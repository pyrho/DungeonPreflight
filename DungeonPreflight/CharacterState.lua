local addonName, ns = ...

-- A fresh snapshot is taken for each plan; absent APIs are not guessed.
local CharacterState = {}
ns.CharacterState = CharacterState

local function secret(value)
    if type(issecretvalue) ~= "function" then return false end
    local ok, result = pcall(issecretvalue, value)
    if not ok then return true end -- secret predicate failed: fail closed
    return result == true or (result ~= false and result ~= nil)
end

local function isPositiveInteger(value)
    return type(value) == "number" and value == value and value % 1 == 0 and value > 0
end

function CharacterState.Read(snapshot)
    local qlog = C_QuestLog
    if not (type(snapshot) == "table" and type(snapshot.quests) == "table" and qlog
        and type(qlog.GetNumQuestLogEntries) == "function" and type(qlog.GetInfo) == "function"
        and type(qlog.IsQuestFlaggedCompleted) == "function") then
        return nil, "quest log API unavailable"
    end
    if not (type(UnitLevel) == "function" and type(UnitClass) == "function"
        and type(UnitFactionGroup) == "function") then return nil, "character API unavailable" end
    local okLevel, level = pcall(UnitLevel, "player")
    local okFaction, faction = pcall(UnitFactionGroup, "player")
    local okClass, _, class = pcall(UnitClass, "player")
    if not okLevel or secret(level) or type(level) ~= "number" or level <= 0
        or not okFaction or secret(faction)
        or (faction ~= "Alliance" and faction ~= "Horde")
        or not okClass or secret(class) or type(class) ~= "string" or class == "" then
        return nil, "character level, faction or class unavailable"
    end
    local okCount, n = pcall(qlog.GetNumQuestLogEntries)
    if not okCount or secret(n) or type(n) ~= "number" or n < 0 then return nil, "quest log unavailable" end
    local active = {}
    for i = 1, n do
        local okEntry, info = pcall(qlog.GetInfo, i)
        if not okEntry or type(info) ~= "table" or secret(info.isHeader) then
            return nil, "quest log entry unavailable"
        end
        if not info.isHeader then
            if secret(info.questID) or type(info.questID) ~= "number" or info.questID <= 0 then
                return nil, "quest log entry ID unavailable"
            end
            if secret(info.isComplete) then return nil, "quest completion state unavailable" end
            if secret(info.isHidden) then return nil, "quest visibility unavailable" end
            -- C_QuestLog.IsComplete is the client's own "ready to turn in"
            -- answer (DungeonJournal and EllesmereUI both read it for that):
            -- GetInfo's isComplete flag alone has been seen false for a quest
            -- whose objectives are already done, which sent the planner back
            -- to the objective instead of the hand-in.
            local ready = false
            if type(qlog.IsComplete) == "function" then
                local ok, value = pcall(qlog.IsComplete, info.questID)
                if not ok or secret(value) then
                    return nil, "quest completion state unavailable"
                end
                if value == true then ready = true end
            end
            if info.isHidden then active[info.questID] = "unknown"
            elseif info.isComplete == -1 then active[info.questID] = "failed"
            elseif info.isComplete == true or info.isComplete == 1 or ready then active[info.questID] = "complete"
            elseif info.isComplete == nil or info.isComplete == false or info.isComplete == 0 then
                active[info.questID] = "active"
            else return nil, "unrecognised quest completion state" end
        end
    end
    local statuses, itemCounts, completedByAPI = {}, {}, {}
    -- Every real quest in the snapshot is queried, plus QUEST_DONE_BY alternatives
    -- even when they are absent from the snapshot: an absent alternative must
    -- still be checked, otherwise a completed alternative cannot satisfy this quest.
    local query, queried = {}, {}
    local function addQuery(id, quest)
        if not isPositiveInteger(id) or queried[id] then return end
        if type(quest) == "table" and (quest.assumed or quest.pseudo or quest.itemStep) then return end
        queried[id] = true
        query[#query + 1] = id
    end
    for id, quest in pairs(snapshot.quests) do
        addQuery(id, quest)
        if type(quest) == "table" and type(quest.doneBy) == "table" then
            for _, alternative in ipairs(quest.doneBy) do
                addQuery(alternative, snapshot.quests[alternative])
            end
        end
    end
    table.sort(query)
    for _, id in ipairs(query) do
        local okQuery, completed = pcall(qlog.IsQuestFlaggedCompleted, id)
        if not okQuery or secret(completed) or (completed ~= true and completed ~= false) then
            return nil, "quest completion state unavailable for " .. tostring(id)
        end
        completedByAPI[id] = completed
    end
    local getCount = C_Item and C_Item.GetItemCount
    local countQueried = {}
    local function readItemCount(itemID)
        if type(getCount) ~= "function" or not isPositiveInteger(itemID)
            or countQueried[itemID] then return end
        countQueried[itemID] = true
        local ok, count = pcall(getCount, itemID)
        if ok and not secret(count) and type(count) == "number" and count >= 0 then
            itemCounts[itemID] = count
        end
    end
    for id, quest in pairs(snapshot.quests) do
        if type(quest) == "table" and (quest.assumed or quest.pseudo or quest.itemStep) then
            statuses[id] = "unknown"
        elseif active[id] then
            statuses[id] = active[id]
        elseif type(quest) == "table" and quest.repeatable then
            statuses[id] = "unknown"
        else
            statuses[id] = completedByAPI[id] and "done" or "available"
        end
        if active[id] == "active" and type(quest) == "table" and type(quest.objectiveGoals) == "table" then
            for _, goal in ipairs(quest.objectiveGoals) do
                readItemCount(goal.itemID)
            end
        end
        -- ItemStep prerequisites gate quests that are not taken yet, so their
        -- counts are read regardless of the dependent quest's active state.
        -- An unreadable count stays absent (unknown), never recorded as zero.
        if type(quest) == "table" then
            for _, groups in ipairs({ quest.preGroups, quest.chainGroups }) do
                if type(groups) == "table" then
                    for _, group in ipairs(groups) do
                        if type(group) == "table" and group.mode == "item"
                            and type(group.item) == "table" then
                            readItemCount(group.item.id)
                        end
                    end
                end
            end
            if (quest.itemStep or quest.pseudo) and type(quest.item) == "table" then
                readItemCount(quest.item.id)
            end
        end
    end

    -- DungeonJournal QUEST_DONE_BY: a completed alternative satisfies this quest.
    -- QUEST_DONE_BY_LOG is separate: an alternative merely present in the log makes
    -- this quest unavailable/skipped; it is not a completion.
    local doneBy, skipped = {}, {}
    for id, quest in pairs(snapshot.quests) do
        if type(quest) == "table" and statuses[id] == "available" then
            if type(quest.doneBy) == "table" then
                for _, alternative in ipairs(quest.doneBy) do
                    if completedByAPI[alternative] == true then
                        statuses[id] = "done"
                        doneBy[id] = alternative
                        break
                    end
                end
            end
            if statuses[id] == "available" and type(quest.doneByLog) == "table" then
                for _, alternative in ipairs(quest.doneByLog) do
                    if active[alternative] ~= nil then
                        statuses[id] = "unknown"
                        skipped[id] = alternative
                        break
                    end
                end
            end
        end
    end
    return { level = level, faction = faction, class = class, quest = statuses,
        itemCounts = itemCounts, doneBy = doneBy, skipped = skipped }
end

-- Deterministic digest of everything Read() derived (quest statuses, item
-- counts, doneBy/skipped, level, faction, class). The preview watch compares it
-- across quest events so an event that changed nothing the planner reads (an
-- objective kill counter ticking without flipping a completion flag or item
-- count) skips Actions/Forecast instead of rebuilding the plan. nil for no
-- state, so callers fail open and recompute.
function CharacterState.Signature(state)
    if type(state) ~= "table" then return nil end
    local function sortedKeys(t)
        local keys = {}
        if type(t) == "table" then
            for key in pairs(t) do keys[#keys + 1] = key end
            table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        end
        return keys
    end
    local parts = { tostring(state.level), tostring(state.faction), tostring(state.class) }
    local quest = state.quest
    for _, id in ipairs(sortedKeys(quest)) do
        parts[#parts + 1] = "q" .. tostring(id) .. "=" .. tostring(quest[id])
    end
    local items = state.itemCounts
    for _, id in ipairs(sortedKeys(items)) do
        parts[#parts + 1] = "i" .. tostring(id) .. "=" .. tostring(items[id])
    end
    local doneBy = state.doneBy
    for _, id in ipairs(sortedKeys(doneBy)) do
        parts[#parts + 1] = "d" .. tostring(id) .. "=" .. tostring(doneBy[id])
    end
    local skipped = state.skipped
    for _, id in ipairs(sortedKeys(skipped)) do
        parts[#parts + 1] = "s" .. tostring(id) .. "=" .. tostring(skipped[id])
    end
    return table.concat(parts, ";")
end
