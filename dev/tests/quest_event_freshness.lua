-- Freshness regression tests for the ACTUAL Sunken.Read + QuestieSupplement +
-- JournalData stack (no cache/fingerprint): a missing or partial QuestieDB,
-- a transient supplement/getter error, changed closure-backed journal hooks,
-- same-identity journal/QuestieDB mutations and snapshot mutation must all be
-- observed by the very next Read. Also pins the synchronous read pass: two
-- Reads inside one WithReadPass build once, and the memo is dropped on exit
-- or error.
--
-- The fixture journal and QuestieDB facade are synthetic; they exercise the real
-- modules (JournalData.lua, QuestieSupplement.lua, SunkenTemple.lua), not a
-- client. Run from the repo root: lua5.1 dev/tests/quest_event_freshness.lua

local checks = 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then error("FAIL: " .. msg .. " (check " .. checks .. ")", 2) end
end

C_AddOns = {
    GetAddOnMetadata = function(addon, field)
        if field == "Version" and (addon == "ForeverDungeonJournal" or addon == "DungeonJournal") then
            return "4.0.2"
        end
    end,
}
GetAddOnMetadata = nil

local DUNGEON = "Fresh Temple"
local function freshJournal()
    return {
        DB = { [DUNGEON] = {
            entrance = { mapID = 1429, x = 0.5, y = 0.5, label = "Entrance" },
            quests = {
                { id = 40001, name = "Kill Quest", faction = "Both", requires = 1,
                    pickup = "Giver, Zone", turnin = "Giver, Zone", objective = "Defeat the thing." },
                { id = 40002, name = "Second Quest", faction = "Both", requires = 1,
                    pickup = "Giver Two, Zone", turnin = "Giver Two, Zone", objective = "Defeat the other thing." },
            },
        } },
        QUEST_PREREQ_CHAINS = {},
        QUEST_PREREQ_DETAILS = {},
        QUEST_START_MAPS = {},
        TURNIN_SPOTS = {},
        MAP_QUEST_PINS = { [DUNGEON] = {} },
    }
end
_G.ForeverDungeonJournal_NS = freshJournal()

-- Contract-6 Forever facade. Getters copy shapes like QuestieDB_Forever and read
-- mutable state so readiness/corrections/errors can be toggled between Reads.
local state
local function resetState()
    state = {
        exists = true,
        zoneReady = true,
        objectivesReady = true,
        failExists = false,
        failSpawns = false,
        startNpc = { [40001] = 101, [40002] = 102 },
        endNpc = { [40001] = 150, [40002] = 150 },
        objectiveNpc = { [40001] = 105, [40002] = 105 },
        spawns = {},
    }
end
local function copy(v)
    if type(v) ~= "table" then return v end
    local o = {}
    for k, x in pairs(v) do o[k] = copy(x) end
    return o
end
local function npcSpawns(id)
    if state.failSpawns and id == state.startNpc[40001] then
        error("transient spawn getter failure")
    end
    local override = state.spawns[id]
    if override then return copy(override) end
    return { [8] = { { 40, 50 } } }
end
local function makeDB()
    local db = {
        contractVersion = 6,
        readMode = "baked",
        flavor = { name = "Forever", expansion = "Forever", rules = "Classic" },
        Support = { Get = function(module)
            if module ~= "ZoneDB" then return nil end
            if not state.zoneReady then return nil end
            return { private = { areaIdToUiMapId = { [8] = 1429 } }, instanceIdToAreaId = {} }
        end },
        Quest = {
            Exists = function(id)
                if state.failExists and id == 40002 then
                    error("transient QuestieDB getter failure")
                end
                if not state.exists then return false end
                return id == 40001 or id == 40002
            end,
            name = function(id) return "Quest " .. tostring(id) end,
            startedBy = function(id)
                local npc = state.startNpc[id]
                if not npc then return {} end
                return { { npc } }
            end,
            finishedBy = function(id)
                local npc = state.endNpc[id]
                if not npc then return {} end
                return { { npc } }
            end,
            objectives = function(id)
                if not state.objectivesReady then return nil end
                local npc = state.objectiveNpc[id]
                if not npc then return {} end
                return { [1] = { { npc, "Kill thing", 0 } } }
            end,
            objectivesText = function() return { "Defeat the thing." } end,
            triggerEnd = function() return nil end,
        },
        Npc = {
            name = function(id) return "NPC " .. tostring(id) end,
            spawns = function(id) return npcSpawns(id) end,
        },
        Object = {
            name = function(id) return "Object " .. tostring(id) end,
            spawns = function() return nil end,
        },
        Item = {
            name = function(id) return "Item " .. tostring(id) end,
            npcDrops = function() return {} end,
            objectDrops = function() return {} end,
        },
    }
    return db
end
local qdb
local getterFail = false
local function installDB()
    _G.GetLibQuestieDB = function(contract, addonNameValue)
        assert(contract == 6 and addonNameValue == "DungeonPreflight", "contract-6 getter expected")
        if getterFail then error("transient GetLibQuestieDB failure") end
        return qdb
    end
end
resetState()
qdb = makeDB()
installDB()

local ns = {}
ns.Print = function() end
assert(loadfile("DungeonPreflight/JournalData.lua"))("DungeonPreflight", ns)
assert(loadfile("DungeonPreflight/QuestieSupplement.lua"))("DungeonPreflight", ns)
assert(loadfile("DungeonPreflight/SunkenTemple.lua"))("DungeonPreflight", ns)
check(ns.JournalData.SourceKey == nil,
    "the broken cross-event SourceKey fingerprint must not exist")
check(ns.SunkenTemple.WithReadPass ~= nil, "Sunken.WithReadPass is exposed for synchronous passes")

-- Count actual module calls through the stack under test.
local readCalls, applyCalls = 0, 0
local realRead, realApply = ns.JournalData.Read, ns.QuestieSupplement.Apply
ns.JournalData.Read = function(...)
    readCalls = readCalls + 1
    return realRead(...)
end
ns.QuestieSupplement.Apply = function(...)
    applyCalls = applyCalls + 1
    return realApply(...)
end
local function resetCounts() readCalls, applyCalls = 0, 0 end

assert(ns.SunkenTemple.SetDungeon(DUNGEON), "dungeon selection")

-- A. QuestieDB data becoming available (Quest.Exists false -> true).
state.exists = false
local a1 = assert(ns.SunkenTemple.Read())
local qa1 = a1.quests[40001]
check(qa1.supplement and qa1.supplement.status == "missing",
    "while QuestieDB reports no quest data the supplement marks it missing")
check(a1.questieSupplement.available == true and a1.questieSupplement.appliedObjective == 0,
    "no objective is applied while QuestieDB reports the quest missing")
state.exists = true
local a2 = assert(ns.SunkenTemple.Read())
local qa2 = a2.quests[40001]
check(a2 ~= a1, "next Read builds a fresh snapshot after QuestieDB data appears")
check(qa2.supplement and qa2.supplement.objective and qa2.supplement.objective.status == "applied",
    "objective supplement is re-evaluated once QuestieDB data exists")
check(a2.questieSupplement.appliedObjective > a1.questieSupplement.appliedObjective,
    "applied objective count reflects the newly available QuestieDB data")
print("ok   A. QuestieDB Exists availability change is observed on the next Read")

-- B. ZoneDB support initially unavailable, then ready.
state.zoneReady = false
local b1 = assert(ns.SunkenTemple.Read())
check(b1.questieSupplement.available == false
    and tostring(b1.questieSupplement.reason):find("ZoneDB", 1, true),
    "unavailable ZoneDB support is reported")
state.zoneReady = true
local b2 = assert(ns.SunkenTemple.Read())
check(b2 ~= b1 and b2.questieSupplement.available == true
    and b2.questieSupplement.appliedObjective > 0,
    "ZoneDB support becoming ready is observed on the next Read")
print("ok   B. ZoneDB support readiness is not cached stale")

-- C. Partial Quest API (Quest.objectives missing, then added).
local realObjectives = qdb.Quest.objectives
qdb.Quest.objectives = nil
local c1 = assert(ns.SunkenTemple.Read())
check(c1.questieSupplement.available == false
    and tostring(c1.questieSupplement.reason):find("objectives", 1, true),
    "a partially ready Quest API is reported unavailable")
qdb.Quest.objectives = realObjectives
local c2 = assert(ns.SunkenTemple.Read())
check(c2 ~= c1 and c2.questieSupplement.available == true
    and c2.questieSupplement.appliedObjective > 0,
    "Quest.objectives appearing is observed on the next Read")
print("ok   C. partial Quest API readiness is re-evaluated every Read")

-- D. Transient supplement failures are re-evaluated, never cached.
-- D1: GetLibQuestieDB itself throws once.
getterFail = true
local d1 = assert(ns.SunkenTemple.Read())
check(d1.questieSupplement.available == false
    and tostring(d1.questieSupplement.reason):find("GetLibQuestieDB", 1, true),
    "a throwing QuestieDB getter reports the supplement unavailable")
getterFail = false
local d2 = assert(ns.SunkenTemple.Read())
check(d2 ~= d1 and d2.questieSupplement.available == true
    and d2.questieSupplement.appliedObjective > 0,
    "after the getter recovers the supplement is applied on the next Read")

-- D2: per-quest getter error swallowed by Apply's pcall becomes a warning;
-- the next Read retries and succeeds instead of keeping the partial result.
state.failExists = true
local e1 = assert(ns.SunkenTemple.Read())
local qe1 = e1.quests[40002]
local sawErrorWarn = false
for _, w in ipairs(e1.warnings or {}) do
    if tostring(w):find("QuestieDB supplement error", 1, true) then sawErrorWarn = true end
end
check(sawErrorWarn, "a transient QuestieDB getter error is recorded as a warning")
check(qe1.supplement == nil, "the failed quest has no supplement on the failed read")
state.failExists = false
local e2 = assert(ns.SunkenTemple.Read())
local qe2 = e2.quests[40002]
local warningsCleared = true
for _, w in ipairs(e2.warnings or {}) do
    if tostring(w):find("QuestieDB supplement error", 1, true) then warningsCleared = false end
end
check(e2 ~= e1 and warningsCleared, "the transient error warning does not persist on the next Read")
check(qe2.supplement ~= nil and qe2.supplement.objective
    and qe2.supplement.objective.status == "applied",
    "the previously failing quest is supplemented on the next Read")

-- D3: entity spawn getter error inside applyQuest also recovers.
state.failSpawns = true
local f1 = assert(ns.SunkenTemple.Read())
local qf1 = f1.quests[40001]
local f1warn = false
for _, w in ipairs(f1.warnings or {}) do
    if tostring(w):find("QuestieDB supplement error", 1, true) then f1warn = true end
end
check(qf1.supplement == nil and f1warn,
    "a transient spawn getter failure leaves the quest unsupplemented with a warning"
        .. " (status=" .. tostring(qf1.supplement and (qf1.supplement.status or qf1.supplement.objective and qf1.supplement.objective.status))
        .. ", warn=" .. tostring(f1warn) .. ")")
state.failSpawns = false
local f2 = assert(ns.SunkenTemple.Read())
check(f2 ~= f1 and f2.quests[40001].supplement ~= nil
    and f2.quests[40001].supplement.objective ~= nil,
    "a recovered spawn getter is re-evaluated on the next Read")
print("ok   D. transient supplement/getter failures are retried on the next Read")

-- A top-level Apply exception must not poison another Read in the same pass.
local realWrappedApply = ns.QuestieSupplement.Apply
local topLevelCalls = 0
ns.QuestieSupplement.Apply = function(...)
    topLevelCalls = topLevelCalls + 1
    if topLevelCalls == 1 then error("temporary top-level failure") end
    return realWrappedApply(...)
end
local passOK, firstPass, secondPass = ns.SunkenTemple.WithReadPass(function()
    local first = assert(ns.SunkenTemple.Read())
    local second = assert(ns.SunkenTemple.Read())
    return first, second
end)
ns.QuestieSupplement.Apply = realWrappedApply
check(passOK and topLevelCalls == 2, "failed Apply must be retried within the same pass")
check(firstPass ~= secondPass and secondPass.questieSupplement ~= nil,
    "same-pass retry must return a freshly supplemented snapshot")

-- E. Closure-backed journal hooks: same function identities, changed closed-over
-- state must reach the next Read.
_G.GetLibQuestieDB = nil -- isolate from QuestieDB supplement for this section
local crumbs = {}
local insideFlag = false
_G.ForeverDungeonJournal_NS.IsBreadcrumbQuest = function(id) return crumbs[id] == true end
_G.ForeverDungeonJournal_NS.ObjectiveInsideDungeon = function() return insideFlag end
local g1 = assert(ns.SunkenTemple.Read())
local qg1 = g1.quests[40001]
check(qg1.optional ~= true and qg1.objective.kind ~= "inside",
    "fixture starts with the hook state false")
crumbs[40001] = true
insideFlag = true
local g2 = assert(ns.SunkenTemple.Read())
local qg2 = g2.quests[40001]
check(g2 ~= g1, "next Read builds fresh after closure state changes")
check(qg2.optional == true, "IsBreadcrumbQuest closure change reaches the next Read")
check(qg2.objective.kind == "inside", "ObjectiveInsideDungeon closure change reaches the next Read")
installDB()
print("ok   E. mutable closure-backed journal hooks are re-evaluated")

-- F. Same-identity data mutations: journal tables, QuestieDB corrections,
-- dynamic removal, and caller mutation of a returned snapshot.
local fdj = _G.ForeverDungeonJournal_NS
fdj.DB[DUNGEON].quests[1].name = "Kill Quest Renamed"
local h1 = assert(ns.SunkenTemple.Read())
check(h1.quests[40001].name == "Kill Quest Renamed",
    "a same-identity DB page edit reaches the next Read")

fdj.QUEST_START_MAPS[40001] = { mapID = 1429, x = 0.4, y = 0.6, targetName = "Giver" }
local h2 = assert(ns.SunkenTemple.Read())
local take = h2.quests[40001].take
check(take.kind == "outside" and take.x == 40 and take.y == 60,
    "a same-identity QUEST_START_MAPS edit reaches the next Read")

-- QuestieDB spawn correction for the objective NPC (105).
state.spawns[105] = { [8] = { { 44, 55 } } }
local h3 = assert(ns.SunkenTemple.Read())
local sup3 = h3.quests[40001].supplement
check(sup3 and sup3.objective and sup3.objective.points and sup3.objective.points[1]
    and sup3.objective.points[1].x == 44 and sup3.objective.points[1].y == 55,
    "a QuestieDB spawn correction reaches the next Read")

-- QuestieDB corrected start NPC (112) with its own spawn: use quest 40002,
-- whose journal take is still unknown (40001 now has an explicit journal map).
state.spawns[112] = { [8] = { { 22, 33 } } }
state.startNpc[40002] = 112
local h4 = assert(ns.SunkenTemple.Read())
local sup4 = h4.quests[40002].supplement
local takePoint = sup4 and sup4.take and ((sup4.take.points and sup4.take.points[1])
    or (sup4.take.alternatives and sup4.take.alternatives[1]))
check(takePoint and takePoint.npcID == 112 and takePoint.x == 22 and takePoint.y == 33,
    "a QuestieDB startedBy correction reaches the next Read")

-- QuestieDB correction removing the quest: old applied result must not be served.
state.exists = false
local h5 = assert(ns.SunkenTemple.Read())
check(h5.quests[40001].supplement and h5.quests[40001].supplement.status == "missing",
    "a QuestieDB correction marking the quest missing replaces the old result")
state.exists = true

-- Caller mutation of a returned snapshot cannot leak into later Reads.
h5.dungeon = "Tampered"
h5.quests[40001].name = "Tampered"
local h6 = assert(ns.SunkenTemple.Read())
check(h6 ~= h5 and h6.dungeon == DUNGEON and h6.quests[40001].name == "Kill Quest Renamed",
    "mutating a returned snapshot never leaks into the next Read")
print("ok   F. same-identity journal/QuestieDB mutations and snapshot mutation are never stale")

-- G. Synchronous read pass: one build for repeated Reads inside a pass; dropped
-- on pass exit, error, and forced read; nested passes share the outer memo.
resetCounts()
local okPass, same = ns.SunkenTemple.WithReadPass(function()
    local r1 = ns.SunkenTemple.Read()
    local okInner, sameInner = ns.SunkenTemple.WithReadPass(function()
        local r2 = ns.SunkenTemple.Read()
        return r1 ~= nil and r1 == r2
    end)
    local r3 = ns.SunkenTemple.Read()
    return sameInner == true and r3 == r1
end)
check(okPass == true and same == true, "nested passes share one snapshot build")
check(readCalls == 1 and applyCalls == 1,
    "a synchronous pass builds JournalData.Read+Apply exactly once (reads=" .. readCalls
        .. ", applies=" .. applyCalls .. ")")
local outside1 = assert(ns.SunkenTemple.Read())
local outside2 = assert(ns.SunkenTemple.Read())
check(outside1 ~= outside2 and readCalls == 3 and applyCalls == 3,
    "direct Reads outside a pass build fresh every time")
resetCounts()
local okForced = ns.SunkenTemple.WithReadPass(function()
    local first = ns.SunkenTemple.Read()
    local second = ns.SunkenTemple.Read(true)
    return first ~= nil and second ~= nil and second ~= first
end)
check(okForced == true and readCalls == 2 and applyCalls == 2,
    "Read(true) inside a pass forces a rebuild")
resetCounts()
local okErr = ns.SunkenTemple.WithReadPass(function() error("pass failure") end)
check(okErr == false, "a failing pass propagates its failure")
local afterError = assert(ns.SunkenTemple.Read())
check(afterError ~= nil and readCalls == 1 and applyCalls == 1,
    "a failed pass clears its memo and the next read builds fresh")
resetCounts()
ns.SunkenTemple.WithReadPass(function() ns.SunkenTemple.Read() end)
ns.SunkenTemple.InvalidateReadCache()
local afterInvalidate = assert(ns.SunkenTemple.Read())
check(afterInvalidate ~= nil and readCalls == 2,
    "InvalidateReadCache never serves a stale snapshot")
print("ok   G. synchronous pass memo builds once, drops on exit/error, and force/invalidate work")

print(string.format("ok   quest-event freshness: %d checks, 0 failures", checks))
