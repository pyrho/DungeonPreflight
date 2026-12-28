-- Read-only DungeonJournal 3.0.x / 4.0.x adapter: synthetic fixture, no installed addon needed.
-- Run from the repo root:  lua5.1 dev/tests/journal_data.lua
--
-- The fixture mirrors the real DJ table layout (DB[dungeon].quests, QUEST_PREREQ_CHAINS,
-- QUEST_PREREQ_DETAILS, QUEST_START_MAPS, MAP_QUEST_PINS, DB[dungeon].entrance) but every
-- name/id/coordinate here is invented for this test.

local checks = 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then error("FAIL: " .. msg .. " (check " .. checks .. ")", 2) end
end

-- Deep, order-independent fingerprint used to prove the adapter never writes to DJ tables.
local function fingerprint(value)
    local t = type(value)
    if t ~= "table" then return t .. ":" .. tostring(value) end
    local keys = {}
    for k in pairs(value) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "=" .. fingerprint(value[k]) end
    return "{" .. table.concat(out, ";") .. "}"
end

local VERSION_TEXT = "3.0.14"
C_AddOns = {
    GetAddOnMetadata = function(addon, field)
        if field == "Version" and (addon == "ForeverDungeonJournal" or addon == "DungeonJournal") then
            return VERSION_TEXT
        end
    end,
}
GetAddOnMetadata = nil

local function fixture()
    return {
        ADDON_VERSION = nil,
        DB = {
            ["Sunken Temple"] = {
                entrance = {
                    mapID = 1435, x = 0.695, y = 0.535,
                    label = "Sunken Temple Entrance", detail = "Swamp of Sorrows", markerType = "dungeon",
                },
                quests = {
                    {
                        id = 100, name = "Main Quest", faction = "Both", level = 52, requires = 47,
                        pickup = "Giver, Somewhere", turnin = "Giver, Somewhere",
                        objective = "Do the thing.", note = "authored note",
                        customUnknown = { nested = true, list = { "a", 2 } },
                    },
                    {
                        id = 101, name = "Inside Quest", faction = "Both", level = 53, requires = 48,
                        pickup = "Marvon, Tanaris", turnin = "Altar of Hakkar, Sunken Temple",
                        objective = "Use the altar.",
                    },
                    {
                        id = 102, name = "Item Quest", faction = "Alliance", classOnly = "DRUID",
                        level = 52, requires = 50, startsInDungeon = true,
                        startItem = { 555, "Thing", 2, "Dropped inside" },
                        pickup = "Thing (drops inside)", turnin = "Font, Sunken Temple",
                        objective = "Use the thing at the font.", rewardSummary = "1g",
                    },
                    {
                        id = 103, name = "Hidden Intro", faction = "Both",
                        classOnly = { "WARRIOR", "PALADIN" }, hideFromMainList = true,
                        level = 52, requires = 50, dungeonStep = false,
                        pickup = "Trainers", turnin = "Trainer, Capital",
                    },
                    {
                        id = 104, name = "Unknown Hand", faction = "Horde", level = 50, requires = 40,
                        pickup = "Giver A, Zone", turnin = "Giver B, Other Zone",
                        unavailableRaces = { Scourge = true },
                    },
                    {
                        id = 105, name = "Inside Conflict", faction = "Both", level = 53, requires = 48,
                        pickup = "Marvon, Tanaris", turnin = "Other Place, Sunken Temple",
                        objective = "A place that disagrees with the pin.",
                    },
                },
            },
        },
        QUEST_START_MAPS = {
            [100] = { mapID = 1446, x = 0.526, y = 0.458, label = "Giver — Tanaris", targetName = "Giver" },
            [101] = { mapID = 1446, x = 0.500, y = 0.400, label = "Marvon — Tanaris", targetName = "Marvon" },
            [104] = { mapID = 1435, x = 0.400, y = 0.500, label = "Giver A — Swamp", targetName = "Giver A" },
            [105] = { mapID = 1446, x = 0.500, y = 0.400, label = "Marvon — Tanaris", targetName = "Marvon" },
            [200] = { mapID = 1446, x = 0.670, y = 0.224, label = "Yeh'kinya — Tanaris", targetName = "Yeh'kinya" },
        },
        QUEST_PREREQ_CHAINS = {
            [100] = {
                { id = 200, name = "Pre One" },
                { id = 201, name = "Pre Two", startsInDungeon = true },
            },
            [101] = { { id = 200, name = "Pre One" } },
            [102] = { { id = 202, name = "Item Step", itemStep = true } },
        },
        QUEST_PREREQ_DETAILS = {
            [200] = {
                level = 51, requires = 46, objective = "Talk to the prequest giver.",
                pickup = "Yeh'kinya, Tanaris", turnin = "Yeh'kinya, Tanaris",
                map = { mapID = 1446, x = 0.670, y = 0.224, label = "Yeh'kinya — Tanaris", targetName = "Yeh'kinya" },
                turninMap = { mapID = 1446, x = 0.670, y = 0.224, label = "Yeh'kinya — Tanaris", targetName = "Yeh'kinya" },
            },
            [201] = {
                level = 51, requires = 46, objective = "Finish the inside step.",
                startsInDungeon = true, pickup = "Altar of Hakkar, Sunken Temple",
                turnin = "Altar of Hakkar, Sunken Temple",
            },
            [202] = {
                level = 50, requires = 45, objective = "Collect the item step.",
                startItem = { 556, "Pre Item", 1, "Dropped inside" }, startsInDungeon = true,
                pickup = "Pre Item (drops inside)", turnin = "Font, Sunken Temple",
            },
        },
        MAP_QUEST_PINS = {
            ["Sunken Temple"] = {
                { floor = 1, x = 0.50186, y = 0.35823, spots = {
                    { name = "Altar of Hakkar", quests = { { id = 101, acts = { "end" } } } },
                } },
                { floor = 1, x = 0.71934, y = 0.80363, spots = {
                    { name = "Font", quests = {
                        { id = 102, acts = { "end" } },
                        { id = 105, acts = { "end" } },
                    } },
                } },
            },
        },
        DUNGEON_SEARCH_ALIASES = {
            ["Sunken Temple"] = { "st", "sunken", "atal'hakkar" },
        },
    }
end

local FDJ = fixture()
_G.ForeverDungeonJournal_NS = FDJ

local ns = {}
assert(loadfile("DungeonPreflight/JournalData.lua"))("DungeonPreflight", ns)
check(type(ns.JournalData) == "table" and type(ns.JournalData.Read) == "function",
    "JournalData.Read must be exposed on the DungeonPreflight namespace")

local function read(name) return ns.JournalData.Read(name) end
local function hasWarning(snap, needle)
    for _, line in ipairs(snap.warnings or {}) do
        if line:find(needle, 1, true) then return true end
    end
    return false
end

-- ---------- capability / error paths ----------
VERSION_TEXT = "2.9.0"
local snap, err = read("Sunken Temple")
check(snap == nil and type(err) == "string" and err:find("3.x", 1, true),
    "a 2.x DungeonJournal must be refused with a visible version error")

VERSION_TEXT = "4.0.1"
snap, err = read("Sunken Temple")
check(snap ~= nil and err == nil and snap.capabilities.version == "4.0.1"
    and snap.capabilities.major == 4 and snap.capabilities.supported == true,
    "DungeonJournal 4.0.x must be accepted (same DB/QUEST_* tables as 3.x)")
check(snap.capabilities.layout == "DungeonJournal 4.0.x",
    "a 4.x snapshot must report its own layout label")

VERSION_TEXT = "5.0.0"
snap, err = read("Sunken Temple")
check(snap == nil and type(err) == "string" and err:find("5.0.0", 1, true),
    "an unknown major version must be refused, not guessed")

VERSION_TEXT = "3.0.14"
_G.ForeverDungeonJournal_NS = nil
snap, err = read("Sunken Temple")
check(snap == nil and type(err) == "string" and err:find("not loaded", 1, true),
    "a missing DungeonJournal namespace must be reported")
_G.ForeverDungeonJournal_NS = FDJ

local savedDB = FDJ.DB
FDJ.DB = nil
snap, err = read("Sunken Temple")
check(snap == nil and type(err) == "string" and err:find("DB", 1, true),
    "a missing DB table must be reported")
FDJ.DB = savedDB

snap, err = read("No Such Dungeon")
check(snap == nil and type(err) == "string" and err:find("No Such Dungeon", 1, true),
    "an unknown dungeon must be reported by name")

snap, err = read("st")
check(snap and snap.dungeon == "Sunken Temple" and snap.resolvedBy == "alias",
    "DungeonJournal's own search aliases must resolve to the canonical dungeon")

snap, err = read("sunken temple")
check(snap and snap.dungeon == "Sunken Temple",
    "dungeon lookup must be case-insensitive without changing the canonical name")

-- ---------- snapshot shape ----------
local before = fingerprint(FDJ)
snap, err = read("Sunken Temple")
check(snap ~= nil and err == nil, "3.0.14-shaped data must produce a snapshot")
check(snap.schema == 1 and snap.moduleVersion, "snapshot must state its schema/module version")
check(snap.capabilities.version == "3.0.14" and snap.capabilities.major == 3
    and snap.capabilities.supported == true and snap.capabilities.versionKnown == true,
    "capabilities must record the parsed DungeonJournal version")
check(snap.capabilities.hasStartMaps == true and snap.capabilities.hasPrereqChains == true
    and snap.capabilities.hasPrereqDetails == true and snap.capabilities.hasQuestPins == true,
    "capabilities must record which optional DJ tables are present")

local c = snap.candidates
check(type(c) == "table" and #c == 6 and c[1] == 100 and c[2] == 101 and c[3] == 102
    and c[4] == 103 and c[5] == 104 and c[6] == 105,
    "candidates must be every dungeon quest id in journal order, including hidden intro steps")

check(snap.quests[201].pre and snap.quests[201].pre[1] == 200,
    "the second chain step must depend on the first, not become a pickup frontier")
check(snap.quests[200].faction == "Both" and snap.quests[201].faction == "Both",
    "a uniquely owned prerequisite chain inherits its candidate faction")
local itemChain = snap.quests[102]
check(itemChain.gateUnknown == nil and type(itemChain.preGroups) == "table"
    and #itemChain.preGroups == 1 and itemChain.preGroups[1].mode == "item"
    and itemChain.preGroups[1].id == 202 and itemChain.preGroups[1].item
    and itemChain.preGroups[1].item.id == 556 and snap.quests[202] == nil,
    "an item pseudo-step is an explicit item group with item metadata, never a fake quest")
check(snap.quests[104].gateUnknown, "an unprocessed race restriction must block unsafe pickup advice")

local reread = fixture()
reread.DB["Sunken Temple"].quests[2].faction = "Horde"
_G.ForeverDungeonJournal_NS = reread
local shared = assert(read("Sunken Temple"))
check(shared.quests[200].faction == nil and shared.quests[200].gateUnknown,
    "a chain step shared across incompatible faction restrictions must not be offered")
_G.ForeverDungeonJournal_NS = FDJ

local variant = fixture()
variant.DB['Sunken Temple'].quests[1].classOnly='HUNTER'
variant.DB['Sunken Temple'].quests[2].classOnly=nil
_G.ForeverDungeonJournal_NS=variant
local mixed=assert(read('Sunken Temple'))
check(not mixed.quests[200].classOnly and mixed.quests[200].gateUnknown,
    'a shared prerequisite with unrestricted and restricted owners cannot inherit the restricted class')
_G.ForeverDungeonJournal_NS=FDJ

local updated=fixture()
updated.DB['Sunken Temple'].quests[1].pickup='Another location'
updated.DB['Sunken Temple'].quests[1].turnin='Another location'
_G.ForeverDungeonJournal_NS=updated
local mismatch=assert(read('Sunken Temple'))
check(mismatch.quests[100].take.kind=='unknown', 'a stale start map contradicting the pickup name must not route to the wrong giver')
_G.ForeverDungeonJournal_NS=FDJ

local movedTurnin=fixture()
movedTurnin.DB['Sunken Temple'].quests[1].turninMap={mapID=1446,x=.2,y=.3,targetName='Someone Else'}
_G.ForeverDungeonJournal_NS=movedTurnin
local mismatchHand=assert(read('Sunken Temple'))
check(mismatchHand.quests[100].hand.kind=='unknown', 'a turn-in map contradicting the named recipient must not be trusted')
_G.ForeverDungeonJournal_NS=FDJ

local differentTurnin=fixture()
differentTurnin.DB['Sunken Temple'].quests[1].turnin='Giver B, Other Zone'
differentTurnin.QUEST_PREREQ_DETAILS[200].map={mapID=1435,x=.4,y=.5,targetName='Giver B'}
_G.ForeverDungeonJournal_NS=differentTurnin
local foundHand=assert(read('Sunken Temple')).quests[100].hand
check(foundHand.kind=='outside' and foundHand.z==1435 and foundHand.x==40 and foundHand.y==50,
    'a turn-in NPC with a unique journal map elsewhere must become a routeable hand-in')
differentTurnin.QUEST_PREREQ_DETAILS[201].turninMap={mapID=1435,x=.8,y=.5,targetName='Giver B'}
local conflictingHand=assert(read('Sunken Temple')).quests[100].hand
check(conflictingHand.kind=='unknown', 'conflicting locations for an NPC must not select one arbitrarily')
_G.ForeverDungeonJournal_NS=FDJ

local startMapHand=fixture()
startMapHand.DB['Sunken Temple'].quests[1].turnin='Quest Giver C, Zone'
startMapHand.QUEST_START_MAPS[999]={mapID=1435,x=.4,y=.5,targetName='Quest Giver C'}
_G.ForeverDungeonJournal_NS=startMapHand
check(assert(read('Sunken Temple')).quests[100].hand.kind=='outside',
    'turn-ins can use exact target names in journal start maps as well as chain details')
_G.ForeverDungeonJournal_NS=FDJ

local turninSpots=fixture()
turninSpots.DB['Sunken Temple'].quests[1].turnin='Quest Giver D, Zone'
turninSpots.TURNIN_SPOTS={{mapID=1435,x=.4,y=.5,targetName='Quest Giver D'}}
_G.ForeverDungeonJournal_NS=turninSpots
check(assert(read('Sunken Temple')).quests[100].hand.kind=='outside',
    'use the DungeonJournal TURNIN_SPOTS table, not just quest starts')
_G.ForeverDungeonJournal_NS=FDJ

local speak=fixture()
speak.DB['Sunken Temple'].quests[1].turnin='Quest Giver D, Zone'
speak.DB['Sunken Temple'].quests[1].objective='Speak with Quest Giver D at the tower.'
speak.TURNIN_SPOTS={{mapID=1435,x=.4,y=.5,targetName='Quest Giver D'}}
_G.ForeverDungeonJournal_NS=speak
local speaking=assert(read('Sunken Temple')).quests[100]
check(speaking.objective.kind=='outside' and speaking.objective.npc=='Quest Giver D',
    'a journal objective explicitly speaking to its mapped hand-in NPC is routeable')
speak.DB['Sunken Temple'].quests[1].objective='Bring items to Quest Giver D.'
check(assert(read('Sunken Temple')).quests[100].objective.kind=='unknown',
    'collecting and delivery text must not be reduced to the hand-in NPC')
-- Partially started chains: "Find X" objectives complete at the turn-in NPC
-- (3445 The Sunken Temple: "Find Marvon Rivetseeker in Tanaris.").
speak.DB['Sunken Temple'].quests[1].objective='Find Quest Giver D in the zone.'
local found = assert(read('Sunken Temple')).quests[100]
check(found.objective.kind=='outside' and found.objective.npc=='Quest Giver D'
    and found.objective.z==1435 and found.objective.x==40 and found.objective.y==50,
    'a find-the-hand-in-NPC objective routes to the hand-in location')
speak.DB['Sunken Temple'].quests[1].objective='Report to Quest Giver D.'
check(assert(read('Sunken Temple')).quests[100].objective.kind=='outside',
    'a report-to objective routes to the hand-in location')
speak.DB['Sunken Temple'].quests[1].objective='Find 5 widgets for Quest Giver D.'
check(assert(read('Sunken Temple')).quests[100].objective.kind=='unknown',
    'find-collect text must not be reduced to the hand-in NPC')
_G.ForeverDungeonJournal_NS=FDJ

local goalData=fixture()
goalData.QUEST_PREREQ_DETAILS[200].routeGoals={
    {301,3,spot={mapID=1435,x=.4,y=.5,label='Item A'}},
    {302,4,spot={mapID=1446,x=.6,y=.7,label='Item B'}},
}
_G.ForeverDungeonJournal_NS=goalData
local goals=assert(read('Sunken Temple')).quests[200].objectiveGoals
check(type(goals)=='table' and #goals==2 and goals[1].itemID==301 and goals[1].count==3
    and goals[1].location.z==1435 and goals[1].location.x==40 and goals[2].location.z==1446,
    'every journal routeGoal must preserve its item, required quantity, and map')
_G.ForeverDungeonJournal_NS=FDJ

local routeHint=fixture()
routeHint.DB['Sunken Temple'].quests[1].routeAsk={'Other Dungeon',200}
_G.ForeverDungeonJournal_NS=routeHint
local hinted=assert(read('Sunken Temple')).quests[100]
check(not hinted.gateUnknown and hinted.routeAsk[2]==200,
    'a journal routeAsk is a routing hint and must not block quest eligibility')
_G.ForeverDungeonJournal_NS=FDJ

local instanceOnly=fixture()
instanceOnly.DB['Sunken Temple'].quests[1].objective='Defeat the dungeon boss.'
instanceOnly.DB['Sunken Temple'].quests[1].dungeonStep=true
_G.ForeverDungeonJournal_NS=instanceOnly
check(assert(read('Sunken Temple')).quests[100].objective.kind=='inside',
    'explicit dungeonStep is an inside objective even without coordinates')
_G.ForeverDungeonJournal_NS=FDJ

local instanceFlag=fixture()
instanceFlag.DB['Sunken Temple'].quests[1].objective='Defeat the dungeon boss.'
instanceFlag.ObjectiveInsideDungeon=function(quest,dungeon)
    return quest.id==100 and dungeon=='Sunken Temple'
end
_G.ForeverDungeonJournal_NS=instanceFlag
check(assert(read('Sunken Temple')).quests[100].objective.kind=='inside',
    'use the journal objective classification when it identifies a dungeon objective')
_G.ForeverDungeonJournal_NS=FDJ

local instanceEvidence=fixture()
instanceEvidence.DB['Sunken Temple'].quests[1].objective='Retrieve the dropped token.'
instanceEvidence.DB['Sunken Temple'].quests[1].requiredItems={{301,'token',1,'Dropped by boss'}}
instanceEvidence.DB['Sunken Temple'].bosses={{loot={{301,'token'}}}}
_G.ForeverDungeonJournal_NS=instanceEvidence
check(assert(read('Sunken Temple')).quests[100].objective.kind=='inside',
    'a quest item explicitly listed among the journal dungeon boss drops is an inside objective')
_G.ForeverDungeonJournal_NS=FDJ

local pickupIndex=fixture()
pickupIndex.DB['Sunken Temple'].quests[1].pickup='Quest Giver C, Zone'
pickupIndex.QUEST_START_MAPS[100]=nil
pickupIndex.TURNIN_SPOTS={{mapID=1435,x=.4,y=.5,targetName='Quest Giver C'}}
_G.ForeverDungeonJournal_NS=pickupIndex
check(assert(read('Sunken Temple')).quests[100].take.kind=='outside',
    'named pickup uses journal-wide NPC coordinates even without its own start map')
_G.ForeverDungeonJournal_NS=FDJ

local sourceName=fixture()
sourceName.DB['Sunken Temple'].quests[1].turnin='Quest Giver E, Zone'
sourceName.TURNIN_SPOTS={{mapID=1435,x=.4,y=.5,label='Quest Giver E — Zone'}}
_G.ForeverDungeonJournal_NS=sourceName
local nameOnly=assert(read('Sunken Temple')).quests[100].hand
check(nameOnly.kind=='outside' and nameOnly.npc=='Quest Giver E',
    'use the journal label prefix when a targetName is absent')
_G.ForeverDungeonJournal_NS=FDJ

local plainLabel=fixture()
plainLabel.DB['Sunken Temple'].quests[1].turnin='Quest Giver E, Zone'
plainLabel.TURNIN_SPOTS={{mapID=1435,x=.4,y=.5,label='Quest Giver E'}}
_G.ForeverDungeonJournal_NS=plainLabel
local plainHand=assert(read('Sunken Temple')).quests[100].hand
check(plainHand.kind=='outside' and plainHand.npc=='Quest Giver E',
    'a journal map labelled with just the NPC name still locates a turn-in')
_G.ForeverDungeonJournal_NS=FDJ

local rounded=fixture()
rounded.DB['Sunken Temple'].quests[1].turnin='Quest Giver E, Zone'
rounded.TURNIN_SPOTS={{mapID=1435,x=.400,y=.500,targetName='Quest Giver E'},
    {mapID=1435,x=.412,y=.495,label='Quest Giver E — Zone'}}
_G.ForeverDungeonJournal_NS=rounded
local roundedHand=assert(read('Sunken Temple')).quests[100].hand
check(roundedHand.kind=='outside' and roundedHand.z==1435,
    'rounding differences for the same NPC place must not be treated as a conflict')
rounded.TURNIN_SPOTS[2].x=.450
_G.ForeverDungeonJournal_NS=rounded
check(assert(read('Sunken Temple')).quests[100].hand.kind=='unknown',
    'maps for the same NPC that genuinely disagree stay unknown')
_G.ForeverDungeonJournal_NS=FDJ

local sameNpc=fixture()
sameNpc.DB['Sunken Temple'].quests[1].pickup='Giver, Hill tower, Zone (56.4, 47.5)'
sameNpc.DB['Sunken Temple'].quests[1].turnin='Giver, Hill, Zone'
_G.ForeverDungeonJournal_NS=sameNpc
local sameNpcHand=assert(read('Sunken Temple')).quests[100].hand
check(sameNpcHand.kind=='outside' and sameNpcHand.source=='same-npc'
    and math.abs(sameNpcHand.x-52.6)<0.01 and math.abs(sameNpcHand.y-45.8)<0.01,
    'pickup and turn-in at the same leading NPC name reuse the pickup location')
sameNpc.DB['Sunken Temple'].quests[1].turnin='Someone Else, Hill, Zone'
_G.ForeverDungeonJournal_NS=sameNpc
check(assert(read('Sunken Temple')).quests[100].hand.kind=='unknown',
    'a different turn-in NPC must not reuse the pickup location')
_G.ForeverDungeonJournal_NS=FDJ

local titles=fixture()
titles.DB['Sunken Temple'].quests[1].turnin='Quest Giver F, Zone'
titles.TURNIN_SPOTS={{mapID=1435,x=.4,y=.5,targetName='High Quest Giver F'}}
_G.ForeverDungeonJournal_NS=titles
check(assert(read('Sunken Temple')).quests[100].hand.kind=='outside',
    'a unique journal target with a title still matches the named NPC')
titles.TURNIN_SPOTS[2]={mapID=1435,x=.8,y=.5,targetName='Low Quest Giver F'}
check(assert(read('Sunken Temple')).quests[100].hand.kind=='unknown',
    'ambiguous title matches are never guessed')
_G.ForeverDungeonJournal_NS=FDJ

local differentTitles=fixture()
differentTitles.DB['Sunken Temple'].quests[1].turnin='Quest Giver F, Zone'
differentTitles.TURNIN_SPOTS={{mapID=1435,x=.4,y=.5,targetName='High Quest Giver F'},
    {mapID=1435,x=.4,y=.5,targetName='Low Quest Giver F'}}
_G.ForeverDungeonJournal_NS=differentTitles
check(assert(read('Sunken Temple')).quests[100].hand.kind=='unknown',
    'different titled NPC identities are ambiguous even if coordinates match')
_G.ForeverDungeonJournal_NS=FDJ

local dynamicGoals=fixture()
dynamicGoals.QUEST_PREREQ_DETAILS[200].routeGoals={
 {301,3,spot={mapID=1435,x=.4,y=.5,label='Item A'}},
 {302,4,spot={mapID=1446,x=.6,y=.7,label='Item B'}},
}
dynamicGoals.DB['Sunken Temple'].quests[1].pickup='Quest Giver F'
dynamicGoals.QUEST_START_MAPS[100]=nil
dynamicGoals.TURNIN_SPOTS={{mapID=1435,x=.4,y=.5,targetName='Quest Giver F'}}
_G.ForeverDungeonJournal_NS=dynamicGoals
local detached=assert(read('Sunken Temple'))
dynamicGoals.QUEST_PREREQ_DETAILS[200].routeGoals[1].spot.x=.9
dynamicGoals.TURNIN_SPOTS[1].x=.9
check(detached.quests[200].objectiveGoals[1].location.x==40 and detached.quests[100].take.x==40,
    'snapshot must not change when journal tables are subsequently updated')
_G.ForeverDungeonJournal_NS=FDJ

local lootInfo=fixture()
lootInfo.QUEST_PREREQ_DETAILS[200].requiredItems={{301,'Dungeon loot',1,'Dropped by a boss'}}
_G.ForeverDungeonJournal_NS=lootInfo
local lootQuest=assert(read('Sunken Temple')).quests[200]
check(not lootQuest.gateUnknown and lootQuest.requiredItems[1][1]==301,
    'journal objective-item descriptions must not be treated as pickup requirements')
_G.ForeverDungeonJournal_NS=FDJ

-- DungeonJournal's singular requiredItem (the "Required Items" loot display, e.g. The Coldbringer's Eye
-- from RFD, Zum'rah's Head from ZF) is the collect-for-the-objective item, not an accept-the-quest gate.
local singleLoot=fixture()
singleLoot.DB['Sunken Temple'].quests[1].requiredItem={301,'Dungeon loot',1,'From the last boss'}
singleLoot.QUEST_PREREQ_DETAILS[200].requiredItem={302,'Another loot',1,'From a boss'}
_G.ForeverDungeonJournal_NS=singleLoot
local singleSnap=assert(read('Sunken Temple'))
check(not singleSnap.quests[100].gateUnknown,
    'a quest-level requiredItem must not be treated as an unknown pickup gate')
check(not singleSnap.quests[200].gateUnknown,
    'a detail-level requiredItem must not be treated as an unknown pickup gate')
_G.ForeverDungeonJournal_NS=FDJ

local q = snap.quests[100]
check(q and q.id == 100 and q.name == "Main Quest" and q.required == 47 and q.level == 52,
    "level/required metadata must be normalized")
check(q.faction == "Both" and q.side == "B", "faction must be preserved and given a side alias")
check(q.member == true and q.candidate == true and q.index == 1 and q.prereq ~= true,
    "membership flags must identify dungeon quests")
check(q.hideFromMainList == nil, "a visible quest must not inherit another quest's hidden flag")
check(q.note == "authored note" and q.startText == "Giver, Somewhere"
    and q.turninText == "Giver, Somewhere" and q.objectiveText == "Do the thing.",
    "authored notes and pickup/turn-in/objective text must be retained")
check(q.extra and q.extra.customUnknown and q.extra.customUnknown.nested == true
    and q.extra.customUnknown.list[1] == "a",
    "unknown record fields must be retained as copies")

check(q.take and q.take.kind == "outside" and q.take.z == 1446
    and math.abs(q.take.x - 52.6) < 0.001 and math.abs(q.take.y - 45.8) < 0.001
    and q.take.npc == "Giver" and q.take.source == "QUEST_START_MAPS",
    "outside pickup coordinates must become z/x/y in 0..100")
check(q.hand and q.hand.kind == "outside" and q.hand.sameAsTake == true
    and q.hand.z == 1446 and math.abs(q.hand.x - 52.6) < 0.001,
    "an identical pickup/turn-in NPC string may reuse the pickup coordinates and must say so")
check(q.objective and q.objective.kind == "unknown" and q.objective.text == "Do the thing.",
    "an objective without structured coordinates must stay unknown, with its text")

local pre = q.pre
check(type(pre) == "table" and #pre == 2 and pre[1] == 200 and pre[2] == 201,
    "pre must be the ordered chain id array")
check(type(q.chainSteps) == "table" and q.chainSteps[2].startsInDungeon == true,
    "chain step flags must be retained")
check(snap.quests[200] and snap.quests[200].member == false and snap.quests[200].prereq == true,
    "chain prerequisites must appear in the quests map and be marked as non-members")
check(snap.quests[200].take.kind == "outside" and snap.quests[200].take.z == 1446
    and snap.quests[200].hand.kind == "outside" and snap.quests[200].hand.z == 1446,
    "prequel details must use their own pickup and turn-in maps")
check(snap.quests[201] and snap.quests[201].take.kind == "inside"
    and snap.quests[201].take.space == "instance" and snap.quests[201].take.text ~= nil,
    "startsInDungeon without a pin must be inside/unknown-coordinate, not outside")

local inside = snap.quests[101]
check(inside.take.kind == "outside" and inside.take.z == 1446 and inside.take.npc == "Marvon",
    "outside take for an inside-turn-in quest must still resolve")
check(inside.hand.kind == "inside" and inside.hand.space == "instance" and inside.hand.floor == 1
    and math.abs(inside.hand.x - 50.186) < 0.001 and math.abs(inside.hand.y - 35.823) < 0.001
    and inside.hand.npc == "Altar of Hakkar" and inside.hand.z == nil,
    "an inside pin must be an instance stop, never a world map stop")
check(inside.hand.source == "MAP_QUEST_PINS" and inside.hand.acts[1] == "end",
    "inside stop provenance and acts must be retained")

local conflict = snap.quests[105]
check(conflict.hand.kind == "unknown" and conflict.hand.conflict == true
    and conflict.hand.textMismatch == true and conflict.hand.pin
    and conflict.hand.pin.kind == "inside" and conflict.hand.pin.npc == "Font"
    and conflict.hand.text == "Other Place, Sunken Temple",
    "disagreeing inside turn-in text and pin must stay unknown while keeping both facts")

local item = snap.quests[102]
check(item.take.kind == "item" and item.take.item.id == 555 and item.take.item.name == "Thing"
    and item.take.inside == true, "startItem must be an item start, flagged inside when explicit")
check(item.hand.kind == "inside" and item.hand.npc == "Font",
    "a dungeon-name turn-in string plus an end pin must resolve inside")
check(item.classOnly == "DRUID" and item.classes[1] == "DRUID",
    "a string classOnly must be preserved and normalized")
check(item.pre == nil and snap.quests[202] == nil,
    "an itemStep pseudo-id must not appear in pre or the quest map")
check(item.chainSteps[1].itemStep == true and item.chainSteps[1].kind == "item"
    and item.chainSteps[1].pseudo == true,
    "itemStep must be retained and classified on the chain step")
check(item.preGroups[1].inside == nil or item.preGroups[1].inside == true,
    "the item group keeps its explicit inside flag without inventing a location")

local hidden = snap.quests[103]
check(hidden.hideFromMainList == true and hidden.dungeonStep == false,
    "hidden intro metadata must be retained, not used to drop the quest")
check(hidden.classOnly[1] == "WARRIOR" and hidden.classOnly[2] == "PALADIN"
    and hidden.classes[1] == "WARRIOR" and hidden.classes[2] == "PALADIN",
    "array classOnly must be preserved and normalized")
check(hidden.take.kind == "unknown" and hidden.take.text == "Trainers"
    and hidden.hand.kind == "unknown" and hidden.hand.text == "Trainer, Capital",
    "unstructured class-trainer locations must stay unknown with their text")

local unknownHand = snap.quests[104]
check(unknownHand.races and unknownHand.races.Scourge == true,
    "race metadata must be retained")
check(unknownHand.hand.kind == "unknown" and unknownHand.hand.text == "Giver B, Other Zone"
    and unknownHand.hand.z == nil and unknownHand.hand.x == nil,
    "a different turn-in NPC must never borrow the pickup map")

check(snap.entrance and snap.entrance.z == 1435
    and math.abs(snap.entrance.x - 69.5) < 0.001 and math.abs(snap.entrance.y - 53.5) < 0.001
    and snap.entrance.label == "Sunken Temple Entrance" and snap.entrance.detail == "Swamp of Sorrows",
    "the dungeon entrance must be normalized to z/x/y 0..100")

-- ---------- read-only proof ----------
check(fingerprint(FDJ) == before, "Read must not mutate any DungeonJournal table")

snap.quests[100].name = "CALLER MUTATED"
snap.quests[100].extra.customUnknown.nested = false
snap.quests[200].take.x = 0
snap.warnings[#snap.warnings + 1] = "caller added"
local again = read("Sunken Temple")
check(again.quests[100].name == "Main Quest" and again.quests[100].extra.customUnknown.nested == true,
    "snapshots must be detached copies, not live references")
check(again.quests[200].take.x > 1, "mutating a prerequisite stop must not reach the journal")
check(fingerprint(FDJ) == before, "mutating a snapshot must not mutate DungeonJournal")

-- ---------- runtime updates ----------
FDJ.DB["Sunken Temple"].quests[1].name = "Main Quest Updated"
FDJ.DB["Sunken Temple"].quests[1].level = 54
FDJ.QUEST_PREREQ_CHAINS[101] = { { id = 203, name = "New Pre" } }
FDJ.QUEST_PREREQ_DETAILS[203] = {
    level = 50, requires = 45, objective = "New prequest.",
    pickup = "New Giver, Tanitor", turnin = "New Giver, Tanitor",
    map = { mapID = 1446, x = 0.100, y = 0.200, label = "New Giver — Tanaris", targetName = "New Giver" },
}
local updated = read("Sunken Temple")
check(updated.quests[100].name == "Main Quest Updated" and updated.quests[100].level == 54,
    "Read must see runtime updates on the next call")
check(updated.quests[101].pre[1] == 203 and updated.quests[203]
    and updated.quests[203].name == "New Pre",
    "runtime chain updates must add the new prerequisite and its details")
check(again.quests[100].name == "Main Quest" and again.quests[101].pre[1] == 200,
    "an earlier snapshot must not change when the journal updates")

-- a runtime update that replaces a chain with a faction variant
FDJ.QUEST_PREREQ_CHAINS[101] = { { id = 204, name = "Other Faction Pre" } }
FDJ.QUEST_PREREQ_DETAILS[204] = {
    level = 50, requires = 45, objective = "Other faction.",
    pickup = "Other Giver, Feralas", turnin = "Other Giver, Feralas",
    map = { mapID = 1444, x = 0.318, y = 0.456, label = "Other Giver — Feralas", targetName = "Other Giver" },
}
local factionUpdated = read("Sunken Temple")
check(factionUpdated.quests[101].pre[1] == 204 and factionUpdated.quests[204].take.z == 1444,
    "the adapter must read the live faction-specific chain, not a cached one")

-- ---------- defensive shape handling ----------
local bad = fixture()
bad.DB["Sunken Temple"].quests[1].startMap = { mapID = 1446, x = 1.5, y = 0.5 }
table.insert(bad.DB["Sunken Temple"].quests, "not a quest")
table.insert(bad.DB["Sunken Temple"].quests, { name = "no id" })
table.insert(bad.DB["Sunken Temple"].quests, { id = 100, name = "Duplicate" })
table.insert(bad.DB["Sunken Temple"].quests, { id = -1, name = "Synthetic Pin" })
bad.QUEST_PREREQ_CHAINS[104] = "not a chain"
bad.DB["Sunken Temple"].entrance = { mapID = nil, x = 2, y = 0.5 }
_G.ForeverDungeonJournal_NS = bad
local badSnap, badErr = read("Sunken Temple")
check(badSnap ~= nil and badErr == nil, "malformed entries must degrade to warnings, not crash")
check(#badSnap.candidates == 6, "invalid entries must not enter candidates")
check(badSnap.ignored and #badSnap.ignored == 1 and badSnap.ignored[1].id == -1
    and badSnap.quests[-1] == nil,
    "non-positive DJ pseudo-quests must be preserved separately, not offered as quests")
check(hasWarning(badSnap, "non-positive"), "ignored pseudo-quests must be warned about")
check(badSnap.quests[100].take.kind == "unknown",
    "an explicit but out-of-range startMap must stay unknown, not be silently replaced")
check(hasWarning(badSnap, "invalid coordinates"), "out-of-range coordinates must be visible")
check(hasWarning(badSnap, "invalid quest entry"), "non-table quest entries must be visible")
check(hasWarning(badSnap, "missing id"), "quest entries without an id must be visible")
check(hasWarning(badSnap, "duplicate"), "duplicate quest ids must be visible")
check(hasWarning(badSnap, "invalid chain"), "malformed chain entries must be visible")
check(badSnap.entrance == nil and hasWarning(badSnap, "entrance"), "an invalid entrance must be nil and warned")

-- ---------- version unknown, structure still valid ----------
local noVersion = fixture()
_G.ForeverDungeonJournal_NS = noVersion
VERSION_TEXT = nil
local vSnap, vErr = read("Sunken Temple")
check(vSnap ~= nil and vErr == nil and vSnap.capabilities.versionKnown == false,
    "when metadata is unavailable, a structurally valid 3.x layout may still be read")
check(hasWarning(vSnap, "version"), "an unknown DungeonJournal version must be warned about")

-- restore and confirm the normal path still works
VERSION_TEXT = "3.0.14"
_G.ForeverDungeonJournal_NS = FDJ
local final = read("Sunken Temple")
check(final and final.quests[100].name == "Main Quest Updated",
    "the normal path must recover after error cases")

-- ---------- live-index invalidation and cached-stop detachment ----------
local liveMaps = fixture()
liveMaps.DB["Sunken Temple"].quests[1].pickup = "New Map Giver, Zone"
liveMaps.DB["Sunken Temple"].quests[1].turnin = "New Map Giver, Zone"
liveMaps.QUEST_START_MAPS[100] = nil
_G.ForeverDungeonJournal_NS = liveMaps
local noMap = assert(read("Sunken Temple")).quests[100]
check(noMap.take.kind == "unknown" and noMap.hand.kind == "unknown",
    "a named NPC absent from the journal maps starts unknown")
liveMaps.TURNIN_SPOTS = {
    { mapID = 1435, x = 0.4, y = 0.5, targetName = "New Map Giver" },
}
local addedMap = assert(read("Sunken Temple")).quests[100]
check(addedMap.take.kind == "outside" and addedMap.take.z == 1435
    and addedMap.take.x == 40 and addedMap.take.npc == "New Map Giver"
    and addedMap.hand.kind == "outside" and addedMap.hand.z == 1435,
    "an NPC map added in place is visible on the next Read (no stale map cache)")
liveMaps.TURNIN_SPOTS[2] = { mapID = 1435, x = 0.8, y = 0.5, targetName = "New Map Giver" }
local conflictingMap = assert(read("Sunken Temple")).quests[100]
check(conflictingMap.take.kind == "unknown" and conflictingMap.hand.kind == "unknown",
    "an in-place conflicting map for the same NPC is observed and rejects the guess")
liveMaps.TURNIN_SPOTS[2] = nil
check(assert(read("Sunken Temple")).quests[100].hand.kind == "outside",
    "removing the conflicting map in place restores resolution")
_G.ForeverDungeonJournal_NS = FDJ

local livePins = fixture()
livePins.MAP_QUEST_PINS["Sunken Temple"] = {
    { floor = 1, x = 0.1, y = 0.2, spots = {
        { name = "Malformed", quests = { { acts = { "end" } } } },
    } },
}
_G.ForeverDungeonJournal_NS = livePins
check(assert(read("Sunken Temple")).quests[101].hand.kind == "unknown",
    "an inside turn-in without a pin cannot claim a location")
livePins.MAP_QUEST_PINS["Sunken Temple"][1] = {
    floor = 1, x = 0.50186, y = 0.35823, spots = {
        { name = "Altar of Hakkar", quests = { { id = 101, acts = { "end" } } } },
    },
}
local pinned = assert(read("Sunken Temple")).quests[101]
check(pinned.hand.kind == "inside" and pinned.hand.npc == "Altar of Hakkar"
    and pinned.hand.acts[1] == "end",
    "a pin added in place is used on the next Read")
pinned.hand.acts[1] = "loot"
local pinnedAgain = assert(read("Sunken Temple")).quests[101]
check(pinnedAgain.hand.acts[1] == "end",
    "mutating a pin stop's acts must not leak into a later snapshot")
_G.ForeverDungeonJournal_NS = FDJ

local liveBosses = fixture()
liveBosses.DB["Sunken Temple"].bosses = { { loot = { {} } } }
_G.ForeverDungeonJournal_NS = liveBosses
check(assert(read("Sunken Temple")) ~= nil, "malformed boss loot without an item ID is ignored")
liveBosses.DB["Sunken Temple"].quests[1].objective = "Retrieve the dropped token."
liveBosses.DB["Sunken Temple"].quests[1].requiredItems = { { 301, "token", 1, "Dropped by boss" } }
liveBosses.DB["Sunken Temple"].bosses = {}
_G.ForeverDungeonJournal_NS = liveBosses
check(assert(read("Sunken Temple")).quests[100].objective.kind == "unknown",
    "a required item not dropped by a journal boss stays unknown")
liveBosses.DB["Sunken Temple"].bosses[1] = { loot = { { 301, "token" } } }
check(assert(read("Sunken Temple")).quests[100].objective.kind == "inside",
    "a boss drop added in place classifies the objective inside on the next Read")
liveBosses.DB["Sunken Temple"].bosses[1] = nil
check(assert(read("Sunken Temple")).quests[100].objective.kind == "unknown",
    "removing the boss drop in place restores the unknown objective")
_G.ForeverDungeonJournal_NS = FDJ

local sharedNpc = fixture()
sharedNpc.DB["Sunken Temple"].quests[1].pickup = "Shared Giver, Zone"
sharedNpc.DB["Sunken Temple"].quests[1].turnin = "Shared Giver, Zone"
sharedNpc.QUEST_START_MAPS[100] = nil
sharedNpc.DB["Sunken Temple"].quests[5].pickup = "Shared Giver, Other Zone"
sharedNpc.DB["Sunken Temple"].quests[5].turnin = "Shared Giver, Other Zone"
sharedNpc.QUEST_START_MAPS[104] = nil
sharedNpc.TURNIN_SPOTS = {
    { mapID = 1435, x = 0.4, y = 0.5, targetName = "Shared Giver" },
}
_G.ForeverDungeonJournal_NS = sharedNpc
local sharedSnap = assert(read("Sunken Temple"))
check(sharedSnap.quests[100].take.kind == "outside"
    and sharedSnap.quests[104].take.kind == "outside"
    and sharedSnap.quests[100].take.text == "Shared Giver, Zone"
    and sharedSnap.quests[104].take.text == "Shared Giver, Other Zone",
    "two quests resolving the same indexed NPC each get their own stop text")
check(sharedSnap.quests[100].take ~= sharedSnap.quests[104].take
    and sharedSnap.quests[100].take ~= sharedSnap.quests[100].hand,
    "cached NPC resolutions must be copied into distinct snapshot stops")
sharedSnap.quests[100].take.text = "MUTATED"
sharedSnap.quests[100].take.npc = "MUTATED"
local sharedAgain = assert(read("Sunken Temple"))
check(sharedAgain.quests[104].take.text == "Shared Giver, Other Zone"
    and sharedAgain.quests[100].take.text == "Shared Giver, Zone"
    and sharedAgain.quests[100].take.npc == "Shared Giver",
    "mutating one quest's indexed NPC stop must not affect another or a later Read")
_G.ForeverDungeonJournal_NS = FDJ

-- ---------- malformed index containers and deferred NPC indexing ----------
local nanPin = fixture()
nanPin.MAP_QUEST_PINS["Sunken Temple"] = {
    { floor = 1, x = 0.50186, y = 0.35823, spots = {
        { name = "Altar of Hakkar", quests = {
            { id = 0/0, acts = { "start" } },
            { id = 101, acts = { "end" } },
        } },
    } },
}
_G.ForeverDungeonJournal_NS = nanPin
local nanPinSnap = assert(read("Sunken Temple"))
check(nanPinSnap.quests[101].hand.kind == "inside"
    and nanPinSnap.quests[101].hand.npc == "Altar of Hakkar",
    "a NaN pin quest id is skipped instead of indexing the bins table with NaN")

local badBosses = fixture()
local badBossQuest = badBosses.DB["Sunken Temple"].quests[1]
badBossQuest.objective = "Retrieve the dropped token."
badBossQuest.requiredItems = { { 301, "token", 1, "Dropped by boss" } }
badBosses.DB["Sunken Temple"].bosses = {
    "not a boss",
    { loot = "not a loot table" },
    { loot = 42 },
    { loot = { "not an item", {}, { 0/0, "nan item" }, { 301, "token" } } },
}
_G.ForeverDungeonJournal_NS = badBosses
local badBossSnap = assert(read("Sunken Temple"))
check(badBossSnap.quests[100].objective.kind == "inside",
    "malformed boss/loot containers and NaN item ids are ignored while valid drops still count")

local badContainers = fixture()
badContainers.DB["Sunken Temple"].quests[1].pickup = "Unknown Giver, Zone"
badContainers.DB["Sunken Temple"].quests[1].turnin = "Unknown Giver, Zone"
badContainers.QUEST_START_MAPS[100] = nil
badContainers.TURNIN_SPOTS = "not a spots table"
badContainers.MAP_QUEST_PINS["Sunken Temple"] = {
    "not a pin",
    { spots = "not spots" },
    { spots = { "not a spot", { quests = "not quests" } } },
}
_G.ForeverDungeonJournal_NS = badContainers
local badContainerSnap = assert(read("Sunken Temple"))
check(badContainerSnap.quests[100].take.kind == "unknown",
    "non-table TURNIN_SPOTS and malformed pin containers do not crash Read")
_G.ForeverDungeonJournal_NS = FDJ

local lazy = fixture()
lazy.DB["Sunken Temple"].quests = {
    {
        id = 100, name = "Structured Only", faction = "Both", level = 50, requires = 45,
        pickup = "Structured Giver, Zone", turnin = "Structured Giver, Zone",
        objective = "Do the structured thing.",
        startMap = { mapID = 1446, x = 0.5, y = 0.5, label = "Structured Giver — Zone", targetName = "Structured Giver" },
        turninMap = { mapID = 1446, x = 0.6, y = 0.6, label = "Structured Giver — Zone", targetName = "Structured Giver" },
    },
}
lazy.QUEST_PREREQ_CHAINS = {}
lazy.QUEST_START_MAPS = {}
lazy.TURNIN_SPOTS = "not a spots table"
lazy.MAP_QUEST_PINS = {}
lazy.QUEST_PREREQ_DETAILS = {}
local detailMapReads = 0
lazy.QUEST_PREREQ_DETAILS[999] = setmetatable({}, {
    __index = function(_, key)
        if key == "map" or key == "turninMap" then detailMapReads = detailMapReads + 1 end
        return nil
    end,
})
_G.ForeverDungeonJournal_NS = lazy
local lazySnap = assert(read("Sunken Temple"))
check(lazySnap.quests[100].take.kind == "outside"
    and lazySnap.quests[100].take.z == 1446 and lazySnap.quests[100].hand.kind == "outside",
    "structured record maps resolve without the journal-wide NPC index")
check(detailMapReads == 0,
    "the journal-wide NPC index is not scanned when no quest needs a knownJournalHand lookup")
_G.ForeverDungeonJournal_NS = FDJ

-- ---------- choice groups, breadcrumbs and item steps ----------
local function chainFixture()
    return {
        DB = {
            ["Chain Temple"] = {
                entrance = { mapID = 1435, x = 0.5, y = 0.5, label = "Chain Entrance" },
                quests = {
                    { id = 8422, name = "Final Feathers", faction = "Both", level = 52, requires = 50,
                        pickup = "Impsy, Felwood", turnin = "Impsy, Felwood" },
                    { id = 9004, name = "Chain Final", faction = "Both", level = 20, requires = 1,
                        pickup = "Giver, Zone", turnin = "Giver, Zone" },
                    { id = 9102, name = "Item Started", faction = "Both", level = 20, requires = 1,
                        pickup = "Giver, Zone", turnin = "Giver, Zone" },
                },
            },
        },
        QUEST_PREREQ_CHAINS = {
            [8422] = {
                { id = 8420, name = "Hot Alternative", choice = "felcloth" },
                { id = 8419, name = "Imp Alternative", choice = "felcloth" },
                { id = 8421, name = "Stuff Middle" },
            },
            [9004] = {
                { id = 9001, name = "First Step" },
                { id = 9003, name = "Crumb Lead", breadcrumb = true },
            },
            [9102] = {
                { id = 9101, name = "Token Step", itemStep = true },
            },
        },
        QUEST_PREREQ_DETAILS = {
            [8420] = { level = 52, requires = 50, pickup = "Impsy, Felwood", turnin = "Impsy, Felwood" },
            [8419] = { level = 52, requires = 50, pickup = "Impsy, Felwood", turnin = "Impsy, Felwood" },
            [8421] = { level = 52, requires = 50, pickup = "Impsy, Felwood", turnin = "Impsy, Felwood" },
            [9001] = { level = 20, requires = 1, pickup = "Giver, Zone", turnin = "Giver, Zone" },
            [9003] = { level = 20, requires = 1, pickup = "Crumb Giver, Zone", turnin = "Crumb Giver, Zone" },
            [9101] = { level = 20, requires = 1, startsInDungeon = true,
                startItem = { 555, "Token", 1, "Dropped inside" },
                pickup = "Token", turnin = "Token" },
            [9102] = { level = 20, requires = 1, pickup = "Giver, Zone", turnin = "Giver, Zone" },
        },
        QUEST_DONE_BY = { [8419] = { 8420 }, [8420] = { 8419 }, [9003] = { 9004 } },
        QUEST_DONE_BY_LOG = { [9003] = { 9004 } },
        QUEST_START_MAPS = {},
    }
end
local chainFDJ = chainFixture()
_G.ForeverDungeonJournal_NS = chainFDJ
local chainBefore = fingerprint(chainFDJ)
local chainSnap = assert(read("Chain Temple"))

local chooser = chainSnap.quests[8422]
check(type(chooser.chainGroups) == "table" and #chooser.chainGroups == 2
    and chooser.chainGroups[1].mode == "any" and chooser.chainGroups[1].choice == "felcloth"
    and chooser.chainGroups[1].ids[1] == 8420 and chooser.chainGroups[1].ids[2] == 8419
    and chooser.chainGroups[2].mode == "all" and chooser.chainGroups[2].ids[1] == 8421,
    "a choice run becomes one OR group followed by the next singleton")
check(chooser.preGroups and chooser.preGroups[1].mode == "any",
    "the owner's preGroups preserve the OR stage")
check(chooser.pre and #chooser.pre == 1 and chooser.pre[1] == 8421,
    "choice alternatives must not be flattened into the ordered AND list")

check(chainSnap.quests[8421].preGroups and chainSnap.quests[8421].preGroups[1].mode == "any"
    and chainSnap.quests[8421].preGroups[1].ids[1] == 8420
    and chainSnap.quests[8421].preGroups[1].ids[2] == 8419,
    "the singleton after the choice depends on the whole OR group")
check((chainSnap.quests[8419].preGroups == nil or #chainSnap.quests[8419].preGroups == 0)
    and (chainSnap.quests[8419].pre == nil or #chainSnap.quests[8419].pre == 0)
    and (chainSnap.quests[8420].preGroups == nil or #chainSnap.quests[8420].preGroups == 0),
    "the alternatives never depend on each other")
check(chainSnap.quests[8419].doneBy[1] == 8420 and chainSnap.quests[8420].doneBy[1] == 8419,
    "QUEST_DONE_BY alternatives are reciprocal in the snapshot")

local crumb = chainSnap.quests[9003]
check(crumb.optional == true and crumb.breadcrumb == true and crumb.doneBy[1] == 9004
    and crumb.doneByLog[1] == 9004,
    "breadcrumbs are optional and keep their separate done-by and in-log metadata")
check(crumb.suppressedBy and crumb.suppressedBy[1] == 9004,
    "a breadcrumb records the chain follower that suppresses it")
check(chainSnap.quests[9004].pre and chainSnap.quests[9004].pre[1] == 9001
    and #chainSnap.quests[9004].pre == 1,
    "a breadcrumb never becomes a required ordered-AND prerequisite")
check(chainSnap.quests[9004].optionalIDs and chainSnap.quests[9004].optionalIDs[1] == 9003,
    "the owning quest keeps optional breadcrumb ids for closure")

local itemURL = chainSnap.quests[9102]
check(chainSnap.quests[9101] == nil and itemURL.pre == nil,
    "itemStep pseudo ids never become fake quests or ordered prerequisites")
check(itemURL.preGroups and itemURL.preGroups[1].mode == "item"
    and itemURL.preGroups[1].id == 9101 and itemURL.preGroups[1].item.id == 555
    and itemURL.preGroups[1].item.name == "Token" and itemURL.preGroups[1].inside == true,
    "the item step remains an explicit item group with its item and inside flag")
check(itemURL.chainSteps[1].kind == "item" and itemURL.chainSteps[1].pseudo == true
    and itemURL.chainSteps[1].item.id == 555,
    "the chain step retains the item pseudo semantics")

check(fingerprint(chainFDJ) == chainBefore,
    "reading choice, breadcrumb and item chains must not mutate DungeonJournal")
_G.ForeverDungeonJournal_NS = FDJ

-- DungeonJournal 3.x breadcrumbs live in QUEST_BREADCRUMBS and are appended to
-- the dungeon quest list as hidden candidates (e.g. Speak with Shoni on the
-- Deadmines) instead of appearing as a breadcrumb chain step.
local crumbMapFDJ = {
    DB = {
        ["Crumb Temple"] = {
            entrance = { mapID = 1435, x = 0.5, y = 0.5, label = "Crumb Entrance" },
            quests = {
                { id = 9004, name = "Chain Final", faction = "Both", level = 20, requires = 1,
                    pickup = "Giver, Zone", turnin = "Giver, Zone" },
                { id = 9003, name = "Crumb Lead", faction = "Both", level = 15, requires = 15,
                    pickup = "Lead Giver, Zone", turnin = "Lead Turn-in, Zone",
                    hideFromMainList = true, dungeonStep = false },
            },
        },
    },
    QUEST_PREREQ_CHAINS = {
        [9004] = { { id = 9001, name = "First Step" } },
    },
    QUEST_PREREQ_DETAILS = {
        [9001] = { level = 20, requires = 1, pickup = "Giver, Zone", turnin = "Giver, Zone" },
        [9003] = { level = 15, requires = 15, pickup = "Lead Giver, Zone", turnin = "Lead Turn-in, Zone" },
        [9004] = { level = 20, requires = 1, pickup = "Giver, Zone", turnin = "Giver, Zone" },
    },
    QUEST_BREADCRUMBS = { [9004] = { { id = 9003, name = "Crumb Lead" } } },
    IsBreadcrumbQuest = function(id) return id == 9003 end,
    QUEST_START_MAPS = {},
}
_G.ForeverDungeonJournal_NS = crumbMapFDJ
local crumbMapSnap = assert(read("Crumb Temple"))
local mapCrumb = crumbMapSnap.quests[9003]
check(mapCrumb and mapCrumb.optional == true and mapCrumb.breadcrumb == true,
    "a QUEST_BREADCRUMBS dungeon candidate is marked optional without a chain breadcrumb step")
check(mapCrumb.suppressedBy and #mapCrumb.suppressedBy == 2
    and mapCrumb.suppressedBy[1] == 9001 and mapCrumb.suppressedBy[2] == 9004,
    "the QUEST_BREADCRUMBS follower and its first chain step suppress the breadcrumb")
check(crumbMapSnap.quests[9004].pre and #crumbMapSnap.quests[9004].pre == 1
    and crumbMapSnap.quests[9004].pre[1] == 9001,
    "a QUEST_BREADCRUMBS candidate never becomes a required prerequisite")
_G.ForeverDungeonJournal_NS = FDJ

-- Dungeon list for the picker: sorted canonical names with a quest list only.
FDJ.DB["Deadmines"] = { quests = { { id = 1 } } }
FDJ.DB["Blackrock Depths"] = { quests = {} }
FDJ.DB["No Quest List"] = {}
FDJ.DB["Broken Entry"] = "not a table"
local dungeonNames = ns.JournalData.Dungeons()
check(type(ns.JournalData.Dungeons) == "function", "JournalData.Dungeons must be exposed")
check(#dungeonNames == 3 and dungeonNames[1] == "Blackrock Depths"
    and dungeonNames[2] == "Deadmines" and dungeonNames[3] == "Sunken Temple",
    "Dungeons returns sorted names of dungeons carrying quest lists")
FDJ.DB["Deadmines"], FDJ.DB["Blackrock Depths"], FDJ.DB["No Quest List"], FDJ.DB["Broken Entry"] =
    nil, nil, nil, nil
_G.ForeverDungeonJournal_NS = nil
check(#ns.JournalData.Dungeons() == 0, "Dungeons without a journal returns an empty list")
_G.ForeverDungeonJournal_NS = FDJ

print(string.format("ok   journal data adapter: %d checks, 0 failures", checks))
