local addonName, ns = ...

-- HearthHint: where to bind the hearthstone and when, from a priced pickups
-- plan. The pickups route ends at the dungeon (the run happens after the
-- last stop), so the bind is judged by the outside hand-ins that follow the
-- run. Innkeepers come from ns.Inns (QuestieDB Forever NPC data: name, zone
-- uiMapID, x/y, friendly factions) so the hint names a real person to talk to,
-- never a zone that may have no inn at all.
--
-- Scoring prices the real post-run trip instead of summing per-hand-in trips:
--   * no hearth: from the dungeon entrance, visit every outside hand-in point
--     (nearest-neighbour order; legs priced WITHOUT the hearthstone);
--   * keep bind: a 15s hearth cast+load to the inn the player is bound to,
--     then the same tour from there;
--   * bind at inn X: the pickup-route detour to reach X, then 15s and the tour
--     from X.
-- The baseline is the better of "no hearth" and "keep bind"; a re-bind is
-- recommended only when the new inn beats that baseline by MIN_SAVING.
-- Hand-ins that get farther from the new bind count as a cost in the tour,
-- never as a zero.
--
-- Where no leg can be priced the hint falls back to same-zone matches and
-- says no time.

local HearthHint = {}
ns.HearthHint = HearthHint

local MIN_SAVING = 150   -- seconds a re-bind must net to be worth it
local HEARTH_CAST = 15   -- 10s cast + 5s loading, same as Travel/Engine.lua

local function fmtTime(sec)
    if ns.fmtTime then return ns.fmtTime(sec) end
    if type(sec) ~= "number" then return "?" end
    local m = math.floor(sec / 60)
    return string.format("%dm%02ds", m, math.floor(sec - m * 60 + 0.5))
end

local function zoneName(z)
    if ns.ZoneName then
        local ok, name = pcall(ns.ZoneName, z)
        if ok and type(name) == "string" and name ~= "" then return name end
    end
    return "Zone " .. tostring(z)
end

local function playerSide()
    if type(UnitFactionGroup) ~= "function" then return nil end
    local ok, faction = pcall(UnitFactionGroup, "player")
    if not ok or type(faction) ~= "string" then return nil end
    if faction == "Alliance" then return "A" end
    if faction == "Horde" then return "H" end
    return nil
end

local function estimate(A, from, to, noHearth)
    if not (A and type(A.Estimate) == "function" and from and to) then return nil end
    if type(from.z) ~= "number" or type(from.x) ~= "number" or type(from.y) ~= "number" then return nil end
    if type(to.z) ~= "number" or type(to.x) ~= "number" or type(to.y) ~= "number" then return nil end
    local options
    if noHearth then options = { noHearth = true } end
    local key = string.format("%.17g:%.17g:%.17g>%.17g:%.17g:%.17g:%s",
        from.z, from.x, from.y, to.z, to.x, to.y, noHearth and "no-hearth" or "normal")
    if A.estimateCache[key] ~= nil then return A.estimateCache[key] end
    if A.beforeEstimate then A.beforeEstimate() end
    local ok, sec = pcall(A.Estimate, from.z, from.x / 100, from.y / 100, to.z, to.x / 100, to.y / 100, options)
    if ok and type(sec) == "number" then A.estimateCache[key] = sec; return sec end
    return nil
end

-- Outside hand-in points for every quest this plan picks up.
local function collectHands(snapshot, stops)
    local quests = snapshot.quests or {}
    local hands, seen = {}, {}
    for _, stop in ipairs(stops) do
        for _, id in ipairs(stop.questIDs or {}) do
            local quest = quests[id]
            local hand = quest and quest.hand
            if type(hand) == "table" and hand.kind == "outside"
                and type(hand.z) == "number" and type(hand.x) == "number" and type(hand.y) == "number" then
                local key = string.format("%d:%.1f:%.1f", hand.z, hand.x, hand.y)
                if not seen[key] then
                    seen[key] = true
                    hands[#hands + 1] = { z = hand.z, x = hand.x, y = hand.y, npc = hand.npc, id = id }
                end
            end
        end
    end
    return hands
end

-- Nearest-neighbour tour over the hand-in points from `start`. Every leg is
-- priced without the hearthstone: the stone is spent on the landing.
local function tour(A, start, hands)
    local pending = {}
    for i, h in ipairs(hands) do pending[i] = h end
    local total, cur = 0, start
    while #pending > 0 do
        local bi, bs
        for i, h in ipairs(pending) do
            local s = estimate(A, cur, h, true)
            if s and (not bs or s < bs) then bi, bs = i, s end
        end
        if not bi then return nil end
        total = total + bs
        cur = pending[bi]
        table.remove(pending, bi)
    end
    return total
end

-- Extra seconds to visit `inn` during the pickups route: the leg inserted
-- between the stop whose zone the inn is in and the next leg of the plan (for
-- the origin zone: between where the player stands and the first stop).
local function detourSeconds(A, plan, inn, zoneIndex, entrance)
    local stops = plan.stops or {}
    local prev, nextStop
    if zoneIndex == 0 then
        prev = plan.origin
        nextStop = stops[1]
    else
        prev = stops[zoneIndex]
        nextStop = stops[zoneIndex + 1] or entrance
    end
    if not prev then return nil end
    local toInn = estimate(A, prev, inn, false)
    if toInn == nil then return nil end
    if not nextStop then return toInn end
    local fromInn = estimate(A, inn, nextStop, false)
    local direct = estimate(A, prev, nextStop, false)
    if fromInn == nil or direct == nil then return nil end
    local delta = toInn + fromInn - direct
    if delta < 0 then delta = 0 end
    return delta
end

local function trimmedLower(value)
    if type(value) ~= "string" then return nil end
    local t = value:gsub("^%s+", ""):gsub("%s+$", "")
    if t == "" then return nil end
    return t:lower()
end

-- GetBindLocation names the place ("Lakeshire"), so resolve the bind name to
-- an inn: Travel.BindInn (client-derived subzone name / innkeeper name / zone
-- name), with an innkeeper-name fallback for fixtures without the engine.
local function resolveBindInn(name)
    local key = trimmedLower(name)
    if not key then return nil end
    local Travel = ns.Travel
    if type(Travel) == "table" and type(Travel.BindInn) == "function" then
        local ok, inn = pcall(Travel.BindInn, name)
        if ok and type(inn) == "table" then return inn end
    end
    for _, inn in ipairs(type(ns.Inns) == "table" and ns.Inns or {}) do
        if trimmedLower(inn.name) == key then return inn end
    end
    return nil
end

local function compute(snapshot, plan, A)
    if type(snapshot) ~= "table" or type(plan) ~= "table" then return nil end
    local stops = plan.stops or {}
    if #stops == 0 then return nil end
    local dungeon = snapshot.dungeon or snapshot.name or plan.dungeon or "the dungeon"
    local hands = collectHands(snapshot, stops)
    local hint = { dungeon = dungeon, handCount = #hands, stopCount = #stops }
    if #hands == 0 then
        hint.action = "none"
        hint.reason = "no_outside_handins"
        return hint
    end

    local entrance = snapshot.entrance
    if type(entrance) ~= "table" or type(entrance.z) ~= "number"
        or type(entrance.x) ~= "number" or type(entrance.y) ~= "number" then
        entrance = nil
    end
    local bindName
    if ns.BindInfo then
        local ok, name = pcall(ns.BindInfo)
        if ok and type(name) == "string" and name ~= "" then bindName = name end
    end
    hint.bindName = bindName

    -- The three real options: no stone, keep the current bind, or re-bind.
    local noHearth, keepBind, keepInn
    if entrance then
        noHearth = tour(A, entrance, hands)
        if bindName then
            keepInn = resolveBindInn(bindName)
            if keepInn then
                local fromBind = tour(A, keepInn, hands)
                if fromBind then keepBind = HEARTH_CAST + fromBind end
            end
        end
    end
    local baseline, baselineLabel
    if noHearth and keepBind then
        if keepBind <= noHearth then baseline, baselineLabel = keepBind, "keep"
        else baseline, baselineLabel = noHearth, "none" end
    elseif keepBind then baseline, baselineLabel = keepBind, "keep"
    elseif noHearth then baseline, baselineLabel = noHearth, "none" end
    local priced = baseline ~= nil
    hint.priced = priced
    hint.noHearth = noHearth
    hint.keepBind = keepBind
    hint.keepInn = keepInn and keepInn.name or nil
    hint.baseline = baseline
    hint.baselineLabel = baselineLabel

    -- Zones the pickups route stands in: where you are now, then each stop.
    local zoneStop = {}
    local function noteZone(z, index, npc)
        if type(z) ~= "number" then return end
        if zoneStop[z] then return end
        zoneStop[z] = { index = index, npc = npc }
    end
    if plan.origin and type(plan.origin.z) == "number" then noteZone(plan.origin.z, 0, nil) end
    for i, stop in ipairs(stops) do noteZone(stop.z, i, stop.npc) end

    -- Candidate binds are real innkeepers in those zones, friendly to the
    -- player's side. A zone without an inn in the data is never proposed.
    local side = playerSide()
    local inns = type(ns.Inns) == "table" and ns.Inns or {}
    local best, bestSame, bestRank, bestCost, bestDetour
    for _, inn in ipairs(inns) do
        local zone = zoneStop[inn.z]
        local wire = inn.wire
        local friendly = (side == nil) or (wire == nil) or wire:find(side, 1, true) ~= nil
        if zone and friendly and type(inn.x) == "number" and type(inn.y) == "number" then
            local same = 0
            for _, h in ipairs(hands) do
                if h.z == inn.z then same = same + 1 end
            end
            local rank = zone.index or 0
            local cost, detour
            if priced then
                detour = detourSeconds(A, plan, inn, rank, entrance)
                local fromInn = detour and tour(A, inn, hands)
                if fromInn then cost = HEARTH_CAST + fromInn + detour end
            end
            local better
            if priced then
                if cost then
                    better = not best or cost < bestCost
                        or (cost == bestCost and (same > bestSame
                            or (same == bestSame and rank < bestRank)))
                end
            else
                better = not best or same > bestSame
                    or (same == bestSame and rank < bestRank)
            end
            if better then
                best, bestSame, bestRank, bestCost, bestDetour = inn, same, rank, cost, detour or 0
            end
        end
    end
    -- Priced baseline but no candidate could be priced: fall back to the
    -- same-zone count rather than claiming a time.
    if priced and not best then
        priced = false
        hint.priced = false
        hint.baseline = nil
        hint.saving = nil
        for _, inn in ipairs(inns) do
            local zone = zoneStop[inn.z]
            local wire = inn.wire
            local friendly = (side == nil) or (wire == nil) or wire:find(side, 1, true) ~= nil
            if zone and friendly and type(inn.x) == "number" and type(inn.y) == "number" then
                local same = 0
                for _, h in ipairs(hands) do
                    if h.z == inn.z then same = same + 1 end
                end
                local rank = zone.index or 0
                if not best or same > bestSame or (same == bestSame and rank < bestRank) then
                    best, bestSame, bestRank = inn, same, rank
                end
            end
        end
    end

    if not best then
        hint.action = "keep"
        hint.reason = "no_inn"
        return hint
    end

    local zone = zoneStop[best.z]
    hint.zone = best.z
    hint.zoneName = zoneName(best.z)
    hint.inn = { name = best.name, z = best.z, x = best.x, y = best.y }
    hint.stopIndex = zone.index or 0
    hint.npc = zone.npc
    hint.sameZoneHands = bestSame or 0
    if priced and bestCost then
        hint.saving = baseline - bestCost
        hint.detour = bestDetour or 0
        hint.bindCost = bestCost
    end

    local alreadyThere = keepInn and keepInn.name == best.name and keepInn.z == best.z
    if alreadyThere then
        hint.action = "keep"
        hint.reason = "bound_there"
    elseif priced and not ((hint.saving or 0) >= MIN_SAVING) then
        hint.action = "keep"
        hint.reason = "small_saving"
    elseif not priced and hint.sameZoneHands == 0 then
        hint.action = "keep"
        hint.reason = "unpriced"
    else
        hint.action = "bind"
        if zone.index == 0 then
            hint.when = "now"
        elseif zone.index == #stops then
            hint.when = "last_stop"
        else
            hint.when = "stop"
        end
    end
    return hint
end

local function oracle(api, beforeEstimate)
    if not api then return nil end
    return { Estimate = api.Estimate, beforeEstimate = beforeEstimate, estimateCache = {} }
end

function HearthHint.Compute(snapshot, plan)
    return compute(snapshot, plan, oracle(ns.API and ns.API() or nil))
end

-- The synchronous scorer remains available to tests and diagnostics; the live
-- path yields before every oracle call so a long tour cannot monopolize a frame.
-- Does not reach the oracle while suspended: resume only from an actual timer.
function HearthHint.Start(snapshot, plan, callback)
    local cancelled = false
    if not (C_Timer and type(C_Timer.After) == "function") then
        return nil, "timer unavailable"
    end
    local api = ns.API and ns.API() or nil
    local wrapped = oracle(api, function() coroutine.yield() end)
    local thread = coroutine.create(function() return compute(snapshot, plan, wrapped) end)
    local function tick()
        if cancelled then return end
        local ok, result = coroutine.resume(thread)
        if not ok then
            if callback then callback(nil, result) end
        elseif coroutine.status(thread) == "dead" then
            local name
            if ns.BindInfo then
                local readOK, value = pcall(ns.BindInfo)
                if readOK and type(value) == "string" and value ~= "" then name = value end
            end
            if result and result.reason ~= "no_outside_handins" and result.bindName ~= name then
                if callback then callback(nil, "context changed") end
            elseif callback then callback(result) end
        else
            C_Timer.After(0, tick)
        end
    end
    C_Timer.After(0, tick)
    return function() cancelled = true end
end

-- Panel/chat lines for a hint. Bind state is read live so the cooldown
-- counts down between renders.
function HearthHint.Lines(hint)
    local lines = {}
    if type(hint) ~= "table" then return lines end
    local function add(text, tone)
        lines[#lines + 1] = { text = text, tone = tone or "text" }
    end
    local bindName, bindLeft
    if ns.BindInfo then
        local ok, name, left = pcall(ns.BindInfo)
        if ok then bindName, bindLeft = name, left end
    end
    if type(bindName) ~= "string" or bindName == "" then bindName = hint.bindName end

    if hint.action == "none" then
        if hint.reason == "no_outside_handins" then
            add("Nothing to hand in outside after the run - the bind does not matter this run.", "muted")
        else
            add("No pickup stop on this route to bind at.", "muted")
        end
    elseif hint.action == "bind" then
        local zn = hint.zoneName or zoneName(hint.zone)
        local inn = hint.inn
        local innText = inn and string.format("%s (%s, %s)", tostring(inn.name),
            string.format("%.1f", inn.x), string.format("%.1f", inn.y))
            or ("the inn in " .. zn)
        if hint.when == "now" then
            add(string.format("Set your hearthstone in %s now, before you leave: %s.", zn, innText))
        elseif hint.when == "last_stop" then
            add(string.format("Bind your hearthstone at stop %d (%s) at %s in %s - your last stop before %s.",
                hint.stopIndex, tostring(hint.npc or "stop"), innText, zn,
                tostring(hint.dungeon or "the dungeon")))
        else
            add(string.format("Bind your hearthstone at stop %d (%s) at %s in %s.",
                hint.stopIndex, tostring(hint.npc or "stop"), innText, zn))
        end
        if hint.sameZoneHands and hint.sameZoneHands > 0 then
            add(string.format("The outside hand-ins are in %s too - the hearth lands you there.", zn), "muted")
        end
        if hint.saving then
            local versus = hint.baselineLabel == "keep" and "keeping your current bind" or "no hearthstone"
            add(string.format("Hearth covers the trip out of %s: about %s saved vs %s (trip to the inn counted).",
                tostring(hint.dungeon or "the dungeon"), fmtTime(hint.saving), versus), "muted")
        else
            add("No travel estimate for the post-run legs; chosen by hand-in zone.", "muted")
        end
    elseif hint.action == "keep" then
        local zn = hint.zoneName or (hint.zone and zoneName(hint.zone)) or "?"
        if hint.reason == "bound_there" then
            add(string.format("Keep your bind: %s is already the hand-in zone (%s).",
                tostring(bindName or zn), zn))
        elseif hint.reason == "small_saving" then
            local saving = hint.saving or 0
            if saving < 0 then
                add(string.format("Keep your bind: binding in %s would cost about %s after the run.",
                    zn, fmtTime(-saving)))
            else
                add(string.format("Keep your bind: binding in %s saves about %s after the run - under the %s bar.",
                    zn, fmtTime(saving), fmtTime(MIN_SAVING)))
            end
        elseif hint.reason == "no_inn" then
            add("Keep your bind: no innkeeper in the zones this route visits.", "muted")
        else
            add("Keep your bind: no pickup zone matches the outside hand-ins and no travel estimate is available.")
        end
    end

    local bits = {}
    if bindName then
        bits[#bits + 1] = "bound to " .. bindName
    else
        bits[#bits + 1] = "bind unknown"
    end
    if type(bindLeft) == "number" then
        if bindLeft <= 0 then
            bits[#bits + 1] = "hearthstone ready"
        else
            bits[#bits + 1] = "hearthstone ready in " .. fmtTime(bindLeft)
        end
    end
    add("Hearthstone " .. table.concat(bits, ", ") .. ".", "muted")
    return lines
end
