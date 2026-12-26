local addonName, ns = ...

-- DungeonPreflight / JournalData.lua
--
-- Read-only adapter for Exehn's DungeonJournal (ForeverDungeonJournal) 3.0.x and
-- 4.0.x. DJ 4.0.1 added its own quest route (arrow + map path) but kept the
-- tables this adapter reads unchanged (verified 2026-12-26: identical snapshot
-- sweep over all 38 dungeons with 3.0.15 and 4.0.1).
-- It builds detached snapshots from the installed journal's live tables. It never
-- writes to FDJ, never requires QuestieDB, Shortest Path Forever, the quest log,
-- Unit* state or any frame.
--
-- Public interface
--   ns.JournalData.Read(dungeonName) -> snapshot, err
--
-- snapshot = {
--   schema = 1, moduleVersion = "1.0.0",
--   dungeon = "Sunken Temple", name = "Sunken Temple",
--   resolvedBy = "exact"|"case"|"alias"|"flat",
--   candidates = { 100, 101, ... },          -- dungeon quest ids in journal order
--   quests = { [id] = normalizedQuest, ... },-- members plus every referenced prerequisite
--   entrance = { z, x, y, label, detail, markerType } or nil,
--   ignored = { { index, id, record } } or nil, -- non-positive DJ map pseudo-entries
--   capabilities = { version, major, minor, patch, versionKnown, supported, ... },
--   warnings = { "..." },
-- }
--
-- normalizedQuest = {
--   id, name, level, required, faction, side, classOnly, classes, races, raceOnly,
--   member, candidate, prereq, prereqFor, index,
--   pre = ordered chain id array or nil,
--   chainSteps = { { id, name, itemStep, startsInDungeon, needsDungeon, ... } } or nil,
--   take = stop, hand = stop, objective = stop,
--   startText, turninText, objectiveText, note, description, warning,
--   rewardSummary, startItem, requiredItems, routeAsk, noteQuestLink,
--   liveXPFallback, hideFromMainList, dungeonStep, startsInDungeon,
--   objectiveInDungeon, extra = { ... } or nil,
-- }
--
-- stop = {
--   kind = "outside"|"inside"|"item"|"unknown",
--   z = uiMapID (outside only), x, y = 0..100,
--   npc = display name or nil, label, detail, source,
--   space = "instance", floor = n (inside only),
--   text = the journal's own string when no structured place exists,
--   reason = why an unknown/inside stop has no world coordinates,
--   item = { id, name, quality, note } (item starts),
--   acts = { "start"|"end"|"loot"|"explore"|"use" } (map pins),
--   sameAsTake = true when a hand-in reuses an identical pickup NPC string,
-- }
--
-- All coordinates leave this module in DungeonPreflight's internal 0..100 stop units.
-- DungeonJournal stores fractions 0..1; out-of-range values become unknown stops
-- with a warning rather than being clamped or treated as a different place.

local JournalData = {}
ns.JournalData = JournalData

JournalData.SCHEMA = 1
JournalData.MODULE_VERSION = "1.0.0"

-- Major versions whose data layout this adapter reads: 3.0.x (tested 3.0.14,
-- 3.0.15) and 4.0.x (tested 4.0.1 — same DB/QUEST_* tables, improved pins).
local SUPPORTED_MAJORS = { [3] = true, [4] = true }
local MAX_PREREQ_NODES = 512
local EMDASH = "\226\128\148"

local function isInteger(value)
    return type(value) == "number" and value == value and value % 1 == 0
        and value >= -2147483648 and value <= 2147483647
end

-- WoW quest ids are positive. DungeonJournal also contains a few negative
-- map-pin pseudo entries (for example -97100); those are preserved separately
-- instead of being offered as quests.
local function isQuestID(value)
    return isInteger(value) and value > 0
end

local function trim(text)
    if type(text) ~= "string" then return nil end
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function lower(text)
    return type(text) == "string" and text:lower() or nil
end

local function flat(text)
    local value = lower(trim(text or ""))
    if not value then return "" end
    return (value:gsub("[%s'%-:]+", ""))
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

local function addUnique(list, value)
    for _, item in ipairs(list) do
        if item == value then return end
    end
    list[#list + 1] = value
end

-- DungeonJournal 3.x chains are ordered lists of prerequisite steps. Three
-- step flags change the meaning of the order:
--   * choice    - consecutive steps sharing a choice key are alternatives (OR),
--                 not a sequence. DJ finalizes 8422 this way at load time.
--   * breadcrumb- an optional lead-in; it never gates the following step and DJ
--                 drops it once a follower is known.
--   * itemStep  - a synthetic item-acquisition step, not a quest id.
-- Groupings keep those semantics explicit instead of flattening to an ordered AND.
local function itemInfoFromStep(fdj, step)
    local detail = step.id and fdj.QUEST_PREREQ_DETAILS and fdj.QUEST_PREREQ_DETAILS[step.id]
    local item
    if type(detail) == "table" then
        local start = detail.startItem
        if type(start) == "table" then
            item = {
                id = isInteger(start[1]) and start[1] or nil,
                name = type(start[2]) == "string" and start[2] or nil,
                quality = start[3],
                note = type(start[4]) == "string" and start[4] or nil,
            }
        else
            local object = detail.startObject
            if type(object) == "table" then
                item = {
                    name = type(object[1]) == "string" and object[1] or nil,
                    icon = type(object[2]) == "string" and object[2] or nil,
                    note = type(object[3]) == "string" and object[3] or nil,
                }
            end
        end
    end
    if item then
        item.name = item.name or (type(step.name) == "string" and step.name or nil)
    end
    return item
end

-- Returns public groups plus the group index for every original chain position.
-- Groups keep their internal startIndex/endIndex for callers that need to attach
-- item metadata; public snapshots strip them.
local function groupChain(fdj, chain)
    local groups, stepGroup = {}, {}
    for index, step in ipairs(chain) do
        if type(step) == "table" and isQuestID(step.id) then
            if step.breadcrumb then
                stepGroup[index] = nil
            elseif step.itemStep then
                local item = itemInfoFromStep(fdj, step)
                local detail = step.id and fdj.QUEST_PREREQ_DETAILS and fdj.QUEST_PREREQ_DETAILS[step.id]
                groups[#groups + 1] = {
                    mode = "item",
                    id = step.id,
                    ids = {},
                    name = type(step.name) == "string" and step.name
                        or (item and item.name) or nil,
                    item = item,
                    inside = (step.startsInDungeon == true
                        or (type(detail) == "table" and detail.startsInDungeon == true)) or nil,
                    startIndex = index,
                    endIndex = index,
                }
                stepGroup[index] = #groups
            elseif step.choice ~= nil then
                local last = groups[#groups]
                if last and last.mode == "any" and last.choice == step.choice then
                    last.ids[#last.ids + 1] = step.id
                    last.endIndex = index
                else
                    groups[#groups + 1] = {
                        mode = "any",
                        choice = step.choice,
                        ids = { step.id },
                        startIndex = index,
                        endIndex = index,
                    }
                end
                stepGroup[index] = #groups
            else
                groups[#groups + 1] = {
                    mode = "all",
                    ids = { step.id },
                    startIndex = index,
                    endIndex = index,
                }
                stepGroup[index] = #groups
            end
        end
    end
    return groups, stepGroup
end

local function publicGroups(groups)
    if type(groups) ~= "table" or #groups == 0 then return nil end
    local out = {}
    for _, group in ipairs(groups) do
        local copy = { mode = group.mode }
        if group.mode == "item" then
            copy.id = group.id
            copy.name = group.name
            copy.item = deepCopy(group.item)
            copy.inside = group.inside
        else
            copy.ids = {}
            for _, id in ipairs(group.ids or {}) do copy.ids[#copy.ids + 1] = id end
            if group.choice ~= nil then copy.choice = deepCopy(group.choice) end
        end
        out[#out + 1] = copy
    end
    return out
end

-- Ordered AND ids only. Choice groups cannot be represented as AND, so they are
-- kept in preGroups instead of being flattened here.
local function flattenPre(groups)
    local out = {}
    for _, group in ipairs(groups or {}) do
        if group.mode == "all" then
            for _, id in ipairs(group.ids or {}) do addUnique(out, id) end
        end
    end
    return out
end

local function groupSignature(groups)
    local parts = {}
    for _, group in ipairs(groups or {}) do
        local ids = {}
        for _, id in ipairs(group.ids or {}) do ids[#ids + 1] = tostring(id) end
        parts[#parts + 1] = tostring(group.mode) .. ":" .. tostring(group.choice) .. ":" .. table.concat(ids, ",")
    end
    return table.concat(parts, "|")
end

local function idList(value)
    local out = {}
    if type(value) ~= "table" then return out end
    for _, item in ipairs(value) do
        if isQuestID(item) then addUnique(out, item) end
    end
    return out
end

local function parseVersion(text)
    local value = trim(text)
    if not value or value == "" then return nil end
    value = value:gsub("^[vV]", "")
    local a, b, c = value:match("^(%d+)%.(%d+)%.(%d+)")
    if not a then a, b = value:match("^(%d+)%.(%d+)") end
    if not a then a = value:match("^(%d+)") end
    if not a then return nil end
    local major, minor, patch = tonumber(a), tonumber(b or "0"), tonumber(c or "0")
    if not major or not minor or not patch then return nil end
    if major > 999 or minor > 999 or patch > 9999 then return nil end
    return { major = major, minor = minor, patch = patch, text = value }
end

local function metadataVersionFor(addon)
    local cAddOns = _G.C_AddOns
    if type(cAddOns) == "table" and type(cAddOns.GetAddOnMetadata) == "function" then
        local ok, value = pcall(cAddOns.GetAddOnMetadata, addon, "Version")
        if ok and type(value) == "string" and trim(value) ~= "" then return value end
    end
    local getter = _G.GetAddOnMetadata
    if type(getter) == "function" then
        local ok, value = pcall(getter, addon, "Version")
        if ok and type(value) == "string" and trim(value) ~= "" then return value end
    end
    return nil
end

local function detectVersion(fdj)
    for _, key in ipairs({ "ADDON_VERSION", "VERSION" }) do
        local value = fdj[key]
        if type(value) == "string" and trim(value) ~= "" then
            return value, "namespace." .. key
        end
    end
    for _, addon in ipairs({ "ForeverDungeonJournal", "DungeonJournal" }) do
        local value = metadataVersionFor(addon)
        if value then return value, "metadata:" .. addon end
    end
    return nil, nil
end

local function stopFromMap(map, kind, source)
    if type(map) ~= "table" then return nil, "not a table" end
    if not isInteger(map.mapID) or map.mapID <= 0 then return nil, "invalid mapID" end
    local x, y = map.x, map.y
    if type(x) ~= "number" or type(y) ~= "number" or x ~= x or y ~= y then
        return nil, "missing coordinates"
    end
    if x < 0 or x > 1 or y < 0 or y > 1 then return nil, "invalid coordinates" end

    local label = type(map.label) == "string" and map.label or nil
    local detail = type(map.detail) == "string" and map.detail or nil
    local npc = type(map.targetName) == "string" and trim(map.targetName) or nil
    if npc == "" then npc = nil end
    local derived = false
    if not npc and label then
        local prefix = label:match("^(.-)%s*" .. EMDASH .. "%s*")
        if prefix and trim(prefix) ~= "" then
            npc = trim(prefix)
            derived = true
        elseif not label:find(EMDASH, 1, true) then
            -- DungeonJournal also ships maps whose label is just the NPC name
            -- (e.g. QUEST_START_MAPS[166] label "Gryan Stoutmantle"). Those
            -- entries are still usable to locate that NPC for turn-ins.
            local plain = trim(label)
            if plain ~= "" then
                npc = plain
                derived = true
            end
        end
    end

    return {
        kind = kind or "outside",
        z = map.mapID,
        x = x * 100,
        y = y * 100,
        npc = npc,
        npcDerived = derived or nil,
        label = label,
        detail = detail,
        source = source,
    }
end

local function hasAct(acts, names)
    if type(acts) ~= "table" or type(names) ~= "table" then return false end
    for _, act in ipairs(acts) do
        for _, wanted in ipairs(names) do
            if act == wanted then return true end
        end
    end
    return false
end

local function copyActs(value)
    local acts = {}
    if type(value) == "table" then
        for _, act in ipairs(value) do
            if type(act) == "string" then acts[#acts + 1] = act end
        end
    end
    return acts
end

-- Build one per-Read index of the journal-wide tables that buildQuest used to
-- rescan for every quest (and for both pickup and turn-in): NPC maps in
-- QUEST_PREREQ_DETAILS/QUEST_START_MAPS/TURNIN_SPOTS, MAP_QUEST_PINS entries,
-- and dungeon boss loot. Built fresh from the live namespace on every Read so
-- in-place journal updates are observed immediately; never persisted.
local function createReadIndex(fdj, dungeon)
    local index = {
        npcByName = {},
        npcNames = {},
        npcResolved = {},
        npcBuilt = false,
        pinsByQuest = {},
        bossDrops = nil,
    }

    -- The journal-wide NPC maps are only consulted by knownJournalHand, which
    -- structured-map dungeons never reach. Build them on first use within this
    -- Read instead of scanning every detail/start/turn-in map up front, while
    -- still deriving them fresh from the live namespace so journal mutations
    -- stay visible on the next Read.
    local function ensureNpcIndex()
        if index.npcBuilt then return end
        index.npcBuilt = true
        local npcByName, npcNames = index.npcByName, index.npcNames
        local function addMap(map, source)
            local stop = stopFromMap(map, "outside", source)
            if not stop then return end
            local target = lower(trim(stop.npc or ""))
            if not target or target == "" then return end
            local bucket = npcByName[target]
            if not bucket then
                bucket = {}
                npcByName[target] = bucket
                npcNames[#npcNames + 1] = target
            end
            bucket[#bucket + 1] = stop
        end

        if type(fdj.QUEST_PREREQ_DETAILS) == "table" then
            for _, detail in pairs(fdj.QUEST_PREREQ_DETAILS) do
                if type(detail) == "table" then
                    addMap(detail.map, "QUEST_PREREQ_DETAILS.map")
                    addMap(detail.turninMap, "QUEST_PREREQ_DETAILS.turninMap")
                end
            end
        end
        if type(fdj.QUEST_START_MAPS) == "table" then
            for _, map in pairs(fdj.QUEST_START_MAPS) do
                addMap(map, "QUEST_START_MAPS")
            end
        end
        if type(fdj.TURNIN_SPOTS) == "table" then
            for _, map in ipairs(fdj.TURNIN_SPOTS) do
                addMap(map, "TURNIN_SPOTS")
            end
        end
    end
    index.ensureNpcIndex = ensureNpcIndex

    local allPins = fdj.MAP_QUEST_PINS
    if type(allPins) == "table" then
        local pins = allPins[dungeon]
        if type(pins) == "table" then
            for _, pin in ipairs(pins) do
                if type(pin) == "table" and type(pin.spots) == "table" then
                    for _, spot in ipairs(pin.spots) do
                        if type(spot) == "table" and type(spot.quests) == "table" then
                            for _, entry in ipairs(spot.quests) do
                                if type(entry) == "table" and isQuestID(entry.id) then
                                    local list = index.pinsByQuest[entry.id]
                                    if not list then
                                        list = {}
                                        index.pinsByQuest[entry.id] = list
                                    end
                                    list[#list + 1] = {
                                        pin = pin,
                                        spot = spot,
                                        entry = entry,
                                        acts = copyActs(entry.acts),
                                    }
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    local page = fdj.DB and fdj.DB[dungeon]
    if type(page) == "table" and type(page.bosses) == "table" then
        local drops = {}
        for _, boss in ipairs(page.bosses) do
            if type(boss) == "table" and type(boss.loot) == "table" then
                for _, item in ipairs(boss.loot) do
                    if type(item) == "table" then
                        local dropID = item[1]
                        if dropID ~= nil and dropID == dropID then drops[dropID] = true end
                    end
                end
            end
        end
        index.bossDrops = drops
    end
    return index
end

local function collectPins(index, questID)
    return index.pinsByQuest[questID] or {}
end

local function samePinPlace(a, b)
    return a.pin.floor == b.pin.floor and a.pin.x == b.pin.x and a.pin.y == b.pin.y
        and a.spot.name == b.spot.name
end

-- Returns one pin when unique (or when repeated entries point at the same place).
-- Returns nil, count when the quest has several genuinely different pin places.
local function choosePin(hits, wantedActs)
    local found = {}
    for _, hit in ipairs(hits or {}) do
        if not wantedActs or hasAct(hit.acts, wantedActs) then found[#found + 1] = hit end
    end
    if #found == 0 then return nil, nil end
    local first = found[1]
    for i = 2, #found do
        if not samePinPlace(first, found[i]) then return nil, #found end
    end
    return first, nil
end

local function pinStop(hit, kind, source)
    local pin, spot = hit.pin, hit.spot
    local x, y = pin.x, pin.y
    if type(x) ~= "number" or type(y) ~= "number" or x ~= x or y ~= y then
        return nil, "missing coordinates"
    end
    if x < 0 or x > 1 or y < 0 or y > 1 then return nil, "invalid coordinates" end

    local floor = isInteger(pin.floor) and pin.floor or nil
    local name = type(spot.name) == "string" and trim(spot.name) or nil
    if name == "" then name = nil end

    local stop = {
        kind = kind or "inside",
        space = "instance",
        floor = floor,
        x = x * 100,
        y = y * 100,
        npc = name,
        label = name,
        source = source,
        acts = copyActs(hit.acts),
    }
    if kind == "item" then stop.inside = true end
    if isInteger(hit.entry.item) then
        stop.item = {
            id = hit.entry.item,
            name = type(hit.entry.itemName) == "string" and hit.entry.itemName or name,
        }
    end
    return stop
end

local function firstSegment(text)
    local value = trim(text)
    if not value or value == "" then return nil end
    local cut = value:find(",", 1, true) or value:find(EMDASH, 1, true) or value:find(" - ", 1, true)
    if cut then value = trim(value:sub(1, cut - 1)) end
    if value == "" then return nil end
    return value
end

local function textMentionsDungeon(text, dungeon)
    local value = lower(text)
    if not value then return false end
    local name = lower(dungeon or "")
    if name and name:sub(1, 4) == "the " then name = name:sub(5) end
    if name and name ~= "" and value:find(name, 1, true) then return true end
    return value:find("inside", 1, true) ~= nil
end

local function textMatchesLabel(text, label)
    local a, b = lower(firstSegment(text)), lower(trim(label or ""))
    if not a or not b or a == "" or b == "" then return false end
    return a == b or a:find(b, 1, true) ~= nil or b:find(a, 1, true) ~= nil
end

-- Prefer exact names; fall back to a unique titled name when recorded maps agree.
-- DungeonJournal often records the same NPC from several quests with slightly
-- different rounded coordinates (e.g. Gryan Stoutmantle 56.2,47.6 / 56.3,47.5 /
-- 56.4,47.5). Those are the same place; maps that genuinely disagree still
-- refuse a guess.
local NPC_CLOSE = 2.0

local function sameNpcPlace(a, b)
    if not a or not b then return false end
    if a.z ~= b.z then return false end
    if lower(trim(a.npc or "")) ~= lower(trim(b.npc or "")) then return false end
    return math.abs(a.x - b.x) <= NPC_CLOSE and math.abs(a.y - b.y) <= NPC_CLOSE
end

local function resolveNpcMatches(list)
    if #list == 0 then return nil end
    for i = 2, #list do
        if not sameNpcPlace(list[1], list[i]) then return nil end
    end
    table.sort(list, function(a, b)
        if a.z ~= b.z then return a.z < b.z end
        if a.x ~= b.x then return a.x < b.x end
        if a.y ~= b.y then return a.y < b.y end
        return tostring(a.npc) < tostring(b.npc)
    end)
    return list[1]
end

local function resolveNpcQuery(index, name)
    index.ensureNpcIndex()
    local cached = index.npcResolved[name]
    if cached ~= nil then
        return cached or nil
    end
    local exact = index.npcByName[name]
    local found
    if exact and #exact > 0 then
        found = resolveNpcMatches(exact)
    else
        local titled = {}
        for _, target in ipairs(index.npcNames) do
            if (#target > #name and target:sub(-(#name + 1)) == " " .. name)
                or (#name > #target and name:sub(-(#target + 1)) == " " .. target) then
                for _, stop in ipairs(index.npcByName[target]) do
                    titled[#titled + 1] = stop
                end
            end
        end
        found = resolveNpcMatches(titled)
    end
    if found then
        index.npcResolved[name] = found
    else
        index.npcResolved[name] = false
    end
    return found
end

local function knownJournalHand(index, text)
    local name = firstSegment(text)
    if not name then return nil end
    name = lower(name)
    local found = resolveNpcQuery(index, name)
    if not found then return nil end
    local stop = deepCopy(found)
    stop.text = text
    stop.derived = true
    return stop
end

local function classesOf(value)
    local classes = {}
    if type(value) == "string" then
        local one = trim(value)
        if one and one ~= "" then classes[1] = one:upper() end
    elseif type(value) == "table" then
        for _, item in ipairs(value) do
            if type(item) == "string" and trim(item) ~= "" then
                classes[#classes + 1] = trim(item):upper()
            end
        end
        if #classes == 0 then
            local mapped = {}
            for key, enabled in pairs(value) do
                if type(key) == "string" and enabled then
                    mapped[#mapped + 1] = key:upper()
                end
            end
            table.sort(mapped)
            classes = mapped
        end
    end
    return #classes > 0 and classes or nil
end

local function sideOf(faction)
    if faction == "Alliance" then return "A" end
    if faction == "Horde" then return "H" end
    if faction == "Both" then return "B" end
    return nil
end

local function valueOf(raw, detail, key)
    if raw and raw[key] ~= nil then return raw[key] end
    if detail and detail[key] ~= nil then return detail[key] end
    return nil
end

local KNOWN_FIELDS = {
    id = true, name = true, level = true, requires = true, faction = true, classOnly = true,
    pickup = true, turnin = true, objective = true, note = true, description = true,
    rewardSummary = true, startsInDungeon = true, startItem = true, requiredItems = true,
    objectiveInDungeon = true, objectiveMap = true, startMap = true, turninMap = true,
    startObject = true, unavailableRaces = true, raceOnly = true, profession = true,
    repeatable = true, hideFromMainList = true, warning = true, dungeonStep = true,
    routeAsk = true, noteQuestLink = true, liveXPFallback = true,
}

local function buildTake(index, fdj, dungeon, id, raw, detail, startMap, startsInDungeon, pickupText, warnings)
    local startItem = valueOf(raw, detail, "startItem")
    if type(startItem) == "table" then
        return {
            kind = "item",
            item = {
                id = isInteger(startItem[1]) and startItem[1] or nil,
                name = type(startItem[2]) == "string" and startItem[2] or nil,
                quality = startItem[3],
                note = type(startItem[4]) == "string" and startItem[4] or nil,
            },
            inside = startsInDungeon == true or nil,
            text = pickupText,
            source = "startItem",
        }
    end

    local hits = collectPins(index, id)
    local startHit, count = choosePin(hits, { "start", "loot" })
    if startHit then
        local kind = hasAct(startHit.acts, { "loot" }) and "item" or "inside"
        local stop, reason = pinStop(startHit, kind, "MAP_QUEST_PINS")
        if stop then
            stop.text = pickupText
            return stop
        end
        warnf(warnings, "pickup pin %s", reason)
    elseif count then
        warnf(warnings, "%d pickup pins in different places", count)
        return {
            kind = "unknown", reason = "multiple inside locations",
            text = pickupText, source = "MAP_QUEST_PINS",
        }
    end

    if startsInDungeon == true then
        return {
            kind = "inside", space = "instance", text = pickupText,
            reason = "startsInDungeon has no coordinates", source = "startsInDungeon",
        }
    end

    local map, source
    if raw and raw.startMap ~= nil then
        map, source = raw.startMap, "record.startMap"
    elseif startMap ~= nil then
        map, source = startMap, "QUEST_START_MAPS"
    elseif detail and detail.map ~= nil then
        map, source = detail.map, "QUEST_PREREQ_DETAILS.map"
    end
    if map ~= nil then
        local stop, reason = stopFromMap(map, "outside", source)
        if stop then
            if type(map.targetName) == "string" and type(pickupText) == "string"
                and not textMatchesLabel(pickupText, map.targetName) then
                return { kind = "unknown", text = pickupText, source = source,
                    reason = "pickup text and map target differ" }
            end
            stop.text = pickupText
            return stop
        end
        warnf(warnings, "%s %s", source, reason)
        return {
            kind = "unknown", reason = source .. ": " .. reason,
            text = pickupText, source = source,
        }
    end

    local startObject = valueOf(raw, detail, "startObject")
    if type(startObject) == "table" then
        return {
            kind = "unknown",
            object = {
                name = type(startObject[1]) == "string" and startObject[1] or nil,
                icon = type(startObject[2]) == "string" and startObject[2] or nil,
                note = type(startObject[3]) == "string" and startObject[3] or nil,
            },
            text = pickupText,
            reason = "object start has no coordinates",
            source = "startObject",
        }
    end

    local known = knownJournalHand(index, pickupText)
    if known then return known end

    return {
        kind = "unknown", text = pickupText,
        reason = "no structured pickup location", source = "none",
    }
end

local function buildHand(index, fdj, dungeon, id, raw, detail, turninText, pickupText, take, startsInDungeon, warnings)
    local map, source
    if raw and raw.turninMap ~= nil then
        map, source = raw.turninMap, "record.turninMap"
    elseif detail and detail.turninMap ~= nil then
        map, source = detail.turninMap, "QUEST_PREREQ_DETAILS.turninMap"
    end
    if map ~= nil then
        local stop, reason = stopFromMap(map, "outside", source)
        if stop then
            if type(map.targetName) == "string" and type(turninText) == "string"
                and not textMatchesLabel(turninText, map.targetName) then
                return { kind = "unknown", text = turninText, source = source,
                    reason = "turn-in text and map target differ" }
            end
            stop.text = turninText
            return stop
        end
        warnf(warnings, "%s %s", source, reason)
        return {
            kind = "unknown", reason = source .. ": " .. reason,
            text = turninText, source = source,
        }
    end

    local hits = collectPins(index, id)
    local endHits = {}
    for _, hit in ipairs(hits) do
        if hasAct(hit.acts, { "end" }) then endHits[#endHits + 1] = hit end
    end

    local insideEvidence = textMentionsDungeon(turninText, dungeon) or startsInDungeon == true
    if not insideEvidence then
        for _, hit in ipairs(endHits) do
            if textMatchesLabel(turninText, hit.spot.name) then
                insideEvidence = true
                break
            end
        end
    end

    if #endHits > 0 and insideEvidence then
        local hit, count = choosePin(endHits, nil)
        if hit then
            local stop, reason = pinStop(hit, "inside", "MAP_QUEST_PINS")
            if stop then
                stop.text = turninText
                if not textMatchesLabel(turninText, hit.spot.name) then
                    -- Two structured journal facts disagree about the place. Keep both,
                    -- but do not claim the pin as the hand-in: a planner must surface it.
                    warnf(warnings, "turn-in text %q differs from inside pin %q",
                        tostring(turninText), tostring(hit.spot.name))
                    return {
                        kind = "unknown",
                        reason = "turn-in text and inside pin disagree",
                        text = turninText,
                        source = "MAP_QUEST_PINS",
                        conflict = true,
                        textMismatch = true,
                        pin = stop,
                    }
                end
                return stop
            end
            warnf(warnings, "turn-in pin %s", reason)
        elseif count then
            warnf(warnings, "%d turn-in pins in different places", count)
            return {
                kind = "unknown", reason = "multiple inside locations",
                text = turninText, source = "MAP_QUEST_PINS",
            }
        end
    end

    -- Same recipient NPC for pickup and turn-in: the pickup stop is the
    -- hand-in stop even when the two journal texts differ in detail (e.g.
    -- "Gryan Stoutmantle, Sentinel Hill tower, Westfall (56.4, 47.5)" vs
    -- "Gryan Stoutmantle, Sentinel Hill, Westfall"). Compare the leading NPC
    -- name, not the whole string.
    local function sameLeadingNpc(a, b)
        local na, nb = firstSegment(a), firstSegment(b)
        return na ~= nil and nb ~= nil and lower(trim(na)) == lower(trim(nb))
    end
    if type(turninText) == "string" and type(pickupText) == "string"
        and sameLeadingNpc(turninText, pickupText)
        and take and take.kind == "outside" and take.z ~= nil then
        local stop = deepCopy(take)
        stop.source = "same-npc"
        stop.sameAsTake = true
        stop.derived = true
        stop.text = turninText
        return stop
    end

    local known = knownJournalHand(index, turninText)
    if known then return known end

    return {
        kind = "unknown", text = turninText,
        reason = "no structured turn-in location", source = "none",
    }
end

local function buildObjective(index, fdj, dungeon, id, raw, detail, objectiveText, startsInDungeon,
    objectiveInDungeon, hand, warnings)
    local map, source
    if raw and raw.objectiveMap ~= nil then
        map, source = raw.objectiveMap, "record.objectiveMap"
    elseif detail and detail.objectiveMap ~= nil then
        map, source = detail.objectiveMap, "QUEST_PREREQ_DETAILS.objectiveMap"
    end
    if map ~= nil then
        local stop, reason = stopFromMap(map, "outside", source)
        if stop then
            stop.text = objectiveText
            return stop
        end
        warnf(warnings, "%s %s", source, reason)
        return {
            kind = "unknown", reason = source .. ": " .. reason,
            text = objectiveText, source = source,
        }
    end

    local hits = collectPins(index, id)
    if #hits > 0 then
        local hit, count = choosePin(hits, nil)
        if hit then
            local kind = hasAct(hit.acts, { "loot" }) and "item" or "inside"
            local stop, reason = pinStop(hit, kind, "MAP_QUEST_PINS")
            if stop then
                stop.text = objectiveText
                return stop
            end
            warnf(warnings, "objective pin %s", reason)
        elseif count then
            warnf(warnings, "%d objective pins in different places", count)
            return {
                kind = "unknown", reason = "multiple inside locations",
                text = objectiveText, source = "MAP_QUEST_PINS",
            }
        end
    end

    local journalInside = false
    if type(fdj.ObjectiveInsideDungeon) == "function" then
        local details = deepCopy(detail or {})
        for key, value in pairs(raw or {}) do details[key] = deepCopy(value) end
        local ok, inside = pcall(fdj.ObjectiveInsideDungeon, details, dungeon)
        journalInside = ok and inside == true
    end
    if not journalInside and objectiveInDungeon ~= false then
        local page = fdj.DB and fdj.DB[dungeon]
        local needed = valueOf(raw, detail, "requiredItems")
        local drops = index.bossDrops
        if type(page) == "table" and type(needed) == "table" and type(drops) == "table" then
            for _, item in ipairs(needed) do
                if type(item) == "table" and drops[item[1]] then journalInside = true; break end
            end
        end
    end
    if objectiveInDungeon == true or startsInDungeon == true or (hand and hand.kind == "inside") or journalInside
        or valueOf(raw, detail, "dungeonStep") == true then
        return {
            kind = "inside", space = "instance", text = objectiveText,
            reason = "inside objective has no coordinates", source = "flags",
        }
    end

    -- Talk-to quests may have the NPC's coordinates only on their hand-in.
    -- Do not infer this for collection or delivery objectives: every verb
    -- still requires the hand-in NPC's exact name immediately after it, so
    -- "Find Marvon Rivetseeker in Tanaris." routes, while "Bring items to
    -- the turn-in" and "Find 5 widgets" stay unknown.
    if type(objectiveText) == "string" and hand and hand.kind == "outside" and hand.npc then
        local text = lower(trim(objectiveText))
        local target = lower(trim(hand.npc))
        for _, prefix in ipairs({ "speak with ", "speak to ", "talk to ", "talk with ",
            "find ", "report to ", "return to ", "go to ", "seek out ", "seek ",
            "meet with ", "meet " }) do
            local words = prefix .. target
            local suffix = text:sub(#words + 1, #words + 1)
            if text:sub(1, #words) == words and (suffix == "" or suffix:match("[%s%p]")) then
                local stop = deepCopy(hand)
                stop.source = "journal talk objective / " .. (hand.source or "hand-in")
                stop.text = objectiveText
                return stop
            end
        end
    end

    return {
        kind = "unknown", text = objectiveText,
        reason = "no structured objective location", source = "none",
    }
end

local function buildQuest(index, fdj, dungeon, id, raw, detail, startMap, chain, chainName)
    local warnings = {}

    local name = valueOf(raw, detail, "name")
    if type(name) ~= "string" or trim(name) == "" then
        name = chainName or ("quest " .. tostring(id))
    end

    local level = valueOf(raw, detail, "level")
    if level ~= nil and type(level) ~= "number" then
        warnf(warnings, "invalid level %q", tostring(level))
        level = nil
    end
    local required = valueOf(raw, detail, "requires")
    if required ~= nil and type(required) ~= "number" then
        warnf(warnings, "invalid required level %q", tostring(required))
        required = nil
    end

    local faction = valueOf(raw, detail, "faction")
    if faction ~= nil and type(faction) ~= "string" then
        warnf(warnings, "invalid faction %q", tostring(faction))
        faction = nil
    end
    local side = sideOf(faction)

    local classOnly = valueOf(raw, detail, "classOnly")
    local classes = classesOf(classOnly)
    if classOnly ~= nil and type(classOnly) ~= "string" and type(classOnly) ~= "table" then
        warnf(warnings, "unsupported classOnly shape %s", type(classOnly))
    end

    local races = valueOf(raw, detail, "unavailableRaces")
    if races ~= nil and type(races) ~= "table" then
        warnf(warnings, "unsupported unavailableRaces shape %s", type(races))
        races = nil
    end
    local raceOnly = valueOf(raw, detail, "raceOnly")
    if raceOnly ~= nil and type(raceOnly) ~= "table" and type(raceOnly) ~= "string" then
        warnf(warnings, "unsupported raceOnly shape %s", type(raceOnly))
        raceOnly = nil
    end

    local startsInDungeon = valueOf(raw, detail, "startsInDungeon") == true
    local objectiveInDungeon = valueOf(raw, detail, "objectiveInDungeon")
    if objectiveInDungeon ~= nil and type(objectiveInDungeon) ~= "boolean" then
        warnf(warnings, "invalid objectiveInDungeon %q", tostring(objectiveInDungeon))
        objectiveInDungeon = nil
    end

    local pickupText = valueOf(raw, detail, "pickup")
    local turninText = valueOf(raw, detail, "turnin")
    local objectiveText = valueOf(raw, detail, "objective")

    local take = buildTake(index, fdj, dungeon, id, raw, detail, startMap, startsInDungeon, pickupText, warnings)
    local hand = buildHand(index, fdj, dungeon, id, raw, detail, turninText, pickupText, take,
        startsInDungeon, warnings)
    local objective = buildObjective(index, fdj, dungeon, id, raw, detail, objectiveText, startsInDungeon,
        objectiveInDungeon, hand, warnings)

    local objectiveGoals
    local goals = valueOf(raw, detail, "routeGoals")
    if type(goals) == "table" then
        objectiveGoals = {}
        for index, goal in ipairs(goals) do
            if type(goal) == "table" and isQuestID(goal[1]) and type(goal[2]) == "number"
                and goal[2] > 0 then
                local location, why = stopFromMap(goal.spot, "outside", "routeGoals")
                if location then
                    objectiveGoals[#objectiveGoals + 1] = { itemID = goal[1], count = goal[2],
                        location = location }
                else
                    warnf(warnings, "route goal %d: %s", index, why)
                end
            else
                warnf(warnings, "invalid route goal %d", index)
            end
        end
    end

    local pre, chainSteps, chainGroups, optionalIDs
    if chain ~= nil then
        if type(chain) ~= "table" then
            warnf(warnings, "invalid chain %s", type(chain))
        else
            local groups = groupChain(fdj, chain)
            chainSteps = {}
            for index, step in ipairs(chain) do
                if type(step) == "table" then
                    local stepID = step.id
                    if isQuestID(stepID) then
                        local copy = deepCopy(step)
                        if step.itemStep then
                            copy.kind = "item"
                            copy.pseudo = true
                            copy.item = itemInfoFromStep(fdj, step)
                            if copy.item == nil then copy.itemUnresolved = true end
                        elseif step.breadcrumb then
                            copy.kind = "breadcrumb"
                            copy.optional = true
                            optionalIDs = optionalIDs or {}
                            addUnique(optionalIDs, stepID)
                        else
                            copy.kind = "quest"
                        end
                        chainSteps[#chainSteps + 1] = copy
                    else
                        chainSteps[#chainSteps + 1] = { raw = deepCopy(step), invalid = true }
                        warnf(warnings, "invalid chain step id at %d", index)
                    end
                else
                    chainSteps[#chainSteps + 1] = { raw = deepCopy(step), invalid = true }
                    warnf(warnings, "invalid chain step at %d", index)
                end
            end
            chainGroups = publicGroups(groups)
            pre = flattenPre(groups)
            if #pre == 0 then pre = nil end
            if #chainSteps == 0 then chainSteps = nil end
            if chainGroups == nil then chainGroups = nil end
        end
    end

    local extra, hasExtra = {}, false
    for _, source in ipairs({ raw, detail }) do
        if source then
            for key, value in pairs(source) do
                if not KNOWN_FIELDS[key] and extra[key] == nil then
                    extra[key] = deepCopy(value)
                    hasExtra = true
                end
            end
        end
    end

    local record = {
        id = id,
        name = name,
        level = level,
        required = required,
        faction = faction,
        side = side,
        classOnly = deepCopy(classOnly),
        classes = classes,
        races = deepCopy(races),
        raceOnly = deepCopy(raceOnly),
        profession = deepCopy(valueOf(raw, detail, "profession")),
        repeatable = deepCopy(valueOf(raw, detail, "repeatable")),
        hideFromMainList = deepCopy(valueOf(raw, detail, "hideFromMainList")),
        dungeonStep = deepCopy(valueOf(raw, detail, "dungeonStep")),
        startsInDungeon = startsInDungeon or nil,
        objectiveInDungeon = objectiveInDungeon,
        startText = pickupText,
        turninText = turninText,
        objectiveText = objectiveText,
        note = valueOf(raw, detail, "note"),
        description = valueOf(raw, detail, "description"),
        warning = valueOf(raw, detail, "warning"),
        rewardSummary = valueOf(raw, detail, "rewardSummary"),
        startItem = deepCopy(valueOf(raw, detail, "startItem")),
        requiredItems = deepCopy(valueOf(raw, detail, "requiredItems")),
        routeAsk = deepCopy(valueOf(raw, detail, "routeAsk")),
        noteQuestLink = deepCopy(valueOf(raw, detail, "noteQuestLink")),
        liveXPFallback = valueOf(raw, detail, "liveXPFallback"),
        pre = pre,
        chainSteps = chainSteps,
        chainGroups = chainGroups,
        preGroups = deepCopy(chainGroups),
        optionalIDs = optionalIDs,
        choice = deepCopy(valueOf(raw, detail, "choice")),
        doneBy = idList(fdj.QUEST_DONE_BY and fdj.QUEST_DONE_BY[id]),
        doneByLog = idList(fdj.QUEST_DONE_BY_LOG and fdj.QUEST_DONE_BY_LOG[id]),
        take = take,
        hand = hand,
        objective = objective,
        objectiveGoals = objectiveGoals,
        extra = hasExtra and extra or nil,
    }
    local unknown = {}
    for _, key in ipairs({ "unavailableRaces", "raceOnly", "profession", "repNeeds", "attunement",
        "unavailable", "requiredItem", "routeGate", "noPickUp", "lostIf" }) do
        local value = valueOf(raw, detail, key)
        if value ~= nil and value ~= false then unknown[#unknown + 1] = key end
    end
    for _, step in ipairs(chainSteps or {}) do
        if step.invalid then
            unknown[#unknown + 1] = "invalid chain step"
            break
        end
    end
    if #unknown > 0 then record.gateUnknown = table.concat(unknown, ", ") end
    if #warnings > 0 then record.warnings = warnings end
    return record
end

local function resolveDungeon(fdj, requested)
    local db = fdj.DB
    if type(db[requested]) == "table" then return requested, "exact" end

    local wantedLower = lower(requested)
    local caseMatches = {}
    for key in pairs(db) do
        if type(key) == "string" and lower(key) == wantedLower and type(db[key]) == "table" then
            caseMatches[#caseMatches + 1] = key
        end
    end
    if #caseMatches == 1 then return caseMatches[1], "case" end
    if #caseMatches > 1 then
        table.sort(caseMatches)
        return nil, "JournalData: dungeon name '" .. requested .. "' is ambiguous ("
            .. table.concat(caseMatches, ", ") .. ")"
    end

    local wantedFlat = flat(requested)
    local aliasMatches, seen = {}, {}
    local aliases = fdj.DUNGEON_SEARCH_ALIASES
    if type(aliases) == "table" then
        for canonical, list in pairs(aliases) do
            if type(canonical) == "string" and type(db[canonical]) == "table"
                and type(list) == "table" then
                for _, alias in ipairs(list) do
                    if type(alias) == "string"
                        and (lower(alias) == wantedLower or flat(alias) == wantedFlat)
                        and not seen[canonical] then
                        seen[canonical] = true
                        aliasMatches[#aliasMatches + 1] = canonical
                    end
                end
            end
        end
    end
    if #aliasMatches == 1 then return aliasMatches[1], "alias" end
    if #aliasMatches > 1 then
        table.sort(aliasMatches)
        return nil, "JournalData: dungeon name '" .. requested .. "' is ambiguous ("
            .. table.concat(aliasMatches, ", ") .. ")"
    end

    local flatMatches = {}
    for key in pairs(db) do
        if type(key) == "string" and type(db[key]) == "table" and flat(key) == wantedFlat then
            flatMatches[#flatMatches + 1] = key
        end
    end
    if #flatMatches == 1 then return flatMatches[1], "flat" end
    if #flatMatches > 1 then
        table.sort(flatMatches)
        return nil, "JournalData: dungeon name '" .. requested .. "' is ambiguous ("
            .. table.concat(flatMatches, ", ") .. ")"
    end

    return nil, "JournalData: dungeon '" .. requested .. "' is not in DungeonJournal"
end

function JournalData.Read(dungeonName)
    local fdj = _G.ForeverDungeonJournal_NS
    if type(fdj) ~= "table" then
        return nil, "JournalData: DungeonJournal is not loaded (ForeverDungeonJournal_NS missing)"
    end
    if type(fdj.DB) ~= "table" then
        return nil, "JournalData: DungeonJournal DB table missing (unsupported layout)"
    end
    for _, key in ipairs({ "QUEST_PREREQ_CHAINS", "QUEST_PREREQ_DETAILS", "QUEST_START_MAPS" }) do
        if type(fdj[key]) ~= "table" then
            return nil, "JournalData: DungeonJournal " .. key
                .. " table missing (unsupported layout)"
        end
    end

    local warnings = {}
    local versionText, versionSource = detectVersion(fdj)
    local version = parseVersion(versionText)
    if versionText ~= nil and version == nil then
        return nil, "JournalData: unrecognised DungeonJournal version '" .. versionText .. "'"
    end
    if version and not SUPPORTED_MAJORS[version.major] then
        return nil, string.format(
            "JournalData: DungeonJournal %s is not supported (requires 3.x or 4.x; tested 3.0.15 and 4.0.1)",
            versionText)
    end
    if not version then
        warnings[#warnings + 1] =
            "DungeonJournal version metadata unavailable; relying on layout checks"
    end

    local requested = trim(dungeonName)
    if not requested or requested == "" then
        return nil, "JournalData: dungeon name required"
    end
    local canonical, resolvedBy = resolveDungeon(fdj, requested)
    if not canonical then return nil, resolvedBy end

    local dungeon = fdj.DB[canonical]
    if type(dungeon) ~= "table" then
        return nil, "JournalData: dungeon '" .. canonical .. "' is not a table"
    end
    if type(dungeon.quests) ~= "table" then
        return nil, "JournalData: dungeon '" .. canonical .. "' has no quest list"
    end
    local readIndex = createReadIndex(fdj, canonical)

    local candidates, rawByID, indexByID, candidateSet, ignored = {}, {}, {}, {}, {}
    for index, raw in ipairs(dungeon.quests) do
        if type(raw) ~= "table" then
            warnf(warnings, "invalid quest entry at %d (not a table)", index)
        elseif not isInteger(raw.id) then
            warnf(warnings, "quest entry at %d is missing id", index)
        elseif not isQuestID(raw.id) then
            warnf(warnings, "quest entry at %d has non-positive id %s (ignored)",
                index, tostring(raw.id))
            ignored[#ignored + 1] = { index = index, id = raw.id, record = deepCopy(raw) }
        elseif candidateSet[raw.id] then
            warnf(warnings, "duplicate quest id %s ignored", tostring(raw.id))
        else
            candidateSet[raw.id] = true
            candidates[#candidates + 1] = raw.id
            rawByID[raw.id] = raw
            indexByID[raw.id] = #candidates
        end
    end

    local chainName = {}
    for _, chain in pairs(fdj.QUEST_PREREQ_CHAINS) do
        if type(chain) == "table" then
            for _, step in ipairs(chain) do
                if type(step) == "table" and isQuestID(step.id) and not step.itemStep
                    and type(step.name) == "string" and chainName[step.id] == nil then
                    chainName[step.id] = step.name
                end
            end
        end
    end

    -- Every candidate plus every real prerequisite reachable from its chain. Item
    -- pseudo-steps are not quests and must never enter the quest map. A visited
    -- set makes self-references and cycles terminate; the cap keeps a broken
    -- journal from making the adapter walk an unbounded graph.
    local work, seen, cursor = {}, {}, 1
    for _, id in ipairs(candidates) do
        work[#work + 1] = id
        seen[id] = true
    end
    while cursor <= #work do
        local id = work[cursor]
        cursor = cursor + 1
        local chain = fdj.QUEST_PREREQ_CHAINS[id]
        if type(chain) == "table" then
            for _, step in ipairs(chain) do
                if type(step) == "table" and isQuestID(step.id) and not step.itemStep
                    and not seen[step.id] then
                    seen[step.id] = true
                    work[#work + 1] = step.id
                    if #work > MAX_PREREQ_NODES then
                        warnings[#warnings + 1] = "prerequisite graph truncated at "
                            .. tostring(MAX_PREREQ_NODES) .. " quests"
                        cursor = #work + 1
                        break
                    end
                end
            end
        end
    end

    local quests = {}
    for _, id in ipairs(work) do
        local raw = rawByID[id]
        local detail = fdj.QUEST_PREREQ_DETAILS[id]
        if type(detail) ~= "table" then detail = nil end
        local startMap = fdj.QUEST_START_MAPS[id]
        if type(startMap) ~= "table" then startMap = nil end
        local chain = fdj.QUEST_PREREQ_CHAINS[id]
        local record = buildQuest(readIndex, fdj, canonical, id, raw, detail, startMap, chain, chainName[id])
        record.member = raw ~= nil
        record.candidate = raw ~= nil
        record.index = indexByID[id]
        if record.warnings then
            for _, line in ipairs(record.warnings) do
                warnings[#warnings + 1] = "quest " .. tostring(id) .. ": " .. line
            end
        end
        quests[id] = record
    end

    -- DJ chains are ordered stages, not a flat list. A quest that owns a chain
    -- gets its groups from buildQuest. Intermediate steps that do not own a chain
    -- derive the stages that precede them in each owning chain; choice alternatives
    -- therefore never become each other's prerequisites.
    local inheritedFaction, inheritedClass = {}, {}
    local function remember(hints, id, value)
        if type(value) ~= "string" or value == "" then value = "<unknown>" end
        hints[id] = hints[id] or {}
        hints[id][value] = true
    end
    for _, ownerID in ipairs(work) do
        local owner = quests[ownerID]
        local chain = fdj.QUEST_PREREQ_CHAINS[ownerID]
        if owner and type(chain) == "table" then
            for _, step in ipairs(chain) do
                if type(step) == "table" and isQuestID(step.id) and not step.itemStep then
                    if owner.candidate then
                        remember(inheritedFaction, step.id, owner.faction)
                        remember(inheritedClass, step.id, owner.classOnly)
                    end
                end
            end
        end
    end

    local derived, derivedConflict, suppressed = {}, {}, {}
    local ownerIDs = {}
    for ownerID in pairs(fdj.QUEST_PREREQ_CHAINS) do ownerIDs[#ownerIDs + 1] = ownerID end
    table.sort(ownerIDs, function(a, b) return tostring(a) < tostring(b) end)
    for _, ownerID in ipairs(ownerIDs) do
        local chain = fdj.QUEST_PREREQ_CHAINS[ownerID]
        if type(chain) == "table" then
            local groups, stepGroup = groupChain(fdj, chain)
            local crumbs = {}
            for index, step in ipairs(chain) do
                if type(step) == "table" and isQuestID(step.id) then
                    local node = quests[step.id]
                    if step.breadcrumb then
                        crumbs[#crumbs + 1] = step.id
                        if node then
                            node.breadcrumb = true
                            node.optional = true
                        end
                        suppressed[step.id] = suppressed[step.id] or {}
                        if ownerID ~= step.id then
                            addUnique(suppressed[step.id], ownerID)
                        end
                    else
                        for _, crumb in ipairs(crumbs) do
                            suppressed[crumb] = suppressed[crumb] or {}
                            addUnique(suppressed[crumb], step.id)
                        end
                        local groupIndex = stepGroup[index]
                        if node and groupIndex and not step.itemStep
                            and fdj.QUEST_PREREQ_CHAINS[step.id] == nil then
                            local prior = {}
                            for g = 1, groupIndex - 1 do prior[#prior + 1] = groups[g] end
                            local signature = groupSignature(prior)
                            local existing = derived[step.id]
                            if not existing then
                                derived[step.id] = { groups = prior, signature = signature }
                            elseif existing.signature ~= signature then
                                derivedConflict[step.id] = true
                            end
                        end
                    end
                end
            end
            local ownerRecord = quests[ownerID]
            if ownerRecord then
                for _, crumb in ipairs(crumbs) do
                    ownerRecord.optionalIDs = ownerRecord.optionalIDs or {}
                    addUnique(ownerRecord.optionalIDs, crumb)
                end
            end
        end
    end
    for id, info in pairs(derived) do
        local record = quests[id]
        if record and not record.chainGroups then
            if derivedConflict[id] then
                record.gateUnknown = record.gateUnknown or "conflicting chain prerequisites"
            else
                record.preGroups = publicGroups(info.groups)
                local flat = flattenPre(info.groups)
                record.pre = #flat > 0 and flat or nil
            end
        end
    end
    -- DungeonJournal 3.x keeps its breadcrumb table outside
    -- QUEST_PREREQ_CHAINS and appends those quests to the dungeon quest list
    -- (hideFromMainList, dungeonStep = false). Fold that map into the same
    -- optional/suppressed model as inline chain breadcrumbs.
    if type(fdj.QUEST_BREADCRUMBS) == "table" then
        for followerID, list in pairs(fdj.QUEST_BREADCRUMBS) do
            if isQuestID(followerID) and type(list) == "table" then
                for _, crumb in ipairs(list) do
                    local crumbID = type(crumb) == "table" and crumb.id or nil
                    if isQuestID(crumbID) then
                        suppressed[crumbID] = suppressed[crumbID] or {}
                        addUnique(suppressed[crumbID], followerID)
                        -- DJ.CrumbLost also treats the follower's first
                        -- non-breadcrumb chain step as suppressing the crumb.
                        local followerChain = fdj.QUEST_PREREQ_CHAINS[followerID]
                        if type(followerChain) == "table" then
                            for _, fstep in ipairs(followerChain) do
                                if type(fstep) == "table" and isQuestID(fstep.id)
                                    and not fstep.breadcrumb then
                                    addUnique(suppressed[crumbID], fstep.id)
                                    break
                                end
                            end
                        end
                        local record = quests[crumbID]
                        if record then
                            record.breadcrumb = true
                            record.optional = true
                        end
                    end
                end
            end
        end
    end
    if type(fdj.IsBreadcrumbQuest) == "function" then
        for id, record in pairs(quests) do
            local ok, isCrumb = pcall(fdj.IsBreadcrumbQuest, id)
            if ok and isCrumb == true then
                record.breadcrumb = true
                record.optional = true
            end
        end
    end
    local function flaggedBreadcrumb(source)
        return type(source) == "table"
            and (source.breadcrumb == true or source.isBreadcrumb == true)
    end
    local altDetails = type(fdj.QUEST_PREREQ_DETAILS) == "table" and fdj.QUEST_PREREQ_DETAILS or nil
    for id, record in pairs(quests) do
        if flaggedBreadcrumb(rawByID[id]) or (altDetails and flaggedBreadcrumb(altDetails[id])) then
            record.breadcrumb = true
            record.optional = true
        end
    end
    for id, list in pairs(suppressed) do
        local record = quests[id]
        if record then
            table.sort(list)
            record.suppressedBy = list
            record.breadcrumb = true
            record.optional = true
        end
    end
    local function unique(hints, id)
        local value
        for item in pairs(hints[id] or {}) do
            if value and value ~= item then return nil end
            value = item
        end
        return value ~= "<unknown>" and value or nil
    end
    local function hasConcrete(hints)
        for value in pairs(hints or {}) do
            if value ~= "<unknown>" then return true end
        end
        return false
    end
    for id, record in pairs(quests) do
        if not record.faction then
            record.faction = unique(inheritedFaction, id)
            record.side = sideOf(record.faction)
            if not record.faction and inheritedFaction[id] then
                record.gateUnknown = record.gateUnknown or "conflicting chain factions"
            end
        end
        if not record.classOnly then
            record.classOnly = unique(inheritedClass, id)
            local hints = inheritedClass[id]
            if not record.classOnly and hasConcrete(hints) then
                record.gateUnknown = record.gateUnknown or "conflicting chain classes"
            end
        end
    end

    -- Mark prerequisite membership using every chain edge in the snapshot, not only
    -- the dungeon's own candidates, so deep prequests are visible too. Item
    -- pseudo-steps are item requirements, not quests, and are deliberately skipped.
    local function dependencies(record)
        local out = {}
        if type(record.preGroups) == "table" then
            for _, group in ipairs(record.preGroups) do
                if group.mode ~= "item" then
                    for _, stepID in ipairs(group.ids or {}) do addUnique(out, stepID) end
                end
            end
        else
            for _, stepID in ipairs(record.pre or {}) do addUnique(out, stepID) end
        end
        return out
    end
    for _, record in pairs(quests) do
        for _, prereqID in ipairs(dependencies(record)) do
            local target = quests[prereqID]
            if target then
                target.prereq = true
                target.prereqFor = target.prereqFor or {}
                addUnique(target.prereqFor, record.id)
            end
        end
    end
    for _, record in pairs(quests) do
        if record.prereqFor then table.sort(record.prereqFor) end
    end

    local entrance
    local entranceRaw = dungeon.entrance
    if type(entranceRaw) == "table" then
        local stop, reason = stopFromMap(entranceRaw, "outside", "DB.entrance")
        if stop then
            stop.markerType = entranceRaw.markerType
            stop.text = nil
            entrance = stop
        else
            warnf(warnings, "entrance unavailable: %s", reason)
        end
    else
        warnings[#warnings + 1] = "entrance unavailable: DungeonJournal has no entrance entry"
    end

    local capabilities = {
        version = versionText,
        major = version and version.major or nil,
        minor = version and version.minor or nil,
        patch = version and version.patch or nil,
        versionKnown = version ~= nil,
        versionSource = versionSource,
        supported = true,
        layout = (version and version.major == 4) and "DungeonJournal 4.0.x" or "DungeonJournal 3.0.x",
        hasStartMaps = type(fdj.QUEST_START_MAPS) == "table",
        hasPrereqChains = type(fdj.QUEST_PREREQ_CHAINS) == "table",
        hasPrereqDetails = type(fdj.QUEST_PREREQ_DETAILS) == "table",
        hasQuestPins = type(fdj.MAP_QUEST_PINS) == "table",
        hasAliases = type(fdj.DUNGEON_SEARCH_ALIASES) == "table",
        hasEntrance = entrance ~= nil,
        candidateCount = #candidates,
        questCount = #work,
    }

    return {
        schema = JournalData.SCHEMA,
        moduleVersion = JournalData.MODULE_VERSION,
        dungeon = canonical,
        name = canonical,
        resolvedBy = resolvedBy,
        candidates = candidates,
        quests = quests,
        entrance = entrance,
        ignored = #ignored > 0 and ignored or nil,
        capabilities = capabilities,
        warnings = warnings,
    }
end

-- Sorted canonical names of every DungeonJournal dungeon carrying a quest
-- list. Used by the panel's dungeon picker; layout problems simply yield
-- a shorter list, and Read() reports the real error when one is picked.
function JournalData.Dungeons()
    local fdj = _G.ForeverDungeonJournal_NS
    if type(fdj) ~= "table" or type(fdj.DB) ~= "table" then return {} end
    local names = {}
    for key, dungeon in pairs(fdj.DB) do
        if type(key) == "string" and type(dungeon) == "table"
            and type(dungeon.quests) == "table" then
            names[#names + 1] = key
        end
    end
    table.sort(names)
    return names
end
