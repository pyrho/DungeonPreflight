local addonName, ns = ...

-- DungeonPreflight / QuestieSupplement.lua
--
-- Optional, independent QuestieDB (contract 6) gap-filler for a detached
-- JournalData snapshot. It never reads or writes DungeonJournal, never sends a
-- route, and never calls the quest log or Unit* APIs. It only reads QuestieDB's
-- composed entity data at runtime.
--
-- PURPOSE
--   DungeonJournal is authoritative. This module fills only locations that are
--   missing or have no world coordinates (unknown/inside-without-coords) from
--   QuestieDB, especially outside NPC/object spawns and item drop sites. It never
--   overwrites an explicit DungeonJournal location. Contradicting QuestieDB data
--   is preserved as an alternative/conflict, never as a silent replacement.
--
--   An item that STARTS a quest is not a pickup action. Its drop location is
--   recorded separately in supplement.takeItem as an obtain-loot candidate and
--   is never applied to quest.take.
--
-- PUBLIC INTERFACE
--   local snapshot, summary = ns.QuestieSupplement.Apply(snapshot)
--
--   snapshot is the detached table returned by ns.JournalData.Read (or an
--   equivalent adapter). It is mutated in place, but only this snapshot:
--     * snapshot.capabilities.questieSupplement = availability/version summary
--     * snapshot.questieSupplement = { available, contract, version, flavor, ... }
--     * snapshot.warnings may gain diagnostics for data that was present but
--       unusable. It never gains a warning for an absent optional QuestieDB, for
--       a location DungeonJournal already supplied, or for a quest QuestieDB has
--       no data about.
--     * for each processed quest:
--         quest.supplement = {
--           source = "QuestieDB", contract = 6, version = "...",
--           take = fieldResult, hand = fieldResult, objective = objectiveResult,
--           takeItem = itemStartResult or nil,  -- item-started quests only
--           conflicts = { ... } or nil,
--         }
--         quest.objectivePoints = { point, ... } or nil  -- one per distinct
--             outside objective target when several exist
--
--   fieldResult = {
--     status = "applied" | "preserved" | "preserved_inside"
--               | "preserved_invalid" | "preserved_item" | "preserved_multi"
--               | "multiple" | "item_start" | "unavailable" | "none",
--     partial = true or nil,       -- applied one routable point while other
--                                  -- objectives have no world point
--     selected = point or nil,     -- deterministic QuestieDB representative
--     points = { point, ... },     -- points applied by this module; each is a
--                                  -- distinct target, not a spawn alternative
--     alternatives = { point, ... }, -- other spatial options for the same target
--     components = { component, ... }, -- objective only; includes inside/unknown
--     reason = string or nil,
--   }
--
--   itemStartResult = {
--     status = "separate" | "none",
--     kind = "item", route = false,
--     reason = string,
--     items = { { id, name }, ... },
--     sources = { point, ... },   -- informational obtain-loot candidates only
--     rejected = { instance, sentinel, unmapped, invalid },
--     completion = "unverified",
--   }
--
--   point = {
--     kind = "outside", z = uiMapID, x, y = 0..100,
--     npc / npcID     -- NPC display name / id when the target or drop source is an NPC
--     objectID        -- object id when the target or drop source is an object
--     itemID/itemName -- item objective, when applicable
--     entityType/entityID/entityName -- the actual NPC/OBJECT whose spawn was used
--     targetType/targetID/targetName -- the quest target (may be an item)
--     objectiveIndex, objectiveIndexScope, objectiveType, objectiveText,
--     icon, threshold, baseID, targetIDs -- objective reference; see below
--     source = "QuestieDB.Npc.spawns" | "QuestieDB.Object.spawns"
--              | "QuestieDB.Quest.triggerEnd"
--     zone = AreaID, rejected = { instance, sentinel, unmapped, invalid },
--     alternatives = { point, ... }, completion = "unverified",
--   }
--
--   component = point shape, or when no world point exists:
--     { kind = "inside"|"unknown", reason, objectiveIndex, objectiveIndexScope,
--       objectiveType, objectiveText, icon, threshold, baseID, targetIDs,
--       target..., rejected..., completion = "unverified" }
--
-- QUESTIEDB OBJECTIVE SHAPE (contract 6)
--   Quest.objectives is six positional groups:
--     [1] creature    rows { npcID, text?, icon }
--     [2] object      rows { objectID, text?, icon }
--     [3] item        rows { itemID, text?, icon }
--     [4] reputation  one FLAT pair { factionID, standingValue } (not a row list)
--     [5] kill-credit rows { { creditNPCIDs }, baseID, text?, icon }
--   [6] spell         rows { spellID, text?, itemID }
--   entry[3] of groups 1-3 and entry[4] of group 5 are ICONS, not required
--   counts. QuestieDB does not carry a required count in these rows; this module
--   therefore never invents one. Group 5 entry[2] is QuestieDB's artificial base
--   id used to group the row, not a unique spawn target; every id in entry[1] is
--   a credit NPC and they are alternatives for one objective.
--
-- COMPLETION
--   QuestieDB does not carry live character completion and this module does not
--   assume that one finished objective means the rest are done. Every distinct
--   target is returned. objectiveIndex is the 1-based position in QuestieDB's
--   canonical objective order (creature, object, item, reputation, kill-credit,
--   spell, then triggerEnd fallback) and objectiveIndexScope = "QuestieDB.objectives".
--   It is NOT C_QuestLog.GetQuestObjectives' index and must not be mapped to it;
--   QuestieDB has no client-index field. A parent may compare objectiveText with
--   the client's objective text and skip only entries the client reports
--   finished. Without a reliable text match, keep all points: partial completion
--   is not inferred here.
--
-- MAPS
--   AreaID -> uiMapID comes only from Support.Get("ZoneDB").private.areaIdToUiMapId
--   (a Lua source chunk in the shipped artifact). Areas without a known positive
--   uiMapID are rejected. Instance-area spawns and (-1,-1) sentinels are rejected
--   explicitly. A (-1,-1) row is presence, not a drawable point and not by itself
--   evidence that the target is inside: it yields kind "unknown" unless the area
--   is a known instance area (then kind "inside").
--
--   Only the Forever flavor is accepted. Other QuestieDB flavors use different
--   entity records and zone projections, so this module refuses them instead of
--   mixing data.
--
--   Coordinates are already in the project's 0..100 units. Do not apply
--   QuestieDB.EraToForever here: the repository's existing QuestieDB pipeline
--   and this Forever artifact already use client percentages for these records.

local QuestieSupplement = {}
ns.QuestieSupplement = QuestieSupplement

QuestieSupplement.VERSION = "1.1.0"
QuestieSupplement.CONTRACT = 6
QuestieSupplement.SOURCE = "QuestieDB"

local CONTRACT = QuestieSupplement.CONTRACT
local CLOSE_PLACE = 2.0 -- percent distance treated as the same journal place

local function isInteger(value)
    return type(value) == "number" and value == value and value % 1 == 0
        and value >= -2147483648 and value <= 2147483647
end

local function isUiMap(value)
    return isInteger(value) and value > 0
end

local function validPercent(value)
    return type(value) == "number" and value == value
        and value >= 0 and value <= 100
end

local function validCoords(x, y)
    return validPercent(x) and validPercent(y)
end

local function trim(text)
    if type(text) ~= "string" then return nil end
    local value = text:gsub("^%s+", ""):gsub("%s+$", "")
    if value == "" then return nil end
    return value
end

local function deepCopy(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local copy = {}
    seen[value] = copy
    for key, item in pairs(value) do
        copy[deepCopy(key, seen)] = deepCopy(item, seen)
    end
    return copy
end

local function warnf(list, fmt, ...)
    list[#list + 1] = string.format(fmt, ...)
end

local function isSameValue(stop)
    return stop == "same" or (type(stop) == "table" and stop.kind == "same")
end

local function isExplicitInside(stop)
    if stop == "inside" then return true end
    if type(stop) ~= "table" then return false end
    if stop.kind == "inside" then return true end
    if stop.space == "instance" then return true end
    return (stop.kind == "outside" or stop.kind == "item") and stop.inside == true
end

local function isItemStart(stop)
    if type(stop) ~= "table" then return false end
    -- Only the journal's explicit item-start stop. An outside stop may carry
    -- item metadata without being an item start.
    return stop.kind == "item"
end

local function isExplicitOutside(stop)
    return type(stop) == "table" and stop.kind == "outside"
        and (stop.z ~= nil or stop.x ~= nil or stop.y ~= nil)
end

local function isUsableOutside(stop)
    return isExplicitOutside(stop) and isUiMap(stop.z)
        and validCoords(stop.x, stop.y)
end

local function samePlace(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    if not validCoords(a.x, a.y) or not validCoords(b.x, b.y) then return false end
    if a.z ~= b.z then return false end
    return math.abs(a.x - b.x) <= CLOSE_PLACE and math.abs(a.y - b.y) <= CLOSE_PLACE
end

local function pointOrder(a, b)
    local az, bz = a.z or 0, b.z or 0
    if az ~= bz then return az < bz end
    local ax, bx = a.x or 0, b.x or 0
    if ax ~= bx then return ax < bx end
    local ay, by = a.y or 0, b.y or 0
    if ay ~= by then return ay < by end
    local aa, ba = a.zone or 0, b.zone or 0
    if aa ~= ba then return aa < ba end
    return tostring(a.entityID or "") < tostring(b.entityID or "")
end

-- Distinct entities at the same coordinates stay distinct spatial alternatives.
local function addUniquePoint(out, point)
    local key = table.concat({
        tostring(point.z), tostring(point.x), tostring(point.y),
        tostring(point.entityType or ""), tostring(point.entityID or ""),
        tostring(point.targetID or ""),
    }, ":")
    if out.seen[key] then return end
    out.seen[key] = true
    out.points[#out.points + 1] = point
end

local function newCollector()
    return {
        points = {},
        seen = {},
        hasData = false,
        rejected = { instance = 0, sentinel = 0, unmapped = 0, invalid = 0 },
    }
end

local function rejectedTotal(collector)
    local rejected = collector.rejected
    return rejected.instance + rejected.sentinel + rejected.unmapped + rejected.invalid
end

-- Reads a QuestieDBSpawnList ({ [areaID] = { {x,y,phase?}, ... } }).
-- meta may carry the target/item/drop-source identity that should be stamped
-- on each point. Rejected data is counted, never converted to coordinates.
local function collectSpawns(spawns, maps, out, meta)
    if type(spawns) ~= "table" then return out end
    local areas = {}
    for area in pairs(spawns) do
        if isInteger(area) then areas[#areas + 1] = area end
    end
    table.sort(areas)
    if #areas > 0 then out.hasData = true end
    for _, area in ipairs(areas) do
        local coords = spawns[area]
        if maps.instanceAreas[area] then
            out.rejected.instance = out.rejected.instance + 1
        else
            local ui = maps.areas[area]
            if not isUiMap(ui) then
                out.rejected.unmapped = out.rejected.unmapped + 1
            elseif type(coords) == "table" then
                for _, coord in ipairs(coords) do
                    local x = type(coord) == "table" and coord[1] or nil
                    local y = type(coord) == "table" and coord[2] or nil
                    if x == -1 and y == -1 then
                        -- Presence only. Do not turn this into a world point and
                        -- do not treat it as proof that the target is inside.
                        out.rejected.sentinel = out.rejected.sentinel + 1
                    elseif not validCoords(x, y) then
                        out.rejected.invalid = out.rejected.invalid + 1
                    else
                        local point = {
                            kind = "outside",
                            z = ui,
                            x = x,
                            y = y,
                            zone = area,
                            source = meta and meta.source or "QuestieDB.spawns",
                            completion = "unverified",
                        }
                        for key, value in pairs(meta or {}) do
                            if point[key] == nil then point[key] = value end
                        end
                        addUniquePoint(out, point)
                    end
                end
            end
        end
    end
    return out
end

local function entityName(entity, id)
    if type(entity.name) == "function" then
        return trim(entity.name(id))
    end
    return nil
end

local function collectEntity(entity, id, entityType, maps, out, meta)
    if not isInteger(id) or id <= 0 then return out end
    if type(entity.spawns) ~= "function" then return out end
    local spawns = entity.spawns(id)
    if type(spawns) ~= "table" then return out end
    local name = entityName(entity, id)
    local stamped = {
        source = "QuestieDB." .. (entityType == "npc" and "Npc.spawns" or "Object.spawns"),
        entityType = entityType,
        entityID = id,
        entityName = name,
        npc = entityType == "npc" and name or nil,
        npcID = entityType == "npc" and id or nil,
        objectID = entityType == "object" and id or nil,
    }
    for key, value in pairs(meta or {}) do
        if stamped[key] == nil then stamped[key] = value end
    end
    return collectSpawns(spawns, maps, out, stamped)
end

local function itemName(itemDB, id)
    if type(itemDB.name) == "function" then
        return trim(itemDB.name(id))
    end
    return nil
end

-- A drop source is an alternative way to get one item objective, not a new
-- mandatory task. All source NPC/object spawns are merged into one collector.
local function collectItemSources(itemDB, npcDB, objectDB, itemID, maps, out)
    if not isInteger(itemID) or itemID <= 0 then return out end
    out.hasData = true
    local name = itemName(itemDB, itemID)
    local meta = {
        itemID = itemID,
        itemName = name,
        targetType = "item",
        targetID = itemID,
        targetName = name,
    }
    local npcDrops = type(itemDB.npcDrops) == "function" and itemDB.npcDrops(itemID) or nil
    if type(npcDrops) == "table" then
        for _, npcID in ipairs(npcDrops) do
            if isInteger(npcID) and npcID > 0 then
                local stamped = {}
                for key, value in pairs(meta) do stamped[key] = value end
                stamped.sourceType = "npc"
                stamped.sourceID = npcID
                collectEntity(npcDB, npcID, "npc", maps, out, stamped)
            end
        end
    end
    local objectDrops = type(itemDB.objectDrops) == "function" and itemDB.objectDrops(itemID) or nil
    if type(objectDrops) == "table" then
        for _, objectID in ipairs(objectDrops) do
            if isInteger(objectID) and objectID > 0 then
                local stamped = {}
                for key, value in pairs(meta) do stamped[key] = value end
                stamped.sourceType = "object"
                stamped.sourceID = objectID
                collectEntity(objectDB, objectID, "object", maps, out, stamped)
            end
        end
    end
    return out
end

-- Deterministic representative: the zone with the most distinct spawn points
-- wins; ties go to the lowest AreaID. Within that zone, the lowest (x,y) wins.
-- The other points remain explicit alternatives; they are not separate tasks.
local function choosePoint(points)
    if type(points) ~= "table" or #points == 0 then return nil, {} end
    local byArea, areas = {}, {}
    for _, point in ipairs(points) do
        local area = isInteger(point.zone) and point.zone or 0
        if not byArea[area] then
            byArea[area] = {}
            areas[#areas + 1] = area
        end
        byArea[area][#byArea[area] + 1] = point
    end
    table.sort(areas)
    local bestArea, bestCount
    for _, area in ipairs(areas) do
        local count = #byArea[area]
        if not bestCount or count > bestCount then
            bestArea, bestCount = area, count
        end
    end
    local pool = byArea[bestArea]
    table.sort(pool, pointOrder)
    local selected = pool[1]
    local alternatives = {}
    for _, point in ipairs(points) do
        if point ~= selected then alternatives[#alternatives + 1] = point end
    end
    table.sort(alternatives, pointOrder)
    return selected, alternatives
end

local function componentFromCollector(collector, meta)
    local selected, alternatives = choosePoint(collector.points)
    local total = rejectedTotal(collector)
    local component
    if selected then
        component = deepCopy(selected)
        component.alternatives = deepCopy(alternatives)
        component.completion = "unverified"
    else
        local rejected = collector.rejected
        local reasons = {}
        if rejected.instance > 0 then
            reasons[#reasons + 1] = "QuestieDB only has instance-area presence for this target"
        end
        if rejected.sentinel > 0 then
            reasons[#reasons + 1] =
                "QuestieDB only has (-1,-1) presence sentinels for this target (no coordinates)"
        end
        if rejected.unmapped > 0 then
            reasons[#reasons + 1] = "QuestieDB spawn areas have no known uiMapID"
        end
        if rejected.invalid > 0 then
            reasons[#reasons + 1] = "QuestieDB spawn coordinates are invalid"
        end
        if #reasons == 0 then
            reasons[1] = "QuestieDB has no spawn data for this target"
        end
        -- A sentinel alone means "present, point unknown", not "inside".
        local kindValue = rejected.instance > 0 and "inside" or "unknown"
        component = { kind = kindValue, reason = table.concat(reasons, "; ") }
        component.completion = "unverified"
    end
    component.rejected = deepCopy(collector.rejected)
    component.rejectedTotal = total
    component.hasData = collector.hasData == true or selected ~= nil

    local metaReason = type(meta) == "table" and meta.reason or nil
    for key, value in pairs(meta or {}) do
        if key ~= "reason" and component[key] == nil then component[key] = value end
    end
    if meta and meta.hasData == true then component.hasData = true end
    if component.kind ~= "outside" and metaReason then
        if meta.suppressRejectedReason then
            component.reason = metaReason
        elseif component.reason and component.reason ~= metaReason then
            component.reason = metaReason .. " (" .. component.reason .. ")"
        else
            component.reason = metaReason
        end
    end
    if component.alternatives and #component.alternatives == 0 then component.alternatives = nil end
    return component
end

local function sourceKinds(source, kind)
    local kinds = {}
    if type(source) == "table" then
        if type(source[1]) == "table" and #source[1] > 0 then kinds[#kinds + 1] = "npc" end
        if type(source[2]) == "table" and #source[2] > 0 then kinds[#kinds + 1] = "object" end
        if kind == "take" and type(source[3]) == "table" and #source[3] > 0 then
            kinds[#kinds + 1] = "item"
        end
    end
    if #kinds == 1 then return kinds[1] end
    if #kinds > 1 then return "mixed" end
    return nil
end

-- Builds the pickup/hand-in component. Item ids in startedBy[3] are never
-- turned into pickup points: owning or looting the starting item is a separate
-- obtain step, recorded by buildItemStart.
local function buildPlace(db, source, kind, maps)
    local out = newCollector()
    local fieldLabel = kind == "take" and "starter" or "finisher"
    local sourceName = kind == "take" and "startedBy" or "finishedBy"
    if type(source) ~= "table" then
        return componentFromCollector(out, {
            targetType = "unknown",
            source = "QuestieDB.Quest." .. sourceName,
            reason = "QuestieDB has no " .. fieldLabel .. " data",
        })
    end

    local npcIDs = type(source[1]) == "table" and source[1] or {}
    local objectIDs = type(source[2]) == "table" and source[2] or {}
    local itemIDs = kind == "take" and type(source[3]) == "table" and source[3] or {}
    for _, npcID in ipairs(npcIDs) do
        collectEntity(db.Npc, npcID, "npc", maps, out)
    end
    for _, objectID in ipairs(objectIDs) do
        collectEntity(db.Object, objectID, "object", maps, out)
    end
    out.hasData = #npcIDs > 0 or #objectIDs > 0 or #itemIDs > 0

    local identities = {}
    for _, id in ipairs(npcIDs) do identities["n:" .. tostring(id)] = true end
    for _, id in ipairs(objectIDs) do identities["o:" .. tostring(id)] = true end
    local count = 0
    for _ in pairs(identities) do count = count + 1 end
    if count > 1 then
        return { kind = "unknown", multiple = true, alternatives = deepCopy(out.points),
            reason = "multiple possible " .. fieldLabel .. " entities; faction or choice is not known",
            source = "QuestieDB.Quest." .. sourceName }
    end

    local kinds = sourceKinds(source, kind)
    local firstNPC = #npcIDs > 0 and npcIDs[1] or nil
    local firstObject = #objectIDs > 0 and objectIDs[1] or nil
    local firstItem = #itemIDs > 0 and itemIDs[1] or nil
    local targetType, targetID, targetName
    if kinds == "mixed" then
        targetType = "mixed"
    elseif kinds == "npc" then
        targetType, targetID = "npc", firstNPC
        targetName = entityName(db.Npc, firstNPC)
    elseif kinds == "object" then
        targetType, targetID = "object", firstObject
        targetName = entityName(db.Object, firstObject)
    elseif kinds == "item" then
        targetType, targetID = "item", firstItem
        targetName = itemName(db.Item, firstItem)
    else
        targetType = "unknown"
    end

    local meta = {
        source = "QuestieDB.Quest." .. sourceName,
        targetType = targetType,
        targetID = targetID,
        targetName = targetName,
    }
    if #out.points == 0 then
        if kind == "take" and #itemIDs > 0 and #npcIDs == 0 and #objectIDs == 0 then
            meta.itemStart = true
            meta.itemIDs = itemIDs
            meta.suppressRejectedReason = true
            meta.reason = "quest is started by an item; acquiring the item is a separate obtain step, not a pickup"
        elseif out.hasData then
            meta.reason = fieldLabel .. " has no usable world map location"
        else
            meta.reason = "QuestieDB has no " .. fieldLabel .. " data"
        end
    end
    return componentFromCollector(out, meta)
end

-- Item-started quests: the item's drop sites are useful information but are not
-- a pickup stop. The result is explicitly non-routable.
local function buildItemStart(db, itemIDs, maps)
    local out = newCollector()
    local items, seen = {}, {}
    for _, itemID in ipairs(itemIDs or {}) do
        if isInteger(itemID) and itemID > 0 and not seen[itemID] then
            seen[itemID] = true
            items[#items + 1] = { id = itemID, name = itemName(db.Item, itemID) }
            collectItemSources(db.Item, db.Npc, db.Object, itemID, maps, out)
        end
    end
    table.sort(out.points, pointOrder)
    local info = {
        status = #items > 0 and "separate" or "none",
        kind = "item",
        route = false,
        reason = "the quest starts from an item; owning or looting it is an obtain step, not a pickup stop",
        items = items,
        sources = deepCopy(out.points),
        rejected = deepCopy(out.rejected),
        completion = "unverified",
        source = "QuestieDB.Item.npcDrops/objectDrops",
    }
    if #out.points == 0 then
        info.reason = info.reason .. "; QuestieDB lists no outside drop source"
    end
    return info
end

local function objectiveTextAt(texts, index)
    if type(texts) == "table" then
        local value = texts[index]
        if type(value) == "string" then return trim(value) end
    end
    return nil
end

local function sortedIDKey(ids)
    local parts = {}
    for _, id in ipairs(ids or {}) do parts[#parts + 1] = tostring(id) end
    table.sort(parts)
    return table.concat(parts, ",")
end

local function objectiveComponents(db, questID, maps)
    local objectives = db.Quest.objectives(questID)
    if type(objectives) ~= "table" then objectives = {} end
    local texts = db.Quest.objectivesText(questID)
    if type(texts) ~= "table" then texts = nil end

    local components, seen = {}, {}
    local index = 0

    local function addCollector(groupIndex, collector, meta, dedupeKey)
        index = index + 1
        meta.objectiveIndex = index
        meta.objectiveIndexScope = "QuestieDB.objectives"
        meta.objectiveGroup = groupIndex
        meta.objectiveText = meta.objectiveText or objectiveTextAt(texts, index)
        local component = componentFromCollector(collector, meta)
        if dedupeKey and seen[dedupeKey] then
            local existing = seen[dedupeKey]
            existing.alternatives = existing.alternatives or {}
            local function addAlternative(point)
                if point == existing then return end
                for _, current in ipairs(existing.alternatives) do
                    if current.z == point.z and current.x == point.x and current.y == point.y
                        and current.entityID == point.entityID then
                        return
                    end
                end
                local copy = {}
                for key, value in pairs(point) do
                    if key ~= "alternatives" then copy[key] = value end
                end
                existing.alternatives[#existing.alternatives + 1] = copy
            end
            for _, point in ipairs(component.alternatives or {}) do
                addAlternative(point)
            end
            if component.kind == "outside" and existing.kind == "outside"
                and not samePlace(existing, component) then
                addAlternative(component)
            end
            if component.kind == "outside" and existing.kind ~= "outside" then
                -- Keep the first objective index, but do not lose a real point
                -- contributed by a duplicate target entry.
                for key, value in pairs(component) do
                    if existing[key] == nil then existing[key] = value end
                end
                existing.kind = "outside"
                existing.reason = nil
            end
            return
        end
        if dedupeKey then seen[dedupeKey] = component end
        components[#components + 1] = component
    end

    for groupIndex = 1, 6 do
        local group = objectives[groupIndex]
        if groupIndex == 4 then
            -- Reputation is a single flat { factionID, standingValue } pair.
            -- Treating it as a row list silently drops every reputation objective.
            if type(group) == "table" and (group[1] ~= nil or group[2] ~= nil) then
                local factionID = isInteger(group[1]) and group[1] or nil
                local threshold = type(group[2]) == "number" and group[2] or nil
                local meta = {
                    objectiveType = "reputation",
                    targetType = "faction",
                    targetID = factionID,
                    threshold = threshold,
                    reason = "reputation objective has no world location",
                    hasData = true,
                }
                addCollector(groupIndex, newCollector(), meta,
                    "faction:" .. tostring(factionID))
            end
        elseif type(group) == "table" then
            for _, entry in ipairs(group) do
                if type(entry) == "table" then
                    if groupIndex == 1 or groupIndex == 2 or groupIndex == 3 then
                        local entityType = groupIndex == 1 and "npc"
                            or (groupIndex == 2 and "object" or "item")
                        local id = entry[1]
                        local name
                        if entityType == "npc" then name = entityName(db.Npc, id)
                        elseif entityType == "object" then name = entityName(db.Object, id)
                        else name = itemName(db.Item, id) end
                        local meta = {
                            objectiveType = entityType == "npc" and "creature"
                                or (entityType == "object" and "object" or "item"),
                            targetType = entityType,
                            targetID = id,
                            targetName = name,
                            -- entry[3] is the objective icon, NOT a required count.
                            icon = entry[3],
                            objectiveText = trim(entry[2]),
                            reason = (not isInteger(id) or id <= 0)
                                and "malformed objective id" or nil,
                            hasData = isInteger(id) and id > 0,
                        }
                        local collector = newCollector()
                        if entityType == "item" then
                            collector.hasData = isInteger(id) and id > 0 or false
                            collectItemSources(db.Item, db.Npc, db.Object, id, maps, collector)
                        else
                            collectEntity(entityType == "npc" and db.Npc or db.Object,
                                id, entityType, maps, collector)
                        end
                        addCollector(groupIndex, collector, meta,
                            tostring(entityType) .. ":" .. tostring(id))
                    elseif groupIndex == 5 then
                        -- { {creditNPCIDs}, baseID, text, icon }. baseID groups the
                        -- row; it is not a separate spawn target. entry[4] is an icon.
                        local ids = {}
                        if type(entry[1]) == "table" then
                            for _, id in ipairs(entry[1]) do
                                if isInteger(id) and id > 0 then ids[#ids + 1] = id end
                            end
                        elseif isInteger(entry[1]) and entry[1] > 0 then
                            ids[1] = entry[1]
                        end
                        local baseID = isInteger(entry[2]) and entry[2] or nil
                        local primary = ids[1]
                        local collector = newCollector()
                        collector.hasData = #ids > 0
                        for _, npcID in ipairs(ids) do
                            collectEntity(db.Npc, npcID, "npc", maps, collector)
                        end
                        local meta = {
                            objectiveType = "killcredit",
                            targetType = "killcredit",
                            targetID = primary,
                            targetIDs = ids,
                            baseID = baseID,
                            targetName = primary and entityName(db.Npc, primary) or nil,
                            -- entry[4] is the objective icon, NOT a required count.
                            icon = entry[4],
                            objectiveText = trim(entry[3]),
                            hasData = #ids > 0,
                            reason = #ids == 0
                                and "kill-credit objective has no credit NPC ids" or nil,
                        }
                        local key = "killcredit:" .. sortedIDKey(ids)
                        if #ids == 0 then key = key .. ":" .. tostring(baseID) end
                        addCollector(groupIndex, collector, meta, key)
                    elseif groupIndex == 6 then
                        -- { spellID, text, itemID }
                        local spellID, itemID = entry[1], entry[3]
                        local collector = newCollector()
                        collector.hasData = isInteger(spellID)
                        if isInteger(itemID) and itemID > 0 then
                            collectItemSources(db.Item, db.Npc, db.Object, itemID, maps, collector)
                        end
                        local meta = {
                            objectiveType = "spell",
                            targetType = "spell",
                            targetID = spellID,
                            spellID = spellID,
                            itemID = isInteger(itemID) and itemID > 0 and itemID or nil,
                            itemName = isInteger(itemID) and itemID > 0
                                and itemName(db.Item, itemID) or nil,
                            objectiveText = trim(entry[2]),
                            hasData = isInteger(spellID),
                        }
                        addCollector(groupIndex, collector, meta,
                            "spell:" .. tostring(spellID) .. ":" .. tostring(itemID))
                    end
                end
            end
        end
    end

    if #components == 0 then
        local trigger = db.Quest.triggerEnd(questID)
        if type(trigger) == "table" and type(trigger[2]) == "table" then
            local collector = newCollector()
            collectSpawns(trigger[2], maps, collector, {
                source = "QuestieDB.Quest.triggerEnd",
                targetType = "trigger",
                objectiveType = "trigger",
                objectiveText = trim(trigger[1]),
            })
            local meta = {
                objectiveType = "trigger",
                targetType = "trigger",
                objectiveText = trim(trigger[1]),
            }
            addCollector(0, collector, meta, "trigger")
        end
    end

    table.sort(components, function(a, b)
        local ai, bi = a.objectiveIndex or 0, b.objectiveIndex or 0
        return ai < bi
    end)
    return components
end

local function conflictRecord(field, journal, questie)
    local record = {
        field = field,
        journal = {
            kind = journal and journal.kind or nil,
            z = journal and journal.z or nil,
            x = journal and journal.x or nil,
            y = journal and journal.y or nil,
            npc = journal and journal.npc or nil,
            source = journal and journal.source or nil,
        },
        questie = {
            kind = questie and questie.kind or nil,
            z = questie and questie.z or nil,
            x = questie and questie.x or nil,
            y = questie and questie.y or nil,
            npc = questie and questie.npc or nil,
            source = questie and questie.source or nil,
        },
        note = "DungeonJournal explicit location kept; QuestieDB data is an alternative",
    }
    return record
end

local function recordConflict(quest, field, journal, questie)
    quest.supplement.conflicts = quest.supplement.conflicts or {}
    quest.supplement.conflicts[#quest.supplement.conflicts + 1] =
        conflictRecord(field, journal, questie)
end

local function warnUnresolved(warnings, questID, field, component)
    -- Only spawn data that was present but unusable is a genuine unresolved
    -- location. Absence of QuestieDB data and a preserved journal stop are not.
    if not component or not component.rejectedTotal or component.rejectedTotal <= 0 then return end
    warnf(warnings, "quest %s: no outside %s point: %s",
        tostring(questID), field, tostring(component.reason or "QuestieDB data unusable"))
end

local function applyField(quest, field, component, warnings, questID)
    local existing = quest[field]
    local result = {
        status = "none",
        points = {},
        selected = nil,
        reason = nil,
    }

    if isSameValue(existing) then
        result.status = "preserved"
        if component and component.kind == "outside" then
            result.alternatives = { component }
        end
        return result
    end

    if isExplicitInside(existing) then
        result.status = "preserved_inside"
        if component and component.kind == "outside" then
            result.alternatives = { component }
        end
        return result
    end

    if field == "take" and isItemStart(existing) then
        -- Item starts are own/loot steps, not pickups. Never replace them.
        result.status = "preserved_item"
        result.reason = "DungeonJournal records an item start; no pickup stop is added"
        if component and component.kind == "outside" then
            result.alternatives = { component }
        end
        return result
    end

    if isExplicitOutside(existing) then
        if isUsableOutside(existing) then
            result.status = "preserved"
            if component and component.kind == "outside" then
                result.alternatives = { component }
                if not samePlace(existing, component) then
                    recordConflict(quest, field, existing, component)
                end
            end
        else
            -- An explicit but malformed journal location is still authoritative:
            -- keep it and report the reason instead of substituting a new place.
            result.status = "preserved_invalid"
            result.reason = "DungeonJournal explicit outside location has invalid coordinates; kept"
            if component and component.kind == "outside" then
                result.alternatives = { component }
            end
        end
        return result
    end

    if not component then
        result.status = "none"
        result.reason = "QuestieDB has no data"
        return result
    end

    if component.kind ~= "outside" then
        result.status = component.multiple and "multiple" or (component.itemStart and "item_start" or "unavailable")
        if component.multiple then result.alternatives = component.alternatives end
        result.reason = component.reason
        warnUnresolved(warnings, questID, field, component)
        return result
    end

    if type(existing) == "table" and type(existing.reason) == "string"
        and (existing.reason:find("differ", 1, true) or existing.reason:find("disagree", 1, true)
            or existing.reason:find("multiple", 1, true)) then
        result.status = "conflict"
        result.reason = "DungeonJournal location is ambiguous or internally inconsistent"
        result.alternatives = { deepCopy(component) }
        recordConflict(quest, field, existing, component)
        warnf(warnings, "quest %s: %s %s", tostring(questID), field, result.reason)
        return result
    end

    -- A different named NPC is a source conflict, not a missing map location.
    if type(existing) == "table" and type(existing.text) == "string"
        and (existing.source == "none" or existing.reason == "no structured pickup location"
            or existing.reason == "no structured turn-in location")
        and component.targetType == "npc" and type(component.targetName) == "string" then
        local expected = trim(existing.text:match("^[^,]+") or "")
        local actual = trim(component.targetName)
        if expected and actual and expected:lower() ~= actual:lower() then
            result.status = "conflict"
            result.reason = "DungeonJournal giver text and QuestieDB NPC differ"
            result.alternatives = { deepCopy(component) }
            recordConflict(quest, field, existing, component)
            warnf(warnings, "quest %s: %s %s", tostring(questID), field, result.reason)
            return result
        end
    end

    -- Missing world coordinates: apply the deterministic representative. This
    -- is the only path that replaces a DungeonJournal stop, and it never
    -- happens for an explicit outside/inside/item/same journal location.
    local stop = deepCopy(component)
    stop.supplemented = true
    stop.sourceType = "QuestieDB"
    stop.sourceContract = CONTRACT
    if type(existing) == "table" then
        stop.text = existing.text or stop.text
        stop.item = existing.item or stop.item
        stop.journalKind = existing.kind
        stop.journalReason = existing.reason
        stop.journalInside = existing.inside
    elseif type(existing) == "string" then
        stop.journalKind = existing
    end
    quest[field] = stop
    result.status = "applied"
    result.selected = stop
    result.points = { stop }
    result.reason = nil
    return result
end

local function applyObjective(quest, components, warnings, questID)
    local outside = {}
    local result = {
        status = "none",
        points = {},
        components = components,
        completion = "unverified",
        indexScope = "QuestieDB.objectives",
        filter = {
            api = "C_QuestLog.GetQuestObjectives",
            owner = "parent",
            indexMap = nil,
            note = "objectiveIndex is QuestieDB's canonical objective order, NOT the client's objective index. Match by objectiveText only; if the match is not reliable, keep every point.",
        },
    }
    for _, component in ipairs(components or {}) do
        if component.kind == "outside" then outside[#outside + 1] = component end
    end
    result.points = outside

    local existing = quest.objective
    if isSameValue(existing) then
        result.status = "preserved"
        return result
    end
    if isExplicitInside(existing) then
        result.status = "preserved_inside"
        if #outside > 0 then result.alternatives = outside end
        if #outside > 1 then
            result.multi = true
            result.note = "DungeonJournal inside stop kept; QuestieDB reports several outside targets"
            quest.objectivePoints = outside
        end
        return result
    end
    if isExplicitOutside(existing) then
        if isUsableOutside(existing) then
            result.status = #outside > 1 and "preserved_multi" or "preserved"
            if #outside > 0 then result.alternatives = outside end
            if #outside > 1 then
                result.multi = true
                result.note = "DungeonJournal location kept; QuestieDB reports several targets"
                quest.objectivePoints = outside
            end
            for _, component in ipairs(outside) do
                if not samePlace(existing, component) then
                    recordConflict(quest, "objective", existing, component)
                end
            end
        else
            result.status = "preserved_invalid"
            result.reason = "DungeonJournal explicit objective location has invalid coordinates; kept"
            if #outside > 0 then result.alternatives = outside end
            if #outside > 1 then quest.objectivePoints = outside end
        end
        return result
    end

    if type(components) ~= "table" or #components == 0 then
        result.status = "none"
        result.reason = "QuestieDB has no objective data"
        return result
    end

    if #outside == 0 then
        result.status = "unavailable"
        local reasons, seenReasons = {}, {}
        for _, component in ipairs(components) do
            if component.reason and not seenReasons[component.reason] then
                seenReasons[component.reason] = true
                reasons[#reasons + 1] = component.reason
            end
        end
        if #reasons > 0 then result.reason = table.concat(reasons, "; ") end
        if result.reason then
            -- Keep the stop non-routable but carry QuestieDB's explanation into
            -- the journal's unknown objective so the plan note says why.
            quest.objective = {
                kind = "unknown",
                reason = result.reason,
                text = type(existing) == "table" and existing.text or nil,
                supplemented = true,
                sourceType = "QuestieDB",
            }
        end
        for _, component in ipairs(components) do
            warnUnresolved(warnings, questID, "objective", component)
        end
        return result
    end

    if #outside == 1 then
        local component = outside[1]
        local stop = deepCopy(component)
        stop.supplemented = true
        stop.sourceType = "QuestieDB"
        stop.sourceContract = CONTRACT
        if type(existing) == "table" then
            stop.text = existing.text or stop.text
            stop.item = existing.item or stop.item
            stop.journalKind = existing.kind
            stop.journalReason = existing.reason
            stop.journalInside = existing.inside
        elseif type(existing) == "string" then
            stop.journalKind = existing
        end
        quest.objective = stop
        result.status = "applied"
        result.selected = stop
        result.points = { stop }
        if #components > 1 then
            result.partial = true
            result.note = "one routable objective point applied; other QuestieDB components have no world point"
            quest.objectivePoints = { stop }
        end
        return result
    end

    -- Several genuinely different routable targets. Do not pick one and call the
    -- objective complete: expose all components and keep the journal stop
    -- unknown/multi so a single-stop planner cannot silently drop the rest.
    result.status = "multiple"
    result.reason = string.format("%d distinct objective targets; multi-stop support required",
        #outside)
    quest.objectivePoints = outside
    local was = type(existing) == "table" and existing or {}
    quest.objective = {
        kind = "unknown",
        reason = "multiple QuestieDB objective targets; see objectivePoints/supplement.objective.components",
        multi = true,
        text = was.text,
        journalKind = type(existing) == "string" and existing or was.kind,
        journalReason = was.reason,
        journalOutside = isExplicitOutside(was) or nil,
    }
    return result
end

local function questExists(db, id)
    if type(db.Quest.Exists) ~= "function" then return true end
    return db.Quest.Exists(id) == true
end

local function applyQuest(quest, db, maps, warnings)
    if type(quest) ~= "table" or quest.missing then return nil end
    local id = quest.id
    if not isInteger(id) or id <= 0 then return nil end
    if not questExists(db, id) then
        quest.supplement = {
            source = "QuestieDB", contract = CONTRACT,
            version = tostring(db.contractVersion or CONTRACT),
            status = "missing", reason = "QuestieDB has no quest " .. tostring(id),
        }
        return quest.supplement
    end

    local supplement = {
        source = "QuestieDB",
        contract = CONTRACT,
        version = tostring(db.contractVersion or CONTRACT),
    }
    quest.supplement = supplement
    -- A re-run must not leave points from a previous application.
    quest.objectivePoints = nil

    local startedBy = db.Quest.startedBy(id)
    local finishedBy = db.Quest.finishedBy(id)

    local itemIDs = type(startedBy) == "table" and type(startedBy[3]) == "table"
        and startedBy[3] or nil
    if itemIDs then
        local hasItem = false
        for _, itemID in ipairs(itemIDs) do
            if isInteger(itemID) and itemID > 0 then hasItem = true end
        end
        if hasItem then supplement.takeItem = buildItemStart(db, itemIDs, maps) end
    end

    supplement.take = applyField(quest, "take", buildPlace(db, startedBy, "take", maps),
        warnings, id)
    supplement.hand = applyField(quest, "hand", buildPlace(db, finishedBy, "hand", maps),
        warnings, id)

    local components = objectiveComponents(db, id, maps)
    supplement.objective = applyObjective(quest, components, warnings, id)

    if quest.objectivePoints and #quest.objectivePoints == 0 then quest.objectivePoints = nil end
    if supplement.conflicts and #supplement.conflicts == 0 then supplement.conflicts = nil end
    return supplement
end

local function loadZoneData(db)
    if type(db.Support) ~= "table" or type(db.Support.Get) ~= "function" then
        return nil, "QuestieDB Support.Get is unavailable"
    end
    local ok, zone = pcall(db.Support.Get, "ZoneDB")
    if not ok or type(zone) ~= "table" then
        return nil, "QuestieDB ZoneDB support is unavailable"
    end
    local private = zone.private
    if type(private) ~= "table" then
        return nil, "QuestieDB ZoneDB.private is unavailable"
    end
    local encoded = private.areaIdToUiMapId
    local areas = encoded
    if type(encoded) == "string" then
        if type(loadstring) ~= "function" then
            return nil, "no loadstring for QuestieDB ZoneDB chunk"
        end
        local chunk, err = loadstring(encoded)
        if type(chunk) ~= "function" then
            return nil, "QuestieDB ZoneDB chunk invalid: " .. tostring(err)
        end
        local ok2, value = pcall(chunk)
        if not ok2 or type(value) ~= "table" then
            return nil, "QuestieDB ZoneDB chunk did not return a table"
        end
        areas = value
    end
    if type(areas) ~= "table" then
        return nil, "QuestieDB areaIdToUiMapId is unavailable"
    end
    local map = {}
    for area, ui in pairs(areas) do
        if isInteger(area) and area > 0 and isUiMap(ui) then map[area] = ui end
    end
    local instances = {}
    if type(zone.instanceIdToAreaId) == "table" then
        for _, area in pairs(zone.instanceIdToAreaId) do
            if isInteger(area) and area > 0 then instances[area] = true end
        end
    end
    -- private.dungeons is keyed by instance ID and its [3] is the world zone,
    -- not the instance area; instanceIdToAreaId above is the reliable source.
    return { areas = map, instanceAreas = instances, zone = zone }
end

local function validateApi(db)
    if type(db) ~= "table" then return false, "QuestieDB did not return a library" end
    if type(db.Quest) ~= "table" then return false, "QuestieDB Quest API is unavailable" end
    if type(db.Npc) ~= "table" then return false, "QuestieDB Npc API is unavailable" end
    if type(db.Object) ~= "table" then return false, "QuestieDB Object API is unavailable" end
    if type(db.Item) ~= "table" then return false, "QuestieDB Item API is unavailable" end
    for _, key in ipairs({ "Exists", "name", "startedBy", "finishedBy", "objectives",
        "objectivesText", "triggerEnd" }) do
        if type(db.Quest[key]) ~= "function" then
            return false, "QuestieDB Quest." .. key .. " is unavailable"
        end
    end
    for _, entity in ipairs({ db.Npc, db.Object }) do
        if type(entity.spawns) ~= "function" or type(entity.name) ~= "function" then
            return false, "QuestieDB entity spawn/name API is incomplete"
        end
    end
    for _, key in ipairs({ "npcDrops", "objectDrops", "name" }) do
        if type(db.Item[key]) ~= "function" then
            return false, "QuestieDB Item." .. key .. " is unavailable"
        end
    end
    return true
end

-- Only the Forever artifact's coordinates and zone projection are valid here.
local function validateFlavor(db)
    local flavor = db.flavor
    local name = type(flavor) == "table" and flavor.name or nil
    if name ~= "Forever" then
        return false, "QuestieDB flavor is " .. tostring(name or "unknown")
            .. "; the Forever flavor is required"
    end
    return true
end

local function setUnavailable(snapshot, reason, warn)
    if type(snapshot.capabilities) ~= "table" then snapshot.capabilities = {} end
    snapshot.capabilities.questieSupplement = {
        available = false,
        contract = CONTRACT,
        reason = reason,
    }
    snapshot.questieSupplement = {
        available = false,
        contract = CONTRACT,
        reason = reason,
    }
    if type(snapshot.warnings) ~= "table" then snapshot.warnings = {} end
    -- Absence of an optional addon is not a warning. An installed but
    -- incompatible library is.
    if warn then
        warnf(snapshot.warnings, "QuestieDB supplement unavailable: %s", reason)
    end
    return snapshot, snapshot.questieSupplement
end

function QuestieSupplement.Apply(snapshot)
    if type(snapshot) ~= "table" then
        return nil, "QuestieSupplement: snapshot must be a table"
    end
    if type(snapshot.quests) ~= "table" then
        return nil, "QuestieSupplement: snapshot.quests must be a table"
    end

    local getter = rawget(_G, "GetLibQuestieDB")
    if type(getter) ~= "function" then
        return setUnavailable(snapshot,
            "GetLibQuestieDB is not loaded (QuestieDB is optional)", false)
    end
    local ok, db, message = pcall(getter, CONTRACT, addonName)
    if not ok then
        return setUnavailable(snapshot, "GetLibQuestieDB error: " .. tostring(db), true)
    end
    if not db then
        return setUnavailable(snapshot, tostring(message or "QuestieDB contact refused"), true)
    end

    local apiOK, apiReason = validateApi(db)
    if not apiOK then return setUnavailable(snapshot, apiReason, true) end
    local flavorOK, flavorReason = validateFlavor(db)
    if not flavorOK then return setUnavailable(snapshot, flavorReason, true) end
    local maps, mapReason = loadZoneData(db)
    if not maps then return setUnavailable(snapshot, mapReason, true) end

    if type(snapshot.capabilities) ~= "table" then snapshot.capabilities = {} end
    if type(snapshot.warnings) ~= "table" then snapshot.warnings = {} end
    local summary = {
        available = true,
        contract = CONTRACT,
        version = tostring(db.contractVersion or CONTRACT),
        flavor = db.flavor and db.flavor.name or nil,
        mode = db.readMode,
        areas = 0,
        quests = 0,
        appliedTake = 0,
        appliedHand = 0,
        appliedObjective = 0,
        objectivePoints = 0,
        conflicts = 0,
        itemStarts = 0,
        unresolved = 0,
        noWorldPoint = 0,
    }
    for _ in pairs(maps.areas) do summary.areas = summary.areas + 1 end

    local ids = {}
    for id in pairs(snapshot.quests) do
        if isInteger(id) and id > 0 then ids[#ids + 1] = id end
    end
    table.sort(ids)

    for _, id in ipairs(ids) do
        local quest = snapshot.quests[id]
        local beforeWarnings = #snapshot.warnings
        local candidate = deepCopy(quest)
        local questWarnings = {}
        local okQuest, supplement = pcall(applyQuest, candidate, db, maps, questWarnings)
        if not okQuest then
            warnf(snapshot.warnings, "quest %s: QuestieDB supplement error: %s",
                tostring(id), tostring(supplement))
        elseif supplement then
            quest.take, quest.hand, quest.objective = candidate.take, candidate.hand, candidate.objective
            quest.objectivePoints, quest.supplement = candidate.objectivePoints, candidate.supplement
            for _, warning in ipairs(questWarnings) do snapshot.warnings[#snapshot.warnings + 1] = warning end
            summary.quests = summary.quests + 1
            if supplement.take and supplement.take.status == "applied" then
                summary.appliedTake = summary.appliedTake + 1
            end
            if supplement.hand and supplement.hand.status == "applied" then
                summary.appliedHand = summary.appliedHand + 1
            end
            if supplement.objective and supplement.objective.status == "applied" then
                summary.appliedObjective = summary.appliedObjective + 1
            end
            if supplement.objective and supplement.objective.points then
                summary.objectivePoints = summary.objectivePoints + #supplement.objective.points
            end
            if supplement.conflicts then summary.conflicts = summary.conflicts + #supplement.conflicts end
            if supplement.takeItem and supplement.takeItem.status == "separate" then
                summary.itemStarts = summary.itemStarts + 1
            end
            if supplement.take and supplement.take.status == "unavailable" then
                summary.noWorldPoint = summary.noWorldPoint + 1
            end
            if supplement.hand and supplement.hand.status == "unavailable" then
                summary.noWorldPoint = summary.noWorldPoint + 1
            end
            if supplement.objective and supplement.objective.status == "unavailable" then
                summary.noWorldPoint = summary.noWorldPoint + 1
            end
        end
        if #snapshot.warnings > beforeWarnings then
            summary.unresolved = summary.unresolved + 1
        end
    end

    snapshot.questieSupplement = summary
    snapshot.capabilities.questieSupplement = {
        available = true,
        contract = CONTRACT,
        version = summary.version,
        flavor = summary.flavor,
        mode = summary.mode,
        areas = summary.areas,
        processedQuests = summary.quests,
        appliedTake = summary.appliedTake,
        appliedHand = summary.appliedHand,
        appliedObjective = summary.appliedObjective,
        objectivePoints = summary.objectivePoints,
        conflicts = summary.conflicts,
        itemStarts = summary.itemStarts,
        unresolved = summary.unresolved,
        noWorldPoint = summary.noWorldPoint,
    }
    return snapshot, summary
end
