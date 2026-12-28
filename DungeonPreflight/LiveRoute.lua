local addonName, ns = ...

-- Estimates are directional and character-specific. Collect one estimate per timer tick;
-- never substitute synthetic costs when the oracle cannot answer.
local LiveRoute = {}
ns.LiveRoute = LiveRoute
local activeCancel
-- Upper bound on exact-solver DP edge checks per timer tick. Fixed work (not
-- wall-clock) keeps each slice short regardless of client timing precision.
local EXACT_WORK_PER_TICK = 2048

function LiveRoute.Start(stops, finish, callback, progressCb, options)
    if activeCancel then activeCancel() end
    local progress = type(progressCb) == "function" and progressCb or nil
    local forceFirst
    if type(options) == "table" then
        local first = options.forceFirst
        if type(first) == "number" and first >= 1 and first <= #stops
            and first == math.floor(first) then
            forceFirst = first
        end
    end
    local cancelled, finished = false, false
    local function cancel() cancelled = true end
    activeCancel = cancel
    local function done(result, reason)
        if cancelled or finished then return end
        finished = true
        callback(result, reason)
    end
    local A = ns.API and ns.API()
    if not (A and A.version == 2 and (A.minor or 0) >= 13 and A.Estimate) then
        done(nil, "routing API 2.13+ required")
        return cancel
    end
    if not (C_Timer and C_Timer.After) then
        done(nil, "timer unavailable")
        return cancel
    end
    local n, points, jobs, matrix = #stops, {}, {}, {}
    for i, stop in ipairs(stops) do points[i] = stop end
    if finish then points[n + 1] = finish end
    for i = 1, n do jobs[#jobs + 1] = { 0, i } end
    if n == 0 and finish then jobs[#jobs + 1] = { 0, 1 } end
    for i = 1, n do
        for j = 1, n do if i ~= j then jobs[#jobs + 1] = { i, j } end end
        if finish then jobs[#jobs + 1] = { i, n + 1 } end
    end
    local index = 1
    local function placeOf(p) return { map = p.z, x = p.x / 100, y = p.y / 100 } end
    local function normPlace(p)
        if type(p) ~= "table" then return nil end
        if p.interior then
            -- Interior map place (no zone projection): keep the marker so the
            -- panel can collapse the leg onto its surface entry/exit points.
            return { z = p.map or p.z, interior = true }
        end
        local map, x, y = p.map or p.z, p.x, p.y
        if type(map) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then return nil end
        if x >= 0 and x <= 1 and y >= 0 and y <= 1 then
            return { z = map, x = x * 100, y = y * 100 }
        end
        if x > 1 and x <= 100 and y > 1 and y <= 100 then
            return { z = map, x = x, y = y }
        end
        return nil
    end
    -- Travel legs between consecutive ordered stops, via the routing PlanRoute.
    -- Sequential: a new PlanRoute call from the same owner replaces the
    -- pending one. Failures simply leave that hop without travel lines.
    local function collectTravel(finalResult, orderedIndices)
        if type(A.PlanRoute) ~= "function" or #orderedIndices == 0 then
            done(finalResult)
            return
        end
        local travel = {}
        local destPos = 0
        local function nextPair()
            if cancelled or finished then return end
            destPos = destPos + 1
            if progress then progress("travel", math.min(destPos - 1, #orderedIndices), #orderedIndices) end
            if destPos > #orderedIndices then
                finalResult.travel = travel
                done(finalResult)
                return
            end
            local from
            if destPos == 1 then
                from = "player"
            else
                from = placeOf(points[orderedIndices[destPos - 1]])
            end
            local to = placeOf(points[orderedIndices[destPos]])
            local destIndex = destPos
            local fired = false
            local okCall, first = pcall(A.PlanRoute, addonName .. "Travel", from, to,
                function(route, _reason)
                    if fired then return end
                    fired = true
                    if cancelled or finished then return end
                    if type(route) == "table" and type(route.legs) == "table" then
                        local lines = {}
                        for _, leg in ipairs(route.legs) do
                            if type(leg) == "table" and type(leg.text) == "string"
                                and leg.text ~= "" then
                                local seg = { mode = leg.mode, text = leg.text, seconds = leg.seconds }
                                seg.from = normPlace(leg.from)
                                seg.to = normPlace(leg.to)
                                lines[#lines + 1] = seg
                            end
                        end
                        if #lines > 0 then travel[destIndex] = lines end
                    end
                    nextPair()
                end)
            if (not okCall or first == nil) and not fired then
                fired = true
                nextPair()
            end
        end
        nextPair()
    end
    local function finishSolve(best, bestCost)
        if not best then done(nil, "unreachable"); return end
        local result, ordered = {}, {}
        for _, i in ipairs(best) do
            result[#result + 1] = points[i]
            ordered[#ordered + 1] = i
        end
        if finish then
            result[#result + 1] = finish
            ordered[#ordered + 1] = n + 1
        end
        collectTravel({ stops = result, seconds = bestCost }, ordered)
    end
    local function solve()
        if n == 0 then
            if finish and not matrix[0][1] then done(nil, "unreachable"); return end
            done({ stops = finish and { finish } or {}, seconds = finish and matrix[0][1] or 0 })
            return
        end
        -- Nearest-neighbour from each possible first stop (or only the forced
        -- first stop), scored all the way to the exit.
        local best, bestCost
        local firstFrom, firstTo = 1, n
        if forceFirst then firstFrom, firstTo = forceFirst, forceFirst end
        for first = firstFrom, firstTo do
            local used, order, total = { [first] = true }, { first }, matrix[0][first]
            local last = first
            for _ = 2, total and n or 1 do
                local pick, cost
                for nextStop = 1, n do
                    local c = not used[nextStop] and matrix[last][nextStop]
                    if c and (not cost or c < cost) then pick, cost = nextStop, c end
                end
                if not pick then break end
                total, last = total + cost, pick
                used[pick], order[#order + 1] = true, pick
            end
            if total and #order == n and (not finish or matrix[last][n + 1]) then
                if finish then total = total + matrix[last][n + 1] end
                if not bestCost or total < bestCost then best, bestCost = order, total end
            end
        end
        if n <= 12 then
            -- Exact Held-Karp optimum over the directed matrix. Greedy
            -- nearest-neighbour can miss the best tour even when it starts
            -- at the closest stop (its second choice is a trap), so only a
            -- strictly cheaper exact tour replaces the greedy result.
            -- The DP runs in fixed-size work slices across timer ticks so a
            -- 12-stop solve never blocks the tick that finished the matrix.
            local pow2 = {}
            for i = 1, n do pow2[i] = 2 ^ (i - 1) end
            local size = 2 ^ n
            local dp, parent = {}, {}
            local function hasBit(mask, i)
                return math.floor(mask / pow2[i]) % 2 == 1
            end
            if forceFirst then
                local c = matrix[0][forceFirst]
                if type(c) == "number" then
                    local mask = pow2[forceFirst]
                    dp[mask] = { [forceFirst] = c }
                    parent[mask] = { [forceFirst] = 0 }
                end
            else
                for i = 1, n do
                    local c = matrix[0][i]
                    if type(c) == "number" then
                        local mask = pow2[i]
                        dp[mask] = { [i] = c }
                        parent[mask] = { [i] = 0 }
                    end
                end
            end
            local full = size - 1
            local maskCursor = 1
            local function finishExact()
                local exactBest, exactCost, exactLast
                if dp[full] then
                    for last = 1, n do
                        local total = dp[full][last]
                        if total then
                            if finish then
                                local exit = matrix[last] and matrix[last][n + 1]
                                if type(exit) ~= "number" then total = nil else total = total + exit end
                            end
                            if total and (not exactCost or total < exactCost) then
                                exactCost, exactLast = total, last
                            end
                        end
                    end
                end
                if exactLast then
                    exactBest = {}
                    local mask, last = full, exactLast
                    while last ~= 0 do
                        table.insert(exactBest, 1, last)
                        local prev = parent[mask] and parent[mask][last] or 0
                        mask = mask - pow2[last]
                        last = prev
                    end
                    if #exactBest == n and (not bestCost or exactCost < bestCost) then
                        best, bestCost = exactBest, exactCost
                    end
                end
                finishSolve(best, bestCost)
            end
            local function stepExact()
                if cancelled or finished then return end
                local work = 0
                while maskCursor <= full do
                    local mask = maskCursor
                    local row = dp[mask]
                    if row then
                        for last = 1, n do
                            local base = row[last]
                            if base and hasBit(mask, last) then
                                local edges = matrix[last]
                                if edges then
                                    for nxt = 1, n do
                                        if not hasBit(mask, nxt) then
                                            work = work + 1
                                            local c = edges[nxt]
                                            if type(c) == "number" then
                                                local nmask = mask + pow2[nxt]
                                                local cost = base + c
                                                if not dp[nmask] then dp[nmask] = {} parent[nmask] = {} end
                                                if not dp[nmask][nxt] or cost < dp[nmask][nxt] then
                                                    dp[nmask][nxt] = cost
                                                    parent[nmask][nxt] = last
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                    maskCursor = maskCursor + 1
                    work = work + 1
                    if work >= EXACT_WORK_PER_TICK then break end
                end
                if maskCursor > full then
                    finishExact()
                else
                    C_Timer.After(0, stepExact)
                end
            end
            stepExact()
            return
        end
        finishSolve(best, bestCost)
    end
    local loadRetries = 0
    local function tick()
        if cancelled then return end
        local edge = jobs[index]
        if not edge then solve(); return end
        local from, to = edge[1], edge[2]
        local p, target = points[from], points[to]
        local seconds, reason
        if from == 0 then
            seconds, reason = A.Estimate("player", nil, nil, target.z, target.x / 100, target.y / 100)
        else
            seconds, reason = A.Estimate(p.z, p.x / 100, p.y / 100, target.z, target.x / 100, target.y / 100)
        end
        if type(seconds) ~= "number" or seconds < 0 then
            if reason == "unreachable" then seconds = false
            elseif reason == "loading" or reason == "combat" or reason == nil then
                -- The oracle has not answered yet (first pricing of the session, or
                -- combat): retry this job instead of aborting the whole plan.
                loadRetries = loadRetries + 1
                if loadRetries > 40 then done(nil, reason or "loading"); return end
                if progress then progress("loading", index - 1, #jobs) end
                C_Timer.After(0.25, tick)
                return
            else done(nil, reason or "invalid estimate"); return end
        end
        loadRetries = 0
        matrix[from] = matrix[from] or {}
        matrix[from][to] = seconds
        index = index + 1
        if progress then progress("estimate", index - 1, #jobs) end
        C_Timer.After(0, tick)
    end
    C_Timer.After(0, tick)
    return cancel
end
