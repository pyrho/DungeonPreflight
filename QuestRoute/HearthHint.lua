local addonName, ns = ...

-- HearthHint: where to bind the hearthstone and when, from a priced pickups
-- plan. The pickups route ends at the dungeon (the run happens after the
-- last stop), so the bind is judged by the outside hand-ins that follow the
-- run: binding at an INNKEEPER in a zone the route already stands in costs
-- nothing, and the hearth then covers the trip from the dungeon back toward
-- the hand-ins. Innkeepers come from ns.Inns (QuestieDB Forever NPC data:
-- name, zone uiMapID, x/y, friendly factions) so the hint names a real person
-- to talk to, never a zone that may have no inn at all.
-- Prices come from the routing Estimate; where no leg can be priced the hint
-- falls back to same-zone matches and says no time.

local HearthHint = {}
ns.HearthHint = HearthHint

local MIN_SAVING = 150   -- seconds a re-bind must save to be worth it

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

local function estimate(A, from, to)
    if not (A and type(A.Estimate) == "function" and from and to) then return nil end
    if type(from.z) ~= "number" or type(from.x) ~= "number" or type(from.y) ~= "number" then return nil end
    if type(to.z) ~= "number" or type(to.x) ~= "number" or type(to.y) ~= "number" then return nil end
    local ok, sec = pcall(A.Estimate, from.z, from.x / 100, from.y / 100, to.z, to.x / 100, to.y / 100)
    if ok and type(sec) == "number" then return sec end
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

function HearthHint.Compute(snapshot, plan)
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

    local origin = plan.origin
    local entrance = snapshot.entrance
    if type(entrance) ~= "table" or type(entrance.z) ~= "number"
        or type(entrance.x) ~= "number" or type(entrance.y) ~= "number" then
        entrance = nil
    end
    local A = ns.API and ns.API() or nil
    local priced = false
    if entrance then priced = estimate(A, entrance, hands[1]) ~= nil end

    -- Zones the pickups route stands in: where you are now, then each stop.
    local zoneStop = {}
    local function noteZone(z, index, npc)
        if type(z) ~= "number" then return end
        if zoneStop[z] then return end
        zoneStop[z] = { index = index, npc = npc }
    end
    if origin and type(origin.z) == "number" then noteZone(origin.z, 0, nil) end
    for i, stop in ipairs(stops) do noteZone(stop.z, i, stop.npc) end

    -- Candidate binds are real innkeepers in those zones, friendly to the
    -- player's side. A zone without an inn in the data is never proposed.
    local side = playerSide()
    local inns = type(ns.Inns) == "table" and ns.Inns or {}
    local best, bestSaving, bestSame, bestRank
    for _, inn in ipairs(inns) do
        local zone = zoneStop[inn.z]
        local wire = inn.wire
        local friendly = (side == nil) or (wire == nil) or wire:find(side, 1, true) ~= nil
        if zone and friendly and type(inn.x) == "number" and type(inn.y) == "number" then
            local saving, same = 0, 0
            for _, h in ipairs(hands) do
                if h.z == inn.z then same = same + 1 end
                if priced then
                    local from = estimate(A, entrance, h)
                    local to = estimate(A, inn, h)
                    if from and to and from > to then saving = saving + (from - to) end
                end
            end
            local rank = zone.index or 0
            local better
            if priced then
                better = not best or saving > bestSaving
                    or (saving == bestSaving and (same > bestSame
                        or (same == bestSame and rank < bestRank)))
            else
                better = not best or same > bestSame
                    or (same == bestSame and rank < bestRank)
            end
            if better then
                best, bestSaving, bestSame, bestRank = inn, saving, same, rank
            end
        end
    end

    local bindName
    if ns.BindInfo then
        local ok, name = pcall(ns.BindInfo)
        if ok and type(name) == "string" and name ~= "" then bindName = name end
    end
    hint.bindName = bindName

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
    hint.priced = priced
    if priced then hint.saving = bestSaving end

    -- The client only names the current bind (no coordinates), so compare
    -- names loosely the way the old chat planner did.
    local alreadyThere = bindName
        and string.find(string.lower(bindName), string.lower(hint.zoneName), 1, true) ~= nil

    if alreadyThere then
        hint.action = "keep"
        hint.reason = "bound_there"
    elseif priced and not (bestSaving >= MIN_SAVING) then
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
            add(string.format("Hearth covers the trip out of %s: about %s saved.",
                tostring(hint.dungeon or "the dungeon"), fmtTime(hint.saving)), "muted")
        else
            add("No travel estimate for the post-run legs; chosen by hand-in zone.", "muted")
        end
    elseif hint.action == "keep" then
        local zn = hint.zoneName or (hint.zone and zoneName(hint.zone)) or "?"
        if hint.reason == "bound_there" then
            add(string.format("Keep your bind: %s is already the hand-in zone (%s).",
                tostring(bindName or zn), zn))
        elseif hint.reason == "small_saving" then
            add(string.format("Keep your bind: binding in %s saves less than %s after the run.",
                zn, fmtTime(hint.saving or 0)))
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
