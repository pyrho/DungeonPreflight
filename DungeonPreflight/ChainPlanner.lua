local addonName, ns = ...

-- ChainPlanner: a pure quest-chain action planner. It never calls a client API,
-- never moves the player and never sends a route; it only turns normalized journal
-- data plus live quest state into routeable frontiers and explicit refusals.
--
-- INTERFACE
--   local result, reason = ns.ChainPlanner.Actions(snapshot, phase, state)
--
-- snapshot (from ns.JournalData.Read or an equivalent adapter):
--   {
--     dungeon = "Dungeon name",              -- JournalData's canonical name
--     name = "Dungeon name",                 -- optional alternate display name
--     candidates = { questID, ... },         -- optional; nil means every known quest
--     entrance = { z=mapID, x=0..100, y=0..100, npc="...", npcID=?, unverified=? },
--     warnings = { "adapter diagnostic", ... },
--     quests = {
--       [questID] = {
--         id = questID, name = "Quest name",
--         required = 50,                     -- minimum level; nil/0 means none
--         faction = "A"|"H"|"B"|"Alliance"|"Horde"|"Both",
--         classOnly = nil|false|classID|"CLASS"|{classID or "CLASS", ...},
--         gateUnknown = true|"reason",       -- an unresolved non-level/faction/class gate
--         pre = { questID, ... },            -- ordered AND prerequisites
--         take       = location,             -- pickup
--         objective  = location,             -- current quest objective
--         hand       = location|"same"|"inside",
--       }
--     }
--   }
--
-- location =
--   { kind = "outside", z=mapID, x=0..100, y=0..100, npc="...", npcID=? }
--   { kind = "inside" } | { kind = "item", inside=true? } | { kind = "unknown", reason=? }
--   `trusted = false` refuses an outside location. Kind is mandatory: coordinates
--   without an explicit "outside" kind are never used. There is no 0..1 conversion
--   and no clamping; this module passes the project's 0..100 units through.
--
-- state (live, from ns.CharacterState.Read or an equivalent adapter):
--   {
--     level = 55, faction = "Alliance"|"Horde"|"A"|"H", class = classID|"CLASS",
--     quest = { [questID] = "done"|"complete"|"active"|"available"|"failed" },
--             -- CharacterState.Read shape: done=turned in, complete=ready hand-in,
--             -- available=not started, failed=unknown; this is not the canonical map.
--     quests = { [questID] = "completed"|"active_complete"|"active"|"unknown"|"not_started" },
--     completed = set/array, active = set/array, activeComplete = set/array,
--     unknown = set/array, insideDungeon = true|false|nil,
--     position = { z=mapID, x=0..100, y=0..100 },   -- context only
--   }
--   `quests` is the canonical map and overrides `quest` when both are present.
--   Absent quest state means not started. Explicit "unknown" is never eligible.
--   active values may be `{ isComplete=true }`.
--
-- phase = "before" | "after" | "both"
--   before: pickups, current outside objectives and ready hand-ins that unlock work
--   after:  ready (active_complete) hand-ins only
--   both:   every currently actionable frontier
--
-- result =
--   {
--     phase, status, complete, entrance, dungeon, snapshotWarnings,
--     stops = { { z, x, y, npc, npcID?, actions={labels}, questIDs={ids} } },
--     notes = { string, ... },
--     actions = { { id, name, kind="take"|"objective"|"handin", phase,
--                   depth, label, location={...} } },
--     inside = { same shape, plus item=true for item-based instance steps },
--     blocked = { { id, name, code, reason, waitingOn?, requiredLevel? } },
--     unavailable = { { id, name, code, reason, requiredLevel?, level? } },
--     inProgress = { { id, name, nextKind, code, routable } },
--     completed = { { id, name } },
--     priorTrips = { { id, name, unlocks={questID,...} } },
--     frontier = { questID, ... },
--     counts = { quests, actions, stops, blocked, unavailable, inProgress,
--                completed, priorTrips, inside },
--   }
--   status is one of complete, empty, actions, blocked, unavailable, inside,
--   in_progress, no_actions. `complete` is true only when every candidate and its
--   prerequisite closure is turned in; zero stops alone never means complete.
--
-- LIMITS THE CALLER MUST NORMALIZE
--   * Every `pre` id must be a quest. DungeonJournal `itemStep` and `breadcrumb`
--     pseudo-steps are chain mechanics, not quests with quest-log state; the
--     adapter must either drop/merge them or set gateUnknown on the quest. This
--     planner does not interpret `chainSteps`, race, profession, required-item,
--     repeatable or other journal-specific gates. Set `gateUnknown` for any gate
--     the adapter cannot prove, so a pickup is held back instead of guessed.
--   * `pre` is an ordered AND list. Alternative prerequisites are not represented.
--   * The planner is pure and stateless: call it again after any quest/character
--     change. It never calls a client API, moves the player or sends a route.
--
-- All text is generated here from quest names and codes. The journal's narrative
-- text is neither required nor copied.

local ChainPlanner = {}
ns.ChainPlanner = ChainPlanner
ChainPlanner.VERSION = 1

local CLASS_BY_ID = {
    [1] = "WARRIOR", [2] = "PALADIN", [3] = "HUNTER", [4] = "ROGUE",
    [5] = "PRIEST", [6] = "DEATHKNIGHT", [7] = "SHAMAN", [8] = "MAGE",
    [9] = "WARLOCK", [11] = "DRUID",
}
local CLASS_TOKENS = {}
for _, token in pairs(CLASS_BY_ID) do CLASS_TOKENS[token] = true end

local function tonumberID(value)
    local n = tonumber(value)
    if type(n) ~= "number" or n <= 0 or n % 1 ~= 0 then return nil end
    return n
end

local function classToken(value)
    if type(value) == "number" then return CLASS_BY_ID[value] end
    if type(value) ~= "string" then return nil end
    local token = value:upper():gsub("[%s_%-]", "")
    local numeric = tonumber(value)
    if numeric then return CLASS_BY_ID[numeric] end
    if CLASS_TOKENS[token] then return token end
    return nil
end

local function normFaction(value)
    if type(value) ~= "string" then return nil end
    local token = value:upper():gsub("[%s_%-]", "")
    if token == "A" or token == "ALLIANCE" then return "A" end
    if token == "H" or token == "HORDE" then return "H" end
    if token == "B" or token == "BOTH" or token == "ANY" or token == "NEUTRAL" then return "B" end
    return nil
end

local function normState(value)
    if type(value) == "table" then
        if value.state ~= nil then return normState(value.state) end
        if value.completed == true then return "completed" end
        if value.isComplete == true or value.isComplete == 1
            or value.complete == true or value.ready == true
            or value.activeComplete == true then
            return "active_complete"
        end
        if value.isComplete ~= nil or value.complete ~= nil or value.ready ~= nil
            or value.active ~= nil or value.inProgress ~= nil then
            return "active"
        end
        return "unknown"
    end
    if type(value) == "number" then
        if value == 1 then return "active_complete" end
        if value == 0 then return "active" end
        return "unknown"
    end
    if type(value) ~= "string" then return nil end
    local token = value:lower():gsub("[%s_%-]", "")
    if token == "completed" or token == "done" or token == "turnedin"
        or token == "finished" then return "completed" end
    if token == "activecomplete" or token == "complete" or token == "ready"
        or token == "readytoturnin" or token == "objectivecomplete" then
        return "active_complete"
    end
    if token == "active" or token == "inprogress" or token == "incomplete"
        or token == "started" then return "active" end
    if token == "unknown" or token == "?" then return "unknown" end
    if token == "notstarted" or token == "available" or token == "none" then
        return "not_started"
    end
    return "unknown"
end

local function normCharacterState(value)
    -- CharacterState.Read uses a singular `quest` map with client-facing tokens:
    -- done = turned in, complete = active and ready to hand in, available = not taken.
    if type(value) == "table" then return normState(value) end
    if type(value) ~= "string" then return nil end
    local token = value:lower():gsub("[%s_%-]", "")
    if token == "done" or token == "completed" or token == "turnedin" then
        return "completed"
    end
    if token == "complete" or token == "ready" then return "active_complete" end
    if token == "active" or token == "inprogress" then return "active" end
    if token == "available" or token == "notstarted" then return "not_started" end
    if token == "failed" or token == "unknown" then return "unknown" end
    return "unknown"
end

local function collectIDs(value)
    local set = {}
    if type(value) ~= "table" then return set end
    local n = #value
    local sequential = true
    for key in pairs(value) do
        if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > n then
            sequential = false
            break
        end
    end
    if sequential and n > 0 then
        for i = 1, n do
            local entry = value[i]
            if type(entry) == "number" then
                local id = tonumberID(entry)
                if id then set[id] = true end
            elseif type(entry) == "string" then
                local id = tonumberID(entry)
                if id then set[id] = true end
            elseif type(entry) == "table" then
                local id = tonumberID(entry.id)
                if id then set[id] = true end
            end
        end
    else
        for key, entry in pairs(value) do
            local id = tonumberID(key)
            if id and entry then set[id] = true end
        end
    end
    return set
end

local function stateView(state)
    if type(state) ~= "table" then return nil, "live state must be a table" end
    local completed = collectIDs(state.completed)
    local unknown = collectIDs(state.unknown)
    local active, activeComplete = {}, {}
    if type(state.active) == "table" then
        local n = #state.active
        local sequential = true
        for key in pairs(state.active) do
            if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > n then
                sequential = false
                break
            end
        end
        if sequential and n > 0 then
            for i = 1, n do
                local id = tonumberID(state.active[i])
                if id then active[id] = true end
            end
        else
            for key, value in pairs(state.active) do
                local id = tonumberID(key)
                if id and value then
                    local normalized = normState(value)
                    if normalized == "completed" then
                        completed[id] = true
                    elseif normalized == "active_complete" then
                        activeComplete[id] = true
                    elseif normalized == "unknown" then
                        unknown[id] = true
                    else
                        active[id] = true
                    end
                end
            end
        end
    end
    for id in pairs(collectIDs(state.activeComplete)) do activeComplete[id] = true end

    local explicit = {}
    local function applyQuestMap(map, mapper)
        if type(map) ~= "table" then return end
        for key, value in pairs(map) do
            local id = tonumberID(key)
            if id then
                local normalized = mapper(value)
                if normalized then explicit[id] = normalized end
            end
        end
    end
    applyQuestMap(state.quest, normCharacterState)
    applyQuestMap(state.quests, normState)

    local level = tonumber(state.level or state.playerLevel)
    if not level or level <= 0 then level = nil end
    local rawFaction = state.faction or state.side
    local faction = normFaction(rawFaction)
    if faction == "B" then faction = nil end
    local class = state.classID or state.class
    local token = classToken(class)
    local inside = state.insideDungeon == true or state.inside == true

    local function stateFor(id)
        if completed[id] then return "completed" end
        local known = explicit[id]
        if known then return known end
        if activeComplete[id] then return "active_complete" end
        if active[id] then return "active" end
        if unknown[id] then return "unknown" end
        return "not_started"
    end

    return {
        level = level,
        faction = faction,
        classToken = token,
        classRaw = class,
        insideDungeon = inside,
        stateFor = stateFor,
        skipped = type(state.skipped) == "table" and state.skipped or {},
        itemCounts = type(state.itemCounts) == "table" and state.itemCounts or {},
    }
end

local function normalizeGroups(value)
    if value == nil then return nil, false end
    if type(value) ~= "table" then return nil, true end
    local groups, invalid = {}, false
    for _, raw in ipairs(value) do
        if type(raw) ~= "table" then
            invalid = true
        else
            local mode = raw.mode
            if mode == "item" then
                local id = tonumberID(raw.id)
                local item
                if type(raw.item) == "table" then
                    item = {
                        id = tonumberID(raw.item.id),
                        name = type(raw.item.name) == "string" and raw.item.name or nil,
                        quality = raw.item.quality,
                        note = type(raw.item.note) == "string" and raw.item.note or nil,
                        count = tonumberID(raw.item.count),
                    }
                end
                groups[#groups + 1] = {
                    mode = "item",
                    id = id,
                    name = type(raw.name) == "string" and raw.name or nil,
                    item = item,
                    inside = raw.inside == true or nil,
                    count = tonumberID(raw.count),
                }
            elseif mode == "all" or mode == "any" then
                local ids = {}
                if type(raw.ids) ~= "table" then
                    invalid = true
                else
                    for _, entry in ipairs(raw.ids) do
                        local id = tonumberID(entry)
                        if id then ids[#ids + 1] = id else invalid = true end
                    end
                    for key in pairs(raw.ids) do
                        if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > #ids then
                            invalid = true
                        end
                    end
                end
                if #ids == 0 then invalid = true end
                groups[#groups + 1] = { mode = mode, ids = ids, choice = raw.choice }
            else
                invalid = true
            end
        end
    end
    for key in pairs(value) do
        if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > #value then invalid = true end
    end
    return groups, invalid
end

local function idArray(value)
    local out = {}
    if type(value) ~= "table" then return out end
    for _, entry in ipairs(value) do
        local id = tonumberID(entry)
        if id then out[#out + 1] = id end
    end
    return out
end

local function normalizeQuest(key, raw, arrayMode)
    if type(raw) ~= "table" then return nil, "quest record must be a table" end
    local id
    if arrayMode then
        id = tonumberID(raw.id)
        if not id then return nil, "array quest record has no valid id" end
    else
        local keyID = tonumberID(key)
        if not keyID then return nil, "invalid quest id key: " .. tostring(key) end
        id = tonumberID(raw.id)
        if raw.id ~= nil and not id then return nil, "invalid quest id: " .. tostring(raw.id) end
        if id and id ~= keyID then return nil, "quest id does not match its map key" end
        id = keyID
    end

    local pre, preInvalid, preSeen = {}, false, {}
    if raw.pre == nil then
        pre = {}
    elseif type(raw.pre) == "table" then
        for _, value in ipairs(raw.pre) do
            local preID = tonumberID(value)
            if preID then
                if not preSeen[preID] then
                    preSeen[preID] = true
                    pre[#pre + 1] = preID
                end
            else
                preInvalid = true
            end
        end
        for preKey in pairs(raw.pre) do
            if type(preKey) ~= "number" or preKey % 1 ~= 0 or preKey < 1 or preKey > #raw.pre then
                preInvalid = true
            end
        end
    else
        preInvalid = true
    end

    local preGroups, groupsInvalid = normalizeGroups(raw.preGroups)
    if raw.preGroups ~= nil and groupsInvalid then preInvalid = true end
    local optionalIDs = idArray(raw.optionalIDs)

    local gateUnknown = raw.gateUnknown
    if gateUnknown == nil then gateUnknown = raw.gatesUnknown end
    if gateUnknown == nil then gateUnknown = raw.unknownGate end
    if gateUnknown == nil and type(raw.gates) == "table" and raw.gates.unknown then
        gateUnknown = raw.gates.reason or true
    end
    if type(raw.unknownGates) == "table" and #raw.unknownGates > 0 then
        gateUnknown = table.concat(raw.unknownGates, ", ")
    end

    local faction = raw.faction
    if faction == nil then faction = raw.side end

    return {
        id = id,
        name = type(raw.name) == "string" and raw.name ~= "" and raw.name or ("quest " .. id),
        required = raw.required,
        faction = faction,
        classOnly = raw.classOnly,
        gateUnknown = gateUnknown,
        pre = pre,
        preGroups = preGroups,
        preInvalid = preInvalid,
        optional = raw.optional == true or raw.breadcrumb == true,
        breadcrumb = raw.breadcrumb == true,
        repeatable = raw.repeatable == true or nil,
        choice = raw.choice,
        doneBy = idArray(raw.doneBy),
        doneByLog = idArray(raw.doneByLog),
        suppressedBy = idArray(raw.suppressedBy),
        optionalIDs = optionalIDs,
        take = raw.take,
        hand = raw.hand,
        objective = raw.objective,
        objectiveGoals = raw.objectiveGoals,
        objectivePoints = raw.objectivePoints,
        missing = raw.missing == true,
    }
end

local function questDependencies(quest)
    local out = {}
    if type(quest.preGroups) == "table" then
        for _, group in ipairs(quest.preGroups) do
            if group.mode ~= "item" then
                for _, id in ipairs(group.ids or {}) do out[#out + 1] = id end
            end
        end
    else
        for _, id in ipairs(quest.pre or {}) do out[#out + 1] = id end
    end
    return out
end

local function normalizeSnapshot(snapshot)
    if type(snapshot) ~= "table" then return nil, "snapshot must be a table" end
    local rawQuests = snapshot.quests
    if type(rawQuests) ~= "table" then
        return nil, "snapshot.quests must be a map by quest id"
    end

    local n = #rawQuests
    local arrayMode = n > 0
    if arrayMode then
        for key in pairs(rawQuests) do
            if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > n then
                arrayMode = false
                break
            end
        end
    end

    local quests = {}
    for key, raw in pairs(rawQuests) do
        local quest, err = normalizeQuest(key, raw, arrayMode)
        if not quest then return nil, err end
        if quests[quest.id] then return nil, "duplicate quest id " .. quest.id end
        quests[quest.id] = quest
    end

    local candidateSet, candidates = {}, {}
    local function addCandidate(id)
        if not candidateSet[id] then
            candidateSet[id] = true
            candidates[#candidates + 1] = id
        end
    end
    if snapshot.candidates == nil then
        for id in pairs(quests) do addCandidate(id) end
    elseif type(snapshot.candidates) ~= "table" then
        return nil, "snapshot.candidates must be an array of quest ids"
    else
        for _, value in ipairs(snapshot.candidates) do
            local id = tonumberID(value)
            if not id then return nil, "invalid candidate quest id: " .. tostring(value) end
            addCandidate(id)
        end
    end

    local targetSet, targets = {}, {}
    local function addTarget(id)
        if not targetSet[id] then
            targetSet[id] = true
            targets[#targets + 1] = id
        end
    end
    for _, id in ipairs(candidates) do addTarget(id) end
    local cursor = 1
    while cursor <= #targets do
        local id = targets[cursor]
        cursor = cursor + 1
        local quest = quests[id]
        if quest then
            for _, preID in ipairs(questDependencies(quest)) do addTarget(preID) end
            for _, optionalID in ipairs(quest.optionalIDs) do addTarget(optionalID) end
        end
    end
    table.sort(targets)

    local displayName = snapshot.name
    if type(displayName) ~= "string" or displayName == "" then
        displayName = snapshot.dungeon
    end
    if type(displayName) ~= "string" or displayName == "" then displayName = "the dungeon" end

    return {
        name = displayName,
        dungeon = snapshot.dungeon,
        entrance = snapshot.entrance,
        warnings = snapshot.warnings,
        quests = quests,
        candidateSet = candidateSet,
        candidates = candidates,
        targetSet = targetSet,
        targets = targets,
    }
end

local function computeDepths(quests, targets)
    local depth, cyclic, stack = {}, {}, {}
    local function walk(id)
        if depth[id] then return depth[id] end
        if cyclic[id] then return nil end
        if stack[id] then
            cyclic[id] = true
            return nil
        end
        local quest = quests[id]
        if not quest then
            depth[id] = 1
            return 1
        end
        stack[id] = true
        local maxDepth = 0
        for _, preID in ipairs(questDependencies(quest)) do
            local preDepth = walk(preID)
            if not preDepth then
                cyclic[id] = true
            elseif preDepth > maxDepth then
                maxDepth = preDepth
            end
        end
        stack[id] = nil
        if cyclic[id] then return nil end
        depth[id] = maxDepth + 1
        return depth[id]
    end
    for _, id in ipairs(targets) do walk(id) end
    for _, id in ipairs(targets) do
        if not depth[id] then depth[id] = #targets + 1 end
    end
    return depth, cyclic
end

local function locationInfo(location)
    if location == nil then return { kind = "unknown", reason = "missing" } end
    if type(location) == "string" then
        if location == "inside" then return { kind = "inside" } end
        if location == "same" then return { kind = "same" } end
        return { kind = "unknown", reason = "text location" }
    end
    if type(location) ~= "table" then
        return { kind = "unknown", reason = "not a location table" }
    end

    local kind = location.kind
    if kind == nil then
        if location.inside == true then kind = "inside" else kind = "unknown" end
    end
    if kind == "same" then return { kind = "same" } end
    if kind == "inside" or (kind == "outside" and location.inside == true) then
        return {
            kind = "inside",
            z = location.z or location.mapID,
            x = location.x,
            y = location.y,
            npc = location.npc,
            npcID = location.npcID,
        }
    end
    if kind == "item" then
        return {
            kind = "item",
            inside = (location.inside == true or location.space == "instance") or nil,
            reason = location.reason,
        }
    end
    if kind ~= "outside" then
        return {
            kind = "unknown",
            reason = location.reason or ("unsupported location kind " .. tostring(kind)),
        }
    end

    local z = location.z or location.mapID
    local x, y = location.x, location.y
    local base = { kind = "outside", z = z, x = x, y = y, npc = location.npc, npcID = location.npcID }
    if location.trusted == false or location.verified == false or location.unverified == true then
        base.invalid = true
        base.reason = "untrusted"
        return base
    end
    if type(z) ~= "number" or z <= 0 or z % 1 ~= 0
        or type(x) ~= "number" or type(y) ~= "number"
        or x ~= x or y ~= y or x < 0 or x > 100 or y < 0 or y > 100 then
        base.invalid = true
        base.reason = "coordinates"
        return base
    end
    return base
end

local function insideStep(location)
    return location.kind == "inside"
        or (location.kind == "item" and location.inside == true)
end

local function handLocation(quest)
    local hand = quest.hand
    if hand == "same" or (type(hand) == "table" and hand.kind == "same") then
        hand = quest.take
    end
    return locationInfo(hand)
end

local function gateOf(quest, view)
    if quest.missing then
        return "blocked", "quest_missing", "quest record is missing"
    end
    if quest.gateUnknown then
        local reason = "pickup blocked: requirements unverified"
        if type(quest.gateUnknown) == "string" and quest.gateUnknown ~= "" then
            reason = reason .. " (" .. quest.gateUnknown .. ")"
        end
        return "blocked", "gate_unknown", reason
    end

    local required = quest.required
    if required ~= nil and required ~= 0 then
        local n = tonumber(required)
        if not n or n < 0 or n % 1 ~= 0 then
            return "blocked", "level_unknown", "pickup blocked: level requirement unknown"
        end
        if n > 0 then
            if not view.level then
                return "blocked", "level_unknown",
                    "pickup blocked: player level unknown; level " .. n .. " required"
            end
            if view.level < n then
                return "unavailable", "level_too_low",
                    "pickup blocked: level " .. n .. " required; player is " .. view.level
            end
        end
    end

    local faction = normFaction(quest.faction)
    if not faction then
        return "blocked", "faction_unknown", "pickup blocked: faction unknown or unverified"
    end
    if faction ~= "B" then
        if not view.faction then
            return "blocked", "faction_unknown", "pickup blocked: player faction unknown"
        end
        if faction ~= view.faction then
            return "unavailable", "faction_mismatch", "pickup blocked: wrong faction"
        end
    end

    local classOnly = quest.classOnly
    if classOnly ~= nil and classOnly ~= false and classOnly ~= "" then
        if classOnly == true then
            return "blocked", "class_unknown",
                "pickup blocked: class restriction unresolved"
        end
        local allowed = {}
        if type(classOnly) == "table" then
            local n = #classOnly
            if n > 0 then
                for i = 1, n do allowed[#allowed + 1] = classOnly[i] end
            else
                for key, value in pairs(classOnly) do
                    if value then
                        if type(key) == "number" then allowed[#allowed + 1] = key
                        else allowed[#allowed + 1] = value end
                    end
                end
            end
        elseif type(classOnly) == "string" then
            for part in classOnly:gmatch("[^,;%s]+") do allowed[#allowed + 1] = part end
        else
            allowed[1] = classOnly
        end
        if #allowed == 0 then
            return "ok"
        end
        if not view.classToken then
            return "blocked", "class_unknown",
                "pickup blocked: player class unknown for a class-restricted quest"
        end
        local match = false
        for _, value in ipairs(allowed) do
            if classToken(value) == view.classToken then match = true; break end
        end
        if not match then
            return "unavailable", "class_mismatch", "pickup blocked: wrong class"
        end
    end

    return "ok"
end

local function effectiveState(quest, view)
    local state = view.stateFor(quest.id)
    if state == "unknown" and view.skipped[quest.id] then
        return "skipped", view.skipped[quest.id]
    end
    if state == "completed" or state == "active" or state == "active_complete"
        or state == "unknown" then
        return state
    end
    -- DungeonJournal QUEST_DONE_BY is an alternative-completion map: a completed
    -- alternative satisfies this quest. QUEST_DONE_BY_LOG is different: an
    -- alternative merely present in the log makes this quest unavailable (it is
    -- skipped, not completed), so it must not satisfy a later choice group.
    for _, id in ipairs(quest.doneBy) do
        if view.stateFor(id) == "completed" then return "completed", id end
    end
    for _, id in ipairs(quest.doneByLog) do
        local other = view.stateFor(id)
        if other == "active" or other == "active_complete" then return "skipped", id end
    end
    -- A breadcrumb is optional and DJ loses it as soon as a follower is known.
    if quest.optional and #quest.suppressedBy > 0 then
        for _, id in ipairs(quest.suppressedBy) do
            if view.stateFor(id) == "completed" then return "skipped", id end
        end
        for _, id in ipairs(quest.suppressedBy) do
            local other = view.stateFor(id)
            if other == "active" or other == "active_complete" then return "skipped", id end
        end
    end
    return state
end

local function groupStatus(group, dependent, view, quests, cyclic)
    if group.mode == "item" then
        local own = view.stateFor(dependent.id)
        if own == "active" or own == "active_complete" or own == "completed" then
            return "satisfied"
        end
        -- Possessing the step's item satisfies the step before the dependent
        -- quest is taken. Required count defaults to 1; JournalData does not
        -- emit a count today, so quality is never mistaken for a quantity.
        -- An unreadable count (absent from itemCounts) fails closed: the
        -- step stays an explicit item blocker, never a guessed satisfaction.
        local required = (group.item and group.item.count) or group.count or 1
        local itemID = group.item and group.item.id
        local have = itemID and view.itemCounts and view.itemCounts[itemID] or nil
        if type(issecretvalue) == "function" and issecretvalue(have) then have = nil end
        if type(have) == "number" and have >= required then
            return "satisfied"
        end
        return "item", { item = group }
    end

    local ids = group.ids or {}
    local completed, active, unknown, missing, unavailable, queued = 0, {}, {}, {}, {}, {}
    local allCompleted = #ids > 0
    for _, id in ipairs(ids) do
        local target = quests[id]
        if cyclic[id] then return "cycle", { ids = ids } end
        if not target or target.missing then
            missing[#missing + 1] = id
            allCompleted = false
        else
            local state = effectiveState(target, view)
            if state == "completed" then
                completed = completed + 1
            else
                allCompleted = false
                if state == "active" or state == "active_complete" then
                    active[#active + 1] = id
                elseif state == "unknown" then
                    unknown[#unknown + 1] = id
                elseif state == "not_started" then
                    if gateOf(target, view) == "unavailable" then
                        unavailable[#unavailable + 1] = id
                    else
                        queued[#queued + 1] = id
                    end
                else
                    queued[#queued + 1] = id
                end
            end
        end
    end

    if group.mode == "all" then
        if allCompleted then return "satisfied" end
        local waiting = {}
        for _, id in ipairs(active) do waiting[#waiting + 1] = id end
        for _, id in ipairs(queued) do waiting[#waiting + 1] = id end
        return "pending", { waitingOn = waiting, missing = missing, unknown = unknown,
            unavailable = unavailable }
    end

    if completed > 0 then return "satisfied" end
    if #active > 0 then return "pending", { waitingOn = active, active = true } end
    if #missing > 0 then return "missing", { missing = missing } end
    if #unknown > 0 then return "unknown", { unknown = unknown } end
    if #unavailable > 0 then return "unavailable", { unavailable = unavailable } end
    return "pending", { waitingOn = queued, choice = true }
end

local function currentStepInside(id, view, quests)
    local quest = quests[id]
    if not quest then return false end
    local questState = view.stateFor(id)
    if questState == "completed" or questState == "unknown" then return false end
    if questState == "active_complete" then
        return insideStep(handLocation(quest))
    elseif questState == "active" then
        return insideStep(locationInfo(quest.objective))
    elseif questState == "not_started" then
        return insideStep(locationInfo(quest.take))
    end
    return false
end

local function nameList(ids, quests)
    local names = {}
    for _, id in ipairs(ids) do
        local quest = quests[id]
        names[#names + 1] = quest and quest.name or ("quest " .. id)
    end
    return table.concat(names, ", ")
end

local function prerequisiteStatus(quest, view, quests, cyclic)
    local empty = { unmet = {}, missing = {}, unknown = {}, unavailable = {}, inside = {},
        items = {}, waitingOn = {} }
    if quest.preInvalid then return "missing", empty end
    if cyclic[quest.id] then return "cycle", empty end

    -- New snapshots carry ordered groups. Legacy pre-only snapshots keep the
    -- original ordered-AND behaviour.
    if type(quest.preGroups) == "table" then
        local unmet, missing, unknown, unavailable, inside, items, waitingOn = {},
            {}, {}, {}, {}, {}, {}
        local unsatisfied = false
        for _, group in ipairs(quest.preGroups) do
            local status, info = groupStatus(group, quest, view, quests, cyclic)
            if status == "satisfied" then
                -- done
            elseif status == "cycle" then
                return "cycle", empty
            else
                unsatisfied = true
                if status == "missing" then
                    for _, id in ipairs(info.missing or {}) do
                        unmet[#unmet + 1] = id
                        missing[#missing + 1] = id
                    end
                elseif status == "unknown" then
                    for _, id in ipairs(info.unknown or {}) do
                        unmet[#unmet + 1] = id
                        unknown[#unknown + 1] = id
                        if currentStepInside(id, view, quests) then inside[#inside + 1] = id end
                    end
                elseif status == "unavailable" then
                    for _, id in ipairs(info.unavailable or {}) do
                        unmet[#unmet + 1] = id
                        unavailable[#unavailable + 1] = id
                    end
                elseif status == "item" then
                    items[#items + 1] = info.item
                else
                    for _, id in ipairs(info.waitingOn or {}) do
                        waitingOn[#waitingOn + 1] = id
                        unmet[#unmet + 1] = id
                        if currentStepInside(id, view, quests) then inside[#inside + 1] = id end
                    end
                end
            end
        end
        local detail = { unmet = unmet, missing = missing, unknown = unknown,
            unavailable = unavailable, inside = inside, items = items, waitingOn = waitingOn }
        if not unsatisfied then return "satisfied", detail end
        if #missing > 0 then return "missing", detail end
        if #unknown > 0 then return "unknown", detail end
        if #unavailable > 0 then return "unavailable", detail end
        if #items > 0 then return "item", detail end
        return "pending", detail
    end

    local unmet, missing, unknown, unavailable, inside = {}, {}, {}, {}, {}
    for _, preID in ipairs(quest.pre) do
        local preState = view.stateFor(preID)
        if preState == "completed" then
            -- done
        else
            unmet[#unmet + 1] = preID
            local preQuest = quests[preID]
            if not preQuest or preQuest.missing then
                missing[#missing + 1] = preID
            else
                if cyclic[preID] then
                    return "cycle", { unmet = unmet, missing = missing, unknown = unknown,
                        unavailable = unavailable, inside = inside }
                end
                if preState == "unknown" then
                    unknown[#unknown + 1] = preID
                elseif preState == "not_started" then
                    local status = gateOf(preQuest, view)
                    if status == "unavailable" then
                        unavailable[#unavailable + 1] = preID
                    end
                end
                if currentStepInside(preID, view, quests) then
                    inside[#inside + 1] = preID
                end
            end
        end
    end

    local detail = { unmet = unmet, missing = missing, unknown = unknown,
        unavailable = unavailable, inside = inside }
    if #unmet == 0 then return "satisfied", detail end
    if #missing > 0 then return "missing", detail end
    if #unknown > 0 then return "unknown", detail end
    if #unavailable > 0 then return "unavailable", detail end
    return "pending", detail
end

local function locationReason(base, location)
    if type(location.reason) == "string" and location.reason ~= "" then
        return base .. " (" .. location.reason .. ")"
    end
    return base
end

local function addNote(notes, text)
    notes[#notes + 1] = text
end

local function addBlocked(result, quest, id, code, reason, extra)
    local record = {
        id = id or quest.id,
        name = quest.name or ("quest " .. tostring(id)),
        code = code,
        reason = reason,
    }
    if extra then
        for key, value in pairs(extra) do record[key] = value end
    end
    result.blocked[#result.blocked + 1] = record
    addNote(result.notes, record.name .. " — " .. reason)
    return record
end

local function addUnavailable(result, quest, code, reason, extra)
    local record = {
        id = quest.id,
        name = quest.name,
        code = code,
        reason = reason,
        requiredLevel = tonumber(quest.required),
        level = result.context.level,
    }
    if extra then
        for key, value in pairs(extra) do record[key] = value end
    end
    result.unavailable[#result.unavailable + 1] = record
    addNote(result.notes, record.name .. " — " .. reason)
    return record
end

local function addAction(result, quest, kind, location, depth, phase)
    local label
    if kind == "take" then
        label = "take " .. quest.name
    elseif kind == "objective" then
        label = "objective: " .. quest.name
    else
        label = "hand in " .. quest.name
    end
    local action = {
        id = quest.id,
        name = quest.name,
        kind = kind,
        phase = phase,
        depth = depth,
        label = label,
        repeatable = quest.repeatable == true or nil,
        location = {
            kind = "outside",
            z = location.z,
            x = location.x,
            y = location.y,
            npc = location.npc,
            npcID = location.npcID,
        },
    }
    result.actions[#result.actions + 1] = action
    return action
end

local function addInside(result, quest, kind, location, depth)
    local label
    if kind == "take" then
        label = "take " .. quest.name
    elseif kind == "objective" then
        label = "objective: " .. quest.name
    else
        label = "hand in " .. quest.name
    end
    local record = {
        id = quest.id,
        name = quest.name,
        kind = kind,
        phase = "during",
        depth = depth,
        label = label,
        item = (location.kind == "item") or nil,
        location = {
            kind = "inside",
            z = location.z,
            x = location.x,
            y = location.y,
            npc = location.npc,
            npcID = location.npcID,
        },
    }
    local detail = kind
    if location.kind == "item" then detail = "item " .. kind end
    result.inside[#result.inside + 1] = record
    addNote(result.notes, quest.name .. " — " .. detail
        .. " is inside " .. result.dungeonName .. "; no outside stop planned")
    return record
end

local function addInProgress(result, quest, nextKind, code, routable)
    result.inProgress[#result.inProgress + 1] = {
        id = quest.id,
        name = quest.name,
        nextKind = nextKind,
        code = code,
        routable = routable == true,
    }
end

local function handPhase(quest, phase)
    if phase == "after" then return "after" end
    local take = locationInfo(quest.take)
    local objective = locationInfo(quest.objective)
    if take.kind == "inside" or objective.kind == "inside" then
        return "after"
    end
    return "before"
end

local function planHandin(result, quest, depth, phase, stateFor)
    local location = handLocation(quest)
    if insideStep(location) then
        addInside(result, quest, "handin", location, depth)
        return
    end
    if location.kind == "item" then
        addBlocked(result, quest, nil, "handin_item",
            "hand-in is item-based; no navigable location")
        return
    end
    if location.kind == "outside" and not location.invalid then
        addAction(result, quest, "handin", location, depth, handPhase(quest, phase))
        return
    end
    if location.kind == "outside" and location.invalid then
        addBlocked(result, quest, nil, "handin_invalid",
            locationReason("hand-in coordinates are invalid or untrusted; no stop planned", location))
        return
    end
    addBlocked(result, quest, nil, "handin_unknown",
        locationReason("hand-in location unknown; no stop planned", location))
end

local function planObjective(result, quest, depth, phase, stateFor)
    if type(quest.objectiveGoals) == "table" and #quest.objectiveGoals > 0 then
        local pending = 0
        for _, goal in ipairs(quest.objectiveGoals) do
            local have = result.itemCounts[goal.itemID]
            if type(issecretvalue) == "function" and issecretvalue(have) then have = nil end
            if type(have) ~= "number" or have < goal.count then
                local loc = locationInfo(goal.location)
                if loc.kind == "outside" and not loc.invalid then
                    local action = addAction(result, quest, "objective", loc, depth, "before")
                    local description = goal.location.label or loc.npc or ("item " .. tostring(goal.itemID))
                    action.label = action.label .. " — " .. description .. " (" .. tostring(goal.count) .. ")"
                    if type(goal.location.detail) == "string" and goal.location.detail ~= "" then
                        action.label = action.label .. ": " .. goal.location.detail
                    end
                    pending = pending + 1
                else
                    addBlocked(result, quest, nil, "objective_invalid", "journal objective location is unavailable")
                end
            end
        end
        addInProgress(result, quest, "objective", "objective_goals", pending > 0)
        if pending == 0 then addNote(result.notes, quest.name .. " — item goals met or unavailable; check the quest log") end
        return
    end
    local raw = quest.objective
    local location = locationInfo(raw)
    if insideStep(location) then
        addInside(result, quest, "objective", location, depth)
        addInProgress(result, quest, "objective", "objective_inside", false)
        return
    end
    if location.kind == "item" then
        addBlocked(result, quest, nil, "objective_item",
            "objective is item-based; no navigable location")
        addInProgress(result, quest, "objective", "objective_item", false)
        return
    end
    if location.kind == "outside" and not location.invalid then
        addAction(result, quest, "objective", location, depth, "before")
        addInProgress(result, quest, "objective", "objective_outside", true)
        return
    end
    if location.kind == "outside" and location.invalid then
        addBlocked(result, quest, nil, "objective_invalid",
            locationReason("objective coordinates are invalid or untrusted; no stop planned", location))
        addInProgress(result, quest, "objective", "objective_invalid", false)
        return
    end
    -- Multi-target objective from the QuestieDB supplement (e.g. several drop
    -- sources for one item): route each known outside point when the journal
    -- itself has no usable stop.
    if type(quest.objectivePoints) == "table" and #quest.objectivePoints > 0 then
        local pending, insideCount = 0, 0
        for index, point in ipairs(quest.objectivePoints) do
            local loc = locationInfo(point)
            if insideStep(loc) then
                insideCount = insideCount + 1
            elseif loc.kind == "outside" and not loc.invalid then
                local action = addAction(result, quest, "objective", loc, depth, "before")
                local description = (type(point) == "table" and point.entityName or nil)
                    or loc.npc or ("target " .. tostring(index))
                action.label = action.label .. " — " .. description
                pending = pending + 1
            end
        end
        if pending > 0 then
            addInProgress(result, quest, "objective", "objective_points", true)
            return
        elseif insideCount > 0 then
            addInside(result, quest, "objective", { kind = "inside" }, depth)
            addInProgress(result, quest, "objective", "objective_inside", false)
            return
        end
    end
    if raw == nil then
        addBlocked(result, quest, nil, "objective_missing",
            "no objective step is known; the pickup location is not used as the objective")
        addInProgress(result, quest, "objective", "objective_missing", false)
    else
        addBlocked(result, quest, nil, "objective_unknown",
            locationReason("objective location unknown; no stop planned", location))
        addInProgress(result, quest, "objective", "objective_unknown", false)
    end
end

local function addItemSteps(result, quest, groups)
    for _, group in ipairs(groups or {}) do
        result.itemSteps[#result.itemSteps + 1] = {
            id = group.id,
            name = group.name or (group.item and group.item.name) or ("item " .. tostring(group.id)),
            item = group.item,
            inside = group.inside == true or nil,
            forQuest = quest.id,
            action = "acquire",
        }
    end
end

local function planPickup(result, quest, depth, view, quests, cyclic, insideDungeon)
    local status, code, reason = gateOf(quest, view)
    if status == "unavailable" then
        addUnavailable(result, quest, code, reason)
        return
    elseif status == "blocked" then
        addBlocked(result, quest, nil, code, reason)
        return
    end

    local preStatus, detail = prerequisiteStatus(quest, view, quests, cyclic)
    if preStatus == "cycle" then
        addBlocked(result, quest, nil, "prerequisite_cycle",
            "prerequisite cycle; this stage cannot be ordered")
        return
    elseif preStatus == "missing" then
        local ids = detail.missing
        if #ids == 0 then
            addBlocked(result, quest, nil, "prerequisite_missing",
                "prerequisite data is missing or malformed; pickup held back")
        else
            addBlocked(result, quest, nil, "prerequisite_missing",
                "prerequisite record missing: " .. table.concat(ids, ", "),
                { waitingOn = detail.unmet })
        end
        return
    elseif preStatus == "unknown" then
        addBlocked(result, quest, nil, "prerequisite_state_unknown",
            "waiting on prerequisite " .. nameList(detail.unknown, quests)
                .. " with unknown live state; this stage is not available yet",
            { waitingOn = detail.unmet })
        return
    elseif preStatus == "unavailable" then
        addBlocked(result, quest, nil, "prerequisite_unavailable",
            "prerequisite " .. nameList(detail.unavailable, quests)
                .. " is unavailable to this character",
            { waitingOn = detail.unmet })
        return
    elseif preStatus == "item" then
        addItemSteps(result, quest, detail.items)
        local names = {}
        for _, group in ipairs(detail.items or {}) do
            names[#names + 1] = group.name or (group.item and group.item.name)
                or ("item " .. tostring(group.id))
        end
        addBlocked(result, quest, nil, "item_step_required",
            "item step required before this quest: " .. table.concat(names, ", ")
                .. "; item acquisition is not a quest-log state",
            { items = detail.items })
        return
    elseif preStatus == "pending" then
        local priors = detail.inside
        if #priors > 0 and not insideDungeon then
            addBlocked(result, quest, nil, "prior_dungeon_trip",
                "prerequisite " .. nameList(priors, quests)
                    .. " must be completed inside " .. result.dungeonName
                    .. " first (dungeon trip); this stage is not available yet",
                { waitingOn = detail.unmet, priorTrips = priors })
            for _, preID in ipairs(priors) do
                local record = result.priorTripByID[preID]
                if not record then
                    local preQuest = quests[preID]
                    record = { id = preID, name = preQuest and preQuest.name or ("quest " .. preID),
                        unlocks = {} }
                    result.priorTripByID[preID] = record
                    result.priorTrips[#result.priorTrips + 1] = record
                end
                local seen = false
                for _, unlockID in ipairs(record.unlocks) do
                    if unlockID == quest.id then seen = true; break end
                end
                if not seen then record.unlocks[#record.unlocks + 1] = quest.id end
            end
        else
            local waiting = nameList(detail.unmet, quests)
            local suffix = ""
            if #priors > 0 and insideDungeon then
                suffix = "; can progress inside the current dungeon run"
            end
            addBlocked(result, quest, nil, "prerequisite_pending",
                "waiting on prerequisite " .. waiting
                    .. "; this stage is not available yet" .. suffix,
                { waitingOn = detail.unmet })
        end
        return
    end

    local location = locationInfo(quest.take)
    if insideStep(location) then
        addInside(result, quest, "take", location, depth)
        return
    end
    if location.kind == "item" then
        addBlocked(result, quest, nil, "pickup_item",
            "item start; no pickup location to navigate")
        return
    end
    if location.kind == "outside" and not location.invalid then
        addAction(result, quest, "take", location, depth, "before")
        return
    end
    if location.kind == "outside" and location.invalid then
        addBlocked(result, quest, nil, "pickup_invalid",
            locationReason("pickup coordinates are invalid or untrusted; no stop planned", location))
        return
    end
    addBlocked(result, quest, nil, "pickup_unknown",
        locationReason("pickup location unknown; no stop planned", location))
end

local function activeConflictNote(result, quest, view, quests, cyclic)
    if view.stateFor(quest.id) ~= "active" then return end
    local status, detail = prerequisiteStatus(quest, view, quests, cyclic)
    if status ~= "satisfied" then
        local unmet = detail.unmet or {}
        if #unmet == 0 then return end
        addNote(result.notes, quest.name .. " — active, but prerequisite "
            .. nameList(unmet, quests) .. " is not completed; live state may be inconsistent")
    end
end

local ACTION_PHASE_RANK = { before = 1, during = 2, after = 3 }

local function relevantTargets(normalized, view)
    local relevant = {}
    local function include(id)
        if relevant[id] then return end
        relevant[id] = true
        local quest = normalized.quests[id]
        if quest then
            for _, pre in ipairs(questDependencies(quest)) do include(pre) end
            for _, optionalID in ipairs(quest.optionalIDs) do include(optionalID) end
        end
    end
    for _, id in ipairs(normalized.candidates) do
        local quest = normalized.quests[id]
        local status = view.stateFor(id)
        if quest and (status == "active" or status == "active_complete" or gateOf(quest, view) == "ok") then
            include(id)
        end
    end
    return relevant
end

-- An OR prerequisite is a player choice, not a list of mandatory pickups.
-- Until one option is active or complete, describe the options without sending
-- any of them to the routing API. In particular, do not pick a faction-specific branch by
-- sorting IDs or by estimated distance.
local function choiceHolds(normalized, view, relevant)
    local held, reported, fulfilled, requiredDirectly = {}, {}, {}, {}
    for _, id in ipairs(normalized.targets) do
        local quest = normalized.quests[id]
        if quest and relevant[id] then
            if quest.preGroups then
                for _, group in ipairs(quest.preGroups) do
                    if group.mode == "all" then
                        for _, directID in ipairs(group.ids) do requiredDirectly[directID] = true end
                    end
                end
            else
                for _, directID in ipairs(quest.pre) do requiredDirectly[directID] = true end
            end
            for _, group in ipairs(quest.preGroups or {}) do
                if group.mode == "any" and #group.ids > 1 then
                    local ids = {}
                    for _, choiceID in ipairs(group.ids) do ids[#ids + 1] = choiceID end
                    table.sort(ids)
                    local key = table.concat(ids, ":")
                    if not reported[key] then
                        reported[key] = true
                        local selected, completed = false, false
                        for _, choiceID in ipairs(ids) do
                            local member = normalized.quests[choiceID]
                            local status = member and effectiveState(member, view) or view.stateFor(choiceID)
                            if status == "active" or status == "active_complete" or status == "completed" then
                                selected = true
                            end
                            if status == "completed" then completed = true end
                        end
                        for _, choiceID in ipairs(ids) do
                            local member = normalized.quests[choiceID]
                            local status = member and effectiveState(member, view) or view.stateFor(choiceID)
                            if status == "not_started" then held[choiceID] = true end
                            if completed then fulfilled[choiceID] = true end
                        end
                        if not selected then
                            reported[key] = "Choose one prerequisite: " .. nameList(ids, normalized.quests)
                        else
                            reported[key] = true
                        end
                    end
                end
            end
        end
    end
    local notes = {}
    for _, note in pairs(reported) do
        if type(note) == "string" then notes[#notes + 1] = note end
    end
    table.sort(notes)
    for id in pairs(requiredDirectly) do
        fulfilled[id] = nil
        held[id] = nil
    end
    return held, notes, fulfilled
end

local function actionOrder(a, b)
    local ar, br = ACTION_PHASE_RANK[a.phase] or 4, ACTION_PHASE_RANK[b.phase] or 4
    if ar ~= br then return ar < br end
    if a.depth ~= b.depth then return a.depth < b.depth end
    if a.id ~= b.id then return a.id < b.id end
    return a.label < b.label
end

local function buildStops(actions)
    local stops, byKey = {}, {}
    for _, action in ipairs(actions) do
        local location = action.location
        local key = tostring(location.z) .. ":" .. tostring(location.x) .. ":"
            .. tostring(location.y) .. ":" .. tostring(location.npcID or location.npc or "")
        local stop = byKey[key]
        if not stop then
            stop = {
                z = location.z,
                x = location.x,
                y = location.y,
                npc = location.npc or "Quest stop",
                actions = {},
                questIDs = {},
                acceptIDs = {},
                activeAcceptIDs = {},
                handins = {},
                substeps = {},
            }
            if location.npcID ~= nil then stop.npcID = location.npcID end
            byKey[key] = stop
            stops[#stops + 1] = stop
        end
        stop.actions[#stop.actions + 1] = action.label
        stop.substeps[#stop.substeps + 1] = {
            id = action.id,
            kind = action.kind,
            label = action.label,
            phase = action.phase,
        }
        local seen = false
        for _, questID in ipairs(stop.questIDs) do
            if questID == action.id then seen = true; break end
        end
        if not seen then stop.questIDs[#stop.questIDs + 1] = action.id end
        if action.kind == "take" then
            local acceptSeen = false
            for _, questID in ipairs(stop.acceptIDs) do
                if questID == action.id then acceptSeen = true; break end
            end
            if not acceptSeen then stop.acceptIDs[#stop.acceptIDs + 1] = action.id end
            if action.repeatable then
                local activeSeen = false
                for _, questID in ipairs(stop.activeAcceptIDs) do
                    if questID == action.id then activeSeen = true; break end
                end
                if not activeSeen then stop.activeAcceptIDs[#stop.activeAcceptIDs + 1] = action.id end
            end
        end
        if action.kind == "handin" then
            local already = false
            for _, questID in ipairs(stop.handins) do if questID == action.id then already = true end end
            if not already then stop.handins[#stop.handins + 1] = action.id end
        end
    end
    return stops
end

function ChainPlanner.Forecast(snapshot, phase, state)
    local normalized, err = normalizeSnapshot(snapshot)
    if not normalized then return nil, err end
    if phase ~= "before" and phase ~= "after" and phase ~= "both" then return nil, "invalid phase" end
    local view
    view, err = stateView(state)
    if not view then return nil, err end
    local current
    current, err = ChainPlanner.Actions(snapshot, phase, state)
    if not current then return nil, err end
    local depth = computeDepths(normalized.quests, normalized.targets)
    local forecast = { steps = {}, notes = current.notes, complete = current.complete }
    local relevant = relevantTargets(normalized, view)
    local choices = choiceHolds(normalized, view, relevant)
    for _, action in ipairs(current.actions) do
        if relevant[action.id] then
            forecast.steps[#forecast.steps + 1] = { id=action.id, name=action.name, kind=action.kind,
                depth=action.depth, location=action.location, future=false }
        end
    end
    if phase ~= "after" then
        for _, id in ipairs(normalized.targets) do
            local quest = normalized.quests[id]
            if quest and relevant[id] and not quest.optional and not choices[id] and effectiveState(quest, view) == "not_started" then
                local gate = gateOf(quest, view)
                local active
                for _, step in ipairs(forecast.steps) do if step.id == id then active = true; break end end
                if gate == "ok" and not active then
                    local loc = locationInfo(quest.take)
                    if loc.kind == "outside" and not loc.invalid then
                        forecast.steps[#forecast.steps + 1] = { id=id, name=quest.name, kind="take",
                            depth=depth[id], location=loc, future=true }
                    end
                end
            end
        end
    end
    table.sort(forecast.steps, function(a,b)
        if a.depth ~= b.depth then return a.depth < b.depth end
        if a.id ~= b.id then return a.id < b.id end
        return a.kind < b.kind
    end)
    return forecast
end

function ChainPlanner.Actions(snapshot, phase, state)
    local normalized, err = normalizeSnapshot(snapshot)
    if not normalized then return nil, err end
    if phase ~= "before" and phase ~= "after" and phase ~= "both" then
        return nil, "phase must be before, after or both"
    end
    local view
    view, err = stateView(state)
    if not view then return nil, err end

    local result = {
        phase = phase,
        status = "no_actions",
        complete = false,
        entrance = normalized.entrance,
        stops = {},
        notes = {},
        actions = {},
        inside = {},
        blocked = {},
        unavailable = {},
        inProgress = {},
        completed = {},
        skipped = {},
        itemSteps = {},
        priorTrips = {},
        priorTripByID = {},
        frontier = {},
        context = {
            level = view.level,
            faction = view.faction,
            class = view.classToken,
            insideDungeon = view.insideDungeon,
            position = state.position,
        },
        dungeonName = normalized.name,
        dungeon = normalized.dungeon,
        snapshotWarnings = normalized.warnings,
        itemCounts = type(state.itemCounts) == "table" and state.itemCounts or {},
        counts = {},
    }

    local depth, cyclic = computeDepths(normalized.quests, normalized.targets)
    local relevant = relevantTargets(normalized, view)
    local choices, choiceNotes, fulfilledChoices = choiceHolds(normalized, view, relevant)
    for _, note in ipairs(choiceNotes) do addNote(result.notes, note) end

    for _, id in ipairs(normalized.targets) do
        local quest = normalized.quests[id]
        if not relevant[id] and not normalized.candidateSet[id] then
            -- This prerequisite belongs only to candidates unavailable to the character.
        elseif not quest then
            local placeholder = { id = id, name = "quest " .. id }
            local code = normalized.candidateSet[id] and "candidate_missing" or "quest_missing"
            local reason
            if code == "candidate_missing" then
                reason = "candidate quest is missing from the snapshot"
            else
                reason = "quest record is missing from the snapshot"
            end
            addBlocked(result, placeholder, id, code, reason)
        else
            local questState, doneBy = effectiveState(quest, view)
            if questState == "completed" then
                local record = { id = id, name = quest.name }
                if doneBy then record.doneBy = doneBy end
                result.completed[#result.completed + 1] = record
            elseif quest.optional then
                -- Breadcrumbs are optional lead-ins: never route to them (no
                -- pickup, objective or hand-in stop) and never block on them.
                result.skipped[#result.skipped + 1] = { id = id, name = quest.name,
                    by = questState == "skipped" and doneBy or nil,
                    optional = true, breadcrumb = quest.breadcrumb or nil }
            elseif questState == "skipped" then
                result.skipped[#result.skipped + 1] = { id = id, name = quest.name,
                    by = doneBy, optional = quest.optional or nil }
            elseif questState == "unknown" then
                addBlocked(result, quest, nil, "state_unknown",
                    "quest state unknown; pickup held back; replan when the quest log is readable")
            elseif questState == "active_complete" then
                planHandin(result, quest, depth[id], phase, view.stateFor)
            elseif questState == "active" then
                activeConflictNote(result, quest, view, normalized.quests, cyclic)
                if phase == "after" then
                    addInProgress(result, quest, "objective", "not_ready", false)
                    addNote(result.notes, quest.name .. " — in progress; not ready to hand in")
                else
                    planObjective(result, quest, depth[id], phase, view.stateFor)
                end
            elseif choices[id] then
                result.skipped[#result.skipped + 1] = { id = id, name = quest.name, choice = true }
            else -- not started
                if phase ~= "after" then
                    planPickup(result, quest, depth[id], view, normalized.quests,
                        cyclic, view.insideDungeon)
                end
            end
        end
    end

    table.sort(result.actions, actionOrder)
    table.sort(result.inside, actionOrder)
    result.stops = buildStops(result.actions)

    local frontierSeen = {}
    for _, action in ipairs(result.actions) do
        if not frontierSeen[action.id] then
            frontierSeen[action.id] = true
            result.frontier[#result.frontier + 1] = action.id
        end
    end

    local requiredTargets, requiredDone = 0, 0
    for _, id in ipairs(normalized.targets) do
        local quest = normalized.quests[id]
        if quest and quest.optional then
            -- Optional breadcrumbs never make a plan incomplete.
        else
            requiredTargets = requiredTargets + 1
            if quest and (effectiveState(quest, view) == "completed"
                or (fulfilledChoices[id] and not normalized.candidateSet[id])) then
                requiredDone = requiredDone + 1
            end
        end
    end
    result.complete = requiredTargets > 0 and requiredDone == requiredTargets
    if result.complete then
        result.status = "complete"
    elseif #normalized.targets == 0 then
        result.status = "empty"
    elseif #result.actions > 0 then
        result.status = "actions"
    elseif #result.blocked > 0 then
        result.status = "blocked"
    elseif #result.unavailable > 0 then
        result.status = "unavailable"
    elseif #result.inside > 0 then
        result.status = "inside"
    elseif #result.inProgress > 0 then
        result.status = "in_progress"
    else
        result.status = "no_actions"
    end

    if normalized.entrance and (normalized.entrance.unverified == true
        or normalized.entrance.trusted == false) then
        addNote(result.notes, "Dungeon entrance is marked unverified; confirm it in game.")
    end

    if result.complete then
        addNote(result.notes, "All candidate quests are complete; no travel is needed.")
    elseif #normalized.targets == 0 then
        addNote(result.notes, "No candidate quests are known for this dungeon; this is not a complete plan.")
    elseif #result.actions == 0 then
        addNote(result.notes, string.format(
            "No actionable stops; this plan is not complete (%d blocked, %d unavailable, %d in progress).",
            #result.blocked, #result.unavailable, #result.inProgress))
    end

    result.counts = {
        quests = #normalized.targets,
        actions = #result.actions,
        stops = #result.stops,
        blocked = #result.blocked,
        unavailable = #result.unavailable,
        inProgress = #result.inProgress,
        completed = #result.completed,
        skipped = #result.skipped,
        itemSteps = #result.itemSteps,
        priorTrips = #result.priorTrips,
        inside = #result.inside,
    }
    result.priorTripByID = nil
    return result
end
