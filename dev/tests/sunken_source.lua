-- QuestieDB-backed Sunken Temple snapshot; no game client needed.
local ns = {}
local records = {
    [3444] = { name = "The Stone Circle", requiredLevel = 46, requiredRaces = 0, requiredClasses = 0,
        startedBy = {{7771}}, finishedBy = {{7771}}, preQuestSingle = {3380,3445}, preQuestGroup = nil },
    [3445] = { name = "The Sunken Temple", requiredLevel = 46, requiredRaces = 1, requiredClasses = 0,
        startedBy = {{7900}}, finishedBy = {{7771}} },
    [3380] = { name = "The Sunken Temple", requiredLevel = 46, requiredRaces = 2, requiredClasses = 0,
        startedBy = {{8115}}, finishedBy = {{7771}} },
    [3446] = { name = "Into the Depths", requiredLevel = 46, requiredRaces = 0, requiredClasses = 0,
        startedBy = {{7771}}, finishedBy = { nil, {148836} }, preQuestSingle = {3444} },
    [8256] = { name = "The Ichor of Undeath", requiredLevel = 50, requiredRaces = 0, requiredClasses = 16,
        startedBy = {{100}}, finishedBy = {{100}} },
}
local npcs = {
    [7771] = { name = "Marvon", spawns = { [440] = {{52.7,45.9}} } },
    [7900] = { name = "Angelas", spawns = { [357] = {{31.8,45.6}} } },
    [8115] = { name = "Uzeri", spawns = { [357] = {{74.4,43.4}} } },
    [100] = { name = "Ogtinc", spawns = { [16] = {{42.3,42.7}} } },
}
local function getters(data)
    local t = { Exists = function(id) return data[id] ~= nil end }
    for _, key in ipairs({"name","requiredLevel","requiredRaces","requiredClasses","startedBy","finishedBy",
                           "preQuestSingle","preQuestGroup","spawns","zoneID"}) do
        t[key] = function(id) return data[id] and data[id][key] end
    end
    return t
end
local db = { Quest = getters(records), Npc = getters(npcs), Object = getters({ [148836] = {
    name = "Altar of Hakkar", spawns = { [1477] = {{-1,-1}} } } }),
    Enum = { raceMaskById = { [1] = 1, [2] = 2 } },
    Support = { Get = function() return {private={areaIdToUiMapId="return {[440]=1446,[357]=1444,[16]=1447}"}} end } }
-- Stable QuestieDB 1.1.15 supports contracts 1..6; a request for 7 is refused.
GetLibQuestieDB = function(contract, addon)
    assert(addon == "DungeonPreflight")
    if contract > 6 then return nil, "unsupported contract" end
    return db
end
UnitRace = function() return "Human", "Human", 1 end
UnitClass = function() return "Hunter", "HUNTER", 3 end
UnitLevel = function() return 55 end
C_QuestLog = { IsQuestFlaggedCompleted = function() return false end, GetNumQuestLogEntries = function() return 0 end }
assert(loadfile("DungeonPreflight/SunkenTemple.lua"))("DungeonPreflight", ns)
-- Historical QuestieDB model, not the current journal-backed player entry points.
ns.SunkenTemple.Read = ns.SunkenTemple.LegacyRead
ns.SunkenTemple.Actions = ns.SunkenTemple.LegacyActions
local snapshot = ns.SunkenTemple.Read({3444,3446,8256})
assert(snapshot and snapshot.quests[3444] and snapshot.quests[3445] and snapshot.quests[3380], "must follow both OR prerequisite IDs")
assert(snapshot.quests[3444].preSingle[1] == 3380 and snapshot.quests[3444].preSingle[2] == 3445, "OR IDs lost")
assert(snapshot.quests[3446].hand.kind == "inside" and snapshot.quests[3446].hand.name == "Altar of Hakkar", "instance object must not be a world turn-in")
assert(snapshot.quests[8256].allowed == false, "class gate must use QuestieDB class mask")
assert(snapshot.quests[3445].allowed and not snapshot.quests[3380].allowed, "use actual race bit for faction-specific prerequisites")
assert(snapshot.quests[3445].take.z == 1444 and snapshot.quests[3445].take.x == 31.8, "must map area IDs and retain Forever coordinates")
assert(snapshot.quests[3446].take.z == 1446, "must map NPC area to uiMap")
print("ok   QuestieDB snapshot preserves OR chains, gates, locations and interior objects")

local complete, active = {}, {}
C_QuestLog.IsQuestFlaggedCompleted = function(id) return complete[id] or false end
C_QuestLog.GetNumQuestLogEntries = function() return #active end
C_QuestLog.GetInfo = function(index) return active[index] end
local plan = ns.SunkenTemple.Actions(snapshot, "before")
assert(#plan.stops == 1 and plan.stops[1].npc == "Angelas", "only eligible incomplete chain root should be offered")
local report = table.concat(plan.notes, "\n")
assert(report:find("The Stone Circle", 1, true) and report:find("Into the Depths", 1, true), "blocked chains must be explained")
print("ok   locked quests are not treated as immediately available")

active = { {questID=3445, title="The Sunken Temple", isHeader=false, isComplete=true} }
plan = ns.SunkenTemple.Actions(snapshot, "before")
assert(#plan.stops == 1 and plan.stops[1].npc == "Marvon" and plan.stops[1].actions[1]:find("hand in",1,true),
       "a completed lead-in in the log must route its hand-in before the dungeon")
print("ok   completed prerequisite is a turn-in action, not an already-satisfied gate")

complete[3445] = true
active = {}
plan = ns.SunkenTemple.Actions(snapshot, "before")
assert(#plan.stops == 1 and plan.stops[1].npc == "Marvon" and plan.stops[1].actions[1]:find("take",1,true),
       "Stone Circle unlocks only after the alternative prerequisite was turned in")
print("ok   an OR prerequisite becomes available after turn-in")

complete[3444] = true
active = { {questID=3446, title="Into the Depths", isHeader=false, isComplete=true} }
plan = ns.SunkenTemple.Actions(snapshot, "after")
assert(#plan.stops == 0 and table.concat(plan.notes,"\n"):find("Altar of Hakkar",1,true),
       "inside-object hand-in must be noted, never routed outside")
print("ok   completed inside hand-ins are reported without false external stops")

complete[3444] = nil
active = { {questID=3444, title="The Stone Circle", isHeader=false, isComplete=true} }
plan = ns.SunkenTemple.Actions(snapshot, "after")
assert(#plan.stops == 1 and plan.stops[1].npc == "Marvon" and plan.stops[1].questIDs[1] == 3444,
       "same-NPC hand-in must be included in the live after phase")
print("ok   same-NPC hand-ins survive the phase boundary")

complete = {}
active = {}
records[3445].requiredSkill = {171, 100}
db.Quest.requiredSkill = function(id) return records[id] and records[id].requiredSkill end
snapshot = ns.SunkenTemple.Read({3444})
plan = ns.SunkenTemple.Actions(snapshot, "before")
assert(#plan.stops == 0 and table.concat(plan.notes,"\n"):find("requirements unverified",1,true),
       "unverified profession requirements must not be offered")
print("ok   unverified non-level quest gates fail closed")

records[3445].requiredSkill = nil
records[3444].preQuestSingle = nil
records[3444].preQuestGroup = nil
db.Quest.preQuestSingle = nil
snapshot = ns.SunkenTemple.Read({3444})
assert(snapshot == nil, "missing quest prerequisite getter must fail closed, not throw or assume ungated")
print("ok   incomplete QuestieDB contract fails closed")

db.Quest.preQuestSingle = function(id) return records[id] and records[id].preQuestSingle end
records[3444].startedBy = {{7771,7900}}
snapshot = ns.SunkenTemple.Read({3444})
assert(snapshot.quests[3444].take.kind == "unknown", "multiple quest starters must not silently choose the first")
print("ok   ambiguous quest starters are not guessed")

records[3444].startedBy = {{7771}}
records[3444].nextQuestInChain = 3446
db.Quest.nextQuestInChain = function(id) return records[id] and records[id].nextQuestInChain end
snapshot = ns.SunkenTemple.Read({3444})
complete[3446] = true
plan = ns.SunkenTemple.Actions(snapshot, "before")
assert(#plan.stops == 0, "a completed next quest must disable an earlier breadcrumb")
print("ok   completed successor disables breadcrumb")

complete[3446] = false
records[3444].nextQuestInChain = 3446
snapshot = ns.SunkenTemple.Read({3444})
plan = ns.SunkenTemple.Actions(snapshot, "before")
assert(#plan.stops == 1, "a known inactive/uncompleted successor must not block a chain root")
complete[3446] = true
plan = ns.SunkenTemple.Actions(snapshot, "before")
assert(#plan.stops == 0, "a completed successor must disable its earlier breadcrumb")
print("ok   successor completion gates are evaluated, not simply hidden")

records[3444].nextQuestInChain = nil
records[3444].requiredLevel = nil
snapshot = ns.SunkenTemple.Read({3444})
plan = ns.SunkenTemple.Actions(snapshot, "before")
assert(#plan.stops == 0 and table.concat(plan.notes,"\n"):find("level",1,true), "unknown minimum level must be surfaced, not silently omitted")
print("ok   unknown quest level is reported")

records[3444].requiredLevel = 46
records[3444].preQuestSingle = {-3445}
snapshot = ns.SunkenTemple.Read({3444})
plan = ns.SunkenTemple.Actions(snapshot, "before")
assert(#plan.stops == 0 and table.concat(plan.notes,"\n"):find("unverified",1,true), "negative prerequisite encoding must not be interpreted as a quest ID")
print("ok   unsupported prerequisite encoding fails closed")

records[3444].preQuestSingle = nil
records[3444].preQuestGroup = nil
records[3444].finishedBy = {{7771}}
records[3444].startedBy = {{7771}}
records[3444].requiredSkill = nil
records[3444].nextQuestInChain = nil
snapshot = ns.SunkenTemple.Read({3444})
active = { {questID=3444,title="The Stone Circle",isHeader=false,isComplete=1} }
plan = ns.SunkenTemple.Actions(snapshot,"after")
assert(#plan.stops == 1 and plan.stops[1].npcID == 7771, "hand-in NPC must have an ID")
print("ok   NPC hand-in includes its entity ID")

records[3444].finishedBy = {nil,{31}}
db.Object.name = function() return "Outside object" end
db.Object.spawns = function() return {[440]={{45,50}}} end
snapshot = ns.SunkenTemple.Read({3444})
plan = ns.SunkenTemple.Actions(snapshot,"after")
assert(#plan.stops == 1 and plan.stops[1].npcID == nil, "object IDs must not be sent as SPF NPC IDs")
print("ok   outside object IDs are not mistaken for NPC IDs")
