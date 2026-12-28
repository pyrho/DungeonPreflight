-- End-to-end journal companion: all fixture names, IDs and places are synthetic.
local ns, messages, sent = {}, {}, nil
DEFAULT_CHAT_FRAME = {AddMessage=function(_, s) messages[#messages+1]=s end}
UnitLevel=function() return 50 end
UnitName=function(unit) if unit=='player' then return 'Tester' end return nil end
GetRealmName=function() return 'TestRealm' end
UnitFactionGroup=function() return 'Alliance' end
UnitClass=function() return 'Test', 'HUNTER', 3 end
GetTime=function() return 0 end
C_AddOns={GetAddOnMetadata=function(addon, field) if addon=='DungeonPreflight' then return '9.9.9-test' end return '3.0.14' end}
C_Map={GetBestMapForUnit=function() return 101 end,
 GetPlayerMapPosition=function() return {GetXY=function() return .1,.2 end} end,
 GetMapInfo=function(id) return {name='Map '..id} end}
local done, active = {}, {}
C_QuestLog={IsQuestFlaggedCompleted=function(id) return done[id] or false end,
 GetNumQuestLogEntries=function() return #active end,GetInfo=function(i) return active[i] end}
local frame={RegisterEvent=function() end,SetScript=function() end}
CreateFrame=function() return frame end
SlashCmdList={}
local queue={}
C_Timer={After=function(_,fn) queue[#queue+1]=fn end}
local function pump() while #queue>0 do table.remove(queue,1)() end end
local requested={}
ShortestPathForever={API={version=2,minor=18,
 Estimate=function(from,x,y,to,tx,ty) assert(tx>=0 and tx<=1 and ty>=0 and ty<=1); requested[#requested+1]={from,to,tx,ty};return 20 end,
 NavigateRoute=function(owner,stops) sent={owner=owner,stops=stops};return true end,Cancel=function() return true end}}
_G.ForeverDungeonJournal_NS={DB={['Sunken Temple']={entrance={mapID=103,x=.4,y=.5,label='Entrance'},quests={
 {id=1001,name='Destination',faction='Alliance',requires=40,pickup='Giver, Zone',turnin='Giver, Zone'},
}}},QUEST_PREREQ_CHAINS={[1001]={{id=1000,name='First'}}},
 QUEST_PREREQ_DETAILS={[1000]={name='First',requires=40,pickup='Starter, Zone',turnin='Starter, Zone'}},
 QUEST_START_MAPS={[1000]={mapID=102,x=.3,y=.4,label='Starter',targetName='Starter'},[1001]={mapID=104,x=.6,y=.7,label='Giver',targetName='Giver'}},MAP_QUEST_PINS={}}
-- DungeonJournal 4.0.x exposes its own quest route state (route button active)
_G.ForeverDungeonJournal_NS.IsRouteOn=function(name) return name == 'Sunken Temple' end
local toc=assert(io.open('DungeonPreflight/DungeonPreflight.toc','r'))
for line in toc:lines() do
    line=line:match('^%s*(.-)%s*$')
    if line~='' and line:sub(1,1)~='#' then assert(loadfile('DungeonPreflight/'..line:gsub('\\','/')))('DungeonPreflight',ns) end
end
toc:close()
-- Fresh install: nothing is selected until the journal header picks a dungeon.
assert(ns.SunkenTemple.DungeonName() == nil, 'no default dungeon before a journal selection')
local noneSnap, noneErr = ns.SunkenTemple.Read()
assert(noneSnap == nil and noneErr and noneErr:find('No dungeon selected', 1, true),
    'Read refuses without a selected dungeon')
messages = {}
ns.SunkenTemple.Begin('before', false); pump()
assert(not ns.SunkenTemple.lastPlan and not sent
    and table.concat(messages, '\n'):find('No dungeon selected', 1, true),
    'Begin refuses without a dungeon and says so in chat')
assert(ns.SunkenTemple.SetDungeon('Sunken Temple'), 'Sunken Temple can be selected')
ns.API=function() return ShortestPathForever and ShortestPathForever.API or nil end
SlashCmdList.DUNGEONPREFLIGHT('st'); pump()
assert(ns.SunkenTemple.lastPlan, 'journal-backed preview must produce a plan')
local first=ns.SunkenTemple.lastPlan.stops[1]
assert(first and first.npc=='Starter' and first.questIDs[1]==1000, 'route must use journal chain root rather than legacy candidates')
assert(#ns.SunkenTemple.lastPlan.stops==1, 'do not append the entrance before prerequisites are completed')
SlashCmdList.DUNGEONPREFLIGHT('go')
assert(sent and sent.owner=='DungeonPreflight' and #sent.stops==1 and sent.stops[1].map==102, 'send journal action to SPF')
assert(table.concat(messages,'\n'):find("DungeonJournal's own route is on",1,true),
    'a manual Go must note that DungeonJournal 4.x own route is also active')
print('ok   live DJ chain frontier is sent to SPF from the player')

messages={}
SlashCmdList.DUNGEONPREFLIGHT('probe')
assert(table.concat(messages,'\n'):find('QR PROBE djRoute=true',1,true),
    'probe must report whether DungeonJournal own route is on for the selected dungeon')
assert(table.concat(messages,'\n'):find('QR PROBE addon=9.9.9-test',1,true),
    'probe first line must state the loaded DungeonPreflight version so old installs are visible')
print('ok   probe reports DungeonJournal 4.x route state and the loaded addon version')

done[1000] = true
active = {}
sent=nil
SlashCmdList.DUNGEONPREFLIGHT('st'); pump()
assert(ns.SunkenTemple.lastPlan and ns.SunkenTemple.lastPlan.stops[1].questIDs[1] == 1001,
 'after a turn-in, the next quest in the chain becomes the pickup')
active = {{questID=1001,isHeader=false,isComplete=true}}
SlashCmdList.DUNGEONPREFLIGHT('go')
assert(sent == nil, 'changing quest state must invalidate a preview')
print('ok   replanning advances chain; a changed quest log prevents stale journeys')

sent=nil
SlashCmdList.DUNGEONPREFLIGHT('back'); pump()
assert(sent and #sent.stops==1 and sent.stops[1].map==104 and sent.stops[1].handins[1]==1001,
 'after-run plan sends a completed same-location hand-in to SPF')
print('ok   completed hand-in is recomputed from the actual current player position')

active={}
done[1001] = true
sent=nil
SlashCmdList.DUNGEONPREFLIGHT('st'); pump()
SlashCmdList.DUNGEONPREFLIGHT('go')
assert(sent==nil, 'a completed chain must not silently send an entrance-only journey')
print('ok   zero actionable steps do not send a guessed entrance')

_G.ForeverDungeonJournal_NS=nil
sent=nil
SlashCmdList.DUNGEONPREFLIGHT('st'); pump()
assert(not ns.SunkenTemple.lastPlan and not sent, 'missing journal fails closed')
print('ok   missing DungeonJournal fails closed')

local availableJournal = {DB={['Sunken Temple']={quests={
 {id=2001,name='Quest A',faction='Both',requires=1,pickup='Alpha',turnin='Alpha'},
 {id=2002,name='Quest B',faction='Both',requires=1,pickup='Beta',turnin='Beta'},
}}},QUEST_PREREQ_CHAINS={},QUEST_PREREQ_DETAILS={},QUEST_START_MAPS={
 [2001]={mapID=102,x=.2,y=.3,label='Alpha',targetName='Alpha'}, [2002]={mapID=103,x=.4,y=.5,label='Beta'}},MAP_QUEST_PINS={}}
_G.ForeverDungeonJournal_NS=availableJournal
local validSpot = C_Map.GetPlayerMapPosition
local calls=0
ShortestPathForever.API.Estimate=function() calls=calls+1; if calls==1 then C_Map.GetPlayerMapPosition=function() return nil end end; return 10 end
SlashCmdList.DUNGEONPREFLIGHT('st'); pump()
assert(not ns.SunkenTemple.lastPlan, 'moving or losing position during estimates must invalidate the plan')
C_Map.GetPlayerMapPosition=validSpot
print('ok   mixed or unavailable player origins are rejected')

ShortestPathForever.API.Estimate=function() return nil,'loading' end
messages={}
SlashCmdList.DUNGEONPREFLIGHT('st'); pump()
assert(not ns.SunkenTemple.lastPlan and table.concat(messages,'\n'):find('loading',1,true), 'SPF refusal must propagate')
print('ok   SPF estimate refusals are reported')

ShortestPathForever.API.Estimate=function() return 10 end
SlashCmdList.DUNGEONPREFLIGHT('st')
ns.SunkenTemple.Cancel(); pump()
assert(not ns.SunkenTemple.lastPlan, 'cancelled jobs cannot overwrite state')
print('ok   cancellation suppresses asynchronous result')

local available = {[2001]=true,[2002]=true}
C_QuestLog.IsQuestFlaggedCompleted=function(id) return not available[id] end

-- Route results must not wait for expensive hearthstone advice. A cancelled
-- request must not publish advice into a different plan.
local originalHint = ns.HearthHint
local scheduledHint, hintCancelled
ns.HearthHint = {
 Start = function(_, _, cb) scheduledHint = cb; return function() hintCancelled = true end end,
 Compute = function() error('synchronous hearth scoring blocks the route callback') end,
 Lines = function() return {} end,
}
SlashCmdList.DUNGEONPREFLIGHT('st'); pump()
assert(ns.SunkenTemple.lastPlan and type(scheduledHint) == 'function', 'route publishes before hearth hint finishes')
local startedHint = scheduledHint
startedHint(nil, 'fixture failure')
assert(table.concat(messages, '\n'):find('Hearthstone advice unavailable', 1, true),
    'hint failures are reported without cancelling the route')
SlashCmdList.DUNGEONPREFLIGHT('st'); pump()
startedHint = scheduledHint
-- A changed quest frontier must invalidate advice computed from the old plan.
available[2002] = false
startedHint({action='bind'})
assert(ns.SunkenTemple.lastHearth == nil, 'stale hint cannot publish after quest state changes')
available[2002] = true
SlashCmdList.DUNGEONPREFLIGHT('st'); pump()
startedHint = scheduledHint
startedHint({action='none', reason='no_outside_handins', bindName='The Trade District'})
assert(ns.SunkenTemple.lastHearth and ns.SunkenTemple.lastHearth.action == 'none',
    'completed hint publishes to the current plan')
SlashCmdList.DUNGEONPREFLIGHT('st'); pump()
local lateHint = scheduledHint
ns.SunkenTemple.Cancel()
assert(hintCancelled, 'cancel stops pending hearth hint')
lateHint({action='bind'})
assert(ns.SunkenTemple.lastHearth == nil, 'late hearth hint cannot restore stale advice')
ns.HearthHint = originalHint
print('ok   delayed hearth hint is cancelled with its route')
SlashCmdList.DUNGEONPREFLIGHT('st'); pump()
assert(ns.SunkenTemple.lastPlan, 'two reachable independent steps are planned')
available[2002]=false
sent=nil
SlashCmdList.DUNGEONPREFLIGHT('go')
assert(sent==nil, 'the completed quest must not survive the saved preview')
print('ok   completing an independent quest invalidates the plan')

available[2002]=true
SlashCmdList.DUNGEONPREFLIGHT('st'); pump()
_G.ForeverDungeonJournal_NS.DB['Sunken Temple'].quests[1].faction='Horde'
sent=nil
SlashCmdList.DUNGEONPREFLIGHT('go')
assert(sent==nil, 'a changed journal eligibility must invalidate the plan')
print('ok   changed journal eligibility invalidates the plan')

_G.ForeverDungeonJournal_NS.DB['Sunken Temple'].quests[1].faction='Both'
SlashCmdList.DUNGEONPREFLIGHT('st'); pump()
_G.ForeverDungeonJournal_NS.DB['Sunken Temple'].quests[1].requires=99
sent=nil
SlashCmdList.DUNGEONPREFLIGHT('go')
assert(sent==nil, 'a level change in the journal invalidates the old route')
print('ok   changed minimum level invalidates the plan')

_G.ForeverDungeonJournal_NS.DB['Sunken Temple'].quests[1].requires=1
messages={}
SlashCmdList.DUNGEONPREFLIGHT('st'); pump()
local text=table.concat(messages,'\n')
assert(text:find('not a complete',1,true) or text:find('incomplete',1,true), 'current frontier must not masquerade as full journey')
print('ok   the frontier is identified as a partial plan')

_G.ForeverDungeonJournal_NS.DB['Sunken Temple'].quests[1].pickup='Another location'
sent=nil
SlashCmdList.DUNGEONPREFLIGHT('go')
assert(sent==nil, 'changing the journal pickup label must invalidate a preview')
print('ok   a changed journal pickup invalidates the plan')

-- Dungeon selection: the picker list comes from the journal, switching
-- clears any Sunken Temple plan, and planning follows the new dungeon.
_G.ForeverDungeonJournal_NS.DB['Sunken Temple'].quests[1].pickup = 'Alpha'
_G.ForeverDungeonJournal_NS.DB['Deadmines'] = { quests = {
    { id = 3001, name = 'Mine Quest', faction = 'Both', requires = 1, pickup = 'Mine Giver', turnin = 'Mine Giver' },
} }
_G.ForeverDungeonJournal_NS.QUEST_START_MAPS[3001] = { mapID = 105, x = .25, y = .35, label = 'Mine Giver', targetName = 'Mine Giver' }
C_QuestLog.IsQuestFlaggedCompleted = function(id) return done[id] or false end
active = {}
local dungeonList = ns.SunkenTemple.DungeonList()
assert(#dungeonList == 2 and dungeonList[1] == 'Deadmines' and dungeonList[2] == 'Sunken Temple',
    'dungeon list must come from the journal DB, sorted')
SlashCmdList.DUNGEONPREFLIGHT('st'); pump()
assert(ns.SunkenTemple.lastPlan, 'Sunken Temple plan exists before switching')
assert(ns.SunkenTemple.SetDungeon('Deadmines'), 'switching dungeon succeeds')
assert(ns.SunkenTemple.DungeonName() == 'Deadmines', 'selected dungeon is reported')
assert(not ns.SunkenTemple.lastPlan and not ns.SunkenTemple.lastActions,
    'switching dungeon clears the previous plan')
messages = {}
SlashCmdList.DUNGEONPREFLIGHT('st'); pump()
assert(ns.SunkenTemple.lastPlan and ns.SunkenTemple.lastPlan.stops[1]
    and ns.SunkenTemple.lastPlan.stops[1].questIDs[1] == 3001,
    'plan must follow the selected dungeon, not Sunken Temple')
assert(table.concat(messages, '\n'):find('Deadmines before: planning', 1, true),
    'chat plan header must name the selected dungeon')
assert(ns.SunkenTemple.SetDungeon('Sunken Temple'), 'switching back succeeds')
assert(not ns.SunkenTemple.lastPlan, 'switching back clears the Deadmines plan')
SlashCmdList.DUNGEONPREFLIGHT('st'); pump()
assert(ns.SunkenTemple.lastPlan and #ns.SunkenTemple.lastPlan.stops == 2,
    'Sunken Temple planning works again after switching back')
print('ok   dungeon switching replans against the selected dungeon only')

-- Reload (P14 YES): a legacy saved preview is never imported or displayed and
-- is kept byte-for-byte; the legacy account-wide dungeon selection is still
-- honoured read-only. The player rebuilds the preview once with Plan pickups.
_G.DungeonPreflightDB = { dungeon = 'Deadmines', savedState = { dungeon = 'Deadmines', plan = { marker = true } } }
ns.SunkenTemple.currentDungeon = nil
ns.SunkenTemple.lastPlan = nil
ns.SunkenTemple.RestoreSaved()
assert(ns.SunkenTemple.DungeonName() == 'Deadmines', 'selected dungeon restored after reload')
assert(ns.SunkenTemple.lastPlan == nil and _G.DungeonPreflightDB.savedState
    and _G.DungeonPreflightDB.savedState.plan.marker == true,
    'legacy saved preview is not displayed and stays byte-for-byte')
_G.DungeonPreflightDB = { dungeon = 'Deadmines', savedState = { dungeon = 'Sunken Temple', plan = { marker = true } } }
ns.SunkenTemple.currentDungeon = nil
ns.SunkenTemple.lastPlan = nil
ns.SunkenTemple.RestoreSaved()
assert(ns.SunkenTemple.DungeonName() == 'Deadmines', 'selected dungeon restored')
assert(ns.SunkenTemple.lastPlan == nil and _G.DungeonPreflightDB.savedState
    and _G.DungeonPreflightDB.savedState.plan.marker == true,
    'a legacy saved plan for another dungeon is not applied and is kept read-only')
_G.DungeonPreflightDB = { savedState = { plan = { marker = true } } }
ns.SunkenTemple.currentDungeon = nil
ns.SunkenTemple.lastPlan = nil
ns.SunkenTemple.RestoreSaved()
assert(ns.SunkenTemple.DungeonName() == nil and ns.SunkenTemple.lastPlan == nil
    and _G.DungeonPreflightDB.savedState and _G.DungeonPreflightDB.savedState.plan.marker == true,
    'no saved dungeon stays on the empty state; legacy plan is untouched and unused')
print('ok   selected dungeon persists; legacy previews stay unused and byte-for-byte (P14)')

-- 0.8.61 rename: /dp is the command, /qr and /questroute stay legacy aliases.
assert(SLASH_DUNGEONPREFLIGHT1 == '/dp' and SLASH_DUNGEONPREFLIGHT2 == '/dungeonpreflight'
    and SLASH_DUNGEONPREFLIGHT3 == '/qr' and SLASH_DUNGEONPREFLIGHT4 == '/questroute',
    'slash commands: /dp primary, /qr and /questroute legacy aliases')
assert(type(SlashCmdList.DUNGEONPREFLIGHT) == 'function', 'slash handler registered under the new name')

-- The addon was QuestRoute up to 0.8.60-dev. A player who copied the old saved
-- variables file to DungeonPreflight.lua still loads a QuestRouteDB global;
-- BindDB migrates missing keys once and drops the old global.
DungeonPreflightDB = nil
_G.QuestRouteDB = { dungeon = 'Deadmines', hudPos = { 'TOP', 'TOP', 5, -9 },
    savedState = { dungeon = 'Deadmines', plan = { marker = true } } }
ns.BindDB()
assert(type(DungeonPreflightDB) == 'table' and DungeonPreflightDB.dungeon == 'Deadmines'
    and DungeonPreflightDB.hudPos[3] == 5
    and DungeonPreflightDB.savedState and DungeonPreflightDB.savedState.plan.marker == true,
    'legacy QuestRouteDB migrates into DungeonPreflightDB')
assert(QuestRouteDB == nil, 'legacy global is dropped after migration')
DungeonPreflightDB = { dungeon = 'Sunken Temple' }
_G.QuestRouteDB = { dungeon = 'Deadmines', hudPos = { 'TOP', 'TOP', 1, 2 } }
ns.BindDB()
assert(DungeonPreflightDB.dungeon == 'Sunken Temple' and DungeonPreflightDB.hudPos[3] == 1,
    'existing new keys win; missing keys are filled from the legacy table')
assert(QuestRouteDB == nil, 'legacy global is dropped after merging')
print('ok   legacy QuestRouteDB migrates once; /qr stays a slash alias')

-- QuestieDB supplement: an active quest whose journal objective has only free
-- text is routed from QuestieDB's item-drop / NPC spawn data.
_G.ForeverDungeonJournal_NS.DB['Deadmines'].quests[2] = {
    id = 3002, name = 'Mine Objective', faction = 'Both', requires = 1,
    pickup = 'Mine Giver', turnin = 'Mine Giver',
    objective = 'Recover the mine token from the tunnel.', dungeonStep = false,
}
_G.ForeverDungeonJournal_NS.QUEST_START_MAPS[3002] = { mapID = 105, x = .25, y = .35,
    label = 'Mine Giver', targetName = 'Mine Giver' }
active = { { questID = 3002, isHeader = false, isComplete = false } }
done = {}
C_QuestLog.IsQuestFlaggedCompleted = function(id) return done[id] or false end
local function fakeQDB()
    return {
        contractVersion = 6, flavor = { name = 'Forever' }, readMode = 'baked',
        Quest = {
            Exists = function(id) return id == 3002 end,
            name = function() return 'Mine Objective' end,
            startedBy = function() return { { 501 } } end,
            finishedBy = function() return { { 501 } } end,
            objectives = function() return { [3] = { { 601, nil, 0 } } } end,
            objectivesText = function() return { 'Recover the mine token.' } end,
            triggerEnd = function() return nil end,
        },
        Npc = {
            name = function(id) return id == 777 and 'Tunnel Guard' or 'Mine Giver' end,
            spawns = function(id) if id == 777 then return { [40] = { { 45.1, 69.3 } } } end end,
        },
        Object = { name = function() return 'Chest' end, spawns = function() return nil end },
        Item = {
            name = function() return 'Mine Token' end,
            npcDrops = function() return { 777 } end,
            objectDrops = function() return {} end,
        },
        Support = { Get = function()
            return { private = { areaIdToUiMapId = 'return { [40] = 1436 }' }, instanceIdToAreaId = {} }
        end },
        Enum = {},
    }
end
_G.GetLibQuestieDB = function(contract)
    assert(contract == 6, 'supplement requests QuestieDB contract 6')
    return fakeQDB()
end
assert(ns.SunkenTemple.SetDungeon('Deadmines'), 'Deadmines selected for supplement')
SlashCmdList.DUNGEONPREFLIGHT('st'); pump()
local supPlan = assert(ns.SunkenTemple.lastPlan, 'supplemented plan must price')
local supStop
for _, st in ipairs(supPlan.stops) do
    for _, qid in ipairs(st.questIDs or {}) do
        if qid == 3002 then supStop = st end
    end
end
assert(supStop and supStop.z == 1436 and supStop.npc == 'Tunnel Guard',
    'QuestieDB drop-source spawn must become the objective stop')
_G.GetLibQuestieDB = nil
SlashCmdList.DUNGEONPREFLIGHT('st'); pump()
assert(ns.SunkenTemple.lastPlan, 'plan without QuestieDB still works')
for _, st in ipairs(ns.SunkenTemple.lastPlan.stops) do
    for _, qid in ipairs(st.questIDs or {}) do
        assert(qid ~= 3002, 'without QuestieDB the free-text objective stays unrouted')
    end
end
print('ok   QuestieDB supplement fills free-text objective locations when available')
