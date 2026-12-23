local addonName, ns = ...

-- Planner: turns one dungeon's quest list into an ordered route.
-- Costs come from Shortest Path Forever's own travel estimates, so flights, boats,
-- portals and the tram are already in the numbers. Ordering is nearest-neighbour
-- from a handful of seeds, keeping quest-chain order; nothing is sent to the client
-- until /dp go and /dp back.

-- Routing API: Nav.lua owns the facade (own travel-cost engine + PathLab
-- journey). ns.API stays replaceable by tests.
local function API()
    if type(ns.API) ~= "function" then return nil end
    return ns.API()
end

local FALLBACK_IN_ZONE = 240   -- seconds across a zone when the engine cannot answer
local FALLBACK_CROSS    = 300

local function cost(a, b)
    if not a or not b then return 0, false end
    local A = API()
    if A and A.Estimate then
        local s = A.Estimate(a.z, a.x / 100, a.y / 100, b.z, b.x / 100, b.y / 100)
        if type(s) == "number" then return s, true end
    end
    if a.z == b.z then
        local dx, dy = (a.x - b.x) / 100, (a.y - b.y) / 100
        return math.sqrt(dx * dx + dy * dy) * FALLBACK_IN_ZONE, false
    end
    return FALLBACK_CROSS, false
end

-- First leg from where the player stands: the estimate is asked with a literal "player" origin
-- so an engine can count hearthstone, Astral Recall and class teleports for the opening leg.
local function costFromPlayer(b)
    local A = API()
    if A and A.Estimate and b then
        local s = A.Estimate("player", nil, nil, b.z, b.x / 100, b.y / 100)
        if type(s) == "number" then return s end
    end
    return nil
end

-- Where the hearthstone is bound (name only: the client has no coordinates for it) and whether it is ready.
function ns.BindInfo()
    local name
    if GetBindLocation then
        local ok, v = pcall(GetBindLocation)
        if ok and type(v) == "string" and v ~= "" then name = v end
    end
    local left
    -- Hearthstone cooldown: GetItemCooldown is absent on Forever 16001, so
    -- prefer C_Item.GetItemCooldown and keep the classic call as fallback.
    local start, dur
    if type(C_Item) == "table" and type(C_Item.GetItemCooldown) == "function" then
        local ok, s, d = pcall(C_Item.GetItemCooldown, 6948)
        if ok then start, dur = s, d end
    elseif type(GetItemCooldown) == "function" then
        local ok, s, d, enable = pcall(GetItemCooldown, 6948)
        if ok and not (enable == 0 and s == 0) then start, dur = s, d end
    end
    local readable = function(v)
        return type(v) == "number" and v == v and not (type(issecretvalue) == "function" and issecretvalue(v))
    end
    if readable(start) and readable(dur) and start > 0 and dur > 1.5 then
        local deadline = start + dur
        local now = GetTime and GetTime() or 0
        if deadline > now then left = deadline - now else left = 0 end
    end
    return name, left
end

local function fmtTime(sec)
    sec = math.floor(sec + 0.5)
    if sec < 60 then return sec .. "s" end
    local m, s = math.floor(sec / 60), sec % 60
    if m < 60 then return (s > 0) and string.format("%dm%02ds", m, s) or (m .. "m") end
    return string.format("%dh%02dm", math.floor(m / 60), m % 60)
end
ns.fmtTime = fmtTime

local function stopKey(s)
    return string.format("%d:%.1f:%.1f", s.z or 0, s.x or 0, s.y or 0)
end

local PLAN = { dun = nil, before = nil, after = nil, orderBefore = nil, orderAfter = nil, out = nil }
ns.PLAN = PLAN

-- Order stops so every chain predecessor comes first. Nearest-neighbour from
-- several seeds, keep the cheapest legal tour.
local function order(stops, start, preds, costOf, fromPlayer)
    local n = #stops
    if n == 0 then return {}, 0 end
    local function legalNext(placed, i)
        local p = preds[i]
        if not p then return true end
        for k = 1, #p do
            if not placed[p[k]] then return false end
        end
        return true
    end
    local function walk(seed)
        local placed, orderOut, total = {}, {}, 0
        local cur = start
        local firstIdx = nil
        if seed and not placed[seed] and legalNext(placed, seed) then
            firstIdx = seed
        end
        for step = 1, n do
            local pick
            if step == 1 and firstIdx then
                pick = firstIdx
            else
                local bestC
                for i = 1, n do
                    if not placed[i] and legalNext(placed, i) then
                        local c = costOf(cur, stops[i])
                        if not bestC or c < bestC then bestC, pick = c, i end
                    end
                end
            end
            if not pick then return nil, math.huge end       -- precedence deadlock, drop this seed
            local leg
            if step == 1 and fromPlayer then
                if start and stops[pick].z == start.z then leg = 0   -- you are already there
                else leg = costFromPlayer(stops[pick]) end
            end
            total = total + (leg or costOf(cur, stops[pick]))
            placed[pick] = true
            orderOut[#orderOut + 1] = pick
            cur = stops[pick]
        end
        return orderOut, total
    end

    local bestOrder, bestTotal = walk(nil)
    for seed = 1, math.min(n, 8) do
        local o, t = walk(seed)
        if o and (not bestTotal or t < bestTotal) then bestOrder, bestTotal = o, t end
    end
    if not bestOrder then
        -- never leave the player without a plan: keep chain order as written
        bestOrder, bestTotal = {}, 0
        local cur = start
        for i = 1, n do
            bestOrder[i] = i
            bestTotal = bestTotal + costOf(cur, stops[i])
            cur = stops[i]
        end
    end
    return bestOrder, bestTotal
end

local function buildStops(dun, side, lvl, pclass)
    local log = ns.LogTitles()
    local takeOf, stops, byKey = {}, {}, {}
    local notes = {}

    local function at(s)
        local k = stopKey(s)
        local st = byKey[k]
        if not st then
            st = { z = s.z, x = s.x, y = s.y, npc = s.n, take = {}, hand = {} }
            byKey[k] = st
            stops[#stops + 1] = st
        end
        if s.n and not st.npc then st.npc = s.n end
        return st
    end

    local used, done, out = {}, 0, {}
    local isDone = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
    for _, q in ipairs(dun.q) do
        local finished = q.i and isDone and isDone(q.i)
        local okSide = (q.s == "B" or q.s == side)
        local okLvl = (q.r == 0 or q.r <= lvl) and q.l <= lvl + 4
        local okClass = (q.c == nil) or (pclass ~= nil and q.c == pclass)
        if finished then
            done = done + 1
        elseif not okSide then
            out[#out + 1] = { n = q.n, why = (q.s == "A" and "Alliance only") or "Horde only" }
        elseif not okLvl then
            out[#out + 1] = { n = q.n, why = "needs level " .. tostring(q.r) }
        elseif not okClass then
            out[#out + 1] = { n = q.n, why = q.c .. " only" }
        elseif okSide and okLvl and okClass then
            used[#used + 1] = q
            local inLog = log[q.n] and true or false
            if not inLog and q.t then
                local st = at(q.t)
                st.take[#st.take + 1] = q.n
                if q.chain then st.chain = true end
                takeOf[q.n] = st
            end
            if type(q.h) == "table" then
                at(q.h).hand[#at(q.h).hand + 1] = q.n
            end
            if not inLog and not q.t then
                notes[#notes + 1] = string.format("%s: no giver outside the dungeon (item start or inside)", q.n)
            end
        end
    end

    -- chain order between pickup stops
    local preds = {}
    for i = 1, #stops do preds[i] = nil end
    for _, q in ipairs(used) do
        if q.p and takeOf[q.p] and takeOf[q.n] then
            local a, b
            for i, st in ipairs(stops) do
                if st == takeOf[q.p] then a = i end
                if st == takeOf[q.n] then b = i end
            end
            if a and b and a == b then
                notes[#notes + 1] = string.format(
                    "%s: %s is taken at this same stop and has to be finished before this unlocks",
                    q.n, q.p)
            elseif a and b then
                preds[b] = preds[b] or {}
                preds[b][#preds[b] + 1] = a
            end
        elseif q.p and not takeOf[q.p] and takeOf[q.n] then
            notes[#notes + 1] = string.format("%s: chain starts with %s, outside this route", q.n, q.p)
        end
    end
    -- one line per quest: first reason wins, so the list does not repeat a name
    local seenWhy, uniq = {}, {}
    for _, o in ipairs(out) do
        if not seenWhy[o.n] then seenWhy[o.n] = true; uniq[#uniq + 1] = o end
    end
    PLAN.out = uniq
    return stops, preds, notes, used, done
end

local function split(stops, ent)
    local before, after = {}, {}
    for _, st in ipairs(stops) do
        local take, hand = #st.take > 0, #st.hand > 0
        if hand and not take then
            after[#after + 1] = st
        elseif take then
            before[#before + 1] = st
            if hand then st.handAtSame = true end
        end
    end
    if ent then
        local e = { z = ent.z, x = ent.x, y = ent.y, npc = nil, take = {}, hand = {}, entrance = true }
        before[#before + 1] = e
    end
    return before, after
end

local function describe(st, kind)
    local bits = {}
    if st.npc then bits[#bits + 1] = st.npc end
    bits[#bits + 1] = ns.ZoneName(st.z) .. string.format(" %.0f,%.0f", st.x, st.y)
    local what = {}
    if #st.take > 0 then what[#what + 1] = "take " .. table.concat(st.take, ", ") end
    if #st.hand > 0 and not st.handAtSame then what[#what + 1] = "hand in " .. table.concat(st.hand, ", ") end
    if st.chain then what[#what + 1] = "|cff7f7f7f(chain)|r" end
    if st.entrance then what[#what + 1] = "dungeon entrance" end
    if #what == 0 then what[#what + 1] = kind or "pass" end
    return table.concat(bits, " |cff7f7f7f-|r ") .. " |cff7f7f7f--|r " .. table.concat(what, " |cff7f7f7f+|r ")
end


function ns.Plan(dun)
    local side, lvl = ns.SIDE, ns.PlayerLevel()
    local _, pclass = UnitClass("player")
    local stops, preds, notes, used, done = buildStops(dun, side, lvl, pclass)
    local before, after = split(stops, dun.ent)

    local start = ns.PlayerSpot()
    local startStop = start or nil

    -- indices inside `before` for precedence
    local predsBefore = {}
    for i, st in ipairs(before) do
        predsBefore[i] = nil
        for j, other in ipairs(stops) do
            if other == st and preds[j] then
                local mapped = {}
                for _, pi in ipairs(preds[j]) do
                    for k, bst in ipairs(before) do
                        if stops[pi] == bst then mapped[#mapped + 1] = k end
                    end
                end
                if #mapped > 0 then predsBefore[i] = mapped end
            end
        end
    end
    -- the entrance is last, always
    for i, st in ipairs(before) do
        if st.entrance then
            predsBefore[i] = predsBefore[i] or {}
            for k = 1, #before do
                if k ~= i then predsBefore[i][#predsBefore[i] + 1] = k end
            end
        end
    end

    local orderBefore, totalBefore = order(before, startStop, predsBefore, cost, startStop ~= nil)

    local entranceStop = before[#orderBefore]
    local handStart = nil
    for _, st in ipairs(before) do
        if st.entrance then handStart = st end
    end
    -- hand-ins are priced from the door, unless you are already in that zone
    local afterStart = handStart or startStop
    if startStop then
        for _, st in ipairs(after) do
            if st.z == startStop.z then afterStart = st; break end
        end
    end
    local orderAfter, totalAfter = order(after, afterStart, {}, cost, false)

    local nChain = 0
    for _, q in ipairs(used) do if q.chain then nChain = nChain + 1 end end
    ns.Print("|cffffd100%s|r  level %d-%d  |cff7f7f7f(%d quests for your level and side%s%s)|r",
        dun.n, dun.lvl[1], dun.lvl[2], #used - nChain,
        nChain > 0 and string.format(" + %d chain pickups", nChain) or "",
        done > 0 and string.format(", %d already done", done) or "")

    if #orderBefore == 0 and #orderAfter == 0 then
        ns.Print("Nothing to route: every listed quest is already in your log or out of level range.")
        return
    end

    if startStop then
        ns.Print("You: %s %.1f,%.1f", ns.ZoneName(startStop.z), startStop.x, startStop.y)
    end
    local function here(st) return (startStop and st.z == startStop.z) and " |cff7f7f7f(here)|r" or "" end

    ns.Print("|cff4caf50Before the door|r (%s travel):", fmtTime(totalBefore))
    local n = 0
    for _, i in ipairs(orderBefore) do
        n = n + 1
        ns.Print("  %d. %s%s", n, describe(before[i]), here(before[i]))
    end
    if #orderAfter > 0 then
        ns.Print("|cff4caf50After the run|r (%s travel):", fmtTime(totalAfter))
        for _, i in ipairs(orderAfter) do
            n = n + 1
            ns.Print("  %d. %s%s", n, describe(after[i]), here(after[i]))
        end
    end

    -- hearthstone: the closing trip is the one a hearth removes
    local visited = {}
    for _, i in ipairs(orderBefore) do visited[before[i].z] = true end
    local hub, hubCost
    for _, st in ipairs(after) do
        if visited[st.z] then                      -- binding there is free: the route already stops in that zone
            local c = cost(dun.ent or handStart, st)
            if not hubCost or c > hubCost then hub, hubCost = st, c end
        end
    end

    local bindName, bindLeft = ns.BindInfo()
    local bindText, bindKnown = nil, bindName ~= nil
    if bindName then
        bindText = bindName
        if bindLeft then
            bindText = bindText .. (bindLeft <= 0 and " (|cff4caf50ready|r)"
                or string.format(" (|cffffd100%s left|r)", fmtTime(bindLeft)))
        end
    elseif bindLeft then
        bindText = (bindLeft <= 0 and "|cff4caf50ready|r" or string.format("%s left", fmtTime(bindLeft)))
    end
    local prefix = bindKnown and ("|cffe6cc80Hearthstone|r now bound to " .. bindText .. ". ")
        or "|cffe6cc80Hearthstone|r "

    if hub and hubCost and hubCost > 150 then
        local onTheWay = false
        for _, i in ipairs(orderBefore) do
            if before[i].z == hub.z then onTheWay = true end
        end
        local zoneName = ns.ZoneName(hub.z)
        local alreadyThere = bindName and bindName:lower():find(zoneName:lower(), 1, true) ~= nil
        if alreadyThere then
            ns.Print(prefix .. "already the right bind - the run leaves you %s from that hand-in, "
                .. "so the cast covers it (about %s saved).", fmtTime(hubCost),
                fmtTime(math.max(0, hubCost - 10)))
        elseif onTheWay then
            ns.Print(prefix .. "bind it in %s while you pick up there: the run leaves you %s from that hand-in.",
                zoneName, fmtTime(hubCost))
        else
            ns.Print(prefix .. "setting it in %s costs a detour, but the run leaves you %s from that hand-in.",
                zoneName, fmtTime(hubCost))
        end
    elseif #after > 0 then
        ns.Print(prefix .. "keep it: the hand-ins are close to the dungeon, or nowhere you are already passing.")
    else
        ns.Print(prefix .. "nothing to hand in outside, so the bind does not matter this run.")
    end

    if PLAN.out and #PLAN.out > 0 then
        local bits = {}
        for _, o in ipairs(PLAN.out) do bits[#bits + 1] = string.format("%s (%s)", o.n, o.why) end
        ns.Print("|cff7f7f7fNot shown:|r %s", table.concat(bits, ", "))
    end
    for _, note in ipairs(notes) do ns.Print("|cff7f7f7fnote:|r %s", note) end
    ns.Print("/dp go for the pickups, /dp back for the hand-ins.")

    PLAN.dun, PLAN.before, PLAN.after = dun, before, after
    PLAN.orderBefore, PLAN.orderAfter = orderBefore, orderAfter
end

local function sendStops(order_, list, label)
    local A = API()
    if not A or not A.NavigateRoute then
        ns.Print("The routing API is not answering, so nothing was sent.")
        return false
    end
    local out = {}
    for _, i in ipairs(order_) do
        local st = list[i]
        local title = st.entrance and (PLAN.dun.n .. " entrance") or (st.npc or "stop")
        local tooltip = {}
        for _, q in ipairs(st.take) do tooltip[#tooltip + 1] = "take: " .. q end
        for _, q in ipairs(st.hand) do
            if not st.handAtSame then tooltip[#tooltip + 1] = "hand in: " .. q end
        end
        out[#out + 1] = {
            map = st.z, x = st.x / 100, y = st.y / 100,
            title = title, tooltip = table.concat(tooltip, "\n"),
        }
    end
    local ok, why = A.NavigateRoute("DungeonPreflight", out)
    if ok then
        ns.Print("%s: %d stops sent to PathLab.", label, #out)
    else
        ns.Print("%s: PathLab refused the route (%s).", label, tostring(why or "refused"))
    end
    return ok
end

function ns.Go()
    if not PLAN.dun then ns.Print("Plan a dungeon first: /dp bfd"); return end
    sendStops(PLAN.orderBefore, PLAN.before, "Pickups")
end

function ns.Back()
    if not PLAN.dun then ns.Print("Plan a dungeon first: /dp bfd"); return end
    if #PLAN.orderAfter == 0 then ns.Print("Nothing to hand in outside for this plan."); return end
    sendStops(PLAN.orderAfter, PLAN.after, "Hand-ins")
end

function ns.Clear()
    local A = API()
    if A and A.Cancel then
        if A.Cancel("DungeonPreflight") then ns.Print("Journey cancelled.")
        else ns.Print("No active Dungeon Preflight journey was cancelled.") end
    else
        ns.Print("The routing API is not answering.")
    end
end

function ns.Probe()
    local A = API()
    if A then
        ns.Print("Routing API: version %s, minor %s (%s)", tostring(A.version), tostring(A.minor),
            tostring(A.backend))
        ns.Print("Estimate: %s   PlanRoute: %s   NavigateRoute: %s   Cancel: %s",
            tostring(A.Estimate ~= nil), tostring(A.PlanRoute ~= nil),
            tostring(A.NavigateRoute ~= nil), tostring(A.Cancel ~= nil))
    else
        ns.Print("Routing API: NOT reachable (Nav.lua did not load).")
    end
    local nav = ns.Nav
    ns.Print("Navigator: PathLab=%s   Estimator: %s",
        tostring(nav and nav.PathLab() ~= nil),
        tostring(nav and nav.TravelReady and nav.TravelReady() and "travel engine" or "zone heuristic"))
    local p = ns.PlayerSpot()
    if p then
        ns.Print("You: %s %.1f,%.1f", ns.ZoneName(p.z), p.x, p.y)
    else
        ns.Print("You: position not readable right now (instance, flight or loading).")
    end
    ns.Print("Side %s, level %d, %d dungeons loaded.", ns.SIDE, ns.PlayerLevel(), #ns.PLAN_DATA)
    ns.Print("GetBindLocation: %s   GetItemCooldown: %s   C_Item.GetItemCooldown: %s",
        tostring(GetBindLocation ~= nil), tostring(GetItemCooldown ~= nil),
        tostring(type(C_Item) == "table" and type(C_Item.GetItemCooldown) == "function"))
    local bn, bl = ns.BindInfo()
    local bindInn = bn and ns.Travel and type(ns.Travel.BindInn) == "function" and ns.Travel.BindInn(bn) or nil
    ns.Print("Bind: %s -> %s   Hearth cooldown: %s", tostring(bn),
        bindInn and (bindInn.name .. " (" .. ns.ZoneName(bindInn.z) .. ")") or "no inn matched",
        bl and fmtTime(bl) or "none/unknown")
    if ns.Travel and type(ns.Travel.Context) == "function" then
        local okCtx, ctx = pcall(ns.Travel.Context)
        if okCtx and type(ctx) == "table" then
            local nTaxi, nSpell = 0, 0
            for _ in pairs(ctx.knownTaxis or {}) do nTaxi = nTaxi + 1 end
            for _ in pairs(ctx.knownSpells or {}) do nSpell = nSpell + 1 end
            ns.Print("Travel context: side=%s class=%s taxis=%d teleports=%d bind=%s stoneReady=%s",
                tostring(ctx.faction), tostring(ctx.class), nTaxi, nSpell, tostring(ctx.bind ~= nil),
                tostring(ctx.hearthstoneReady))
        end
    end
    local d = ns.FindDungeon("bfd")
    if d then
        local c = cost(p, d.ent)
        ns.Print("Estimate you -> %s entrance: %s (%s)", d.n, fmtTime(c),
            ns.Nav and ns.Nav.TravelReady and ns.Nav.TravelReady() and "travel estimate" or "zone heuristic")
    end
end