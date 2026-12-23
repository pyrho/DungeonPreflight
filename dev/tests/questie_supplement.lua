-- Offline tests for DungeonPreflight/QuestieSupplement.lua.
-- Run from the repo root:  lua5.1 dev/tests/questie_supplement.lua
--
-- The fixture is a hand-written QuestieDB contract-6 facade shaped exactly like
-- the real 1.1.15 Forever metadata: creature/object/item rows are
-- {id, text?, icon}, reputation is a flat {factionID, standingValue} pair,
-- kill-credit rows are {{creditNPCIDs}, baseID, text?, icon}, and spell rows are
-- {spellID, text?, itemID}. Every name, id and coordinate is synthetic; no
-- QuestieDB data or DungeonJournal code is copied.

local checks = 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then error("FAIL: " .. msg .. " (check " .. checks .. ")", 2) end
end

local function findText(list, needle)
    for _, value in ipairs(list or {}) do
        if type(value) == "string" and value:find(needle, 1, true) then return value end
    end
    return nil
end

local function fingerprint(value)
    local kind = type(value)
    if kind ~= "table" then return kind .. ":" .. tostring(value) end
    local keys = {}
    for key in pairs(value) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local parts = {}
    for _, key in ipairs(keys) do
        parts[#parts + 1] = tostring(key) .. "=" .. fingerprint(value[key])
    end
    return "{" .. table.concat(parts, ";") .. "}"
end

local function started(npc, object, item)
    local out = {}
    if npc then out[1] = type(npc) == "table" and npc or { npc } end
    if object then out[2] = type(object) == "table" and object or { object } end
    if item then out[3] = type(item) == "table" and item or { item } end
    return out
end

local function finished(npc, object)
    local out = {}
    if npc then out[1] = type(npc) == "table" and npc or { npc } end
    if object then out[2] = type(object) == "table" and object or { object } end
    return out
end

local function makeDB()
    local db = {
        contractVersion = 6,
        readMode = "baked",
        flavor = { name = "Forever", expansion = "Forever", rules = "Classic" },
    }

    local npcs = {
        [101] = { name = "Giver One", spawns = { [8] = { { 10, 20 } } } },
        [102] = { name = "Drop One", spawns = { [8] = { { 30, 40 }, { 31, 41 } }, [440] = { { 5, 6 } } } },
        [103] = { name = "Drop Inside", spawns = { [1477] = { { -1, -1 } } } },
        [104] = { name = "Inside Drop", spawns = { [1477] = { { -1, -1 } } } },
        [105] = { name = "Preserved Start", spawns = { [8] = { { 50, 50 } } } },
        [106] = { name = "Preserved Hand", spawns = { [440] = { { 60, 60 } } } },
        [107] = { name = "Preserved Objective", spawns = { [490] = { { 70, 70 } } } },
        [108] = { name = "Item Start Hand", spawns = { [8] = { { 80, 80 } } } },
        [109] = { name = "Invalid Journal Hand", spawns = { [8] = { { 5, 5 } } } },
        [201] = { name = "Alpha", spawns = { [8] = { { 11, 11 }, { 12, 12 } } } },
        [202] = { name = "Beta", spawns = { [440] = { { 21, 21 } } } },
        [203] = { name = "Multi Hand", spawns = { [490] = { { 31, 31 } } } },
        [204] = { name = "Many Spawns", spawns = { [8] = { { 10, 10 }, { 20, 20 }, { 30, 30 }, { 40, 40 } } } },
        [205] = { name = "Bad Spawns", spawns = { [999] = { { 1, 1 } }, [1477] = { { -1, -1 } } } },
        [211] = { name = "Credit One", spawns = { [8] = { { 15, 15 } } } },
        [212] = { name = "Credit Two", spawns = { [440] = { { 25, 25 } } } },
        [213] = { name = "Most Supported", spawns = { [8] = { { 1, 1 } }, [440] = { { 2, 2 }, { 3, 3 } } } },
        [214] = { name = "World Sentinel", spawns = { [8] = { { -1, -1 } } } },
    }
    local objects = {
        [301] = { name = "Inside Object", spawns = { [1477] = { { -1, -1 } } } },
        [401] = { name = "Item Chest", spawns = { [17] = { { 62, 38 } } } },
        [402] = { name = "Spell Object", spawns = { [8] = { { 9, 9 } } } },
        [403] = { name = "Start Item Chest", spawns = { [17] = { { 12, 34 } } } },
    }
    local items = {
        [501] = { name = "Objective Item", npcDrops = { 102, 103 }, objectDrops = {} },
        [502] = { name = "Inside Item", npcDrops = { 104 }, objectDrops = {} },
        [503] = { name = "Start Item", npcDrops = {}, objectDrops = { 401 } },
        [504] = { name = "Spell Item", npcDrops = {}, objectDrops = { 402 } },
        [505] = { name = "Outside Start Item", npcDrops = {}, objectDrops = { 403 } },
        [506] = { name = "Sentinel Item", npcDrops = { 214 }, objectDrops = {} },
    }
    local quests = {
        [101] = {
            name = "Item Objective", startedBy = started(101), finishedBy = finished(101),
            -- { itemID, text, icon }; entry[3] is an icon, not a count.
            objectives = { [3] = { { 501, "Collect Objective Item", 5 } } },
            objectivesText = { "Collect Objective Item." },
            triggerEnd = nil,
        },
        [102] = {
            name = "Two Targets", startedBy = started(201), finishedBy = finished(203),
            objectives = { [1] = { { 201, "Kill Alpha", 0 }, { 202, "Kill Beta", 0 } } },
            objectivesText = { "Kill Alpha and Beta." },
        },
        [103] = {
            name = "Inside Only", startedBy = started(104), finishedBy = finished(nil, 301),
            objectives = { [3] = { { 502, "Collect Inside Item", 0 } } },
        },
        [104] = {
            name = "Preserved Journal", startedBy = started(105), finishedBy = finished(106),
            objectives = { [1] = { { 107, "Kill Preserved Objective", 0 } } },
        },
        [105] = {
            name = "Item Start", startedBy = started(nil, nil, 503), finishedBy = finished(108),
            objectives = {},
        },
        [106] = {
            name = "Alternatives", startedBy = started(101), finishedBy = finished(101),
            objectives = { [1] = { { 204, "Kill Many", 0 } } },
        },
        [107] = {
            name = "No Known Map", startedBy = started(101), finishedBy = finished(101),
            objectives = { [1] = { { 205, "Kill Bad", 0 } } },
        },
        [108] = {
            name = "Invalid Journal", startedBy = started(101), finishedBy = finished(109),
            objectives = {},
        },
        [109] = {
            name = "Trigger End", startedBy = started(101), finishedBy = finished(101),
            objectives = {}, triggerEnd = { "Use the font.", { [8] = { { 70, 70 } } } },
        },
        [110] = nil,
        [111] = {
            name = "Kill Credit", startedBy = started(101), finishedBy = finished(101),
            -- { {creditNPCIDs}, baseID, text, icon }; baseID is not a spawn target.
            objectives = { [5] = { { { 211, 212 }, 211, "Kill either.", 3 } } },
        },
        [112] = {
            name = "Reputation", startedBy = started(101), finishedBy = finished(101),
            -- A FLAT pair, not a list of rows.
            objectives = { [4] = { 72, 3000 } },
        },
        [113] = {
            name = "Spell", startedBy = started(101), finishedBy = finished(101),
            objectives = { [6] = { { 999, "Use the spell item.", 504 } } },
        },
        [114] = {
            name = "No Data", startedBy = started(), finishedBy = finished(), objectives = {},
        },
        [115] = {
            name = "Most Supported Zone", startedBy = started(101), finishedBy = finished(101),
            objectives = { [1] = { { 213, "Kill Supported", 0 } } },
        },
        [116] = {
            name = "Item Start Outside", startedBy = started(nil, nil, 505),
            finishedBy = finished(108), objectives = {},
        },
        [117] = {
            name = "String Journal", startedBy = started(101), finishedBy = finished(101),
            objectives = { [1] = { { 201, "Kill String", 0 } } },
        },
        [118] = {
            name = "World Sentinel", startedBy = started(101), finishedBy = finished(101),
            objectives = { [3] = { { 506, "Collect Sentinel Item", 0 } } },
        },
        [119] = {
            name = "One Routable Plus Rep", startedBy = started(101), finishedBy = finished(101),
            objectives = {
                [1] = { { 201, "Kill Partial", 0 } },
                [4] = { 72, 3000 },
            },
        },
        [120] = {name="Alternative trainers",startedBy=started({101,203}),finishedBy=finished(101),objectives={}},
    }

    local function copyTable(value)
        if type(value) ~= "table" then return value end
        local out = {}
        for key, item in pairs(value) do out[key] = copyTable(item) end
        return out
    end

    db.Quest = {
        Exists = function(id) return quests[id] ~= nil end,
        name = function(id) return quests[id] and quests[id].name end,
        startedBy = function(id) return quests[id] and copyTable(quests[id].startedBy) or nil end,
        finishedBy = function(id) return quests[id] and copyTable(quests[id].finishedBy) or nil end,
        objectives = function(id) return quests[id] and copyTable(quests[id].objectives) or nil end,
        objectivesText = function(id) return quests[id] and copyTable(quests[id].objectivesText) or nil end,
        triggerEnd = function(id) return quests[id] and copyTable(quests[id].triggerEnd) or nil end,
    }
    db.Npc = {
        name = function(id) return npcs[id] and npcs[id].name end,
        spawns = function(id) return npcs[id] and copyTable(npcs[id].spawns) or nil end,
    }
    db.Object = {
        name = function(id) return objects[id] and objects[id].name end,
        spawns = function(id) return objects[id] and copyTable(objects[id].spawns) or nil end,
    }
    db.Item = {
        name = function(id) return items[id] and items[id].name end,
        npcDrops = function(id) return items[id] and copyTable(items[id].npcDrops) or nil end,
        objectDrops = function(id) return items[id] and copyTable(items[id].objectDrops) or nil end,
    }
    db.Support = {
        Get = function(module)
            if module ~= "ZoneDB" then return nil end
            return {
                private = {
                    areaIdToUiMapId = [[return {
                        [8] = 1435, -- synthetic Swamp
                        [17] = 1413, -- synthetic Barrens
                        [440] = 1446, -- synthetic Tanaris
                        [490] = 1449, -- synthetic Un'Goro
                        [1519] = 1453, -- synthetic Stormwind
                        [1477] = 1435, -- deliberately mapped, but also an instance area
                    }]],
                },
                instanceIdToAreaId = { [109] = 1477 },
            }
        end,
    }
    return db
end

local function unknown()
    return { kind = "unknown", reason = "journal has no coordinates", text = "journal text" }
end

local function snapshot(quests)
    local out = {
        dungeon = "Synthetic Temple", name = "Synthetic Temple",
        candidates = {}, quests = {}, warnings = {}, capabilities = {},
    }
    for id, record in pairs(quests) do
        out.candidates[#out.candidates + 1] = id
        out.quests[id] = record
    end
    table.sort(out.candidates)
    return out
end

local function freshSnapshot()
    return snapshot({
        [101] = { id = 101, name = "Item Objective", take = unknown(), hand = unknown(), objective = unknown() },
        [102] = { id = 102, name = "Two Targets", take = unknown(), hand = unknown(), objective = unknown() },
        [103] = { id = 103, name = "Inside Only", take = unknown(), hand = unknown(), objective = unknown() },
        [104] = {
            id = 104, name = "Preserved Journal",
            take = { kind = "outside", z = 1435, x = 1, y = 2, npc = "DJ Start", source = "DJ" },
            hand = { kind = "outside", z = 1446, x = 3, y = 4, npc = "DJ Hand", source = "DJ" },
            objective = { kind = "inside", space = "instance", npc = "DJ Objective", source = "DJ" },
        },
        [105] = {
            id = 105, name = "Item Start",
            take = { kind = "item", item = { id = 503, name = "Start Item" } },
            hand = unknown(), objective = unknown(),
        },
        [106] = { id = 106, name = "Alternatives", take = unknown(), hand = unknown(), objective = unknown() },
        [107] = { id = 107, name = "No Known Map", take = unknown(), hand = unknown(), objective = unknown() },
        [108] = {
            id = 108, name = "Invalid Journal",
            take = unknown(),
            hand = { kind = "outside", z = 1435, x = 150, y = 0, npc = "Bad DJ", source = "DJ" },
            objective = unknown(),
        },
        [109] = { id = 109, name = "Trigger End", take = unknown(), hand = unknown(), objective = unknown() },
        [110] = { id = 110, name = "Missing From QDB", take = unknown(), hand = unknown(), objective = unknown() },
        [111] = { id = 111, name = "Kill Credit", take = unknown(), hand = unknown(), objective = unknown() },
        [112] = { id = 112, name = "Reputation", take = unknown(), hand = unknown(), objective = unknown() },
        [113] = { id = 113, name = "Spell", take = unknown(), hand = unknown(), objective = unknown() },
        [114] = { id = 114, name = "No Data", take = unknown(), hand = unknown(), objective = unknown() },
        [115] = { id = 115, name = "Most Supported Zone", take = unknown(), hand = unknown(), objective = unknown() },
        [116] = { id = 116, name = "Item Start Outside", take = unknown(), hand = unknown(), objective = unknown() },
        [117] = {
            id = 117, name = "String Journal",
            take = "inside", hand = "same", objective = "inside",
        },
        [118] = { id = 118, name = "World Sentinel", take = unknown(), hand = unknown(), objective = unknown() },
        [119] = { id = 119, name = "One Routable Plus Rep", take = unknown(), hand = unknown(), objective = unknown() },
        [120] = { id = 120, name = "Alternative trainers", take = unknown(), hand = unknown(), objective = unknown() },
    })
end

local ns = {}
assert(loadfile("DungeonPreflight/QuestieSupplement.lua"))("DungeonPreflight", ns)
check(type(ns.QuestieSupplement) == "table" and type(ns.QuestieSupplement.Apply) == "function",
    "QuestieSupplement.Apply must be exposed on the DungeonPreflight namespace")

local function applyWith(db)
    _G.GetLibQuestieDB = function(contract, addonNameValue)
        check(contract == 6, "the module must request QuestieDB contract 6")
        check(addonNameValue == "DungeonPreflight", "the module must pass its addon name")
        return db
    end
    local snap = freshSnapshot()
    local beforeDB = fingerprint(db)
    local result, summary = ns.QuestieSupplement.Apply(snap)
    check(result == snap, "Apply must return the same detached snapshot it mutated")
    check(fingerprint(db) == beforeDB, "Apply must not mutate QuestieDB tables")
    _G.GetLibQuestieDB = nil
    return snap, summary
end

-- ---------- graceful absence ----------
_G.GetLibQuestieDB = nil
local absent = freshSnapshot()
local originalHand = absent.quests[101].hand
local result, summary = ns.QuestieSupplement.Apply(absent)
check(result == absent, "a missing QuestieDB must still return the snapshot")
check(summary and summary.available == false and summary.reason:find("GetLibQuestieDB", 1, true),
    "a missing QuestieDB must report why the supplement is unavailable")
check(absent.capabilities.questieSupplement.available == false,
    "capabilities must record an unavailable supplement")
check(absent.quests[101].hand == originalHand and absent.quests[101].hand.kind == "unknown",
    "a missing QuestieDB must not change journal locations")
check(#absent.warnings == 0,
    "an absent optional QuestieDB must not add a warning")

_G.GetLibQuestieDB = function() return nil, "synthetic contract refusal" end
local refused = freshSnapshot()
result, summary = ns.QuestieSupplement.Apply(refused)
check(summary.available == false and summary.reason:find("refusal", 1, true),
    "a refused contact must be reported without error")
check(#refused.warnings == 1, "an installed but refused QuestieDB is a genuine warning")
_G.GetLibQuestieDB = nil

local invalidSnap, invalidErr = ns.QuestieSupplement.Apply(nil)
check(invalidSnap == nil and type(invalidErr) == "string", "a non-table snapshot must be refused")
local noQuests, noQuestsErr = ns.QuestieSupplement.Apply({})
check(noQuests == nil and type(noQuestsErr) == "string", "a snapshot without quests must be refused")

-- ---------- API / flavor / map failures ----------
local brokenDB = makeDB()
brokenDB.Item.objectDrops = nil
_G.GetLibQuestieDB = function() return brokenDB end
local broken, brokenSummary = ns.QuestieSupplement.Apply(freshSnapshot())
check(brokenSummary.available == false and brokenSummary.reason:find("objectDrops", 1, true),
    "an incomplete QuestieDB API must degrade to an explicit unavailable state")
_G.GetLibQuestieDB = nil

local classicDB = makeDB()
classicDB.flavor = { name = "Classic", expansion = "Classic", rules = "Classic" }
_G.GetLibQuestieDB = function() return classicDB end
local classic, classicSummary = ns.QuestieSupplement.Apply(freshSnapshot())
check(classicSummary.available == false and classicSummary.reason:find("Forever", 1, true),
    "a non-Forever QuestieDB flavor must be refused, not mixed with this artifact")
_G.GetLibQuestieDB = nil

local noMapDB = makeDB()
noMapDB.Support.Get = function() return nil end
_G.GetLibQuestieDB = function() return noMapDB end
local noMap, noMapSummary = ns.QuestieSupplement.Apply(freshSnapshot())
check(noMapSummary.available == false and noMapSummary.reason:find("ZoneDB", 1, true),
    "missing ZoneDB support must be reported")
_G.GetLibQuestieDB = nil

local badMapDB = makeDB()
badMapDB.Support.Get = function()
    return { private = { areaIdToUiMapId = "this is not a Lua chunk" }, instanceIdToAreaId = {} }
end
_G.GetLibQuestieDB = function() return badMapDB end
local badMap, badMapSummary = ns.QuestieSupplement.Apply(freshSnapshot())
check(badMapSummary.available == false and badMapSummary.reason:find("chunk", 1, true),
    "an invalid ZoneDB chunk must be reported, not guessed")
_G.GetLibQuestieDB = nil

local thrownDB = makeDB()
_G.GetLibQuestieDB = function() error("synthetic loader explosion") end
local thrown, thrownSummary = ns.QuestieSupplement.Apply(freshSnapshot())
check(thrownSummary.available == false and thrownSummary.reason:find("explosion", 1, true),
    "a throwing GetLibQuestieDB must be caught")
_G.GetLibQuestieDB = nil

-- ---------- full synthetic path ----------
local db = makeDB()
local snap, summary = applyWith(db)
check(summary.available == true and summary.contract == 6 and summary.version == "6"
    and summary.flavor == "Forever",
    "a valid Forever contract-6 library must be recorded")
check(summary.quests == 20 and summary.areas == 6,
    "every snapshot quest must be processed and the synthetic map loaded")
check(snap.questieSupplement ~= nil, "the supplement summary must be recorded")
check(snap.quests[120].take.kind=='unknown'
    and snap.quests[120].supplement.take.status=='multiple',
    'multiple starter NPCs must not select one before faction or player preference is known')
check(snap.quests[120].supplement.take.alternatives
    and #snap.quests[120].supplement.take.alternatives==2,
    'alternative starter locations remain available for an explicit choice')

-- q101: one item objective, several drop sources and spawn alternatives.
local q101 = snap.quests[101]
check(q101.supplement.take.status == "applied" and q101.take.kind == "outside"
    and q101.take.z == 1435 and q101.take.x == 10 and q101.take.y == 20,
    "a missing pickup must use the NPC's known world spawn")
check(q101.supplement.hand.status == "applied" and q101.hand.npc == "Giver One",
    "a missing hand-in must use the NPC's known world spawn")
check(q101.supplement.objective.status == "applied" and q101.objective.kind == "outside"
    and q101.objective.itemID == 501 and q101.objective.z == 1435
    and q101.objective.x == 30 and q101.objective.y == 40,
    "an item objective must use the most-supported drop source zone")
check(q101.objective.alternatives and #q101.objective.alternatives == 2,
    "spawn alternatives must be listed without becoming separate tasks")
check(q101.objective.rejected.instance == 1,
    "the inside drop source must be rejected")
check(q101.objective.count == nil and q101.objective.icon == 5,
    "objective entry[3] is an icon, not a required count")
check(q101.objective.completion == "unverified"
    and q101.objective.objectiveIndex == 1 and q101.objective.objectiveType == "item",
    "objective completion must be marked unverified with a reference index")
check(q101.objective.objectiveIndexScope == "QuestieDB.objectives"
    and q101.supplement.objective.indexScope == "QuestieDB.objectives",
    "objective index must be labelled as QuestieDB's own order")
check(q101.supplement.objective.filter.api == "C_QuestLog.GetQuestObjectives"
    and q101.supplement.objective.filter.indexMap == nil
    and q101.supplement.objective.filter.note:find("NOT the client", 1, true),
    "the filter must not claim a client objective-index mapping")

-- Journal text identifies a different NPC despite a single QuestieDB source.
-- Unknown/conflicting journal maps cannot be overwritten by a blind QDB match.
local mismatchSnap = snapshot({
    [120] = {id=120,name="Alternative trainers",
        take={kind="unknown",text="Different Giver, Elsewhere",reason="no structured pickup location"},
        hand=unknown(),objective=unknown()},
})
local mismatchDB = makeDB()
local oldGetter = GetLibQuestieDB
local oldStarted = mismatchDB.Quest.startedBy
mismatchDB.Quest.startedBy = function(id)
    if id == 120 then return {{101}} end
    return oldStarted(id)
end
GetLibQuestieDB = function() return mismatchDB end
local mismatch = assert(ns.QuestieSupplement.Apply(mismatchSnap))
GetLibQuestieDB = oldGetter
check(mismatch.quests[120].take.kind == "unknown",
    "a QuestieDB starter that contradicts the journal's giver text must not be routed")
local conflictSnap = snapshot({
    [120] = {id=120,name="Alternative trainers",
        take={kind="unknown",text="Giver One",source="QUEST_START_MAPS",
            reason="pickup text and map target differ"},hand=unknown(),objective=unknown()},
})
GetLibQuestieDB = function() return mismatchDB end
local conflicted = assert(ns.QuestieSupplement.Apply(conflictSnap))
GetLibQuestieDB = oldGetter
check(conflicted.quests[120].take.kind == "unknown",
    "a journal's internally contradictory location must not be silently overwritten")
local throwSnap = snapshot({
    [120] = {id=120,name="Alternative trainers",take=unknown(),hand=unknown(),objective=unknown()},
})
local throwDB = makeDB()
throwDB.Quest.finishedBy = function() error('synthetic unavailable finisher') end
GetLibQuestieDB = function() return throwDB end
local thrown, throwSummary = ns.QuestieSupplement.Apply(throwSnap)
GetLibQuestieDB = oldGetter
check(thrown.quests[120].take.kind == "unknown" and thrown.quests[120].supplement == nil,
    "an error after pickup lookup must not leave a partly modified quest")
check(findText(thrown.warnings, "synthetic unavailable finisher") ~= nil,
    "a failed source getter must surface the error")
local pickupSnap = snapshot({
    [120] = {id=120,name="Alternative trainers",take=unknown(),hand=unknown(),objective=unknown()},
})
local pickupDB = makeDB()
pickupDB.Npc.spawns = function() error('synthetic spawn source failure') end
GetLibQuestieDB = function() return pickupDB end
local pickupFailed = assert(ns.QuestieSupplement.Apply(pickupSnap))
GetLibQuestieDB = oldGetter
check(findText(pickupFailed.warnings, 'synthetic spawn source failure') ~= nil,
    'entity spawn getter errors are not silently treated as missing records')

-- q102: two genuinely different targets, not two spawns of one target.
local q102 = snap.quests[102]
check(q102.supplement.objective.status == "multiple", "two target NPCs must be multiple")
check(type(q102.objectivePoints) == "table" and #q102.objectivePoints == 2,
    "multiple targets must expose one point per target")
check(q102.objectivePoints[1].objectiveIndex == 1 and q102.objectivePoints[2].objectiveIndex == 2,
    "each target must keep a stable objective index")
check(q102.objectivePoints[1].z ~= q102.objectivePoints[2].z,
    "the two targets must stay distinct")
check(q102.objective.kind == "unknown" and q102.objective.multi == true and q102.objective.z == nil,
    "a single-stop journal objective must not silently route one of several targets")
check(q102.supplement.objective.selected == nil,
    "multiple routable targets must not select a single representative")

-- q103: instance-only take, hand and item drops.
local q103 = snap.quests[103]
check(q103.supplement.hand.status == "unavailable" and q103.hand.kind == "unknown",
    "an instance-only hand-in must not become a world stop")
check(q103.supplement.objective.status == "unavailable" and q103.objective.kind == "unknown",
    "an instance-only item objective must not be fabricated")
check(q103.supplement.objective.reason:find("instance", 1, true),
    "the instance-only refusal must be explicit")
check(q103.supplement.objective.components[1].kind == "inside",
    "a known instance area is inside evidence")

-- q104: authoritative journal locations win; contradictions are preserved.
local q104 = snap.quests[104]
check(q104.take.z == 1435 and q104.take.x == 1 and q104.take.y == 2 and q104.take.npc == "DJ Start",
    "an explicit journal pickup must be preserved")
check(q104.hand.z == 1446 and q104.hand.x == 3 and q104.hand.y == 4 and q104.hand.npc == "DJ Hand",
    "an explicit journal hand-in must be preserved")
check(q104.supplement.take.status == "preserved" and q104.supplement.hand.status == "preserved",
    "preserved journal fields must report their status")
check(q104.supplement.conflicts and #q104.supplement.conflicts == 2,
    "both contradicting QuestieDB locations must be recorded")
local conflictFields = {}
for _, conflict in ipairs(q104.supplement.conflicts) do conflictFields[conflict.field] = true end
check(conflictFields.take and conflictFields.hand, "conflicts must identify their fields")
check(q104.supplement.hand.alternatives and q104.supplement.hand.alternatives[1].z == 1446,
    "the QuestieDB alternative must remain available next to the journal value")
check(q104.supplement.objective.status == "preserved_inside"
    and q104.supplement.objective.alternatives
    and q104.supplement.objective.alternatives[1].z == 1449,
    "an explicit inside objective must be preserved with the outside QuestieDB alternative")

-- q105: an item start is never converted into a pickup stop.
local q105 = snap.quests[105]
check(q105.take.kind == "item" and q105.take.item and q105.take.item.id == 503
    and q105.take.supplemented == nil,
    "an item-start take must not be replaced by its drop location")
check(q105.supplement.take.status == "preserved_item",
    "an item-start take must be reported as preserved_item")
check(q105.supplement.takeItem.status == "separate"
    and q105.supplement.takeItem.route == false
    and q105.supplement.takeItem.items[1].id == 503,
    "the starting item must be recorded as a separate obtain step")
check(#q105.supplement.takeItem.sources == 1
    and q105.supplement.takeItem.sources[1].objectID == 401
    and q105.supplement.takeItem.sources[1].z == 1413,
    "the item's outside drop source is informational, not a route stop")

-- q106: many spawns of one target = one task plus alternatives.
local q106 = snap.quests[106]
check(q106.supplement.objective.status == "applied" and q106.objective.z == 1435
    and q106.objective.x == 10 and q106.objective.y == 10,
    "one target with many spawns must select a deterministic representative")
check(#q106.objective.alternatives == 3,
    "the other spawns must be alternatives, not additional mandatory objectives")

-- q107: unknown map and instance sentinel only.
local q107 = snap.quests[107]
check(q107.supplement.objective.status == "unavailable"
    and q107.supplement.objective.reason:find("uiMapID", 1, true),
    "areas without a known uiMapID must be rejected")
check(q107.supplement.objective.components[1].rejected.unmapped == 1
    and q107.supplement.objective.components[1].rejected.instance == 1,
    "unmapped and instance spawns must be counted separately")

-- q108: invalid explicit journal coordinates are still preserved.
local q108 = snap.quests[108]
check(q108.hand.kind == "outside" and q108.hand.z == 1435
    and q108.hand.x == 150 and q108.hand.npc == "Bad DJ",
    "invalid explicit journal coordinates must not be replaced")
check(q108.supplement.hand.status == "preserved_invalid"
    and q108.supplement.hand.reason:find("invalid", 1, true),
    "an invalid explicit journal stop must be reported")

-- q109: triggerEnd is a legitimate fallback objective source.
local q109 = snap.quests[109]
check(q109.supplement.objective.status == "applied" and q109.objective.kind == "outside"
    and q109.objective.z == 1435 and q109.objective.x == 70 and q109.objective.y == 70,
    "triggerEnd spawns must fill an otherwise missing objective")
check(q109.objective.source == "QuestieDB.Quest.triggerEnd"
    and q109.objective.objectiveType == "trigger",
    "triggerEnd provenance must be marked")

-- q110: missing from QuestieDB.
local q110 = snap.quests[110]
check(q110.supplement and q110.supplement.status == "missing"
    and q110.supplement.reason:find("110", 1, true),
    "a quest missing from QuestieDB must be explicit")
check(q110.hand.kind == "unknown", "a missing QuestieDB quest must not change the journal stop")

-- q111: kill-credit rows use entry[1] credit NPCs; entry[2] is a base id.
local q111 = snap.quests[111]
check(q111.supplement.objective.status == "applied" and q111.objective.z == 1435 and q111.objective.x == 15,
    "a kill-credit objective must resolve through its credit NPCs")
check(q111.objective.objectiveType == "killcredit"
    and q111.objective.targetIDs and #q111.objective.targetIDs == 2
    and q111.objective.targetID == 211 and q111.objective.baseID == 211,
    "kill-credit target ids must be retained separately from the base id")
check(q111.objective.count == nil and q111.objective.icon == 3,
    "kill-credit entry[4] is an icon, not a required count")
check(q111.objective.objectiveText == "Kill either.",
    "kill-credit entry[3] is the objective text")
check(#q111.objective.alternatives == 1,
    "the second credit NPC must be an alternative, not a second task")

-- q112: reputation is a flat pair and has no world point.
local q112 = snap.quests[112]
check(q112.supplement.objective.status == "unavailable"
    and q112.supplement.objective.components[1].objectiveType == "reputation",
    "a reputation objective must be reported as having no world point")
check(q112.supplement.objective.components[1].targetID == 72
    and q112.supplement.objective.components[1].threshold == 3000,
    "the reputation faction and standing value must survive the flat-pair shape")

-- q113: spell objective uses its item's drop site.
local q113 = snap.quests[113]
check(q113.supplement.objective.status == "applied" and q113.objective.z == 1435
    and q113.objective.itemID == 504 and q113.objective.spellID == 999,
    "a spell objective must use the associated item's outside source")
check(q113.objective.objectiveType == "spell", "spell objective type must be retained")

-- q114: no starter/finisher/objective data at all.
local q114 = snap.quests[114]
check(q114.supplement.take.status == "unavailable"
    and q114.supplement.take.reason:find("starter", 1, true),
    "a missing starter must be reported")
check(q114.supplement.hand.status == "unavailable"
    and q114.supplement.hand.reason:find("finisher", 1, true),
    "a missing finisher must be reported")
check(q114.supplement.objective.status == "none",
    "no objective data must be reported as none, not fabricated")

-- q115: deterministic representative prefers the zone with the most spawns.
local q115 = snap.quests[115]
check(q115.supplement.objective.status == "applied" and q115.objective.z == 1446
    and q115.objective.x == 2 and q115.objective.y == 2,
    "the most-supported zone must win the deterministic representative")
check(q115.objective.zone == 440, "the representative must retain its AreaID provenance")

-- q116: an outside item start is still not a pickup.
local q116 = snap.quests[116]
check(q116.take.kind == "unknown" and q116.take.z == nil,
    "an item start with an outside drop must not become a world pickup")
check(q116.supplement.take.status == "item_start",
    "an unresolved item start must report item_start, not applied")
check(q116.supplement.takeItem.status == "separate"
    and #q116.supplement.takeItem.sources == 1
    and q116.supplement.takeItem.sources[1].objectID == 403
    and q116.supplement.takeItem.sources[1].x == 12
    and q116.supplement.takeItem.sources[1].y == 34,
    "the outside drop belongs in takeItem.sources")

-- q117: string journal values are authoritative.
local q117 = snap.quests[117]
check(q117.take == "inside" and q117.supplement.take.status == "preserved_inside",
    "a string 'inside' take must not be overwritten")
check(q117.hand == "same" and q117.supplement.hand.status == "preserved",
    "a string 'same' hand-in must not be overwritten")
check(q117.objective == "inside" and q117.supplement.objective.status == "preserved_inside",
    "a string 'inside' objective must not be overwritten")

-- q118: a (-1,-1) sentinel is presence, not inside.
local q118 = snap.quests[118]
check(q118.objective.kind == "unknown", "a world sentinel must not become an outside point")
check(q118.supplement.objective.status == "unavailable"
    and q118.supplement.objective.components[1].kind == "unknown",
    "a world sentinel must be unknown, not inside")
check(q118.supplement.objective.components[1].rejected.sentinel == 1
    and q118.supplement.objective.reason:find("sentinel", 1, true),
    "the sentinel rejection must be explicit")

-- q119: one routable target may apply even when another objective has no point.
local q119 = snap.quests[119]
check(q119.supplement.objective.status == "applied"
    and q119.supplement.objective.partial == true,
    "one routable objective plus an unlocatable one must apply the routable point")
check(q119.objective.kind == "outside" and q119.objective.z == 1435
    and q119.objective.x == 11 and q119.objective.y == 11,
    "the single routable target must be the applied point")
check(q119.objectivePoints and #q119.objectivePoints == 1,
    "a partial result must expose the single applied point")

-- ---------- warnings only on genuine unresolved ----------
local warningText = table.concat(snap.warnings, "\n")
check(summary.unresolved == 3, "only three quests have genuinely unusable QuestieDB spawn data")
for _, warning in ipairs(snap.warnings) do
    check(warning:find("quest 103", 1, true) or warning:find("quest 107", 1, true)
        or warning:find("quest 118", 1, true),
        "unexpected warning for resolved or absent data: " .. warning)
end
check(not warningText:find("quest 104", 1, true),
    "a preserved journal location must not warn")
check(not warningText:find("quest 114", 1, true),
    "absent QuestieDB data must not warn")
check(not warningText:find("quest 112", 1, true),
    "a reputation objective with no world point by design must not warn")
check(not warningText:find("quest 117", 1, true),
    "a preserved string journal value must not warn")
check(findText(snap.warnings, "quest 118") ~= nil,
    "a rejected sentinel must warn because QuestieDB data was present")

-- ---------- determinism / detached snapshot ----------
local first = freshSnapshot()
local second = freshSnapshot()
_G.GetLibQuestieDB = function() return makeDB() end
ns.QuestieSupplement.Apply(first)
_G.GetLibQuestieDB = function() return makeDB() end
ns.QuestieSupplement.Apply(second)
_G.GetLibQuestieDB = nil
check(first.quests[101].objective.x == second.quests[101].objective.x
    and first.quests[101].objective.y == second.quests[101].objective.y
    and first.quests[115].objective.z == second.quests[115].objective.z,
    "repeated runs on identical data must choose the same representatives")

local mutated = first.quests[101].objective
mutated.x = 999
mutated.alternatives[1].x = 999
check(second.quests[101].objective.x == 30 and second.quests[101].objective.alternatives[1].x == 31,
    "snapshots must own their supplemental tables, including alternatives")

check(snap.capabilities.questieSupplement.available == true
    and snap.capabilities.questieSupplement.contract == 6
    and snap.capabilities.questieSupplement.flavor == "Forever"
    and snap.capabilities.questieSupplement.unresolved == summary.unresolved,
    "capabilities must summarize the supplement")
check(summary.appliedTake == 12 and summary.appliedHand == 14
    and summary.appliedObjective == 7 and summary.conflicts == 2
    and summary.itemStarts == 2 and summary.noWorldPoint == 8,
    "summary counts must reflect the synthetic fixture")

print(string.format("ok   questie supplement: %d checks, 0 failures", checks))
