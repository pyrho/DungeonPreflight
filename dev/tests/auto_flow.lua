-- End-to-end automatic replan: synthetic journal and SPF only.
local ns, messages, frames, timers = {}, {}, {}, {}
local clock=0
DEFAULT_CHAT_FRAME={AddMessage=function(_,s) messages[#messages+1]=s end}
UnitLevel=function() return 50 end
UnitFactionGroup=function() return 'Alliance' end
UnitClass=function() return 'Test','HUNTER',3 end
UnitName=function(unit) if unit=='player' then return 'Tester' end return nil end
GetRealmName=function() return 'TestRealm' end
GetTime=function() return clock end
local combat=false
InCombatLockdown=function() return combat end
C_AddOns={GetAddOnMetadata=function() return '3.0.14' end}
C_Map={GetBestMapForUnit=function() return 101 end,
 GetPlayerMapPosition=function() return {GetXY=function() return .1,.2 end} end,
 GetMapInfo=function(id) return {name='Map '..id} end}
local done, active, bag = {}, {}, {}
C_QuestLog={IsQuestFlaggedCompleted=function(id) return done[id] or false end,
 GetNumQuestLogEntries=function() return #active end,GetInfo=function(i) return active[i] end}
C_Item={GetItemCount=function(id) return bag[id] or 0 end}
CreateFrame=function()
 local f={events={},scripts={}}
 function f:RegisterEvent(e) self.events[e]=true end
 function f:UnregisterEvent(e) self.events[e]=nil end
 function f:SetScript(k,v) self.scripts[k]=v end
 frames[#frames+1]=f; return f
end
SlashCmdList={}
C_Timer={After=function(delay,fn) timers[#timers+1]={at=clock+delay,fn=fn} end}
local function advance(dt)
 local target=clock+dt
 for n=1,10000 do
  local ix
  for i,t in ipairs(timers) do if t.at<=target and (not ix or t.at<timers[ix].at) then ix=i end end
  if not ix then clock=target; return end
  local t=table.remove(timers,ix); clock=t.at; t.fn()
 end
 error('timer loop')
end
local function event(e)
 for _,f in ipairs(frames) do if f.events[e] and f.scripts.OnEvent then f.scripts.OnEvent(f,e) end end
end
local owner, lastEnd, endedAt, submissions, subscribers = nil, nil, nil, {}, {}
local API={version=2,minor=18,
 Estimate=function() return 20 end,
 CurrentStop=function(who) if owner==who then return 1 end return nil,'none' end,
 Active=function() return owner~=nil end,
 Ended=function() if lastEnd then return lastEnd,endedAt or 0 end return nil,'none' end,
 NavigateRoute=function(who,stops) owner=who; lastEnd=nil; submissions[#submissions+1]=stops; return true end,
 Cancel=function(who) if owner~=who then return false end; owner=nil;lastEnd='cancelled';endedAt=clock;return true end,
 Subscribe=function(fn) subscribers[#subscribers+1]=fn;return function() for i,v in ipairs(subscribers) do if v==fn then table.remove(subscribers,i);break end end end end}
ShortestPathForever={API=API}
_G.ForeverDungeonJournal_NS={DB={['Sunken Temple']={quests={
 {id=1001,name='Destination',faction='Alliance',requires=40,pickup='Giver',turnin='Giver'},
}}}, QUEST_PREREQ_CHAINS={[1001]={{id=1000,name='First'}}},
 QUEST_PREREQ_DETAILS={[1000]={name='First',requires=40,pickup='Starter',turnin='Starter',
 routeGoals={{301,3,spot={mapID=103,x=.4,y=.5,label='Item A'}},{302,4,spot={mapID=104,x=.6,y=.7,label='Item B'}}}}},
 QUEST_START_MAPS={[1000]={mapID=102,x=.3,y=.4,targetName='Starter'},[1001]={mapID=105,x=.8,y=.9,targetName='Giver'}},MAP_QUEST_PINS={}}
local toc=assert(io.open('DungeonPreflight/DungeonPreflight.toc'))
for line in toc:lines() do
 line=line:match('^%s*(.-)%s*$')
 if line~='' and line:sub(1,1)~='#' then assert(loadfile('DungeonPreflight/'..line:gsub('\\','/')))('DungeonPreflight',ns) end
end
toc:close()

local function charSlot()
  local db = _G.DungeonPreflightDB
  return db and db.previewsByCharacterV2 and db.previewsByCharacterV2["tester|testrealm"]
end
local function setSlotRecord(rec)
  local db = _G.DungeonPreflightDB
  if type(db) ~= "table" then db = {}; _G.DungeonPreflightDB = db end
  if type(db.previewsByCharacterV2) ~= "table" then db.previewsByCharacterV2 = {} end
  db.previewsByCharacterV2["tester|testrealm"] = rec
  return rec
end
assert(ns.SunkenTemple.DungeonName()==nil,'no dungeon is selected by default')
ns.API=function() return API end
messages={}
ns.SunkenTemple.ReplanAndGo(); advance(.2)
assert(#submissions==0 and table.concat(messages,'\n'):find('No dungeon selected',1,true),
 'planning before a dungeon is selected fails closed with guidance')
assert(ns.SunkenTemple.SetDungeon('Sunken Temple'),'journal selection sets the dungeon')
ns.SunkenTemple.ReplanAndGo(); advance(.2)
assert(#submissions==1 and submissions[1][1].map==102,'manual start sends initial pickup')
assert(ns.AutoReplan and ns.AutoReplan.IsWatching(),'successful manual start enables automatic replan')
active={{questID=1000,isComplete=false}}
event('QUEST_ACCEPTED');event('QUEST_LOG_UPDATE');advance(1)
assert(#submissions==2 and #submissions[2]==2,'quest acceptance automatically routes both objective goals')
bag[301]=3;event('BAG_UPDATE_DELAYED');advance(1)
assert(#submissions==3 and #submissions[3]==1 and submissions[3][1].map==104,'bag progress removes the completed objective')
active[1].isComplete=true;event('QUEST_LOG_UPDATE');advance(1)
assert(#submissions==4 and submissions[4][1].map==102,'completion automatically routes hand-in')
active={};done[1000]=true;event('QUEST_TURNED_IN');advance(1)
assert(#submissions==5 and submissions[5][1].map==105,'turn-in unlocks and routes next chain pickup')
combat=true;event('PLAYER_REGEN_DISABLED');active={{questID=1001,isComplete=true}};event('QUEST_LOG_UPDATE');advance(2)
assert(#submissions==5,'combat defers replanning')
combat=false;event('PLAYER_REGEN_ENABLED');advance(1)
assert(#submissions==6 and submissions[6][1].map==105,'replanning resumes after combat')
owner='AnotherAddon';for _,f in ipairs(subscribers) do f({changed=true}) end
event('QUEST_LOG_UPDATE');advance(1)
assert(#submissions==6 and owner=='AnotherAddon','foreign journey is not replaced')
print('ok   full automatic quest progression, bag goals, combat and ownership')

-- Empty actionable frontiers clear stale guidance but stay subscribed for progress.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
local beforeEmpty=#submissions
active={{questID=1000,isComplete=false}};bag[301]=3;bag[302]=4
event('QUEST_ACCEPTED');advance(1)
assert(owner==nil and lastEnd=='cancelled','empty frontier clears our obsolete SPF route')
assert(ns.AutoReplan.IsWatching(),'empty frontier still watches for quest progress')
active[1].isComplete=true;event('QUEST_LOG_UPDATE');advance(1)
assert(#submissions==beforeEmpty+1 and submissions[#submissions][1].map==102,
    'later progress resumes after a locally emptied journey')
print('ok   empty frontiers clear stale guidance and resume on progress')

-- A turn-in that empties the frontier must drop the old priced plan too, so
-- the panel cannot keep showing its stale NEXT card beside the new DONE list.
active={};bag={};done={[1001]=true};owner=nil;lastEnd=nil
active={{questID=1000,isComplete=true}}
ns.SunkenTemple.ReplanAndGo();advance(.5)
assert(ns.SunkenTemple.lastPlan and ns.SunkenTemple.lastPlan.stops
    and #ns.SunkenTemple.lastPlan.stops==1 and owner=='DungeonPreflight',
    'ready hand-in is planned and sent')
local function completedHas(id)
    for _, q in ipairs((ns.SunkenTemple.lastActions or {}).completed or {}) do
        if q.id==id then return true end
    end
    return false
end
assert(ns.SunkenTemple.lastActions and not completedHas(1000),
    'the hand-in quest is not completed yet')
done[1000]=true;active={}
event('QUEST_TURNED_IN');advance(1)
assert(ns.SunkenTemple.lastPlan==nil,
    'emptying the frontier clears the old priced plan instead of leaving stale NEXT cards')
assert(owner==nil and ns.AutoReplan.IsWatching(),
    'the emptied journey is cleared while the watch stays armed')
local doneNames={}
for _, q in ipairs(ns.SunkenTemple.lastActions.completed or {}) do doneNames[q.id]=true end
assert(doneNames[1000], 'the turned-in quest is listed as DONE')
print('ok   emptied frontier drops the stale plan and lists the turn-in as DONE')

-- Panel preview without a running journey must still follow quest progress:
-- the preview watch updates DONE/NEXT without navigating or taking ownership.
local savedUI = ns.SunkenUI
local refreshed = 0
ns.SunkenUI = { IsOpen = function() return true end, Refresh = function() refreshed = refreshed + 1 end }
active={};bag={};done={[1001]=true};owner=nil;lastEnd=nil
ns.SunkenTemple.Cancel(); messages={}
active={{questID=1000,isComplete=true}}
ns.SunkenTemple.Begin('before', false); advance(.5)
assert(ns.SunkenTemple.lastPlan and #ns.SunkenTemple.lastPlan.stops==1 and owner==nil,
    'preview prices a hand-in plan without sending a journey')
local subsBeforePreview=#submissions
messages={}
done[1000]=true;active={}
event('QUEST_TURNED_IN');advance(1)
assert(owner==nil and #submissions==subsBeforePreview,
    'preview refresh never sends a PathLab goal')
assert(ns.SunkenTemple.lastPlan==nil and completedHas(1000),
    'preview refresh moves the turned-in step into DONE and drops its NEXT card')
assert(refreshed>0,'preview refresh redraws the open panel')
assert(not table.concat(messages,'\n'):find('No routeable quest steps',1,true),
    'silent preview refresh does not spam chat')
print('ok   panel preview follows quest progress without a running journey')

-- Preview progress that changes the stop list re-prices it silently and
-- still never takes over PathLab navigation.
active={};bag={};done={};owner=nil;lastEnd=nil
ns.SunkenTemple.Cancel(); messages={}
active={{questID=1000,isComplete=false}}
ns.SunkenTemple.Begin('before', false); advance(.5)
assert(ns.SunkenTemple.lastPlan and #ns.SunkenTemple.lastPlan.stops==2 and owner==nil,
    'preview plans both item goals without navigating')
refreshed=0; messages={}
bag[301]=3
event('BAG_UPDATE_DELAYED'); advance(1)
assert(owner==nil and #submissions==subsBeforePreview,
    'preview re-pricing never sends a PathLab goal')
assert(ns.SunkenTemple.lastPlan and #ns.SunkenTemple.lastPlan.stops==1
    and ns.SunkenTemple.lastPlan.stops[1].z==104,
    'preview re-prices the remaining objective after the bag update')
assert(not table.concat(messages,'\n'):find('planning',1,true),
    'preview re-pricing stays quiet in chat')
ns.SunkenUI = savedUI
print('ok   preview re-pricing follows changed stops without noise')

-- HUD-only preview (main panel closed): the HUD shows NEXT n/n for a priced
-- preview, so accepting/advancing a quest must move the plan even though the
-- panel was never opened. Regression: previewEligible used to require IsOpen().
active={};bag={};done={};owner=nil;lastEnd=nil
ns.SunkenTemple.Cancel(); messages={}
local savedUIclosed = ns.SunkenUI
local refreshedClosed = 0
ns.SunkenUI = { IsOpen = function() return false end, Refresh = function() refreshedClosed = refreshedClosed + 1 end }
active={{questID=1000,isComplete=false}}
ns.SunkenTemple.Begin('before', false); advance(.5)
assert(ns.SunkenTemple.lastPlan and #ns.SunkenTemple.lastPlan.stops==2,
    'HUD-only preview prices both item goals')
local subsClosed = #submissions
bag[301]=3
event('BAG_UPDATE_DELAYED'); advance(1)
assert(owner==nil and #submissions==subsClosed,
    'HUD-only preview refresh never sends a PathLab goal')
assert(refreshedClosed>0, 'HUD-only preview refreshes after quest progress with the panel closed')
assert(ns.SunkenTemple.lastPlan and #ns.SunkenTemple.lastPlan.stops==1
    and ns.SunkenTemple.lastPlan.stops[1].z==104,
    'HUD-only preview re-prices the remaining objective with the panel closed')
ns.SunkenTemple.Cancel(); messages={}
active={};bag={};done={}
active={{questID=1000,isComplete=false}}
ns.SunkenTemple.Begin('before', false); advance(.5)
local restoredPlan, restoredActions = ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions
assert(restoredPlan and restoredActions, 'preview plan built for restore test')
ns.SunkenTemple.Cancel()
ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions = restoredPlan, restoredActions
refreshedClosed = 0
ns.SunkenTemple.PreviewWatch()
advance(.5)
assert(refreshedClosed>0, 'PreviewWatch arms the preview and catches up a restored plan at login')
assert(owner==nil and #submissions==subsClosed, 'PreviewWatch never sends a PathLab goal')
ns.SunkenUI = savedUIclosed
print('ok   HUD-only preview follows quest progress with the panel closed (PreviewWatch)')

-- A turn-in whose completion flag settles just after the event must still
-- unlock the next chain step without another event or a manual replan.
active={};bag={};done={};owner=nil;lastEnd=nil
ns.SunkenTemple.Cancel()
active={{questID=1000,isComplete=true}}
ns.SunkenTemple.ReplanAndGo();advance(.5)
assert(#submissions>0 and submissions[#submissions][1].map==102,
    'running journey starts on the hand-in stop')
local beforeLag=#submissions
event('QUEST_TURNED_IN')
C_Timer.After(0.8,function() active={};done[1000]=true end)
advance(3)
assert(#submissions==beforeLag+1 and submissions[#submissions][1].map==105,
    'late-settling turn-in flag still unlocks and routes the next chain pickup')
print('ok   automatic replan catches a chain unlock that settles after the event')

-- Same lag for the panel preview watch (no journey running).
active={};bag={};done={};owner=nil;lastEnd=nil
ns.SunkenTemple.Cancel(); messages={}
local savedUI2 = ns.SunkenUI
ns.SunkenUI = { IsOpen = function() return true end, Refresh = function() end }
active={{questID=1000,isComplete=true}}
ns.SunkenTemple.Begin('before', false); advance(.5)
assert(ns.SunkenTemple.lastPlan and ns.SunkenTemple.lastPlan.stops[1].z==102 and owner==nil,
    'preview shows the hand-in step only')
local subsLagPreview=#submissions
event('QUEST_TURNED_IN')
C_Timer.After(0.8,function() active={};done[1000]=true end)
advance(3)
assert(owner==nil and #submissions==subsLagPreview,
    'preview refresh never sends a PathLab goal')
assert(ns.SunkenTemple.lastPlan and ns.SunkenTemple.lastPlan.stops[1].z==105,
    'preview catches the late-settling chain unlock and shows the new pickup')
ns.SunkenUI = savedUI2
print('ok   preview refresh catches a chain unlock that settles after the event')

-- Substeps of the current step that finished stay on step 1 as doneSubsteps
-- (the panel renders them greyed) while the remaining substep stays active.
ns.SunkenTemple.Cancel(); owner=nil; lastEnd=nil; done={}; active={}; bag={}; messages={}
local savedJournalSub=_G.ForeverDungeonJournal_NS
_G.ForeverDungeonJournal_NS={DB={['Sunken Temple']={quests={
 {id=4101,name='Alpha',faction='Alliance',requires=1,pickup='Giver',turnin='Giver'},
 {id=4102,name='Beta',faction='Alliance',requires=1,pickup='Giver',turnin='Giver'},
}}},QUEST_PREREQ_CHAINS={},QUEST_PREREQ_DETAILS={},
 QUEST_START_MAPS={
  [4101]={mapID=102,x=.3,y=.4,targetName='Giver'},
  [4102]={mapID=102,x=.3,y=.4,targetName='Giver'},
 },MAP_QUEST_PINS={}}
ns.SunkenTemple.Begin('before', false); advance(.5)
local multi=ns.SunkenTemple.lastPlan and ns.SunkenTemple.lastPlan.stops[1]
assert(multi and #multi.substeps==2 and #multi.actions==2,
    'two quests at one NPC form one stop with two substeps')
local savedUI3=ns.SunkenUI
ns.SunkenUI={IsOpen=function() return true end,Refresh=function() end}
active={{questID=4101,isComplete=false}}
event('QUEST_ACCEPTED'); advance(1)
ns.SunkenUI=savedUI3
local step1=ns.SunkenTemple.lastPlan and ns.SunkenTemple.lastPlan.stops[1]
assert(step1 and #step1.actions==1 and step1.actions[1]=='take Beta',
    'the accepted substep leaves the active action list')
assert(step1 and step1.doneSubsteps and #step1.doneSubsteps==1
    and step1.doneSubsteps[1].id==4101 and step1.doneSubsteps[1].kind=='take'
    and step1.doneSubsteps[1].label=='take Alpha',
    'the accepted substep is kept on the current step as a completed substep')
_G.ForeverDungeonJournal_NS=savedJournalSub
print('ok   completed substeps of the current step are kept as doneSubsteps')

-- Another addon takes ownership during the asynchronous estimate, before SPF
-- has dispatched its subscription callbacks.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
local beforeRace=#submissions
local estimate=API.Estimate
API.Estimate=function(...) owner='AnotherAddon';return estimate(...) end
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
event('QUEST_ACCEPTED');advance(1)
API.Estimate=estimate
assert(#submissions==beforeRace and owner=='AnotherAddon',
    'automatic send rechecks ownership at the end of pricing')
print('ok   an ownership change during pricing cannot be overwritten')

-- Start while the player is moving, then remain still. An automatic replan
-- priced while moving carries the new spot as its origin instead of failing.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
local beforeMove=#submissions
local playerXY=.1
C_Map.GetPlayerMapPosition=function() return {GetXY=function() return playerXY,.2 end} end
estimate=API.Estimate
API.Estimate=function(...) playerXY=.11;return estimate(...) end
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
event('QUEST_ACCEPTED');advance(2)
API.Estimate=estimate
assert(#submissions==beforeMove+1 and #submissions[#submissions]==2,
    'a position change during automatic pricing still sends the fresh route')
print('ok   moving during automatic pricing updates from the new position')

-- Ongoing movement during pricing must not exhaust retries or drop guidance:
-- automatic replans accept the spot the player is standing on when they finish.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
local beforeWalk=#submissions
estimate=API.Estimate
API.Estimate=function(...) playerXY=playerXY+.001;return estimate(...) end
active={{questID=1000,isComplete=false}};event('QUEST_ACCEPTED');advance(6)
API.Estimate=estimate
assert(owner=='DungeonPreflight' and ns.AutoReplan.IsWatching(),
    'movement during pricing does not suspend or cancel the journey')
assert(#submissions==beforeWalk+1, 'the updated route is sent once while moving')
print('ok   persistent movement during pricing still updates the journey')

-- Combat that begins while estimates are running must retry at regen.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
local beforeCombat=#submissions
estimate=API.Estimate
API.Estimate=function(...) if combat then return nil,'combat' end;return estimate(...) end
active={{questID=1000,isComplete=false}};event('QUEST_ACCEPTED')
combat=true;event('PLAYER_REGEN_DISABLED');advance(1)
assert(#submissions==beforeCombat,'combat prevents pricing')
combat=false;event('PLAYER_REGEN_ENABLED');advance(1);API.Estimate=estimate
assert(#submissions==beforeCombat+1,'after combat replan without another quest event')
print('ok   combat while pricing resumes automatically')

-- Combat begins inside the first SPF estimate, after the replan timer fired.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
beforeCombat=#submissions
estimate=API.Estimate
API.Estimate=function(...) combat=true;event('PLAYER_REGEN_DISABLED');return nil,'combat' end
active={{questID=1000,isComplete=false}};event('QUEST_ACCEPTED');advance(1)
assert(#submissions==beforeCombat and ns.AutoReplan.IsWatching(),'async combat does not send')
API.Estimate=estimate;combat=false;event('PLAYER_REGEN_ENABLED');advance(1)
assert(#submissions==beforeCombat+1,'async combat failure retries at regen')
print('ok   combat starting during estimates retries at regen')

-- Combat begins only after the last estimate, before final dispatch.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
beforeCombat=#submissions
estimate=API.Estimate
API.Estimate=function(...) local x=estimate(...);combat=true;event('PLAYER_REGEN_DISABLED');return x end
active={{questID=1000,isComplete=false}};event('QUEST_ACCEPTED');advance(1)
API.Estimate=estimate;combat=false;event('PLAYER_REGEN_ENABLED');advance(1)
assert(#submissions==beforeCombat+1,'combat at dispatch must retry on regen')
print('ok   combat starting before dispatch retries at regen')

-- Clearing during the first pricing tick prevents a later asynchronous send.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
local beforeCancel=#submissions
estimate=API.Estimate
API.Estimate=function(...) ns.SunkenTemple.Cancel();return estimate(...) end
active={{questID=1000,isComplete=false}};event('QUEST_ACCEPTED');advance(1)
API.Estimate=estimate
assert(#submissions==beforeCancel and not ns.AutoReplan.IsWatching(),
    'cancelling while pricing prevents the queued send')
print('ok   cancel during pricing prevents a later send')

-- A paused SPF route belongs to the player even though DungeonPreflight owns it.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
local beforePause=#submissions
API.Guidance=function() return nil,'paused' end
active={{questID=1000,isComplete=false}};event('QUEST_ACCEPTED');advance(1)
assert(#submissions==beforePause,'a paused SPF journey must not be resumed by automatic replanning')
API.Guidance=nil
print('ok   paused guidance is not automatically replaced')

-- Relevant state changes during pricing invalidate the result; retry the
-- current snapshot rather than leaving the previous pickup route in place.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
local beforeRaceState=#submissions
estimate=API.Estimate
local changed=false
API.Estimate=function(...)
 if not changed then bag[301]=3;changed=true;event('BAG_UPDATE_DELAYED') end
 return estimate(...)
end
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
event('QUEST_ACCEPTED');advance(2);API.Estimate=estimate
assert(#submissions==beforeRaceState+1 and #submissions[#submissions]==1
 and submissions[#submissions][1].map==104,'state changes during pricing must retry a fresh plan')
print('ok   changed quest state during pricing triggers a fresh plan')

-- State can settle after the initial debounce without emitting a further event;
-- the final snapshot check must itself schedule a new attempt.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
beforeRaceState=#submissions;estimate=API.Estimate;changed=false
API.Estimate=function(...) if not changed then bag[301]=3;changed=true end;return estimate(...) end
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
event('QUEST_ACCEPTED');advance(2);API.Estimate=estimate
assert(#submissions==beforeRaceState+1 and #submissions[#submissions]==1,
    'a stale final snapshot triggers retry even without a second event')
print('ok   stale result itself triggers a fresh plan')

-- Starting another addon while pricing, then cancelling it, must not allow the
-- old job to resume based on stale ownership evidence.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
local beforeHandoff=#submissions;estimate=API.Estimate;changed=false
API.Estimate=function(...)
 if not changed then
  changed=true;owner='AnotherAddon';lastEnd='replaced'
  local copy={};for i,v in ipairs(subscribers) do copy[i]=v end
  for _,f in ipairs(copy) do f({changed=true}) end
  owner=nil
 end
 return estimate(...)
end
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
event('QUEST_ACCEPTED');advance(2);API.Estimate=estimate
assert(#submissions==beforeHandoff and not ns.AutoReplan.IsWatching(),
 'loss of ownership during pricing invalidates the job even if the new route later ends')
print('ok   ownership loss cancels in-flight pricing')

-- When SPF reports temporary loading while pricing, defer instead of losing
-- the quest event or replacing guidance of an unknown owner.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
local beforeLoading=#submissions;estimate=API.Estimate
local current=API.CurrentStop;changed=false;local loading=false
API.CurrentStop=function(who) if loading then return nil,'loading' end return current(who) end
API.Estimate=function(...)
 if not changed then loading=true;changed=true;C_Timer.After(.2,function() loading=false end) end
 return estimate(...)
end
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
event('QUEST_ACCEPTED');advance(2);API.Estimate=estimate;API.CurrentStop=current
assert(#submissions==beforeLoading+1,'temporary SPF loading during dispatch must retry safely')
print('ok   SPF loading during pricing retries safely')

-- Empty frontier discovered while SPF is loading must also retry clearing.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
current=API.CurrentStop;local reads=0
API.CurrentStop=function(who)
 reads=reads+1
 if reads==2 then return nil,'loading' end
 return current(who)
end
active={{questID=1000,isComplete=false}};bag[301]=3;bag[302]=4
event('QUEST_ACCEPTED');advance(2);API.CurrentStop=current
assert(owner==nil,'empty stale journey is eventually cleared after loading')
print('ok   empty frontier during SPF loading retries the clear')

-- Changes to details relevant to a remaining stop must update SPF even if
-- the destination coordinates and quest IDs remain identical.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
event('QUEST_ACCEPTED');advance(1)
local beforeDetail=#submissions
_G.ForeverDungeonJournal_NS.QUEST_PREREQ_DETAILS[1000].routeGoals[1].spot.detail='Bring a tool'
event('QUEST_LOG_UPDATE');advance(1)
assert(#submissions==beforeDetail+1 and submissions[#submissions][1].tooltip:find('Bring a tool',1,true),
 'updated journal objective details must refresh the route tooltip')
print('ok   journal objective details reach SPF and invalidate stale plans')

-- When a quest is discovered to be complete at replan time, SPF must suppress
-- the game's original quest marker at the hand-in, including before phase.
active[1].isComplete=true;event('QUEST_LOG_UPDATE');advance(1)
local handed=submissions[#submissions][1]
assert(handed.handins and handed.handins[1]==1000,
 'pre-dungeon hand-ins must carry SPF handins metadata')
print('ok   pre-dungeon hand-ins carry SPF hand-in metadata')

-- Whole-chain planning keeps dependencies but shows future known outside steps
-- without claiming locked pickups are currently available.
local full=assert(ns.SunkenTemple.Read())
local snapshot=assert(ns.CharacterState.Read(full))
local tour=assert(ns.ChainPlanner.Forecast(full,'before',snapshot))
assert(type(tour.steps)=='table' and #tour.steps>=2,'forecast contains current and later chain steps')
local future=false
for _,step in ipairs(tour.steps) do if step.id==1001 and step.kind=='take' and step.future then future=true end end
assert(future,'locked subsequent pickup is shown as a future step')
print('ok   full chain forecast includes locked future steps')

-- Preview should actually expose the forecast, not bury it in a pure helper.
ns.SunkenTemple.Cancel()
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
messages={};SlashCmdList.DUNGEONPREFLIGHT('st');advance(1)
local preview=table.concat(messages,'\n')
assert(preview:find('Future',1,true) and preview:find('Destination',1,true),
 'preview must show future chain steps and mark them as not yet available')
print('ok   preview exposes future chain steps')

local protected=_G.ForeverDungeonJournal_NS.DB['Sunken Temple'].quests[1]
protected.classOnly='MAGE'
messages={};SlashCmdList.DUNGEONPREFLIGHT('st');advance(1)
assert(not table.concat(messages,'\n'):find('Future (locked): take First',1,true),
 'preview must not advertise prerequisites for a quest unavailable to the character')
protected.classOnly=nil
print('ok   forecast does not leak another class chain')

-- SPF documents "paused" both when the player paused guidance and while a
-- held objective area is being worked. The latter must not disable updating.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
event('QUEST_ACCEPTED');advance(1)
local beforeHeld=#submissions
API.Guidance=function() return nil,'paused' end
API.Journey=function() return {owner='DungeonPreflight',guided=true} end
bag[301]=3;event('BAG_UPDATE_DELAYED');advance(1)
assert(#submissions==beforeHeld+1 and submissions[#submissions][1].map==104,
 'automatic updates continue while an objective area is held')
API.Guidance=nil;API.Journey=nil
print('ok   held objective guidance pause still permits progress updates')

active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
API.Guidance=function() return nil,'paused' end
API.Journey=function() return {owner='DungeonPreflight',guided=false} end
local beforeUserPause=#submissions
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
event('QUEST_ACCEPTED');advance(1)
assert(#submissions==beforeUserPause and not ns.AutoReplan.IsWatching(),
 'the documented user guidance toggle must stop auto replanning')
API.Guidance=nil;API.Journey=nil
print('ok   player-paused guidance stays paused')

-- Starting while outside combat on a taxi/loading screen can succeed after
-- the user lands, without a second manual click.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
local posReader=C_Map.GetPlayerMapPosition
local beforeLanding=#submissions
C_Map.GetPlayerMapPosition=function() return nil end
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
event('QUEST_ACCEPTED');advance(1)
C_Map.GetPlayerMapPosition=posReader
event('PLAYER_ENTERING_WORLD');advance(1)
assert(#submissions==beforeLanding+1,'unavailable position resumes after landing/world load')
print('ok   world transition retries unavailable position')

-- Failed automatic updates should surface why they stopped, not leave a
-- misleading old route alive with no future retry.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
estimate=API.Estimate
API.Estimate=function() return nil,'invalid' end
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
event('QUEST_ACCEPTED');advance(1);API.Estimate=estimate
assert(not ns.AutoReplan.IsWatching() and ns.AutoReplan.LastSuspension(),
 'permanent SPF failure must visibly suspend the update')
print('ok   permanent pricing failures suspend visibly')

-- If the initial route is sent just before SPF finishes loading, the watch is
-- still legitimately ours and should replan when SPF becomes ready.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
local savedNavigate, savedCurrent=API.NavigateRoute,API.CurrentStop
local initiallyLoading=true
API.NavigateRoute=function(...) local ok=savedNavigate(...);initiallyLoading=true;return ok end
API.CurrentStop=function(who) if initiallyLoading then return nil,'loading' end return savedCurrent(who) end
ns.SunkenTemple.ReplanAndGo();advance(.2)
assert(ns.AutoReplan.IsWatching(),'accepted SPF route arms watch while ownership read loads')
initiallyLoading=false
local loadedCount=#submissions
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
event('QUEST_ACCEPTED');advance(1)
assert(#submissions==loadedCount+1,'watch started during SPF loading follows progress')
API.NavigateRoute=savedNavigate;API.CurrentStop=savedCurrent
print('ok   accepted route while ownership loads resumes progress')

-- A loading/invalidating snapshot is not the same as an unchanged plan.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
local availableFDJ=_G.ForeverDungeonJournal_NS
_G.ForeverDungeonJournal_NS=nil
event('QUEST_LOG_UPDATE');advance(1)
assert(not ns.AutoReplan.IsWatching() and ns.AutoReplan.LastSuspension(),
 'loss of journal data must suspend and report, not keep outdated guidance silently')
_G.ForeverDungeonJournal_NS=availableFDJ
print('ok   unavailable journal suspends stale auto routing')

-- Empty-frontier cancellation should not repeatedly fire for unrelated bag
-- updates and manufacture an apparent loop in the player's chat.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
active={{questID=1000,isComplete=false}};bag[301]=3;bag[302]=4
event('QUEST_ACCEPTED');advance(1)
messages={}
event('BAG_UPDATE_DELAYED');advance(1)
assert(not table.concat(messages,'\n'):find('No routeable quest steps',1,true),
 'unchanged empty frontier is not recalculated repeatedly')
print('ok   unchanged empty frontier is deduplicated')

-- Empty frontier cancellation is owned by DungeonPreflight, but if the player
-- starts and later cancels a different journey we must relinquish control.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
active={{questID=1000,isComplete=false}};bag[301]=3;bag[302]=4
event('QUEST_ACCEPTED');advance(1)
assert(ns.AutoReplan.IsWatching() and owner==nil,'empty watch remains armed')
owner='AnotherAddon';local callbacks={};for i,v in ipairs(subscribers) do callbacks[i]=v end
for _,f in ipairs(callbacks) do f({started=true}) end
owner=nil
active[1].isComplete=true;local beforeForeign=#submissions
event('QUEST_LOG_UPDATE');advance(1)
assert(#submissions==beforeForeign and not ns.AutoReplan.IsWatching(),
 'empty watch relinquishes control after another addon takes over')
print('ok   empty watch relinquishes ownership to a foreign journey')

-- Empty -> foreign start and clear in one frame can be collapsed by SPF's
-- once-per-frame subscription. Any intervening start must relinquish control.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
active={{questID=1000,isComplete=false}};bag[301]=3;bag[302]=4
event('QUEST_ACCEPTED');advance(1)
callbacks={};for i,v in ipairs(subscribers) do callbacks[i]=v end
for _,f in ipairs(callbacks) do f({started=true,ended=true}) end
active[1].isComplete=true;beforeForeign=#submissions
event('QUEST_LOG_UPDATE');advance(1)
assert(#submissions==beforeForeign and not ns.AutoReplan.IsWatching(),
 'coalesced foreign start and clear disables an empty watch')
print('ok   coalesced foreign journey cannot be overwritten')

-- After DungeonPreflight replaces an empty frontier, SPF can coalesce its own start
-- and the following arrival. It must not be mistaken for another addon.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
active={{questID=1000,isComplete=false}};bag[301]=3;bag[302]=4
event('QUEST_ACCEPTED');advance(1)
active[1].isComplete=true;event('QUEST_LOG_UPDATE');advance(1)
assert(owner=='DungeonPreflight' and ns.AutoReplan.IsWatching(),'journey resumed')
owner=nil;lastEnd='arrived'
callbacks={};for i,v in ipairs(subscribers) do callbacks[i]=v end
for _,f in ipairs(callbacks) do f({started=true,ended=true}) end
assert(ns.AutoReplan.IsWatching(),'a coalesced own start and natural arrival must stay watched')
print('ok   coalesced own arrival remains watched')

-- Some SPF versions may accept the route but expose no current stop until
-- a later frame. A callback immediately after the send must count as ours.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
active={{questID=1000,isComplete=false}};bag[301]=3;bag[302]=4
event('QUEST_ACCEPTED');advance(1)
savedNavigate,savedCurrent=API.NavigateRoute,API.CurrentStop
local hidden=false
API.NavigateRoute=function(...) local ok=savedNavigate(...);hidden=true;return ok end
API.CurrentStop=function(who) if hidden then return nil,'loading' end;return savedCurrent(who) end
active[1].isComplete=true;event('QUEST_LOG_UPDATE');advance(1)
assert(ns.AutoReplan.IsWatching(),'accepted send remains watched while SPF settles')
hidden=false;API.NavigateRoute=savedNavigate;API.CurrentStop=savedCurrent
assert(ns.AutoReplan.CanSend(),'ownership is established after SPF settles')
print('ok   successful send survives delayed ownership visibility')

-- When SPF accepts a new journey and finishes it before its stop becomes
-- observable, a stale "empty" marker must not misclassify that own start.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
active={{questID=1000,isComplete=false}};bag[301]=3;bag[302]=4
event('QUEST_ACCEPTED');advance(1)
savedNavigate,savedCurrent=API.NavigateRoute,API.CurrentStop;hidden=false
API.NavigateRoute=function(...) local ok=savedNavigate(...);hidden=true;return ok end
API.CurrentStop=function(who) if hidden then return nil,'loading' end;return savedCurrent(who) end
active[1].isComplete=true;event('QUEST_LOG_UPDATE');advance(1)
hidden=false;owner=nil;lastEnd='arrived'
callbacks={};for i,v in ipairs(subscribers) do callbacks[i]=v end
for _,f in ipairs(callbacks) do f({started=true,ended=true}) end
assert(ns.AutoReplan.IsWatching(),'accepted own route should survive arrival while delayed')
API.NavigateRoute=savedNavigate;API.CurrentStop=savedCurrent
print('ok   delayed own start and arrival remains watched')

-- If navigation hands off before SPF's subscribe callback arrives, a failed
-- ownership check must not leave the previous watcher armed indefinitely.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
estimate=API.Estimate
API.Estimate=function(...) owner='AnotherAddon';return estimate(...) end
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
event('QUEST_ACCEPTED');advance(1);API.Estimate=estimate
assert(not ns.AutoReplan.IsWatching() and owner=='AnotherAddon',
 'loss detected at send must stop the watch without waiting for SPF notification')
print('ok   send-time ownership loss stops the watch immediately')

-- Empty stale guidance must not continue after a permanent replan failure.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
estimate=API.Estimate;API.Estimate=function() return nil,'invalid' end
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
event('QUEST_ACCEPTED');advance(1);API.Estimate=estimate
assert(owner==nil and not ns.AutoReplan.IsWatching(),
 'stale DungeonPreflight guidance must be cleared on a permanent planning failure')
print('ok   permanent failure clears obsolete own guidance')

active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
estimate=API.Estimate
local beforeMovingGuidance=#submissions
API.Estimate=function(...) playerXY=playerXY+.001;return estimate(...) end
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
event('QUEST_ACCEPTED');advance(6);API.Estimate=estimate
assert(owner=='DungeonPreflight' and ns.AutoReplan.IsWatching()
    and #submissions==beforeMovingGuidance+1,
 'movement during pricing keeps the updated own guidance instead of cancelling it')
print('ok   movement during pricing keeps updated guidance')

-- Preview does not take control; a route already started should keep updating.
active={};done[1000]=nil;done[1001]=nil;owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
assert(ns.AutoReplan.IsWatching(),'manual journey is watched')
SlashCmdList.DUNGEONPREFLIGHT('st');advance(.2)
assert(ns.AutoReplan.IsWatching(),'a read-only preview does not stop automatic replanning')
local beforePreview=#submissions
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
event('QUEST_ACCEPTED');advance(1)
assert(#submissions==beforePreview+1,'after preview, actual quest progress updates the journey')
print('ok   preview does not disable an active auto journey')

-- "Go" through the slash path during an active watch should not be able to
-- submit a stale saved preview that SPF has already advanced past.
local beforeGo=#submissions
SlashCmdList.DUNGEONPREFLIGHT('go');advance(.2)
assert(#submissions==beforeGo and ns.AutoReplan.IsWatching(),
 'repeated go must not restart an active journey from an old preview')
print('ok   repeated go does not rewind the active journey')

-- "Go pickups" is intentionally re-price-and-send. When the phase and
-- action set are already active, do not rewind SPF's progress either.
beforeGo=#submissions
ns.SunkenTemple.ReplanAndGo();advance(.2)
assert(#submissions==beforeGo and ns.AutoReplan.IsWatching(),
 'repeated Go pickups must not rewind the current journey')
print('ok   repeated Go pickups does not rewind the active journey')

local apiCurrent=API.CurrentStop
API.CurrentStop=function() error('temporarily unavailable') end
local ok=pcall(ns.SunkenTemple.ReplanAndGo)
API.CurrentStop=apiCurrent
assert(ok and ns.AutoReplan.IsWatching(),'unavailable ownership check must not crash or reset the watch')
print('ok   unavailable duplicate-start check is safe')

-- Starting while nothing is routable must still watch for manual progress.
ns.SunkenTemple.Cancel(); owner=nil;lastEnd=nil;done={};active={}
local oldMaps=_G.ForeverDungeonJournal_NS.QUEST_START_MAPS
_G.ForeverDungeonJournal_NS.QUEST_START_MAPS={}
ns.SunkenTemple.ReplanAndGo();advance(.2)
assert(ns.AutoReplan.IsWatching(), 'empty initial frontier must keep watching for quest progress')
_G.ForeverDungeonJournal_NS.QUEST_START_MAPS=oldMaps
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
local beforeResume=#submissions
event('QUEST_ACCEPTED');advance(1)
assert(#submissions==beforeResume+1 and owner=='DungeonPreflight',
 'after manually advancing an initially empty frontier, resume guidance')
print('ok   empty initial frontier starts an event-driven watch')

-- Empty-start must not replace an unrelated route, including a foreign route
-- which both starts and ends before SPF's coalesced notification is delivered.
ns.SunkenTemple.Cancel();owner='AnotherAddon';lastEnd=nil;active={};done={}
_G.ForeverDungeonJournal_NS.QUEST_START_MAPS={}
ns.SunkenTemple.ReplanAndGo();advance(.2)
assert(not ns.AutoReplan.IsWatching() and owner=='AnotherAddon',
 'initial empty state must not watch over a foreign journey')
owner=nil;lastEnd=nil
ns.SunkenTemple.ReplanAndGo();advance(.2)
assert(ns.AutoReplan.IsWatching(),'initial empty watch starts once SPF is idle')
callbacks={};for i,v in ipairs(subscribers) do callbacks[i]=v end
for _,f in ipairs(callbacks) do f({started=true,ended=true}) end
assert(not ns.AutoReplan.IsWatching(), 'coalesced foreign journey ends the empty watch')
_G.ForeverDungeonJournal_NS.QUEST_START_MAPS=oldMaps
print('ok   initially empty watch respects foreign journey ownership')

-- Repeated empty planning retains the original watch and must not adopt a
-- foreign journey that began in the meantime.
ns.SunkenTemple.Cancel();owner=nil;lastEnd=nil;active={};done={}
_G.ForeverDungeonJournal_NS.QUEST_START_MAPS={}
ns.SunkenTemple.ReplanAndGo();advance(.2)
assert(ns.AutoReplan.IsWatching(),'empty watch is armed')
API.CurrentStop=function() return nil,'loading' end
ns.SunkenTemple.ReplanAndGo();advance(.2)
API.CurrentStop=apiCurrent
assert(ns.AutoReplan.IsWatching(), 'loading ownership during repeated Go preserves the watch')
ns.SunkenTemple.Cancel();_G.ForeverDungeonJournal_NS.QUEST_START_MAPS=oldMaps
print('ok   repeated Go during SPF loading preserves empty watch')

ns.SunkenTemple.Cancel();owner=nil;lastEnd=nil;active={};done={}
_G.ForeverDungeonJournal_NS.QUEST_START_MAPS={}
ns.SunkenTemple.ReplanAndGo();advance(.2)
API.CurrentStop=function() return nil,'loading' end
ns.SunkenTemple.ReplanAndGo();advance(.2)
API.CurrentStop=apiCurrent
_G.ForeverDungeonJournal_NS.QUEST_START_MAPS=oldMaps
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
beforeResume=#submissions;event('QUEST_ACCEPTED');advance(1)
assert(#submissions==beforeResume+1 and owner=='DungeonPreflight',
 'repeated Go during loading must preserve ability to resume after progress')
print('ok   repeated Go during loading still resumes progress')

ns.SunkenTemple.Cancel();owner='DungeonPreflight';lastEnd=nil;active={};done={}
_G.ForeverDungeonJournal_NS.QUEST_START_MAPS={}
ns.SunkenTemple.ReplanAndGo();advance(.2)
assert(not ns.AutoReplan.IsWatching() and owner=='DungeonPreflight',
 'initial empty start cannot adopt an existing own route it did not clear')
_G.ForeverDungeonJournal_NS.QUEST_START_MAPS=oldMaps
print('ok   empty start does not adopt an old own route')

-- A previous cancelled route can be in SPF's history when the player starts
-- a new empty watch. Repeated unrelated log events must not erase that watch.
ns.SunkenTemple.Cancel();owner=nil;lastEnd='cancelled';active={};done={}
_G.ForeverDungeonJournal_NS.QUEST_START_MAPS={}
ns.SunkenTemple.ReplanAndGo();advance(.2)
assert(ns.AutoReplan.IsWatching(), 'empty watch can start after historical cancellation')
event('QUEST_LOG_UPDATE');advance(1)
event('QUEST_LOG_UPDATE');advance(1)
assert(ns.AutoReplan.IsWatching(), 'historical cancellation must not be mistaken for a new cancellation')
_G.ForeverDungeonJournal_NS.QUEST_START_MAPS=oldMaps
print('ok   historical cancellation does not cancel a new empty watch')

ns.SunkenTemple.Cancel();owner=nil;lastEnd='cancelled';endedAt=clock;active={};done={}
_G.ForeverDungeonJournal_NS.QUEST_START_MAPS={}
ns.SunkenTemple.ReplanAndGo();advance(.2)
event('QUEST_LOG_UPDATE');advance(1)
_G.ForeverDungeonJournal_NS.QUEST_START_MAPS=oldMaps
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
beforeResume=#submissions;event('QUEST_ACCEPTED');advance(1)
assert(#submissions==beforeResume+1 and owner=='DungeonPreflight',
 'new empty watch after historical cancellation must resume on progress')
print('ok   historical cancellation does not block resuming guidance')

ns.SunkenTemple.Cancel();owner=nil;lastEnd='cancelled';endedAt=clock;active={};done={}
_G.ForeverDungeonJournal_NS.QUEST_START_MAPS={}
ns.SunkenTemple.ReplanAndGo();advance(.2)
event('QUEST_LOG_UPDATE');advance(1)
active={{questID=1000,isComplete=false}};bag[301]=0;bag[302]=0
beforeResume=#submissions;event('QUEST_ACCEPTED');advance(1)
assert(#submissions==beforeResume+1 and owner=='DungeonPreflight',
 'empty watch stays resumable even when the unresolved pickup remains unresolved')
_G.ForeverDungeonJournal_NS.QUEST_START_MAPS=oldMaps
print('ok   repeated empty frontier remains resumable')

-- End-to-end choice pipeline: no SPF tour may demand both alternatives, but
-- accepting either should immediately advance that branch's objective.
ns.SunkenTemple.Cancel();owner=nil;lastEnd=nil;done={};active={};bag={}
local savedJournal=_G.ForeverDungeonJournal_NS
_G.ForeverDungeonJournal_NS={DB={['Sunken Temple']={quests={
 {id=2003,name='Final',faction='Alliance',requires=1,pickup='Final Giver',turnin='Final Giver'},
}}},QUEST_PREREQ_CHAINS={[2003]={
 {id=2001,name='Option A',choice='pick'}, {id=2002,name='Option B',choice='pick'},
}},QUEST_PREREQ_DETAILS={
 [2001]={requires=1,pickup='Giver A',turnin='Giver A',
    routeGoals={{401,1,spot={mapID=106,x=.4,y=.5,label='Branch A goal'}}}},
 [2002]={requires=1,pickup='Giver B',turnin='Giver B'},
},QUEST_START_MAPS={
 [2001]={mapID=102,x=.3,y=.4,targetName='Giver A'},
 [2002]={mapID=103,x=.4,y=.5,targetName='Giver B'},
 [2003]={mapID=105,x=.8,y=.9,targetName='Final Giver'},
},MAP_QUEST_PINS={}}
beforeResume=#submissions
ns.SunkenTemple.ReplanAndGo();advance(.2)
assert(#submissions==beforeResume and ns.AutoReplan.IsWatching(),
 'initial choice presents options without sending both stops')
active={{questID=2001,isComplete=false}};event('QUEST_ACCEPTED');advance(1)
assert(#submissions==beforeResume+1 and submissions[#submissions][1].map==106,
 'accepting one choice automatically routes that branch objective')
ns.SunkenTemple.Cancel();_G.ForeverDungeonJournal_NS=savedJournal
print('ok   journal choice flows through initial empty watch and SPF')

-- Item pseudo-step is an acquisition gate, not a quest. Once the item is in
-- the player's bags the explicitly mapped follow-up can be offered.
ns.SunkenTemple.Cancel();owner=nil;lastEnd=nil;done={};active={};bag={}
_G.ForeverDungeonJournal_NS={DB={['Sunken Temple']={quests={
 {id=3002,name='Item followup',faction='Alliance',requires=1,pickup='Giver',turnin='Giver'},
}}},QUEST_PREREQ_CHAINS={[3002]={{id=3001001,name='Quest token',itemStep=true}}},
QUEST_PREREQ_DETAILS={[3001001]={startItem={777,'Quest token',1},pickup='Token'}},
QUEST_START_MAPS={[3002]={mapID=105,x=.8,y=.9,targetName='Giver'}},MAP_QUEST_PINS={}}
beforeResume=#submissions
ns.SunkenTemple.ReplanAndGo();advance(.2)
assert(ns.AutoReplan.IsWatching() and #submissions==beforeResume,
 'missing required item blocks followup while keeping the watch')
bag[777]=1;event('BAG_UPDATE_DELAYED');advance(1)
assert(#submissions==beforeResume+1 and submissions[#submissions][1].map==105,
 'acquiring the journal item automatically unlocks its mapped followup')
ns.SunkenTemple.Cancel();_G.ForeverDungeonJournal_NS=savedJournal
print('ok   item acquisition unlocks a journal prerequisite')

-- Go pickups reuses an existing priced plan near its origin (no SPF
-- recomputation); moving away from the origin forces a fresh computation.
_G.ForeverDungeonJournal_NS=savedJournal
ns.SunkenTemple.Cancel();owner=nil;lastEnd=nil;done={};active={};bag={}
local estimateCalls=0
local origEstimate=API.Estimate
API.Estimate=function(...) estimateCalls=estimateCalls+1; return origEstimate(...) end
ns.SunkenTemple.Begin('before', false);advance(.5)
assert(ns.SunkenTemple.lastPlan,'preview priced a plan')
local pricedEstimates=estimateCalls
assert(pricedEstimates>0,'preview priced via SPF estimates')
local subsBefore=#submissions
ns.SunkenTemple.ReplanAndGo();advance(.2)
assert(#submissions==subsBefore+1,'Go near the origin sends the existing plan')
assert(estimateCalls==pricedEstimates,'Go near the origin does not recompute estimates')
owner=nil;lastEnd='done';endedAt=clock
local px,py=.9,.9
C_Map.GetPlayerMapPosition=function() return {GetXY=function() return px,py end} end
ns.SunkenTemple.ReplanAndGo();advance(.5)
assert(estimateCalls>pricedEstimates,'Go far from the origin recomputes the route')
assert(#submissions==subsBefore+2,'recomputed Go sends a fresh journey')
print('ok   Go pickups reuses a nearby priced plan and recomputes only after moving away')

-- Priced state persists in SavedVariables: after a reload the panel can
-- restore the plan (SPF resumes its own journey independently).
_G.DungeonPreflightDB={}
ns.SunkenTemple.Cancel();owner=nil;lastEnd=nil;done={};active={};bag={}
px,py=.1,.2
ns.SunkenTemple.Begin('before', false);advance(.5)
assert(ns.SunkenTemple.lastPlan and charSlot()
  and charSlot().plan==ns.SunkenTemple.lastPlan,
  'priced plan is persisted to SavedVariables')
local savedPlan=ns.SunkenTemple.lastPlan
ns.SunkenTemple.lastPlan=nil;ns.SunkenTemple.lastActions=nil;ns.SunkenTemple.lastForecast=nil
ns.SunkenTemple.RestoreSaved()
assert(ns.SunkenTemple.lastPlan==savedPlan,'saved plan restored after reload')
print('ok   priced plan persists across reloads and restores')

-- A running journey is NOT resumed automatically after /reload or relog
-- (P13 approved): saved journeyActive/journeyGoal markers are ignored. The
-- panel restores a safe preview and the player presses Go pickups manually;
-- a preview plan has no marker and is never auto-sent either.
_G.DungeonPreflightDB={}
ns.AutoReplan.Stop()
ns.SunkenTemple.Cancel(); owner=nil; lastEnd=nil; done={}; active={}; bag={}; px,py=.1,.2
active={{questID=1000,isComplete=false}}
ns.SunkenTemple.Begin('before', false); advance(.5)
assert(charSlot() and charSlot().v==2 and not charSlot().journeyActive,
    'preview plan is saved in the own slot without a journey marker')
assert(ns.SunkenTemple.AutoResume==nil, 'automatic journey resume is removed')
ns.SunkenTemple.ReplanAndGo(); advance(.3)
assert(owner=='DungeonPreflight' and charSlot().journeyActive==nil,
    'sending a journey persists the preview without journeyActive/journeyGoal markers')
assert(charSlot().journeyGoal==nil and charSlot().journeyCharacter==nil,
    'no persisted goal identity or owner fields are written')
local reloadSaved = charSlot()
local reloadSubs = #submissions
-- simulate /reload: in-memory journey, watch and plan are gone, saved file stays
ns.AutoReplan.Stop(); owner=nil; lastEnd=nil
ns.SunkenTemple.lastPlan=nil; ns.SunkenTemple.lastActions=nil
ns.SunkenTemple.lastForecast=nil; ns.SunkenTemple.lastHearth=nil
setSlotRecord(reloadSaved)
ns.SunkenTemple.RestoreSaved()
assert(ns.SunkenTemple.lastPlan, 'saved preview restored after reload')
advance(3)
assert(#submissions==reloadSubs and owner==nil and not ns.AutoReplan.IsWatching(),
    'reload never auto-sends or re-arms the watch without a manual Go')
assert(charSlot() and charSlot().journeyActive==nil,
    'reload keeps the saved record preview-only')
-- player presses Go pickups manually
ns.SunkenTemple.ReplanAndGo(); advance(1)
assert(#submissions==reloadSubs+1 and owner=='DungeonPreflight',
    'manual Go pickups after reload sends the journey')
assert(ns.AutoReplan.IsWatching(), 'manual Go re-arms auto-replan')
assert(charSlot() and charSlot().journeyActive==nil and charSlot().journeyGoal==nil,
    'markers stay absent after a manual journey start')
-- journey end writes no marker either
for _,f in ipairs(subscribers) do f({ended=true}) end
assert(charSlot() and charSlot().journeyActive==nil,
    'ended journey writes no resume marker')
ns.AutoReplan.Stop()
print('ok   no auto-resume after reload: preview restored, manual Go starts, markers inert')

-- Accepted-quest gating: Send forwards pickup acceptIDs (hand-ins stay
-- arrival-driven), legacy plans derive them from substeps, and a partial
-- grouped-pickup acceptance/replan keeps the pending pickup first instead of
-- letting AutoReplan jump to an objective elsewhere.
do
    local savedGateJournal = _G.ForeverDungeonJournal_NS
    local savedGateNav, savedGateCurrent = API.NavigateRoute, API.CurrentStop
    ns.SunkenTemple.Cancel(); ns.AutoReplan.Stop(); owner=nil; lastEnd=nil; done={}; active={}; bag={}; messages={}
    _G.DungeonPreflightDB={}
    _G.ForeverDungeonJournal_NS={DB={['Sunken Temple']={quests={
        {id=4101,name='Alpha',faction='Alliance',requires=1,pickup='Giver M',turnin='Giver M'},
        {id=4102,name='Beta',faction='Alliance',requires=1,pickup='Giver M',turnin='Giver M'},
        {id=4103,name='Ready Handin',faction='Alliance',requires=1,pickup='Giver H',turnin='Giver H'},
    }}},QUEST_PREREQ_CHAINS={},QUEST_PREREQ_DETAILS={
        [4101]={name='Alpha',requires=1,pickup='Giver M',turnin='Giver M',
            routeGoals={{301,1,spot={mapID=106,x=.5,y=.5,label='Alpha objective'}}}},
    },QUEST_START_MAPS={
        [4101]={mapID=102,x=.3,y=.4,targetName='Giver M'},
        [4102]={mapID=102,x=.3,y=.4,targetName='Giver M'},
        [4103]={mapID=104,x=.6,y=.7,targetName='Giver H'},
    },MAP_QUEST_PINS={}}
    local currentStops
    API.NavigateRoute=function(who, stops)
        currentStops=stops
        return savedGateNav(who, stops)
    end
    API.CurrentStop=function(who)
        if owner==who then
            return {index=1,total=currentStops and #currentStops or 1,
                stop=currentStops and currentStops[1] or nil}
        end
        return nil,'none'
    end
    active={{questID=4103,isComplete=true}}
    local beforeGate=#submissions
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    assert(owner=='DungeonPreflight' and #submissions==beforeGate+1,
        'gated pickup + handin journey starts in one send')
    local firstSend=submissions[#submissions]
    local byMap={}
    for _,stop in ipairs(firstSend) do byMap[stop.map]=stop end
    assert(byMap[102] and type(byMap[102].acceptIDs)=='table'
        and #byMap[102].acceptIDs==2 and byMap[102].acceptIDs[1]==4101
        and byMap[102].acceptIDs[2]==4102,
        'Send forwards every grouped pickup questID in acceptIDs')
    assert(byMap[104] and byMap[104].acceptIDs==nil,
        'hand-in stop carries no acceptIDs gate (current semantics preserved)')
    assert(byMap[102].handins==nil and byMap[102].owner==nil,
        'pickup stop keeps existing fields and does not invent ownership')
    local savedGatePlan=charSlot()
        and charSlot().plan
    local savedGated=false
    for _,st in ipairs(savedGatePlan and savedGatePlan.stops or {}) do
        if st.z==102 and type(st.acceptIDs)=='table' and #st.acceptIDs==2 then
            savedGated=true
        end
    end
    assert(savedGated, 'saved plan persists pickup acceptIDs for reload')
    local firstPlan=ns.SunkenTemple.lastPlan
    local subsBeforePartial=#submissions
    active={{questID=4101,isComplete=false},{questID=4103,isComplete=true}}
    event('QUEST_ACCEPTED'); advance(1.5)
    assert(#submissions==subsBeforePartial+1 and ns.AutoReplan.IsWatching()
        and owner=='DungeonPreflight',
        'partial grouped acceptance replans with pending group first instead of bypassing it')
    local partialSend=submissions[#submissions]
    assert(partialSend[1].map==102 and partialSend[1].acceptIDs
        and #partialSend[1].acceptIDs==1 and partialSend[1].acceptIDs[1]==4102,
        'partial replan sends fresh pending pickup gate first')
    local partialPlan=ns.SunkenTemple.lastPlan
    assert(partialPlan and partialPlan~=firstPlan, 'partial replan builds a fresh plan')
    assert(partialPlan.stops[1].z==102 and partialPlan.stops[1].actions[1]=='take Beta',
        'fresh plan puts the pending pickup stop first')
    assert(partialPlan.stops[1].doneSubsteps and #partialPlan.stops[1].doneSubsteps==1
        and partialPlan.stops[1].doneSubsteps[1].id==4101
        and partialPlan.stops[1].doneSubsteps[1].kind=='take',
        'fresh first card keeps accepted Alpha as a done substep')
    local staleTake, saw106, saw104 = false, false, false
    for _,act in ipairs(ns.SunkenTemple.lastActions.actions or {}) do
        if act.kind=='take' and act.id==4101 then staleTake=true end
    end
    for _,st in ipairs(partialPlan.stops) do
        if st.z==106 then saw106=true end
        if st.z==104 then saw104=true end
    end
    assert(not staleTake, 'live action list has no stale take Alpha after partial acceptance')
    assert(saw106 and saw104, 'fresh partial plan still includes unrelated objective and hand-in content')
    local savedHeld=charSlot() and charSlot().heldPickup
    assert(savedHeld and savedHeld.dungeon=='Sunken Temple' and type(savedHeld.ids)=='table'
        and #savedHeld.ids==2 and savedHeld.ids[1]==4101 and savedHeld.ids[2]==4102,
        'held pickup identity persists dungeon plus original stable quest IDs')
    active={{questID=4101,isComplete=false},{questID=4102,isComplete=false},{questID=4103,isComplete=true}}
    event('QUEST_ACCEPTED'); advance(1.5)
    assert(#submissions==subsBeforePartial+2,
        'completing the grouped pickups triggers another automatic replan')
    local afterAll=submissions[#submissions]
    local sawObjective=false
    for _,stop in ipairs(afterAll) do
        assert(not stop.acceptIDs or #stop.acceptIDs==0,
            'after all grouped pickups are accepted no pickup gate remains')
        if stop.map==106 then sawObjective=true end
        assert(stop.map~=102, 'completed grouped pickup stop is gone from the fresh route')
    end
    assert(sawObjective, 'after all pickups are accepted the objective becomes routeable')
    local heldAfter=charSlot() and charSlot().heldPickup
    assert(heldAfter==nil, 'all IDs accepted releases held pickup priority')
    -- Legacy/restored plan without acceptIDs derives pickup gates from substeps.
    ns.SunkenTemple.Cancel(); ns.AutoReplan.Stop(); owner=nil; lastEnd=nil; done={}; active={}; bag={}; messages={}
    API.NavigateRoute, API.CurrentStop = savedGateNav, savedGateCurrent
    active={{questID=4103,isComplete=true}}
    ns.SunkenTemple.Begin('before', false); advance(.5)
    local preview=ns.SunkenTemple.lastPlan
    assert(preview and #preview.stops>0, 'preview built for legacy fallback')
    local strippedGroup=false
    for _,st in ipairs(preview.stops) do
        if st.z==102 then
            strippedGroup=true
            st.acceptIDs=nil
        end
    end
    assert(strippedGroup, 'grouped pickup stop present before stripping acceptIDs')
    local subsBeforeLegacy=#submissions
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    assert(#submissions==subsBeforeLegacy+1, 'stripped legacy plan sends')
    local legacySend=submissions[#submissions]
    local legacyPickup
    for _,stop in ipairs(legacySend) do if stop.map==102 then legacyPickup=stop end end
    assert(legacyPickup and type(legacyPickup.acceptIDs)=='table'
        and #legacyPickup.acceptIDs==2 and legacyPickup.acceptIDs[1]==4101
        and legacyPickup.acceptIDs[2]==4102,
        'Send derives pending pickup acceptIDs from substeps when acceptIDs is absent')
    local materialized
    for _,st in ipairs(preview.stops) do
        if st.z==102 then materialized=st.acceptIDs end
    end
    assert(type(materialized)=='table' and #materialized==2 and materialized[1]==4101
        and materialized[2]==4102,
        'Send materializes original take IDs on the legacy plan before persistence')
    local savedLegacy=charSlot()
    assert(savedLegacy and savedLegacy.heldPickup and savedLegacy.heldPickup.dungeon=='Sunken Temple'
        and #savedLegacy.heldPickup.ids==2 and savedLegacy.heldPickup.ids[1]==4101
        and savedLegacy.heldPickup.ids[2]==4102,
        'legacy plan persists original gate identity across reload')
    ns.SunkenTemple.Cancel(); ns.AutoReplan.Stop()
    API.NavigateRoute, API.CurrentStop = savedGateNav, savedGateCurrent
    _G.ForeverDungeonJournal_NS=savedGateJournal
    print('ok   accepted-quest gate metadata, forced-first partial replan and legacy gate materialization')
end

-- Accepted-quest gate: reload restores the persisted acceptIDs gate; combat
-- defers, a partial grouped acceptance holds the old journey/plan, and
-- completing the group triggers exactly one fresh route without bypass.
do
    local savedReloadJournal = _G.ForeverDungeonJournal_NS
    local savedReloadNav, savedReloadCurrent = API.NavigateRoute, API.CurrentStop
    local savedMapPos = C_Map.GetPlayerMapPosition
    C_Map.GetPlayerMapPosition=function() return {GetXY=function() return .1,.2 end} end
    local fixture={DB={['Sunken Temple']={quests={
        {id=4101,name='Alpha',faction='Alliance',requires=1,pickup='Giver M',turnin='Giver M'},
        {id=4102,name='Beta',faction='Alliance',requires=1,pickup='Giver M',turnin='Giver M'},
    }}},QUEST_PREREQ_CHAINS={},QUEST_PREREQ_DETAILS={
        [4101]={name='Alpha',requires=1,pickup='Giver M',turnin='Giver M',
            routeGoals={{301,1,spot={mapID=106,x=.5,y=.5,label='Alpha objective'}}}},
    },QUEST_START_MAPS={
        [4101]={mapID=102,x=.3,y=.4,targetName='Giver M'},
        [4102]={mapID=102,x=.3,y=.4,targetName='Giver M'},
    },MAP_QUEST_PINS={}}
    _G.ForeverDungeonJournal_NS=fixture
    local currentStops
    API.NavigateRoute=function(who, stops) currentStops=stops; return savedReloadNav(who, stops) end
    API.CurrentStop=function(who)
        if owner==who then return {index=1,total=currentStops and #currentStops or 1,stop=currentStops and currentStops[1]} end
        return nil,'none'
    end
    _G.DungeonPreflightDB={}
    ns.SunkenTemple.Cancel(); ns.AutoReplan.Stop(); owner=nil; lastEnd=nil; done={}; active={}; bag={}
    local beforeStart=#submissions
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    assert(owner=='DungeonPreflight' and #submissions==beforeStart+1, 'grouped gate fixture starts')
    local startSend=submissions[#submissions]
    assert(startSend[1].map==102 and startSend[1].acceptIDs and #startSend[1].acceptIDs==2,
        'initial grouped send carries both pickup acceptIDs')
    -- Reload while that gated route is active: preview only, no auto send;
    -- the player presses Go pickups manually and the gate is preserved.
    ns.AutoReplan.Stop(); owner=nil; lastEnd=nil
    local saved=charSlot()
    assert(saved and saved.plan and saved.plan.stops and saved.plan.stops[1].acceptIDs
        and #saved.plan.stops[1].acceptIDs==2 and saved.plan.stops[1].acceptIDs[1]==4101
        and saved.plan.stops[1].acceptIDs[2]==4102,
        'saved running plan persists the grouped pickup acceptIDs')
    assert(saved.journeyActive==nil and saved.journeyGoal==nil,
        'saved record has no resume markers')
    ns.SunkenTemple.lastPlan=nil; ns.SunkenTemple.lastActions=nil
    ns.SunkenTemple.lastForecast=nil; ns.SunkenTemple.lastHearth=nil
    setSlotRecord(saved)
    ns.SunkenTemple.RestoreSaved()
    assert(ns.SunkenTemple.lastPlan and ns.SunkenTemple.lastPlan.stops[1].acceptIDs
        and #ns.SunkenTemple.lastPlan.stops[1].acceptIDs==2,
        'reload restores the gated preview only')
    local beforeResume=#submissions
    advance(3)
    assert(#submissions==beforeResume and owner==nil and not ns.AutoReplan.IsWatching(),
        'reload sends nothing without a manual Go')
    ns.SunkenTemple.ReplanAndGo(); advance(1)
    assert(owner=='DungeonPreflight' and ns.AutoReplan.IsWatching()
        and #submissions==beforeResume+1, 'manual Go after reload sends the gated journey')
    local resumed=submissions[#submissions]
    assert(resumed and resumed[1] and resumed[1].map==102 and resumed[1].acceptIDs
        and #resumed[1].acceptIDs==2 and resumed[1].acceptIDs[1]==4101
        and resumed[1].acceptIDs[2]==4102,
        'manual Go after reload keeps the grouped pickup acceptIDs gate')
    -- Combat defers then partial acceptance holds the old journey/plan.
    local beforeCombat=#submissions
    combat=true; event('PLAYER_REGEN_DISABLED')
    active={{questID=4101,isComplete=false}}
    event('QUEST_ACCEPTED'); advance(2)
    assert(#submissions==beforeCombat and owner=='DungeonPreflight' and ns.AutoReplan.IsWatching(),
        'combat defers partial grouped acceptance without losing the journey')
    combat=false; event('PLAYER_REGEN_ENABLED'); advance(2)
    assert(#submissions==beforeCombat+1,
        'regen resolves partial acceptance with fresh forced-first route, not bypass')
    local partial=ns.SunkenTemple.lastPlan
    assert(partial and partial.stops[1].z==102 and partial.stops[1].actions[1]=='take Beta'
        and partial.stops[1].doneSubsteps and partial.stops[1].doneSubsteps[1].id==4101,
        'fresh first card shows pending Beta and done Alpha with no stale step')
    assert(owner=='DungeonPreflight' and ns.AutoReplan.IsWatching(),
        'journey remains owned and watched after partial replan')
    -- Completing the group triggers one fresh route to Alpha objective.
    active={{questID=4101,isComplete=false},{questID=4102,isComplete=false}}
    event('QUEST_ACCEPTED'); advance(2)
    assert(#submissions==beforeCombat+2,
        'completing the grouped pickups sends exactly one fresh route')
    local final=submissions[#submissions]
    assert(final and final[1] and final[1].map==106,
        'fresh route after group completion goes to the objective, not the pending pickup')
    for _,stop in ipairs(final) do
        assert(stop.map~=102 and (not stop.acceptIDs or #stop.acceptIDs==0),
            'fresh route drops the completed grouped pickup and its gate')
    end
    assert(ns.AutoReplan.IsWatching(), 'watch remains armed after the completion replan')
    local finalHeld=charSlot() and charSlot().heldPickup
    assert(finalHeld==nil, 'held priority cleared once all group IDs are accepted')
    ns.SunkenTemple.Cancel(); ns.AutoReplan.Stop()
    API.NavigateRoute, API.CurrentStop = savedReloadNav, savedReloadCurrent
    C_Map.GetPlayerMapPosition=savedMapPos
    _G.ForeverDungeonJournal_NS=savedReloadJournal
    print('ok   accepted-quest gate survives reload, combat defer and forced-first partial replan')
end

-- Real Nav + LiveRoute + AutoReplan travel alignment. Synthetic costs make
-- the objectives differ in distance; travel legs must always describe the
-- actual stop order and re-sum to plan.seconds.
do
    local savedNavAPI = ns.API
    local savedJournalReal = _G.ForeverDungeonJournal_NS
    local savedMapBest, savedMapPos = C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition
    local savedTravel = ns.Nav.TravelSeconds
    local savedSunkUI = ns.SunkenUI
    local savedPathlab = PathlabAPI
    local facade = ns.Nav.Facade()
    local savedFacadeNav = facade.NavigateRoute
    ns.SunkenUI = { IsOpen = function() return false end, Refresh = function() end }
    C_Map.GetBestMapForUnit = function() return 102 end
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return .3, .4 end } end
    local costs = {
        [102] = { [102] = 1, [106] = 1, [104] = 100 },
        [104] = { [102] = 100, [106] = 100, [104] = 1 },
        [106] = { [102] = 1, [104] = 100, [106] = 1 },
    }
    ns.Nav.TravelSeconds = function(from, to)
        if from.z == to.z then return 1 end
        local row = costs[from.z]
        return (row and row[to.z]) or 500
    end
    local fixture = { ADDON_VERSION = "4.0.1",
        DB = { ["Sunken Temple"] = { quests = {
            { id = 4101, name = "Alpha", faction = "Alliance", requires = 1, pickup = "Giver M", turnin = "Giver M" },
            { id = 4102, name = "Beta", faction = "Alliance", requires = 1, pickup = "Giver M", turnin = "Giver M" },
            { id = 4103, name = "Gamma", faction = "Alliance", requires = 1, pickup = "Giver G", turnin = "Giver G" },
        } } },
        QUEST_PREREQ_CHAINS = {}, QUEST_PREREQ_DETAILS = {
            [4101] = { name = "Alpha", requires = 1, pickup = "Giver M", turnin = "Giver M",
                routeGoals = { { 301, 1, spot = { mapID = 106, x = .5, y = .5, label = "Alpha objective" } } } },
        },
        QUEST_START_MAPS = {
            [4101] = { mapID = 102, x = .3, y = .4, targetName = "Giver M" },
            [4102] = { mapID = 102, x = .3, y = .4, targetName = "Giver M" },
            [4103] = { mapID = 104, x = .6, y = .7, targetName = "Giver G" },
        },
        MAP_QUEST_PINS = {},
    }
    _G.ForeverDungeonJournal_NS = fixture
    local sentRoutes = {}
    facade.NavigateRoute = function(who, stops, ...)
        sentRoutes[#sentRoutes+1] = stops
        return savedFacadeNav(who, stops, ...)
    end
    ns.API = function() return facade end
    local function newRealPathlab()
        local P = { version = 3, goals = {}, setCalls = 0, clearCalls = 0, current = nil, nextID = 0, subs = {} }
        function P.SetGoal(map, x, y, title, opts)
            P.setCalls = P.setCalls + 1
            local prev = P.current
            if prev and prev.map == map and prev.x == x and prev.y == y
                and prev.owner == opts.owner and prev.held == opts.hold then
                prev.title = title
                return true, prev.id
            end
            P.nextID = P.nextID + 1
            local g = { id = P.nextID, map = map, x = x, y = y, title = title,
                owner = opts.owner, held = opts.hold, state = "route", seconds = 30 }
            P.current = g
            P.goals[#P.goals+1] = g
            return true, g.id
        end
        function P.ClearGoal(id)
            if P.current and (id == nil or id == P.current.id) then
                P.current = nil
                P.clearCalls = P.clearCalls + 1
            end
        end
        function P.GetGoal() return P.current end
        function P.Subscribe(cb)
            P.subs[#P.subs+1] = cb
            return function() end
        end
        return P
    end
    local function assertAligned(tag, plan, expected, originMap)
        assert(plan and type(plan.stops) == "table" and #plan.stops == #expected,
            tag .. ': stop count for [' .. table.concat(expected, ",") .. ']')
        local total = 0
        for i, st in ipairs(plan.stops) do
            assert(st.z == expected[i], tag .. ': stop ' .. i .. ' z=' .. tostring(st.z)
                .. ' expected ' .. tostring(expected[i]))
            local legs = type(plan.travel) == "table" and plan.travel[i] or nil
            assert(type(legs) == "table" and #legs > 0, tag .. ': missing travel[' .. i .. ']')
            local fromMap = i == 1 and (plan.origin and plan.origin.z or originMap) or plan.stops[i-1].z
            assert(legs[1].from and legs[1].from.z == fromMap,
                tag .. ': travel[' .. i .. '] starts at ' .. tostring(legs[1].from and legs[1].from.z)
                .. ' expected ' .. tostring(fromMap))
            for k, leg in ipairs(legs) do
                assert(leg.to and leg.to.z == st.z,
                    tag .. ': travel[' .. i .. '] leg ' .. k .. ' ends at '
                    .. tostring(leg.to and leg.to.z) .. ' not stop ' .. tostring(st.z))
                total = total + (tonumber(leg.seconds) or 0)
            end
        end
        assert(math.abs(total - plan.seconds) < 0.0001,
            tag .. ': travel total ' .. tostring(total) .. ' == plan.seconds ' .. tostring(plan.seconds))
    end
    local function resetReal()
        ns.AutoReplan.Stop(); ns.Nav.Reset()
        ns.SunkenTemple.Cancel()
        pcall(function() facade.Cancel("DungeonPreflight") end)
        _G.DungeonPreflightDB = {}
        active, done, bag = {}, {}, {}
        sentRoutes = {}
        clock = 0; timers = {}
    end

    -- Scenario A: partial grouped acceptance reprices fresh with pending stop first;
    -- full acceptance releases priority and prices the natural aligned route.
    local P = newRealPathlab(); PathlabAPI = P
    resetReal()
    active = {}
    ns.SunkenTemple.SetDungeon("Sunken Temple")
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    local initial = ns.SunkenTemple.lastPlan
    assert(initial and initial.stops[1].z == 102 and initial.seconds == 101,
        'realnav partial: initial route starts at grouped 102 with priced seconds')
    assert(#sentRoutes == 1, 'realnav partial: initial route sent once')
    assertAligned('realnav partial/initial', initial, { 102, 104 }, 102)
    active = { { questID = 4101, isComplete = false } }
    event("QUEST_ACCEPTED"); advance(1.5)
    assert(#sentRoutes == 2, 'realnav partial: fresh forced-first route sent on partial acceptance')
    local partialPlan = ns.SunkenTemple.lastPlan
    assert(partialPlan and partialPlan ~= initial, 'realnav partial: fresh plan object priced')
    assertAligned('realnav partial/repriced', partialPlan, { 102, 106, 104 }, 102)
    assert(partialPlan.seconds == 102, 'realnav partial: fresh estimate covers forced leg plus rest')
    assert(partialPlan.stops[1].actions[1] == 'take Beta'
        and partialPlan.stops[1].doneSubsteps and partialPlan.stops[1].doneSubsteps[1].id == 4101,
        'realnav partial: fresh card shows pending Beta / done Alpha')
    assert(ns.Nav.Facade().CurrentStop("DungeonPreflight").map == 102,
        'realnav partial: journey stays on the pending stop at 102 with reused goal')
    local sentPartial = sentRoutes[2]
    assert(sentPartial[1].map == 102 and sentPartial[1].acceptIDs
        and #sentPartial[1].acceptIDs == 1 and sentPartial[1].acceptIDs[1] == 4102,
        'realnav partial: sent route starts with pending pickup gate')
    active = { { questID = 4101, isComplete = false }, { questID = 4102, isComplete = false } }
    event("QUEST_ACCEPTED"); advance(1.5)
    assert(#sentRoutes == 3, 'realnav partial: full group acceptance sends one fresh route')
    local afterPartial = ns.SunkenTemple.lastPlan
    assertAligned('realnav partial/full', afterPartial, { 106, 104 }, 102)
    assert(afterPartial.seconds == 101, 'realnav partial/full: total recomputed for natural order')
    assert(afterPartial.stops[1].z == 106, 'realnav partial/full: objective 106 precedes distant pickup 104')
    assert(ns.Nav.Facade().CurrentStop("DungeonPreflight").map == 106,
        'realnav partial/full: Nav goal is the new plan stop 1')
    local sentA = sentRoutes[#sentRoutes]
    assert(sentA[1].map == 106 and sentA[2].map == 104,
        'realnav partial/full: Sent stop order matches aligned travel order')
    local heldA = charSlot() and charSlot().heldPickup
    assert(heldA == nil, 'realnav partial/full: all accepted IDs release held priority')
    ns.AutoReplan.Stop(); ns.Nav.Reset(); ns.SunkenTemple.Cancel(); pcall(function() facade.Cancel("DungeonPreflight") end); advance(2)

    -- Scenario B: direct full grouped acceptance (different scenario) must not force distant 104 ahead of 106.
    P = newRealPathlab(); PathlabAPI = P
    resetReal()
    active = {}
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    local fullInitial = ns.SunkenTemple.lastPlan
    assertAligned('realnav full/initial', fullInitial, { 102, 104 }, 102)
    active = { { questID = 4101, isComplete = false }, { questID = 4102, isComplete = false } }
    event("QUEST_ACCEPTED"); advance(1.5)
    local fullPlan = ns.SunkenTemple.lastPlan
    assert(fullPlan and fullPlan ~= fullInitial, 'realnav full: replan built')
    assertAligned('realnav full/final', fullPlan, { 106, 104 }, 102)
    assert(fullPlan.seconds == 101, 'realnav full: estimate matches natural objective-first tour')
    assert(fullPlan.stops[1].z == 106 and fullPlan.travel[1][1].to.z == 106,
        'realnav full: no stale 104 priority from old Nav current target')
    local sentB = sentRoutes[#sentRoutes]
    assert(sentB and #sentB == 2 and sentB[1].map == 106 and sentB[2].map == 104,
        'realnav full: fresh route sent in aligned order')
    assert(P.current and P.current.map == 106, 'realnav full: PathLab goal is 106, not forced 104')
    assert(ns.AutoReplan.IsWatching(), 'realnav full: watch armed')
    ns.AutoReplan.Stop(); ns.Nav.Reset(); ns.SunkenTemple.Cancel(); pcall(function() facade.Cancel("DungeonPreflight") end); advance(2)

    facade.NavigateRoute = savedFacadeNav
    ns.API = savedNavAPI
    C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition = savedMapBest, savedMapPos
    ns.Nav.TravelSeconds = savedTravel
    ns.SunkenUI = savedSunkUI
    PathlabAPI = savedPathlab
    _G.ForeverDungeonJournal_NS = savedJournalReal
    print('ok   real Nav+LiveRoute travel legs stay paired after forced-first partial and natural full grouped acceptance')
end

-- Fail-close malformed pickup gates in Send instead of silently dropping them
-- (dropping would turn the stop into arrival-advanced legacy).
do
    local savedMalJournal = _G.ForeverDungeonJournal_NS
    local savedMalMapPos = C_Map.GetPlayerMapPosition
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return .1, .2 end } end
    _G.ForeverDungeonJournal_NS = { DB = { ['Sunken Temple'] = { quests = {
        { id = 4101, name = 'Alpha', faction = 'Alliance', requires = 1, pickup = 'Giver M', turnin = 'Giver M' },
        { id = 4102, name = 'Beta', faction = 'Alliance', requires = 1, pickup = 'Giver M', turnin = 'Giver M' },
    } } }, QUEST_PREREQ_CHAINS = {}, QUEST_PREREQ_DETAILS = {}, QUEST_START_MAPS = {
        [4101] = { mapID = 102, x = .3, y = .4, targetName = 'Giver M' },
        [4102] = { mapID = 102, x = .3, y = .4, targetName = 'Giver M' },
    }, MAP_QUEST_PINS = {} }
    local function previewForMalformed()
        ns.SunkenTemple.Cancel(); ns.AutoReplan.Stop(); owner = nil; lastEnd = nil
        done = {}; active = {}; bag = {}; _G.DungeonPreflightDB = {}
        ns.SunkenTemple.Begin('before', false); advance(.5)
        assert(ns.SunkenTemple.lastPlan and ns.SunkenTemple.lastPlan.stops[1],
            'malformed fixture plan built')
        return ns.SunkenTemple.lastPlan
    end
    local plan = previewForMalformed()
    plan.stops[1].acceptIDs = { "bad" }
    local before = #submissions
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    assert(#submissions == before + 1, 'malformed gate plan still reaches Send')
    assert(type(submissions[#submissions][1].acceptIDs) == 'table'
        and submissions[#submissions][1].acceptIDs[1] == 'bad',
        'Send preserves malformed acceptIDs table instead of dropping the gate')
    plan = previewForMalformed()
    plan.stops[1].acceptIDs = true
    before = #submissions
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    assert(#submissions == before + 1, 'non-table malformed gate plan reaches Send')
    assert(submissions[#submissions][1].acceptIDs == true,
        'Send forwards non-table malformed acceptIDs as a fail-closed marker')
    plan = previewForMalformed()
    plan.stops[1].acceptIDs = nil
    plan.stops[1].substeps = { { id = "bad", kind = "take", label = "take bad" } }
    before = #submissions
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    assert(#submissions == before + 1, 'malformed substeps gate plan reaches Send')
    assert(submissions[#submissions][1].acceptIDs == false,
        'Send sends a fail-closed marker when derived substep pickup IDs are malformed')
    ns.SunkenTemple.Cancel(); ns.AutoReplan.Stop()
    C_Map.GetPlayerMapPosition = savedMalMapPos
    _G.ForeverDungeonJournal_NS = savedMalJournal
    print('ok   malformed acceptIDs/substeps fail closed in Send')
end

-- Reload while a grouped pickup is partially accepted must resume the held
-- saved route (pending stop first) instead of repricing a bypass route.
do
    local savedPAJournal = _G.ForeverDungeonJournal_NS
    local savedPANav, savedPACurrent = API.NavigateRoute, API.CurrentStop
    local savedPAMapPos = C_Map.GetPlayerMapPosition
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return .1, .2 end } end
    _G.ForeverDungeonJournal_NS = { DB = { ['Sunken Temple'] = { quests = {
        { id = 4101, name = 'Alpha', faction = 'Alliance', requires = 1, pickup = 'Giver M', turnin = 'Giver M' },
        { id = 4102, name = 'Beta', faction = 'Alliance', requires = 1, pickup = 'Giver M', turnin = 'Giver M' },
    } } }, QUEST_PREREQ_CHAINS = {}, QUEST_PREREQ_DETAILS = {
        [4101] = { name = 'Alpha', requires = 1, pickup = 'Giver M', turnin = 'Giver M',
            routeGoals = { { 301, 1, spot = { mapID = 106, x = .5, y = .5, label = 'Alpha objective' } } } },
    }, QUEST_START_MAPS = {
        [4101] = { mapID = 102, x = .3, y = .4, targetName = 'Giver M' },
        [4102] = { mapID = 102, x = .3, y = .4, targetName = 'Giver M' },
    }, MAP_QUEST_PINS = {} }
    local currentStops
    API.NavigateRoute = function(who, stops) currentStops = stops; return savedPANav(who, stops) end
    API.CurrentStop = function(who)
        if owner == who then
            return { index = 1, total = currentStops and #currentStops or 1,
                stop = currentStops and currentStops[1] or nil }
        end
        return nil, 'none'
    end
    _G.DungeonPreflightDB = {}
    ns.SunkenTemple.Cancel(); ns.AutoReplan.Stop(); owner = nil; lastEnd = nil
    done = {}; active = {}; bag = {}
    local beforeStart = #submissions
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    assert(owner == 'DungeonPreflight' and #submissions == beforeStart + 1,
        'partial-reload fixture starts')
    active = { { questID = 4101, isComplete = false } }
    event('QUEST_ACCEPTED'); advance(1.5)
    assert(#submissions == beforeStart + 2,
        'partial acceptance reprices fresh before reload')
    local saved = charSlot()
    assert(saved and saved.plan and saved.plan.stops[1].acceptIDs
        and #saved.plan.stops[1].acceptIDs == 1 and saved.plan.stops[1].acceptIDs[1] == 4102
        and saved.journeyActive == nil,
        'partial plan saves fresh pending gate without a resume marker')
    assert(saved.heldPickup and saved.heldPickup.dungeon == 'Sunken Temple'
        and #saved.heldPickup.ids == 2 and saved.heldPickup.ids[1] == 4101
        and saved.heldPickup.ids[2] == 4102,
        'partial plan saves original held group identity across reload')
    assert(saved.plan.stops[1].actions[1] == 'take Beta'
        and saved.plan.stops[1].doneSubsteps[1].id == 4101,
        'saved partial card shows pending Beta / done Alpha')
    ns.AutoReplan.Stop(); owner = nil; lastEnd = nil
    ns.SunkenTemple.lastPlan = nil; ns.SunkenTemple.lastActions = nil
    ns.SunkenTemple.lastForecast = nil; ns.SunkenTemple.lastHearth = nil
    setSlotRecord(saved)
    ns.SunkenTemple.RestoreSaved()
    assert(ns.SunkenTemple.lastPlan ~= nil, 'partial journey restores its preview')
    local beforeResume = #submissions
    advance(3)
    assert(#submissions == beforeResume and owner == nil and not ns.AutoReplan.IsWatching(),
        'reload during partial group sends nothing without a manual Go')
    ns.SunkenTemple.ReplanAndGo(); advance(1)
    assert(#submissions == beforeResume + 1 and owner == 'DungeonPreflight'
        and ns.AutoReplan.IsWatching(),
        'manual Go after partial reload re-prices/sends one fresh route and keeps watch')
    local resumed = submissions[#submissions]
    assert(resumed[1].map == 102 and resumed[1].acceptIDs
        and #resumed[1].acceptIDs == 1 and resumed[1].acceptIDs[1] == 4102,
        'manual Go after partial reload anchors route on pending pickup group first')
    assert(ns.SunkenTemple.lastPlan.stops[1].map == 102 or
        ns.SunkenTemple.lastPlan.stops[1].z == 102,
        'manual Go plan stays on pending stop')
    local resumedHeld = charSlot()
        and charSlot().heldPickup
    assert(resumedHeld and #resumedHeld.ids == 2,
        'manual Go keeps original held identity until incomplete group resolves')
    active = { { questID = 4101, isComplete = false }, { questID = 4102, isComplete = false } }
    event('QUEST_ACCEPTED'); advance(2)
    assert(#submissions == beforeResume + 2,
        'completing group after partial reload sends one fresh route')
    local after = submissions[#submissions]
    assert(after[1].map == 106 and after[1].acceptIDs == nil,
        'fresh route after partial reload goes to objective without pickup gate')
    local afterHeld = charSlot()
        and charSlot().heldPickup
    assert(afterHeld == nil, 'partial reload held priority clears after all IDs accepted')
    ns.SunkenTemple.Cancel(); ns.AutoReplan.Stop()
    API.NavigateRoute, API.CurrentStop = savedPANav, savedPACurrent
    C_Map.GetPlayerMapPosition = savedPAMapPos
    _G.ForeverDungeonJournal_NS = savedPAJournal
    print('ok   reload during partial grouped pickup reprices fresh with pending group first')
end

-- Review-3 reload/hold regressions, real Nav + LiveRoute + AutoReplan:
-- pending group identity is only {dungeon, stable IDs}; every resume rebuilds
-- fresh actions and a fresh priced route from the current player with that
-- pending stop forced first before travel calculation.
do
    local savedR3API = ns.API
    local savedR3Journal = _G.ForeverDungeonJournal_NS
    local savedR3Best, savedR3Pos = C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition
    local savedR3Travel = ns.Nav.TravelSeconds
    local savedR3UI = ns.SunkenUI
    local savedR3Pathlab = PathlabAPI
    local savedR3SetPin, savedR3ClearPin, savedR3Vector = C_Map.SetUserWaypoint, C_Map.ClearUserWaypoint, CreateVector2D
    local savedR3NewTicker = C_Timer.NewTicker
    local facade = ns.Nav.Facade()
    local savedR3FacadeNav = facade.NavigateRoute
    local spotMap, spotX, spotY = 102, .3, .4
    C_Map.GetBestMapForUnit = function() return spotMap end
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return spotX, spotY end } end
    local r3costs = {
        [105] = { [105] = 1, [102] = 1, [103] = 100, [104] = 100, [106] = 100 },
        [102] = { [102] = 1, [105] = 100, [104] = 100, [106] = 1, [103] = 100 },
        [104] = { [104] = 1, [102] = 100, [105] = 100, [106] = 100, [103] = 100 },
        [106] = { [106] = 1, [102] = 1, [104] = 100, [105] = 100, [103] = 100 },
        [103] = { [103] = 1, [102] = 100, [106] = 1, [104] = 100, [105] = 100 },
    }
    ns.Nav.TravelSeconds = function(from, to)
        if from.z == to.z then return 1 end
        local row = r3costs[from.z]
        return (row and row[to.z]) or 500
    end
    ns.SunkenUI = { IsOpen = function() return false end, Refresh = function() end }
    _G.ForeverDungeonJournal_NS = { ADDON_VERSION = '4.0.1', DB = { ['Sunken Temple'] = { quests = {
        { id = 1000, name = 'Ready Handin', faction = 'Alliance', requires = 1, pickup = 'Giver A', turnin = 'Giver A' },
        { id = 4101, name = 'Alpha', faction = 'Alliance', requires = 1, pickup = 'Giver M', turnin = 'Giver M' },
        { id = 4102, name = 'Beta', faction = 'Alliance', requires = 1, pickup = 'Giver M', turnin = 'Giver M' },
        { id = 4103, name = 'Gamma', faction = 'Alliance', requires = 1, pickup = 'Giver G', turnin = 'Giver G' },
    } } }, QUEST_PREREQ_CHAINS = {}, QUEST_PREREQ_DETAILS = {
        [4101] = { name = 'Alpha', requires = 1, pickup = 'Giver M', turnin = 'Giver M',
            routeGoals = { { 301, 1, spot = { mapID = 106, x = .5, y = .5, label = 'Alpha objective' } } } },
    }, QUEST_START_MAPS = {
        [1000] = { mapID = 105, x = .2, y = .2, targetName = 'Giver A' },
        [4101] = { mapID = 102, x = .3, y = .4, targetName = 'Giver M' },
        [4102] = { mapID = 102, x = .3, y = .4, targetName = 'Giver M' },
        [4103] = { mapID = 104, x = .6, y = .7, targetName = 'Giver G' },
    }, MAP_QUEST_PINS = {} }
    local sentRoutes = {}
    facade.NavigateRoute = function(who, stops, ...)
        sentRoutes[#sentRoutes + 1] = stops
        return savedR3FacadeNav(who, stops, ...)
    end
    ns.API = function() return facade end
    local function newP()
        local P = { version = 3, goals = {}, nextID = 0, current = nil, subs = {}, setCalls = 0, clearCalls = 0 }
        function P.SetGoal(map, x, y, title, opts)
            P.setCalls = P.setCalls + 1
            local prev = P.current
            if prev and prev.map == map and prev.x == x and prev.y == y
                and prev.owner == opts.owner and prev.held == opts.hold then
                prev.title = title; return true, prev.id
            end
            P.nextID = P.nextID + 1
            local g = { id = P.nextID, map = map, x = x, y = y, title = title,
                owner = opts.owner, held = opts.hold, state = 'route', seconds = 30 }
            P.current = g; P.goals[#P.goals + 1] = g
            return true, g.id
        end
        function P.ClearGoal(id)
            if P.current and (id == nil or id == P.current.id) then
                P.current = nil; P.clearCalls = P.clearCalls + 1
            end
        end
        function P.GetGoal() return P.current end
        function P.Subscribe(cb) P.subs[#P.subs + 1] = cb; return function() end end
        function P.emit(ev, id) for _, cb in ipairs(P.subs) do cb(ev, id) end end
        function P.arrive()
            if P.current then P.current.state = 'arrived'; P.emit('arrived', P.current.id) end
        end
        return P
    end
    local function cleanupR3()
        ns.AutoReplan.Stop(); ns.Nav.Reset(); ns.SunkenTemple.Cancel()
        pcall(facade.Cancel, 'DungeonPreflight')
        _G.DungeonPreflightDB = {}
        active, done, bag = {}, {}, {}
        sentRoutes = {}; timers = {}; clock = 0
    end
    local function routeMaps(stops)
        local t = {}
        for i, st in ipairs(stops or {}) do t[i] = tostring(st.map or st.z) end
        return table.concat(t, ',')
    end
    local function checkPaired(tag, plan, originMap)
        assert(plan and type(plan.stops) == 'table' and #plan.stops > 0, tag .. ': plan missing')
        local total = 0
        for i, st in ipairs(plan.stops) do
            local legs = plan.travel and plan.travel[i]
            assert(type(legs) == 'table' and #legs > 0, tag .. ': missing travel[' .. i .. ']')
            local fromMap = i == 1 and (plan.origin and plan.origin.z or originMap) or plan.stops[i - 1].z
            assert(legs[1].from and legs[1].from.z == fromMap,
                tag .. ': travel[' .. i .. '] starts at ' .. tostring(legs[1].from and legs[1].from.z)
                .. ' expected ' .. tostring(fromMap))
            for _, leg in ipairs(legs) do
                assert(leg.to and leg.to.z == st.z, tag .. ': travel[' .. i .. '] ends at wrong stop')
                total = total + (tonumber(leg.seconds) or 0)
            end
        end
        assert(math.abs(total - plan.seconds) < 0.0001,
            tag .. ': travel sum ' .. tostring(total) .. ' != seconds ' .. tostring(plan.seconds))
    end
    local function simulateReloadR3()
        ns.AutoReplan.Stop(); ns.Nav.Reset()
        ns.SunkenTemple.lastPlan = nil; ns.SunkenTemple.lastActions = nil
        ns.SunkenTemple.lastForecast = nil; ns.SunkenTemple.lastHearth = nil
        ns.SunkenTemple.RestoreSaved()
    end

    -- A: pending group at stop index 2; reload must reprice fresh from current
    -- player with pending group 102 first, never re-send completed stop 105.
    cleanupR3()
    spotMap, spotX, spotY = 105, .2, .2
    ns.SunkenTemple.SetDungeon('Sunken Temple')
    local P = newP(); PathlabAPI = P
    active = { { questID = 1000, isComplete = true } }
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    assert(routeMaps(sentRoutes[#sentRoutes]) == '105,102,104', 'r3 A initial order')
    assert(ns.Nav.Facade().CurrentStop('DungeonPreflight').map == 105, 'r3 A starts at 105')
    P.arrive()
    local cur = ns.Nav.Facade().CurrentStop('DungeonPreflight')
    assert(cur.index == 2 and cur.map == 102, 'r3 A legacy hand-in arrival reaches group at index 2')
    spotMap, spotX, spotY = 102, .3, .4
    P.arrive()
    active = { { questID = 1000, isComplete = true }, { questID = 4101, isComplete = false } }
    event('QUEST_ACCEPTED'); advance(1.5)
    local planA = ns.SunkenTemple.lastPlan
    assert(routeMaps(sentRoutes[#sentRoutes]) == routeMaps((function()
        local t = {}; for _, st in ipairs(planA.stops) do t[#t+1] = { map = st.z } end; return t end)()),
        'r3 A sent route matches fresh plan order')
    assert(planA.stops[1].z == 102 and planA.stops[1].actions[1] == 'take Beta',
        'r3 A partial replan puts pending group 102 first')
    assert(planA.stops[1].acceptIDs and #planA.stops[1].acceptIDs == 1
        and planA.stops[1].acceptIDs[1] == 4102, 'r3 A fresh gate is pending Beta only')
    assert(planA.stops[1].doneSubsteps and planA.stops[1].doneSubsteps[1].id == 4101,
        'r3 A done Alpha remains visible')
    checkPaired('r3 A partial', planA, 102)
    assert(ns.Nav.Facade().CurrentStop('DungeonPreflight').index == 1
        and ns.Nav.Facade().CurrentStop('DungeonPreflight').map == 102,
        'r3 A Nav current is fresh plan stop 1 at 102')
    local savedA = charSlot()
    assert(savedA.heldPickup and savedA.heldPickup.dungeon == 'Sunken Temple'
        and #savedA.heldPickup.ids == 2 and savedA.heldPickup.ids[1] == 4101
        and savedA.heldPickup.ids[2] == 4102, 'r3 A original group identity persisted')
    local beforeReloadA = #sentRoutes
    simulateReloadR3()
    local P2 = newP(); PathlabAPI = P2
    assert(ns.SunkenTemple.lastPlan ~= nil and ns.SunkenTemple.AutoResume == nil,
        'r3 A reload restores preview only (no AutoResume)')
    advance(3)
    assert(#sentRoutes == beforeReloadA and P2.current == nil,
        'r3 A reload sends nothing without a manual Go')
    ns.SunkenTemple.ReplanAndGo(); advance(1)
    local resumedA = ns.SunkenTemple.lastPlan
    local routeA = sentRoutes[#sentRoutes]
    assert(#sentRoutes == beforeReloadA + 1, 'r3 A manual Go after reload sends one route')
    assert(routeA[1].map == 102 and routeA[1].acceptIDs
        and #routeA[1].acceptIDs == 1 and routeA[1].acceptIDs[1] == 4102,
        'r3 A manual Go starts at pending 102, not stale 105')
    assert(resumedA.stops[1].z == 102 and resumedA.stops[1].actions[1] == 'take Beta',
        'r3 A manual Go plan card 1 is pending group')
    local curA = ns.Nav.Facade().CurrentStop('DungeonPreflight')
    assert(curA.index == 1 and curA.map == 102 and P2.current and P2.current.map == 102,
        'r3 A manual Go Nav/PathLab target pending 102')
    assert(resumedA.origin.z == 102, 'r3 A manual Go origin is current player map 102')
    checkPaired('r3 A resumed', resumedA, 102)
    active = { { questID = 1000, isComplete = true }, { questID = 4101, isComplete = false },
        { questID = 4102, isComplete = false } }
    event('QUEST_ACCEPTED'); advance(1.5)
    assert(ns.SunkenTemple.lastPlan.stops[1].z == 106,
        'r3 A all IDs accepted releases priority for natural objective-first plan')
    assert(charSlot().heldPickup == nil,
        'r3 A held priority cleared after all IDs accepted')
    -- Later fixtures do not include the stop-1 ready hand-in quest 1000.
    table.remove(_G.ForeverDungeonJournal_NS.DB['Sunken Temple'].quests, 1)
    _G.ForeverDungeonJournal_NS.QUEST_START_MAPS[1000] = nil

    -- B: unrelated hand-in turned in while partial; fresh plan drops it and
    -- includes the newly unlocked objective 106, also after reload.
    cleanupR3()
    spotMap, spotX, spotY = 102, .3, .4
    ns.SunkenTemple.SetDungeon('Sunken Temple')
    P = newP(); PathlabAPI = P
    active = { { questID = 4103, isComplete = true } }
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    assert(routeMaps(sentRoutes[#sentRoutes]) == '102,104',
        'r3 B initial route [102,104] got ' .. routeMaps(sentRoutes[#sentRoutes]))
    active = { { questID = 4101, isComplete = false }, { questID = 4103, isComplete = true } }
    event('QUEST_ACCEPTED'); advance(1.5)
    assert(#sentRoutes == 2 and ns.SunkenTemple.lastPlan.stops[1].z == 102,
        'r3 B partial replan keeps pending 102 first')
    active = { { questID = 4101, isComplete = false } }
    done[4103] = true
    event('QUEST_TURNED_IN'); advance(1.5)
    local planB = ns.SunkenTemple.lastPlan
    local saw104B, saw106B = false, false
    for _, st in ipairs(planB.stops) do
        if st.z == 104 then saw104B = true end
        if st.z == 106 then saw106B = true end
    end
    assert(not saw104B and saw106B, 'r3 B fresh partial replan drops turned-in 104 and includes new objective 106')
    assert(routeMaps(sentRoutes[#sentRoutes]) == '102,106',
        'r3 B sent fresh route includes pending 102 and new objective 106')
    checkPaired('r3 B unrelated turn-in', planB, 102)
    local beforeReloadB = #sentRoutes
    simulateReloadR3()
    local P3 = newP(); PathlabAPI = P3
    assert(ns.SunkenTemple.lastPlan ~= nil, 'r3 B reload restores preview only')
    advance(3)
    assert(#sentRoutes == beforeReloadB and P3.current == nil,
        'r3 B reload sends nothing without a manual Go')
    ns.SunkenTemple.ReplanAndGo(); advance(1)
    assert(#sentRoutes == beforeReloadB + 1, 'r3 B manual Go after reload sends one route')
    local planB2 = ns.SunkenTemple.lastPlan
    saw104B, saw106B = false, false
    for _, st in ipairs(planB2.stops) do
        if st.z == 104 then saw104B = true end
        if st.z == 106 then saw106B = true end
    end
    assert(not saw104B and saw106B and planB2.stops[1].z == 102,
        'r3 B manual Go uses fresh actions (no stale 104, includes 106)')
    assert(routeMaps(sentRoutes[#sentRoutes]) == '102,106', 'r3 B manual Go order')
    checkPaired('r3 B reload', planB2, 102)
    -- C/D fixtures have only Alpha/Beta plus Alpha objective.
    table.remove(_G.ForeverDungeonJournal_NS.DB['Sunken Temple'].quests)
    _G.ForeverDungeonJournal_NS.QUEST_START_MAPS[4103] = nil

    -- C: player moved to 103 and 10000s passed before reload; resume must use
    -- fresh origin 103, fresh time and priced travel, not stale 102 estimate.
    cleanupR3()
    spotMap, spotX, spotY = 102, .3, .4
    ns.SunkenTemple.SetDungeon('Sunken Temple')
    P = newP(); PathlabAPI = P
    active = {}
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    active = { { questID = 4101, isComplete = false } }
    event('QUEST_ACCEPTED'); advance(1.5)
    assert(ns.SunkenTemple.lastPlan.origin.z == 102, 'r3 C partial plan origin 102')
    spotMap, spotX, spotY = 103, .5, .5
    clock = clock + 10000
    simulateReloadR3()
    local P4 = newP(); PathlabAPI = P4
    assert(ns.SunkenTemple.lastPlan ~= nil and ns.SunkenTemple.AutoResume == nil,
        'r3 C reload restores preview only')
    local beforeC = #sentRoutes
    advance(3)
    assert(#sentRoutes == beforeC and P4.current == nil,
        'r3 C reload sends nothing without a manual Go')
    ns.SunkenTemple.ReplanAndGo(); advance(1)
    local planC = ns.SunkenTemple.lastPlan
    assert(planC.stops[1].z == 102 and planC.origin.z == 103,
        'r3 C manual Go fresh origin 103 with pending 102 first')
    assert(planC.travel[1][1].from and planC.travel[1][1].from.z == 103,
        'r3 C first travel leg starts at fresh player 103')
    assert(planC.seconds == 101, 'r3 C fresh estimate 103->102 (100) + 102->106 (1) got ' .. tostring(planC.seconds))
    assert(clock - (planC.started or 0) <= 5, 'r3 C estimate timestamp is fresh, not 10000s old')
    assert(P4.current and P4.current.map == 102, 'r3 C fresh goal is pending 102')
    checkPaired('r3 C moved/expired', planC, 103)

    -- D: legacy saved plan without acceptIDs; Send materializes original IDs,
    -- partial replan preserves held identity, reload keeps pending 102 first.
    cleanupR3()
    spotMap, spotX, spotY = 102, .3, .4
    ns.SunkenTemple.SetDungeon('Sunken Temple')
    P = newP(); PathlabAPI = P
    active = {}
    ns.SunkenTemple.Begin('before', false); advance(.5)
    local previewD = ns.SunkenTemple.lastPlan
    for _, st in ipairs(previewD.stops) do st.acceptIDs = nil end
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    local matStop
    for _, st in ipairs(previewD.stops) do if st.z == 102 then matStop = st end end
    assert(matStop and type(matStop.acceptIDs) == 'table' and #matStop.acceptIDs == 2,
        'r3 D legacy Send materializes original take IDs')
    local savedD0 = charSlot()
    assert(savedD0.heldPickup and #savedD0.heldPickup.ids == 2,
        'r3 D legacy plan persists original group identity')
    active = { { questID = 4101, isComplete = false } }
    event('QUEST_ACCEPTED'); advance(1.5)
    local planD = ns.SunkenTemple.lastPlan
    assert(planD.stops[1].z == 102 and planD.stops[1].acceptIDs
        and #planD.stops[1].acceptIDs == 1 and planD.stops[1].acceptIDs[1] == 4102,
        'r3 D partial legacy replan keeps pending 102 first')
    local savedD1 = charSlot()
    assert(savedD1.heldPickup and #savedD1.heldPickup.ids == 2
        and savedD1.heldPickup.ids[1] == 4101 and savedD1.heldPickup.ids[2] == 4102,
        'r3 D legacy held identity retains full original gate')
    spotMap, spotX, spotY = 103, .5, .5
    simulateReloadR3()
    local P5 = newP(); PathlabAPI = P5
    assert(ns.SunkenTemple.lastPlan ~= nil, 'r3 D legacy reload restores preview only')
    local beforeD = #sentRoutes
    advance(3)
    assert(#sentRoutes == beforeD and P5.current == nil,
        'r3 D legacy reload sends nothing without a manual Go')
    ns.SunkenTemple.ReplanAndGo(); advance(1)
    assert(routeMaps(sentRoutes[#sentRoutes]) == '102,106',
        'r3 D legacy manual Go reprices pending 102 first, not objective 106')
    assert(P5.current and P5.current.map == 102, 'r3 D legacy goal pending 102')
    local savedD2 = charSlot()
    assert(savedD2.heldPickup and #savedD2.heldPickup.ids == 2,
        'r3 D manual Go keeps original held identity')

    -- E: pin mode partial replan also forces pending first without resetting.
    cleanupR3()
    spotMap, spotX, spotY = 102, .3, .4
    PathlabAPI = nil
    C_Map.SetUserWaypoint = function() return true end
    C_Map.ClearUserWaypoint = function() end
    CreateVector2D = function(x, y) return { x = x, y = y } end
    local pinTickFn
    C_Timer.NewTicker = function(_, fn)
        pinTickFn = fn
        local t = {}
        function t:Cancel() if pinTickFn == fn then pinTickFn = nil end end
        return t
    end
    ns.Nav.Reset()
    ns.SunkenTemple.SetDungeon('Sunken Temple')
    active = { { questID = 4103, isComplete = true } }
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    assert(ns.Nav.Facade().CurrentStop('DungeonPreflight').map == 102, 'r3 E pin starts at 102')
    active = { { questID = 4101, isComplete = false }, { questID = 4103, isComplete = true } }
    event('QUEST_ACCEPTED'); advance(1.5)
    assert(ns.SunkenTemple.lastPlan.stops[1].z == 102
        and ns.Nav.Facade().CurrentStop('DungeonPreflight').map == 102,
        'r3 E pin mode partial replan stays on pending 102')
    active = { { questID = 4101, isComplete = false }, { questID = 4102, isComplete = false },
        { questID = 4103, isComplete = true } }
    event('QUEST_ACCEPTED'); advance(1.5)
    assert(ns.SunkenTemple.lastPlan.stops[1].z == 106
        and ns.Nav.Facade().CurrentStop('DungeonPreflight').map == 106,
        'r3 E pin mode full acceptance releases priority to natural 106')
    C_Map.SetUserWaypoint, C_Map.ClearUserWaypoint, CreateVector2D = savedR3SetPin, savedR3ClearPin, savedR3Vector
    C_Timer.NewTicker = savedR3NewTicker

    -- F: stale PathLab goal events after partial/full replans are ignored.
    cleanupR3()
    spotMap, spotX, spotY = 102, .3, .4
    ns.Nav.Reset(); ns.SunkenTemple.SetDungeon('Sunken Temple')
    P = newP(); PathlabAPI = P
    active = {}
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    local goalOld = P.current.id
    active = { { questID = 4101, isComplete = false } }
    event('QUEST_ACCEPTED'); advance(1.5)
    P.emit('arrived', goalOld)
    advance(.1)
    assert(ns.Nav.Facade().CurrentStop('DungeonPreflight').map == 102,
        'r3 F stale arrived echo does not advance pending gated stop')
    active = { { questID = 4101, isComplete = false }, { questID = 4102, isComplete = false } }
    event('QUEST_ACCEPTED'); advance(1.5)
    local goalNew = P.current.id
    P.emit('arrived', goalOld)
    P.emit('replaced', goalNew)
    advance(.1)
    assert(ns.Nav.Facade().CurrentStop('DungeonPreflight').map == 106,
        'r3 F stale old-goal and own replaced echoes leave new goal intact')

    -- G: wrong dungeon, cancel and unavailable quest state fail closed.
    cleanupR3()
    spotMap, spotX, spotY = 102, .3, .4
    ns.Nav.Reset(); ns.SunkenTemple.SetDungeon('Sunken Temple')
    P = newP(); PathlabAPI = P
    active = {}
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    active = { { questID = 4101, isComplete = false } }
    event('QUEST_ACCEPTED'); advance(1.5)
    local savedG = charSlot()
    assert(savedG and savedG.heldPickup, 'r3 G partial saved state exists')
    setSlotRecord(savedG)
    charSlot().dungeon = 'Some Other Dungeon'
    simulateReloadR3()
    assert(ns.SunkenTemple.lastPlan == nil and ns.SunkenTemple.AutoResume == nil,
        'r3 G wrong dungeon drops saved partial plan and never resumes')
    ns.SunkenTemple.SetDungeon('Sunken Temple')
    local beforeCancel = #sentRoutes
    ns.SunkenTemple.Cancel(); ns.AutoReplan.Stop(); pcall(facade.Cancel, 'DungeonPreflight')
    assert(charSlot() ~= nil and charSlot().plan == nil and charSlot().heldPickup == nil,
        'r3 G cancel clears own partial record explicitly and cannot resume')
    advance(3)
    assert(#sentRoutes == beforeCancel, 'r3 G cancel/wrong dungeon sends nothing')
    -- unavailable quest state during partial reload: defer, then recover fresh.
    cleanupR3()
    spotMap, spotX, spotY = 102, .3, .4
    ns.Nav.Reset(); ns.SunkenTemple.SetDungeon('Sunken Temple')
    P = newP(); PathlabAPI = P
    active = {}
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    active = { { questID = 4101, isComplete = false } }
    event('QUEST_ACCEPTED'); advance(1.5)
    local savedU = charSlot()
    ns.AutoReplan.Stop(); ns.Nav.Reset()
    ns.SunkenTemple.lastPlan = nil; ns.SunkenTemple.lastActions = nil
    ns.SunkenTemple.lastForecast = nil; ns.SunkenTemple.lastHearth = nil
    setSlotRecord(savedU)
    local savedQLog = _G.C_QuestLog
    _G.C_QuestLog = nil
    ns.SunkenTemple.RestoreSaved()
    assert(ns.SunkenTemple.AutoResume == nil and ns.SunkenTemple.lastPlan ~= nil,
        'r3 H unavailable state restores preview only (no AutoResume)')
    local beforeU = #sentRoutes
    advance(3)
    assert(#sentRoutes == beforeU and ns.Nav.Facade().CurrentStop('DungeonPreflight') == nil,
        'r3 H unavailable quest state never auto-sends')
    _G.C_QuestLog = savedQLog
    advance(6)
    assert(#sentRoutes == beforeU and ns.Nav.Facade().CurrentStop('DungeonPreflight') == nil,
        'r3 H restoring quest state still never auto-sends')
    local P6 = newP(); PathlabAPI = P6
    ns.SunkenTemple.ReplanAndGo(); advance(1)
    assert(#sentRoutes == beforeU + 1, 'r3 H manual Go sends one route after recovery')
    assert(routeMaps(sentRoutes[#sentRoutes]) == '102,106',
        'r3 H manual Go keeps pending 102 before new objective 106')
    assert(P6.current and P6.current.map == 102, 'r3 H recovered goal pending 102')

    facade.NavigateRoute = savedR3FacadeNav
    ns.API = savedR3API
    C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition = savedR3Best, savedR3Pos
    ns.Nav.TravelSeconds = savedR3Travel
    ns.SunkenUI = savedR3UI
    PathlabAPI = savedR3Pathlab
    _G.ForeverDungeonJournal_NS = savedR3Journal
    print('ok   review3 A-D reload/partial scenarios plus pin, stale events, wrong dungeon/cancel/unavailable')
end

-- Review-4 regressions (real Nav + LiveRoute + AutoReplan + PathLab stub):
-- split held pickup groups retain identity until all original IDs resolve, and
-- reload/load never auto-writes any PathLab goal (only manual Go takes over).
do
    local savedR4API = ns.API
    local savedR4Journal = _G.ForeverDungeonJournal_NS
    local savedR4Best, savedR4Pos = C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition
    local savedR4Travel = ns.Nav.TravelSeconds
    local savedR4UI = ns.SunkenUI
    local savedR4Pathlab = PathlabAPI
    local facade = ns.Nav.Facade()
    local savedR4FacadeNav = facade.NavigateRoute
    local savedR4Active = facade.Active
    local spotMap, spotX, spotY = 102, .3, .4
    C_Map.GetBestMapForUnit = function() return spotMap end
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return spotX, spotY end } end
    local r4costs = {
        [102] = { [102] = 1, [106] = 1, [107] = 100, [104] = 100 },
        [104] = { [104] = 1, [102] = 100, [106] = 100, [107] = 100 },
        [106] = { [106] = 1, [102] = 50, [107] = 100, [104] = 100 },
        [107] = { [107] = 1, [102] = 100, [106] = 1, [104] = 100 },
    }
    ns.Nav.TravelSeconds = function(from, to)
        if from.z == to.z then return 1 end
        local row = r4costs[from.z]
        return (row and row[to.z]) or 500
    end
    ns.SunkenUI = { IsOpen = function() return false end, Refresh = function() end }
    local sentRoutes = {}
    facade.NavigateRoute = function(who, stops, ...)
        sentRoutes[#sentRoutes + 1] = stops
        return savedR4FacadeNav(who, stops, ...)
    end
    ns.API = function() return facade end
    local function splitFixture()
        return { ADDON_VERSION = '4.0.1', DB = { ['Sunken Temple'] = { quests = {
            { id = 4101, name = 'Alpha', faction = 'Alliance', requires = 1, pickup = 'Giver M', turnin = 'Giver M' },
            { id = 4102, name = 'Beta', faction = 'Alliance', requires = 1, pickup = 'Giver M', turnin = 'Giver M' },
            { id = 4103, name = 'Gamma', faction = 'Alliance', requires = 1, pickup = 'Giver M', turnin = 'Giver M' },
        } } }, QUEST_PREREQ_CHAINS = {}, QUEST_PREREQ_DETAILS = {
            [4101] = { name = 'Alpha', requires = 1, pickup = 'Giver M', turnin = 'Giver M',
                routeGoals = { { 301, 1, spot = { mapID = 106, x = .5, y = .5, label = 'Alpha objective' } } } },
            [4103] = { name = 'Gamma', requires = 1, pickup = 'Giver M', turnin = 'Giver M',
                routeGoals = { { 302, 1, spot = { mapID = 106, x = .5, y = .5, label = 'Gamma objective' } } } },
        }, QUEST_START_MAPS = {
            [4101] = { mapID = 102, x = .3, y = .4, targetName = 'Giver M' },
            [4102] = { mapID = 102, x = .3, y = .4, targetName = 'Giver M' },
            [4103] = { mapID = 102, x = .3, y = .4, targetName = 'Giver M' },
        }, MAP_QUEST_PINS = {} }
    end
    local function plainFixture()
        return { ADDON_VERSION = '4.0.1', DB = { ['Sunken Temple'] = { quests = {
            { id = 4101, name = 'Alpha', faction = 'Alliance', requires = 1, pickup = 'Giver M', turnin = 'Giver M' },
            { id = 4102, name = 'Beta', faction = 'Alliance', requires = 1, pickup = 'Giver M', turnin = 'Giver M' },
        } } }, QUEST_PREREQ_CHAINS = {}, QUEST_PREREQ_DETAILS = {
            [4101] = { name = 'Alpha', requires = 1, pickup = 'Giver M', turnin = 'Giver M',
                routeGoals = { { 301, 1, spot = { mapID = 106, x = .5, y = .5, label = 'Alpha objective' } } } },
        }, QUEST_START_MAPS = {
            [4101] = { mapID = 102, x = .3, y = .4, targetName = 'Giver M' },
            [4102] = { mapID = 102, x = .3, y = .4, targetName = 'Giver M' },
        }, MAP_QUEST_PINS = {} }
    end
    local function newP(initial)
        local P = { version = 3, goals = {}, nextID = 0, current = initial, subs = {}, setCalls = 0, clearCalls = 0 }
        function P.SetGoal(map, x, y, title, opts)
            P.setCalls = P.setCalls + 1
            local prev = P.current
            if prev and prev.map == map and prev.x == x and prev.y == y
                and prev.owner == opts.owner and prev.held == opts.hold then
                prev.title = title; return true, prev.id
            end
            P.nextID = P.nextID + 1
            local g = { id = P.nextID, map = map, x = x, y = y, title = title,
                owner = opts.owner, held = opts.hold, state = 'route', seconds = 30 }
            P.current = g; P.goals[#P.goals + 1] = g
            return true, g.id
        end
        function P.ClearGoal(id)
            if P.current and (id == nil or id == P.current.id) then
                P.current = nil; P.clearCalls = P.clearCalls + 1
            end
        end
        function P.GetGoal() return P.current end
        function P.Subscribe(cb) P.subs[#P.subs + 1] = cb; return function() end end
        function P.emit(ev, id) for _, cb in ipairs(P.subs) do cb(ev, id) end end
        return P
    end
    local function cleanupR4()
        ns.AutoReplan.Stop(); ns.Nav.Reset(); ns.SunkenTemple.Cancel()
        pcall(facade.Cancel, 'DungeonPreflight')
        _G.DungeonPreflightDB = {}
        active, done, bag = {}, {}, {}
        sentRoutes = {}; timers = {}; clock = 0
    end
    local function checkPairedR4(tag, plan, originMap)
        assert(plan and plan.stops and plan.travel, tag .. ': missing plan/travel')
        local total = 0
        for i, st in ipairs(plan.stops) do
            local legs = plan.travel[i]
            assert(legs and legs[1] and legs[1].from
                and legs[1].from.z == (i == 1 and (plan.origin and plan.origin.z or originMap)
                    or plan.stops[i - 1].z), tag .. ': leg from mismatch ' .. i)
            for _, leg in ipairs(legs) do
                assert(leg.to and leg.to.z == st.z, tag .. ': leg to mismatch ' .. i)
                total = total + (tonumber(leg.seconds) or 0)
            end
        end
        assert(math.abs(total - plan.seconds) < 1e-6, tag .. ': travel total mismatch')
    end
    local function routeMapsR4(stops)
        local t = {}
        for i, st in ipairs(stops or {}) do t[i] = tostring(st.map or st.z) end
        return table.concat(t, ',')
    end
    local function heldSaved()
        local saved = _G.DungeonPreflightDB and charSlot()
        return saved and saved.heldPickup
    end
    local function assertHeldAll(tag)
        local h = heldSaved()
        assert(h and h.dungeon == 'Sunken Temple' and #h.ids == 3
            and h.ids[1] == 4101 and h.ids[2] == 4102 and h.ids[3] == 4103,
            tag .. ': original held IDs retained')
    end
    local function reloadR4()
        ns.AutoReplan.Stop(); ns.Nav.Reset()
        ns.SunkenTemple.lastPlan = nil; ns.SunkenTemple.lastActions = nil
        ns.SunkenTemple.lastForecast = nil; ns.SunkenTemple.lastHearth = nil
        ns.SunkenTemple.RestoreSaved()
    end
    local function setupPartialR4()
        cleanupR4(); spotMap, spotX, spotY = 102, .3, .4
        _G.ForeverDungeonJournal_NS = plainFixture()
        ns.SunkenTemple.SetDungeon('Sunken Temple')
        local P = newP(); PathlabAPI = P
        active = {}
        ns.SunkenTemple.ReplanAndGo(); advance(.5)
        active = { { questID = 4101, isComplete = false } }
        event('QUEST_ACCEPTED'); advance(1.5)
        return P
    end
    local function setupOrdinaryR4()
        cleanupR4(); spotMap, spotX, spotY = 102, .3, .4
        _G.ForeverDungeonJournal_NS = plainFixture()
        ns.SunkenTemple.SetDungeon('Sunken Temple')
        local P = newP(); PathlabAPI = P
        active = {}
        ns.SunkenTemple.ReplanAndGo(); advance(.5)
        return P
    end

    -- 1. Split held IDs: accepting one current stop must not release remaining
    -- held pending 4102; repeated split/rejoin keeps forced pending first.
    cleanupR4(); spotMap, spotX, spotY = 102, .3, .4
    _G.ForeverDungeonJournal_NS = splitFixture()
    ns.SunkenTemple.SetDungeon('Sunken Temple')
    local P = newP(); PathlabAPI = P
    active = {}
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    assert(routeMapsR4(sentRoutes[#sentRoutes]) == '102', 'r4 split initial route')
    assertHeldAll('r4 split initial')
    _G.ForeverDungeonJournal_NS.QUEST_START_MAPS[4101] = { mapID = 107, x = .7, y = .7, targetName = 'Giver M2' }
    active = { { questID = 4103, isComplete = false } }
    event('QUEST_ACCEPTED'); advance(1.5)
    local planSplit1 = ns.SunkenTemple.lastPlan
    assert(planSplit1.stops[1].z == 107 and planSplit1.stops[1].acceptIDs
        and planSplit1.stops[1].acceptIDs[1] == 4101,
        'r4 split partial pins moved Alpha 107 first')
    assertHeldAll('r4 split partial')
    checkPairedR4('r4 split partial', planSplit1, 102)
    spotMap, spotX, spotY = 107, .7, .7
    active = { { questID = 4103, isComplete = false }, { questID = 4101, isComplete = false } }
    event('QUEST_ACCEPTED'); advance(1.5)
    local planSplit2 = ns.SunkenTemple.lastPlan
    assert(planSplit2.stops[1].z == 102 and planSplit2.stops[1].actions[1] == 'take Beta'
        and planSplit2.stops[1].acceptIDs and planSplit2.stops[1].acceptIDs[1] == 4102,
        'r4 split accepted advance keeps pending held 4102 at 102 forced first')
    assertHeldAll('r4 split after Alpha accepted')
    assert(routeMapsR4(sentRoutes[#sentRoutes]) == routeMapsR4((function()
        local t = {}; for _, st in ipairs(planSplit2.stops) do t[#t+1] = { map = st.z } end; return t end)()),
        'r4 split sent route matches fresh forced-first plan')
    checkPairedR4('r4 split after Alpha accepted', planSplit2, 107)
    -- Repeated split/rejoin cycle via location changes and QUEST_LOG_UPDATE.
    _G.ForeverDungeonJournal_NS.QUEST_START_MAPS[4102] = { mapID = 107, x = .8, y = .8, targetName = 'Giver M3' }
    event('QUEST_LOG_UPDATE'); advance(1.5)
    local planRejoin = ns.SunkenTemple.lastPlan
    assert(planRejoin.stops[1].z == 107 and planRejoin.stops[1].actions[1] == 'take Beta',
        'r4 repeated rejoin moves forced pending Beta to 107')
    assertHeldAll('r4 repeated rejoin at 107')
    checkPairedR4('r4 repeated rejoin at 107', planRejoin, 107)
    _G.ForeverDungeonJournal_NS.QUEST_START_MAPS[4102] = { mapID = 102, x = .3, y = .4, targetName = 'Giver M' }
    event('QUEST_LOG_UPDATE'); advance(1.5)
    local planResplit = ns.SunkenTemple.lastPlan
    assert(planResplit.stops[1].z == 102 and planResplit.stops[1].actions[1] == 'take Beta',
        'r4 repeated split moves forced pending Beta back to 102')
    assertHeldAll('r4 repeated split back at 102')
    checkPairedR4('r4 repeated split back at 102', planResplit, 107)
    spotMap, spotX, spotY = 102, .3, .4
    active = { { questID = 4101, isComplete = false }, { questID = 4102, isComplete = false },
        { questID = 4103, isComplete = false } }
    event('QUEST_ACCEPTED'); advance(1.5)
    local planAll = ns.SunkenTemple.lastPlan
    assert(planAll.stops[1].z == 106, 'r4 all accepted releases held priority to objectives 106')
    for _, st in ipairs(planAll.stops) do
        assert(st.z ~= 102, 'r4 all accepted drops completed pickup 102')
    end
    assert(heldSaved() == nil, 'r4 all accepted clears held identity')
    checkPairedR4('r4 all accepted', planAll, 102)

    -- 2. Foreign/ownerless goal on reload: preview only, no auto send and no
    --    goal write; foreign goal stays untouched across time/events. Manual
    --    Go intentionally takes a readable foreign goal over.
    setupPartialR4()
    reloadR4()
    local foreign = { id = 900, owner = 'AnotherAddon', map = 104, x = .6, y = .7, held = false, state = 'route' }
    local P2 = newP(foreign); PathlabAPI = P2
    local beforeForeign = #sentRoutes
    assert(ns.SunkenTemple.AutoResume == nil, 'r4 AutoResume removed')
    assert(ns.SunkenTemple.lastPlan ~= nil, 'r4 preview restored beside foreign goal')
    advance(2)
    assert(#sentRoutes == beforeForeign and P2.current == foreign and P2.setCalls == 0
        and P2.clearCalls == 0, 'r4 reload preserves foreign PathLab goal and sends nothing')
    assert(facade.CurrentStop('DungeonPreflight') == nil, 'r4 foreign has no own stop')
    assert(charSlot() and charSlot().heldPickup, 'r4 partial preview keeps inert held hint')
    -- foreign events / clear never auto-start our journey
    P2.current = nil
    P2.emit('cleared', 900)
    advance(5)
    assert(P2.current == nil and #sentRoutes == beforeForeign and not ns.AutoReplan.IsWatching(),
        'r4 foreign clear event never triggers an automatic start')
    -- Manual Go intentionally takes over the readable foreign goal (restored).
    P2.current = foreign
    ns.SunkenTemple.ReplanAndGo(); advance(1)
    assert(#sentRoutes == beforeForeign + 1 and P2.current
        and P2.current.owner == 'DungeonPreflight' and P2.clearCalls == 0,
        'r4 manual Go takes over foreign ownership without clearing it')
    local planF = ns.SunkenTemple.lastPlan
    assert(planF.stops[1].z == 102 and planF.stops[1].actions[1] == 'take Beta',
        'r4 manual takeover forces pending 102 first')
    checkPairedR4('r4 manual foreign takeover', planF, 102)
    -- foreign replacement while our journey is live ends ours, is not overwritten
    local replacement = { id = 901, owner = 'AnotherAddon', map = 104, x = .6, y = .7, held = false, state = 'route' }
    P2.current = replacement
    P2.emit('replaced', 901)
    advance(.1)
    assert(P2.current == replacement and P2.current.owner == 'AnotherAddon'
        and facade.CurrentStop('DungeonPreflight') == nil,
        'r4 foreign replacement ends own journey and is not overwritten')
    assert(charSlot() and charSlot().plan == nil and charSlot().journeyActive == nil
        and charSlot().journeyGoal == nil,
        'r4 foreign replacement clears preview record (no markers)')

    -- 3. Ordinary reload with a foreign goal: same no-auto behavior; manual Go
    --    starts only when the player presses it.
    setupOrdinaryR4()
    reloadR4()
    local foreign2 = { id = 910, owner = 'AnotherAddon', map = 104, x = .6, y = .7, held = false, state = 'route' }
    local P3 = newP(foreign2); PathlabAPI = P3
    local beforeOrd = #sentRoutes
    assert(ns.SunkenTemple.AutoResume == nil and ns.SunkenTemple.lastPlan ~= nil,
        'r4 ordinary reload preview only')
    advance(2)
    assert(#sentRoutes == beforeOrd and P3.current == foreign2 and P3.setCalls == 0,
        'r4 ordinary reload never overwrites foreign goal')
    ns.SunkenTemple.ReplanAndGo(); advance(1)
    assert(#sentRoutes == beforeOrd + 1 and P3.current
        and P3.current.owner == 'DungeonPreflight' and P3.current.map == 102,
        'r4 ordinary manual Go owns goal 102 after takeover')
    local planOrd = ns.SunkenTemple.lastPlan
    checkPairedR4('r4 ordinary manual', planOrd, 102)

    -- 4. Unavailable api.Active / ownerless goal: reload never runs ownership
    --    checks or writes; manual Go takes over a readable ownerless goal.
    setupPartialR4()
    reloadR4()
    local P4 = newP(); PathlabAPI = P4
    facade.Active = function() error('ownership unavailable') end
    local beforeUnknown = #sentRoutes
    advance(2)
    assert(#sentRoutes == beforeUnknown and P4.current == nil and P4.setCalls == 0,
        'r4 unavailable api.Active: reload sends nothing')
    assert(charSlot() and charSlot().heldPickup,
        'r4 unavailable api.Active keeps preview held hint')
    facade.Active = savedR4Active
    local ambiguous = { id = 920, owner = nil, map = 104, x = .6, y = .7, held = false, state = 'route' }
    P4.current = ambiguous
    advance(5)
    assert(#sentRoutes == beforeUnknown and P4.current == ambiguous and P4.setCalls == 0,
        'r4 ambiguous ownerless PathLab goal is never auto-replaced')
    ns.SunkenTemple.ReplanAndGo(); advance(1)
    assert(#sentRoutes == beforeUnknown + 1 and P4.current
        and P4.current.owner == 'DungeonPreflight' and P4.current.map == 102,
        'r4 manual Go recovers by intentionally taking over ownerless goal')
    checkPairedR4('r4 manual ownerless', ns.SunkenTemple.lastPlan, 102)

    -- 5. Explicit manual Go remains a separate, allowed takeover path.
    setupOrdinaryR4()
    reloadR4()
    local foreign3 = { id = 930, owner = 'AnotherAddon', map = 104, x = .6, y = .7, held = false, state = 'route' }
    local P5 = newP(foreign3); PathlabAPI = P5
    local beforeManual = #sentRoutes
    advance(2)
    assert(#sentRoutes == beforeManual and P5.current == foreign3,
        'r4 manual takeover: reload preserves foreign')
    ns.SunkenTemple.ReplanAndGo(); advance(1)
    assert(#sentRoutes == beforeManual + 1 and P5.current
        and P5.current.owner == 'DungeonPreflight',
        'r4 explicit manual Go takes over foreign ownership')

    facade.Active = savedR4Active
    facade.NavigateRoute = savedR4FacadeNav
    ns.API = savedR4API
    C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition = savedR4Best, savedR4Pos
    ns.Nav.TravelSeconds = savedR4Travel
    ns.SunkenUI = savedR4UI
    PathlabAPI = savedR4Pathlab
    _G.ForeverDungeonJournal_NS = savedR4Journal
    print('ok   review4 split/rejoin held IDs retained; no auto-send on load; manual Go takeover only')
end

-- Review-5 ownership boundary + single-flight resume regressions (real Nav +
-- LiveRoute + AutoReplan + PathLab stubs).
do
    local savedR5API = ns.API
    local savedR5Journal = _G.ForeverDungeonJournal_NS
    local savedR5Best, savedR5Pos = C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition
    local savedR5Travel = ns.Nav.TravelSeconds
    local savedR5UI = ns.SunkenUI
    local savedR5Pathlab = PathlabAPI
    local savedR5Secret = issecretvalue
    local facade = ns.Nav.Facade()
    local savedR5FacadeNav = facade.NavigateRoute
    local spotMap, spotX, spotY = 102, .3, .4
    C_Map.GetBestMapForUnit = function() return spotMap end
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return spotX, spotY end } end
    local r5costs = {
        [102] = { [102] = 1, [104] = 100, [106] = 1 },
        [104] = { [104] = 1, [102] = 100, [106] = 100 },
        [106] = { [106] = 1, [102] = 1, [104] = 100 },
    }
    ns.Nav.TravelSeconds = function(from, to)
        if from.z == to.z then return 1 end
        local row = r5costs[from.z]
        return (row and row[to.z]) or 500
    end
    ns.SunkenUI = { IsOpen = function() return false end, Refresh = function() end }
    local sentRoutes = {}
    facade.NavigateRoute = function(who, stops, ...)
        sentRoutes[#sentRoutes + 1] = stops
        return savedR5FacadeNav(who, stops, ...)
    end
    ns.API = function() return facade end
    local function routeMapsR5(stops)
        local t = {}
        for i, st in ipairs(stops or {}) do t[i] = tostring(st.map or st.z) end
        return table.concat(t, ",")
    end
    local function r5Fixture(quests)
        return { ADDON_VERSION = "4.0.1", DB = { ["Sunken Temple"] = { quests = quests or {
            { id = 4101, name = "Alpha", faction = "Alliance", requires = 1, pickup = "Giver M", turnin = "Giver M" },
            { id = 4102, name = "Beta", faction = "Alliance", requires = 1, pickup = "Giver M", turnin = "Giver M" },
        } } }, QUEST_PREREQ_CHAINS = {}, QUEST_PREREQ_DETAILS = {
            [4101] = { name = "Alpha", requires = 1, pickup = "Giver M", turnin = "Giver M",
                routeGoals = { { 301, 1, spot = { mapID = 106, x = .5, y = .5, label = "Alpha objective" } } } },
        }, QUEST_START_MAPS = {
            [4101] = { mapID = 102, x = .3, y = .4, targetName = "Giver M" },
            [4102] = { mapID = 102, x = .3, y = .4, targetName = "Giver M" },
        }, MAP_QUEST_PINS = {} }
    end
    local function newP5(initial)
        local P = { version = 3, goals = {}, nextID = 0, current = initial, subs = {}, setCalls = 0, clearCalls = 0 }
        function P.SetGoal(map, x, y, title, opts)
            P.setCalls = P.setCalls + 1
            local prev = P.current
            if prev and prev.map == map and prev.x == x and prev.y == y
                and prev.owner == opts.owner and prev.held == opts.hold then
                prev.title = title
                return true, prev.id
            end
            P.nextID = P.nextID + 1
            local g = { id = P.nextID, map = map, x = x, y = y, title = title,
                owner = opts.owner, held = opts.hold, state = "route", seconds = 30 }
            P.current = g
            P.goals[#P.goals + 1] = g
            return true, g.id
        end
        function P.ClearGoal(id)
            if P.current and (id == nil or id == P.current.id) then
                P.current = nil
                P.clearCalls = P.clearCalls + 1
            end
        end
        function P.GetGoal() return P.current end
        function P.Subscribe(cb)
            P.subs[#P.subs + 1] = cb
            return function()
                for i = #P.subs, 1, -1 do if P.subs[i] == cb then table.remove(P.subs, i) end end
            end
        end
        function P.emit(ev, id) for _, cb in ipairs(P.subs) do cb(ev, id) end end
        function P.arrive()
            if P.current then P.current.state = "arrived" end
            P.emit("arrived", P.current and P.current.id)
        end
        return P
    end
    local function cleanupR5()
        ns.AutoReplan.Stop(); ns.SunkenTemple.Cancel()
        pcall(facade.Cancel, "DungeonPreflight")
        ns.Nav.Reset()
        _G.DungeonPreflightDB = {}
        active, done, bag = {}, {}, {}
        timers = {}
        clock = 0
        sentRoutes = {}
        spotMap, spotX, spotY = 102, .3, .4
    end
    local function reloadR5()
        ns.AutoReplan.Stop(); ns.Nav.Reset()
        ns.SunkenTemple.lastPlan = nil; ns.SunkenTemple.lastActions = nil
        ns.SunkenTemple.lastForecast = nil; ns.SunkenTemple.lastHearth = nil
        ns.SunkenTemple.RestoreSaved()
    end
    local function setupPartialR5()
        cleanupR5()
        _G.ForeverDungeonJournal_NS = r5Fixture()
        ns.SunkenTemple.SetDungeon("Sunken Temple")
        local P = newP5(); PathlabAPI = P
        active = {}
        ns.SunkenTemple.ReplanAndGo(); advance(.5)
        active = { { questID = 4101, isComplete = false } }
        event("QUEST_ACCEPTED"); advance(1.5)
        assert(ns.SunkenTemple.lastPlan and ns.SunkenTemple.lastPlan.stops[1].z == 102, "r5 partial setup")
        return P
    end

    -- 1. Foreign takeover with a batched (not yet delivered) replaced event.
    cleanupR5()
    _G.ForeverDungeonJournal_NS = r5Fixture()
    ns.SunkenTemple.SetDungeon("Sunken Temple")
    local P = newP5(); PathlabAPI = P
    active = {}
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    assert(routeMapsR5(sentRoutes[#sentRoutes]) == "102", "r5 race initial route")
    assert(ns.AutoReplan.IsWatching(), "r5 race watch armed")
    local foreignRace = { id = 900, owner = "AnotherAddon", map = 104, x = .6, y = .7, held = false, state = "route" }
    P.current = foreignRace
    assert(facade.CurrentStop("DungeonPreflight") == nil, "r5 race foreign goal is not exposed as own stop")
    assert(facade.Active() == true, "r5 race foreign goal counts as active")
    local routesBeforeRace = #sentRoutes
    local writesBeforeRace = P.setCalls
    active = { { questID = 4101, isComplete = false } }
    event("QUEST_ACCEPTED"); advance(1.5)
    assert(P.current == foreignRace and P.current.owner == "AnotherAddon",
        "r5 race automatic replan never overwrites a foreign goal before the replaced event")
    assert(#sentRoutes == routesBeforeRace and P.setCalls == writesBeforeRace,
        "r5 race automatic replan does not dispatch over stale CurrentStop")

    -- 2. Nav.Reset unsubscribes its old PathLab callback before re-hooking.
    cleanupR5()
    local resetP = newP5(); PathlabAPI = resetP
    ns.Nav.PathLab(); ns.Nav.PathLab()
    local subsBefore528 = #resetP.subs
    ns.Nav.Reset()
    ns.Nav.PathLab()
    assert(#resetP.subs == subsBefore528, "r5 reset re-hooks PathLab without duplicate callbacks")
    local routeNotes = 0
    facade.Subscribe(function(ch) if ch.goal_event then routeNotes = routeNotes + 1 end end)
    resetP.emit("route", 900)
    assert(routeNotes == 0, "r5 foreign PathLab events emit no resume goal_event hook")

    -- 3. Foreign goal across reload: no automatic send, no retry timers, and
    --    no write to the foreign goal across time or foreign events.
    setupPartialR5()
    reloadR5()
    local foreignBlocked = { id = 910, owner = "AnotherAddon", map = 104, x = .6, y = .7, held = false, state = "route" }
    local P2 = newP5(foreignBlocked); PathlabAPI = P2
    local beforeBlocked = #sentRoutes
    assert(ns.SunkenTemple.AutoResume == nil, "r5 AutoResume removed")
    assert(ns.SunkenTemple.lastPlan ~= nil, "r5 preview restored")
    advance(2)
    local c1 = #timers
    for _ = 1, 5 do P2.emit("route", 910) end
    local c2 = #timers
    advance(12)
    local c4 = #timers
    assert(#sentRoutes == beforeBlocked and P2.setCalls == 0 and P2.clearCalls == 0,
        "r5 foreign reload sends nothing and never writes the foreign goal")
    assert(P2.current == foreignBlocked and P2.current.owner == "AnotherAddon",
        "r5 foreign goal preserved")
    assert(c2 == c1 and c4 <= 2,
        "r5 no resume retry timer chain (c1,c2,c4=" .. c1 .. "," .. c2 .. "," .. c4 .. ")")
    P2.current = nil
    P2.emit("cleared", 910)
    advance(3)
    assert(#sentRoutes == beforeBlocked and P2.current == nil and not ns.AutoReplan.IsWatching(),
        "r5 foreign clear never auto-starts a journey")
    -- manual Go after the foreign goal is gone starts on a now-free goal
    ns.SunkenTemple.ReplanAndGo(); advance(1)
    assert(#sentRoutes == beforeBlocked + 1 and P2.current and P2.current.owner == "DungeonPreflight"
        and P2.current.map == 102, "r5 manual Go starts once the foreign goal is clear")

    -- 4. Throwing quest-log reads and secret predicates fail closed without
    --    auto-sending or breaking the reload path.
    setupPartialR5()
    local P4 = newP5(); PathlabAPI = P4
    local beforeRead = #sentRoutes
    local savedGetInfo = C_QuestLog.GetInfo
    C_QuestLog.GetInfo = function() error("quest log read failed") end
    reloadR5()
    local okErr = pcall(advance, 2)
    assert(okErr, "r5 throwing GetInfo does not abort reload")
    assert(#sentRoutes == beforeRead and P4.current == nil, "r5 throwing GetInfo sends nothing")
    C_QuestLog.GetInfo = savedGetInfo
    advance(10)
    assert(#sentRoutes == beforeRead and P4.current == nil and not ns.AutoReplan.IsWatching(),
        "r5 restoring quest-log read never auto-sends")
    ns.SunkenTemple.ReplanAndGo(); advance(1)
    assert(#sentRoutes == beforeRead + 1 and P4.current and P4.current.map == 102,
        "r5 manual Go recovers after quest-log read is restored")

    setupPartialR5()
    local P4b = newP5(); PathlabAPI = P4b
    local beforeSecret = #sentRoutes
    local savedRec = charSlot()
    local savedPlanBefore = savedRec and savedRec.plan
    issecretvalue = function() error("issecretvalue exploded") end
    reloadR5()
    local okSecretErr = pcall(advance, 2)
    assert(okSecretErr, "r5 throwing secret predicate does not abort reload")
    assert(#sentRoutes == beforeSecret and P4b.current == nil
        and charSlot() and charSlot().plan == savedPlanBefore,
        "r5 throwing secret predicate fails closed: no send, no write")
    issecretvalue = savedR5Secret
    ns.SunkenTemple.RestoreSaved()
    advance(10)
    assert(#sentRoutes == beforeSecret and P4b.current == nil and ns.SunkenTemple.lastPlan ~= nil,
        "r5 restored secret predicate hydrates preview only, no auto-send")
    ns.SunkenTemple.ReplanAndGo(); advance(1)
    assert(#sentRoutes == beforeSecret + 1 and P4b.current and P4b.current.map == 102,
        "r5 manual Go works after secret predicate is restored")

    -- 5. Malformed substeps fail closed in Send and keep the pickup gate armed.
    cleanupR5()
    _G.ForeverDungeonJournal_NS = r5Fixture()
    ns.SunkenTemple.SetDungeon("Sunken Temple")
    local P5 = newP5(); PathlabAPI = P5
    active = {}
    ns.SunkenTemple.Begin("before", false); advance(.5)
    local plan5 = ns.SunkenTemple.lastPlan
    assert(plan5 and plan5.stops[1], "r5 malformed plan built")
    plan5.stops[1].acceptIDs = nil
    plan5.stops[1].substeps = { foo = "bad" }
    local beforeMal = #sentRoutes
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    local sentMal = sentRoutes[#sentRoutes]
    assert(#sentRoutes == beforeMal + 1 and sentMal[1].acceptIDs == false,
        "r5 non-array substeps send a fail-closed marker instead of dropping the gate")
    P5.arrive(); advance(.1)
    assert(facade.CurrentStop("DungeonPreflight") and facade.CurrentStop("DungeonPreflight").index == 1,
        "r5 non-array substep gate waits on arrival")
    active = { { questID = 4101, isComplete = false }, { questID = 4102, isComplete = false } }
    event("QUEST_ACCEPTED"); advance(.5)
    assert(P5.current and P5.current.owner == "DungeonPreflight"
        and facade.CurrentStop("DungeonPreflight") and facade.CurrentStop("DungeonPreflight").index == 1,
        "r5 non-array substep gate stays fail-closed even when quests are accepted")
    ns.AutoReplan.Stop(); ns.SunkenTemple.Cancel()
    cleanupR5()
    _G.ForeverDungeonJournal_NS = r5Fixture()
    ns.SunkenTemple.SetDungeon("Sunken Temple")
    local P5b = newP5(); PathlabAPI = P5b
    active = {}
    ns.SunkenTemple.Begin("before", false); advance(.5)
    local plan5b = ns.SunkenTemple.lastPlan
    plan5b.stops[1].acceptIDs = nil
    plan5b.stops[1].substeps = { "garbage" }
    beforeMal = #sentRoutes
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    sentMal = sentRoutes[#sentRoutes]
    assert(#sentRoutes == beforeMal + 1 and sentMal[1].acceptIDs == false,
        "r5 garbage substeps also send a fail-closed marker")
    P5b.arrive(); advance(.1)
    assert(facade.CurrentStop("DungeonPreflight") and facade.CurrentStop("DungeonPreflight").index == 1,
        "r5 garbage substep gate waits on arrival")

    -- 6. Manual Go pricing with a foreign goal appearing mid-price: the
    --    explicit player action intentionally takes over the readable goal at
    --    the final side effect (never clears it).
    setupPartialR5()
    reloadR5()
    local P6 = newP5(); PathlabAPI = P6
    local beforeRaceResume = #sentRoutes
    local foreignPricing = { id = 950, owner = "AnotherAddon", map = 104, x = .6, y = .7, held = false, state = "route" }
    local realStart = ns.LiveRoute.Start
    local startedPricing = false
    ns.LiveRoute.Start = function(...)
        local cancel, err = realStart(...)
        P6.current = foreignPricing
        startedPricing = true
        return cancel, err
    end
    assert(ns.SunkenTemple.lastPlan ~= nil, "r5 pricing race preview restored")
    -- move away from the restored plan origin so ReplanAndGo re-prices fresh
    spotMap, spotX, spotY = 101, .1, .1
    ns.SunkenTemple.ReplanAndGo(); advance(3)
    ns.LiveRoute.Start = realStart
    assert(startedPricing, "r5 manual Go priced")
    assert(P6.current and P6.current.owner == "DungeonPreflight" and P6.clearCalls == 0,
        "r5 manual Go intentionally takes over foreign goal appearing during pricing")
    assert(#sentRoutes == beforeRaceResume + 1, "r5 one manual send")
    local plan6 = ns.SunkenTemple.lastPlan
    assert(plan6 and plan6.stops[1].z == 102 and plan6.stops[1].acceptIDs
        and plan6.stops[1].acceptIDs[1] == 4102,
        "r5 manual re-price keeps pending pickup stop gate")

    -- 7. A foreign goal disappearing without any event still never starts a
    --    journey; the preview wait/watch does not poll it.
    setupPartialR5()
    reloadR5()
    local P7 = newP5({ id = 960, owner = "AnotherAddon", map = 104, x = .6, y = .7, held = false, state = "route" })
    PathlabAPI = P7
    local beforeFallback = #sentRoutes
    advance(2)
    P7.current = nil
    advance(6)
    assert(#sentRoutes == beforeFallback and P7.current == nil and not ns.AutoReplan.IsWatching(),
        "r5 no time-based start after foreign goal disappears")
    ns.SunkenTemple.ReplanAndGo(); advance(1)
    assert(#sentRoutes == beforeFallback + 1 and P7.current and P7.current.owner == "DungeonPreflight"
        and P7.current.map == 102, "r5 manual Go starts after foreign goal disappears")

    -- 8. Cancel after reload clears the own preview record and leaves the
    --    foreign goal untouched; nothing starts later.
    setupPartialR5()
    reloadR5()
    local foreignCancel = { id = 970, owner = "AnotherAddon", map = 104, x = .6, y = .7, held = false, state = "route" }
    local P8 = newP5(foreignCancel); PathlabAPI = P8
    local beforeCancel = #sentRoutes
    advance(2)
    ns.SunkenTemple.Cancel()
    advance(10)
    assert(#sentRoutes == beforeCancel and P8.current == foreignCancel
        and P8.setCalls == 0 and P8.clearCalls == 0,
        "r5 cancel keeps the foreign goal and never writes PathLab")
    assert(charSlot() ~= nil and charSlot().plan == nil and charSlot().journeyActive == nil,
        "r5 cancel clears own preview record explicitly")
    advance(10)
    assert(#sentRoutes == beforeCancel, "r5 nothing starts after cancel")

    facade.NavigateRoute = savedR5FacadeNav
    ns.API = savedR5API
    C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition = savedR5Best, savedR5Pos
    ns.Nav.TravelSeconds = savedR5Travel
    ns.SunkenUI = savedR5UI
    PathlabAPI = savedR5Pathlab
    _G.ForeverDungeonJournal_NS = savedR5Journal
    issecretvalue = savedR5Secret
    print("ok   review5 ownership boundary, no resume retry, throwing reads and malformed substeps")
end

-- ---------------------------------------------------------------------------
-- Quest-event freshness + synchronous pass coalescing: an objective kill tick
-- fires QUEST_LOG_UPDATE + BAG_UPDATE_DELAYED without changing anything the
-- planner reads. Events are still coalesced into one debounced tick plus one
-- 1.5s follow-up, and one synchronous tick builds the journal snapshot once
-- (previewTick hands it to Begin; a journey replan shares it between signature,
-- Begin and Send). Snapshots are NOT cached across events: every tick rebuilds
-- from live JournalData + QuestieSupplement so QuestieDB readiness/errors,
-- closure-backed hooks, in-place journal edits and same-identity mutations are
-- always observed, and item/quest state changes reach the preview and journey.
-- Deterministic fixture: exact counts, no timing assertions.
-- ---------------------------------------------------------------------------
do
    local savedQA = ns.API
    local savedQJournal = _G.ForeverDungeonJournal_NS
    local savedQUI = ns.SunkenUI
    local savedQPathlab = PathlabAPI
    local savedQDB = _G.DungeonPreflightDB
    local savedQHearth = ns.HearthHint

    local function questJournal()
        return {
            DB = { ['Sunken Temple'] = { entrance = { mapID = 102, x = .3, y = .4, label = 'Entrance' }, quests = {
                { id = 5002, name = 'Item Step', faction = 'Alliance', requires = 1, pickup = 'Collector', turnin = 'Collector' },
                { id = 5001, name = 'Chain First', faction = 'Alliance', requires = 1, pickup = 'Giver', turnin = 'Giver' },
            } } },
            QUEST_PREREQ_CHAINS = {
                [5001] = { { id = 5000, name = 'Root' } },
                [5002] = { { id = 5001, name = 'Chain First' } },
            },
            QUEST_PREREQ_DETAILS = {
                [5000] = { name = 'Root', requires = 1, pickup = 'Starter', turnin = 'Starter',
                    routeGoals = {
                        { 501, 3, spot = { mapID = 103, x = .4, y = .5, label = 'Item A' } },
                        { 502, 4, spot = { mapID = 104, x = .6, y = .7, label = 'Item B' } },
                    } },
            },
            QUEST_START_MAPS = {
                [5000] = { mapID = 102, x = .3, y = .4, targetName = 'Starter' },
                [5001] = { mapID = 105, x = .8, y = .9, targetName = 'Giver' },
                [5002] = { mapID = 106, x = .2, y = .2, targetName = 'Collector' },
            },
            TURNIN_SPOTS = {},
            MAP_QUEST_PINS = {},
        }
    end

    local evOwner, evEnded
    local evSubmissions = {}
    -- Hearth advice has its own async verification read; stub it out here so
    -- the counts below isolate the quest-event change pass itself.
    ns.HearthHint = { Start = function() return function() end end, Lines = function() return {} end }
    local evAPI = { version = 2, minor = 18,
        Estimate = function() return 20 end,
        CurrentStop = function(who) if evOwner == who then return 1 end return nil, 'none' end,
        Active = function() return evOwner ~= nil end,
        Ended = function() if evEnded then return evEnded end return nil, 'none' end,
        NavigateRoute = function(who, stops)
            evOwner = who; evEnded = nil; evSubmissions[#evSubmissions + 1] = stops; return true
        end,
        Cancel = function(who)
            if evOwner ~= who then return false end
            evOwner = nil; evEnded = 'cancelled'; return true
        end,
        Subscribe = function() return function() end end,
    }

    local readCalls, applyCalls, actionCalls = 0, 0, 0
    local realRead, realApply, realActions = ns.JournalData.Read, ns.QuestieSupplement.Apply, ns.ChainPlanner.Actions
    ns.JournalData.Read = function(...) readCalls = readCalls + 1; return realRead(...) end
    ns.QuestieSupplement.Apply = function(...) applyCalls = applyCalls + 1; return realApply(...) end
    ns.ChainPlanner.Actions = function(...) actionCalls = actionCalls + 1; return realActions(...) end

    local refreshed = 0
    local function resetCounts()
        readCalls, applyCalls, actionCalls, refreshed = 0, 0, 0, 0
    end
    local function stopAt(z)
        for _, st in ipairs((ns.SunkenTemple.lastPlan and ns.SunkenTemple.lastPlan.stops) or {}) do
            if st.z == z then return true end
        end
        return false
    end
    local function stagePreview(journal, activeRows, bagCounts)
        _G.ForeverDungeonJournal_NS = journal
        ns.API = function() return evAPI end
        PathlabAPI = nil
        evOwner, evEnded = nil, nil
        for i = #evSubmissions, 1, -1 do evSubmissions[i] = nil end
        combat = false
        active, done, bag = activeRows, {}, bagCounts or {}
        ns.SunkenUI = { IsOpen = function() return false end, Refresh = function() refreshed = refreshed + 1 end }
        ns.SunkenTemple.Cancel()
        _G.DungeonPreflightDB = {}
        ns.SunkenTemple.SetDungeon('Sunken Temple')
        ns.SunkenTemple.Begin('before', false)
        advance(.5)
        assert(ns.SunkenTemple.lastPlan, 'quest-event fixture must build a preview plan')
    end
    local function armPreview(journal, activeRows, bagCounts)
        stagePreview(journal, activeRows, bagCounts)
        -- one idle burst arms the preview watch and drains both debounce
        -- timers so each test starts from a quiet clock
        event('QUEST_LOG_UPDATE')
        advance(2.5)
        resetCounts()
    end

    -- 1. Unchanged objective event burst: three events coalesce into one 0.5s
    -- tick plus one 1.5s follow-up. Each tick builds ONE fresh snapshot from
    -- live sources (never a stale cross-event cache) and the unchanged stop
    -- list is not re-priced or re-sent.
    armPreview(questJournal(), { { questID = 5000, isComplete = false } }, {})
    local quietPlan = ns.SunkenTemple.lastPlan
    assert(#quietPlan.stops == 2 and stopAt(103) and stopAt(104),
        'item-goal fixture starts with both item stops')
    event('QUEST_LOG_UPDATE'); event('QUEST_LOG_UPDATE'); event('BAG_UPDATE_DELAYED')
    advance(3)
    assert(readCalls == 2 and applyCalls == 2,
        'event burst coalesces to one fresh snapshot per tick, not per event (reads='
            .. readCalls .. ', applies=' .. applyCalls .. ')')
    assert(actionCalls == 4,
        'each preview tick plans and forecasts once from its own snapshot (actions=' .. actionCalls .. ')')
    assert(ns.SunkenTemple.lastPlan == quietPlan and #ns.SunkenTemple.lastPlan.stops == 2,
        'unchanged burst keeps the same priced preview plan')
    print('ok   unchanged objective burst coalesces and rebuilds fresh per tick')

    -- 2. Changed quest state is recognised from the fresh snapshot. The tick
    -- hands its snapshot and actions to Begin, so the changed plan costs ONE
    -- read/apply/plan call in this synchronous pass (no duplicate read).
    armPreview(questJournal(), { { questID = 5000, isComplete = false } }, {})
    event('QUEST_LOG_UPDATE')
    active[1].isComplete = true
    event('QUEST_LOG_UPDATE'); event('BAG_UPDATE_DELAYED')
    advance(1)
    assert(readCalls == 1 and applyCalls == 1,
        'preview tick plus Begin rebuild the snapshot exactly once (reads=' .. readCalls
            .. ', applies=' .. applyCalls .. ')')
    assert(actionCalls == 2,
        'preview hands its actions to Begin; only preview+forecast run (actions=' .. actionCalls .. ')')
    assert(ns.SunkenTemple.lastPlan and #ns.SunkenTemple.lastPlan.stops == 1 and stopAt(102),
        'ready-to-turn-in quest moves the preview to the hand-in stop')
    print('ok   changed quest state is recognised with one snapshot and one planning pass')

    -- 3. Changed item count is recognised from the fresh snapshot.
    armPreview(questJournal(), { { questID = 5000, isComplete = false } }, {})
    bag[501] = 3
    event('BAG_UPDATE_DELAYED')
    advance(1)
    assert(readCalls == 1 and applyCalls == 1 and actionCalls == 2,
        'looted item goal builds once and plans/forecasts once (reads=' .. readCalls .. ', actions=' .. actionCalls .. ')')
    assert(ns.SunkenTemple.lastPlan and #ns.SunkenTemple.lastPlan.stops == 1 and stopAt(104),
        'completed item goal drops its stop from the preview plan')
    print('ok   changed item count is recognised on the next fresh read')

    -- 4. A flag that settles after the event is still discovered by the 1.5s
    -- follow-up, which reads fresh again (second timer tick, second read).
    armPreview(questJournal(), { { questID = 5000, isComplete = true } }, {})
    assert(ns.SunkenTemple.lastPlan.stops[1].z == 102, 'fixture previews the hand-in stop')
    event('QUEST_TURNED_IN')
    C_Timer.After(0.8, function() active = {}; done[5000] = true end)
    advance(3)
    assert(readCalls == 2 and applyCalls == 2,
        'follow-up tick reads fresh after the late flag settles (reads=' .. readCalls .. ')')
    assert(ns.SunkenTemple.lastPlan and #ns.SunkenTemple.lastPlan.stops == 1 and stopAt(105),
        'the 1.5s follow-up catches a chain unlock that settles after the event')
    print('ok   delayed quest state at the 1.5s follow-up is read fresh and updates the plan')

    -- 5. Combat defers the burst before any read or planning; progress applies
    -- after combat; preview never sends.
    armPreview(questJournal(), { { questID = 5000, isComplete = false } }, {})
    combat = true
    bag[501] = 3
    event('QUEST_LOG_UPDATE'); event('BAG_UPDATE_DELAYED')
    advance(3)
    assert(actionCalls == 0 and readCalls == 0 and applyCalls == 0,
        'combat defers the refresh before any planning or read (actions=' .. actionCalls .. ')')
    assert(ns.SunkenTemple.lastPlan and #ns.SunkenTemple.lastPlan.stops == 2,
        'preview plan stays unchanged while in combat')
    combat = false
    event('PLAYER_REGEN_ENABLED')
    advance(1)
    assert(readCalls == 1 and applyCalls == 1 and actionCalls == 2,
        'combat-deferred refresh reads and plans once after combat (reads=' .. readCalls .. ')')
    assert(ns.SunkenTemple.lastPlan and #ns.SunkenTemple.lastPlan.stops == 1 and stopAt(104),
        'queued quest progress applies after combat ends')
    assert(#evSubmissions == 0, 'preview refresh never sends a journey')
    print('ok   combat deferral and burst coalescing keep preview fresh after combat')

    -- 6. Running journey (STEP/auto replan): unchanged bursts rebuild fresh per
    -- fire but never re-send; changed item/quest state replans. The AutoReplan
    -- signature read, Begin and Send share ONE snapshot per synchronous fire.
    stagePreview(questJournal(), { { questID = 5000, isComplete = false } }, {})
    ns.SunkenTemple.ReplanAndGo()
    advance(.5)
    assert(evOwner == 'DungeonPreflight' and ns.AutoReplan.IsWatching(),
        'journey fixture starts a watched route')
    assert(#evSubmissions == 1, 'journey fixture sent its initial route')
    resetCounts()
    event('QUEST_LOG_UPDATE'); event('BAG_UPDATE_DELAYED')
    advance(3)
    assert(readCalls == 2 and applyCalls == 2,
        'unchanged journey burst reads fresh once per debounced fire (reads=' .. readCalls .. ')')
    assert(#evSubmissions == 1, 'unchanged journey burst does not re-send the route')
    resetCounts()
    bag[501] = 3
    event('BAG_UPDATE_DELAYED')
    advance(3)
    assert(readCalls == 3 and applyCalls == 3,
        'journey replan shares one snapshot across signature+Begin; async Send recheck and follow-up read fresh (reads='
            .. readCalls .. ')')
    assert(#evSubmissions == 2 and ns.SunkenTemple.lastPlan and #ns.SunkenTemple.lastPlan.stops == 1
        and stopAt(104), 'journey replans the remaining item goal and sends it')
    resetCounts()
    active[1].isComplete = true
    event('QUEST_LOG_UPDATE')
    advance(3)
    assert(readCalls == 3 and applyCalls == 3,
        'journey hand-in transition reads fresh per synchronous pass (reads=' .. readCalls .. ')')
    assert(#evSubmissions == 3 and ns.SunkenTemple.lastPlan and stopAt(102),
        'journey sends the hand-in stop after quest state changes')
    print('ok   running journey reads fresh per fire and shares one snapshot per pass')

    -- 7. Cancel/generation: timers armed before Cancel do no work afterwards.
    armPreview(questJournal(), { { questID = 5000, isComplete = false } }, {})
    event('QUEST_LOG_UPDATE')
    advance(.1)
    ns.SunkenTemple.Cancel()
    resetCounts()
    advance(3)
    assert(ns.SunkenTemple.lastPlan == nil and ns.SunkenTemple.lastActions == nil,
        'a cancelled preview drops its plan')
    assert(readCalls == 0 and applyCalls == 0 and actionCalls == 0,
        'pending preview timers do nothing after Cancel')
    print('ok   cancelled preview timers are inert and read nothing')

    -- 8. In-place journal edits under the same table identity are observed by
    -- the very next read (no cross-event cache); same-identity DB page edits
    -- and caller mutation of a returned snapshot never leak into later reads.
    local live = questJournal()
    armPreview(live, { { questID = 5000, isComplete = false } }, {})
    table.insert(live.DB['Sunken Temple'].quests,
        { id = 5003, name = 'New Step', faction = 'Alliance', requires = 1, pickup = 'New Giver', turnin = 'New Giver' })
    live.QUEST_START_MAPS[5003] = { mapID = 107, x = .7, y = .7, targetName = 'New Giver' }
    event('QUEST_LOG_UPDATE')
    advance(1)
    assert(readCalls == 1 and applyCalls == 1,
        'an in-place journal edit is observed on the next tick (reads=' .. readCalls
            .. ', applies=' .. applyCalls .. ')')
    assert(stopAt(107), 'the quest added in place is planned from the fresh snapshot')
    advance(2) -- drain the paired 1.5s follow-up tick before recounting
    resetCounts()
    event('QUEST_LOG_UPDATE'); event('BAG_UPDATE_DELAYED')
    advance(3)
    assert(readCalls == 2 and applyCalls == 2, 'each event tick still reads fresh')
    live.QUEST_START_MAPS[5003].x = .9
    local direct = assert(ns.SunkenTemple.Read())
    assert(readCalls == 3 and applyCalls == 3,
        'a direct Read after an in-place edit builds fresh (reads=' .. readCalls .. ')')
    assert(direct.quests[5003] and direct.quests[5003].take and direct.quests[5003].take.x == 90,
        'the in-place coordinate edit reaches the fresh snapshot')
    local directAgain = assert(ns.SunkenTemple.Read())
    assert(directAgain ~= direct and readCalls == 4 and applyCalls == 4,
        'a second direct Read builds a fresh snapshot instead of serving the first')
    assert(directAgain.quests[5003].take.x == 90, 'the fresh read still has the edited coordinate')
    -- A mutation inside the dungeon's own DB page alone must also be seen.
    live.DB['Sunken Temple'].quests[1].name = 'Item Step Renamed'
    local renamed = assert(ns.SunkenTemple.Read())
    assert(readCalls == 5 and renamed ~= directAgain
        and renamed.quests[5002].name == 'Item Step Renamed',
        'a same-identity DB page edit reaches the fresh snapshot (reads=' .. readCalls .. ')')
    -- Caller mutation of a returned snapshot must not survive into later reads.
    renamed.quests[5001].take.kind = 'inside'
    renamed.dungeon = 'Tampered'
    local afterTamper = assert(ns.SunkenTemple.Read())
    assert(readCalls == 6 and afterTamper.dungeon == 'Sunken Temple'
        and afterTamper.quests[5001].take.kind ~= 'inside',
        'a mutated snapshot is never reused by the next Read')
    print('ok   same-identity edits and snapshot mutation are never served stale')

    -- 9. Synchronous read pass: repeated reads inside one pass share one build;
    -- the memo is dropped when the pass ends (or errors), so the next event or
    -- direct read rebuilds. Manual Plan pickups refreshes exactly once.
    resetCounts()
    ns.SunkenTemple.InvalidateReadCache()
    local okPass, same = ns.SunkenTemple.WithReadPass(function()
        local a = ns.SunkenTemple.Read()
        local b = ns.SunkenTemple.Read()
        return a ~= nil and a == b
    end)
    assert(okPass and same, 'two Reads inside one synchronous pass share one snapshot')
    assert(readCalls == 1 and applyCalls == 1,
        'one synchronous pass builds the snapshot once (reads=' .. readCalls
            .. ', applies=' .. applyCalls .. ')')
    local afterPass1 = assert(ns.SunkenTemple.Read())
    local afterPass2 = assert(ns.SunkenTemple.Read())
    assert(afterPass1 ~= afterPass2 and readCalls == 3,
        'reads outside a pass build fresh every call (reads=' .. readCalls .. ')')
    local okErr = ns.SunkenTemple.WithReadPass(function() error('pass failure') end)
    assert(okErr == false, 'a failing pass reports its error')
    resetCounts()
    local afterError = assert(ns.SunkenTemple.Read())
    assert(afterError ~= nil and readCalls == 1 and applyCalls == 1,
        'a failed pass clears its memo and the next read rebuilds')
    -- Manual refresh seam + login/addon-load hooks still work and never serve
    -- old results.
    resetCounts()
    ns.SunkenTemple.Begin('before', false)
    advance(.5)
    assert(readCalls == 1 and applyCalls == 1,
        'a manual Plan pickups press refreshes the snapshot once (reads=' .. readCalls .. ')')
    resetCounts()
    event('PLAYER_ENTERING_WORLD')
    advance(1)
    assert(readCalls >= 1, 'PLAYER_ENTERING_WORLD still leads to a fresh read')
    resetCounts()
    local sawAddonFrame = false
    for _, f in ipairs(frames) do
        if f.events and f.events['ADDON_LOADED'] and f.scripts and f.scripts.OnEvent then
            f.scripts.OnEvent(f, 'ADDON_LOADED', 'ForeverDungeonJournal')
            sawAddonFrame = true
        end
    end
    assert(sawAddonFrame, 'fixture must reach an ADDON_LOADED handler')
    live.QUEST_START_MAPS[5003].x = .75
    local afterLoad = assert(ns.SunkenTemple.Read())
    assert(readCalls == 1 and afterLoad.quests[5003].take.x == 75,
        'ADDON_LOADED for DungeonJournal never leaves an old result served')
    resetCounts()
    for _, f in ipairs(frames) do
        if f.events and f.events['ADDON_LOADED'] and f.scripts and f.scripts.OnEvent then
            f.scripts.OnEvent(f, 'ADDON_LOADED', 'SomeOtherAddon')
        end
    end
    assert(ns.SunkenTemple.Read() ~= nil and readCalls == 1,
        'an unrelated ADDON_LOADED does not break reading')
    print('ok   pass memo drops on exit/error; refresh and addon-load seams stay fresh')

    -- 10. Switching dungeon always reads the selected dungeon and never serves
    -- the other dungeon's data.
    local twoDungeons = questJournal()
    twoDungeons.DB['Other Temple'] = { entrance = { mapID = 102, x = .3, y = .4, label = 'Entrance' }, quests = {
        { id = 5101, name = 'Other Quest', faction = 'Alliance', requires = 1, pickup = 'Other Giver', turnin = 'Other Giver' } } }
    twoDungeons.QUEST_START_MAPS[5101] = { mapID = 108, x = .1, y = .1, targetName = 'Other Giver' }
    _G.ForeverDungeonJournal_NS = twoDungeons
    resetCounts()
    ns.SunkenTemple.SetDungeon('Other Temple')
    local otherSnap = assert(ns.SunkenTemple.Read())
    assert(readCalls == 1 and otherSnap.dungeon == 'Other Temple',
        'switching dungeon builds for the selected dungeon')
    ns.SunkenTemple.SetDungeon('Sunken Temple')
    local backSnap = assert(ns.SunkenTemple.Read())
    assert(readCalls == 2 and backSnap.dungeon == 'Sunken Temple' and backSnap ~= otherSnap,
        'switching back builds fresh instead of serving the other dungeon snapshot')
    print('ok   dungeon switches never reuse another dungeon snapshot')

    ns.ChainPlanner.Actions = realActions
    ns.JournalData.Read = realRead
    ns.QuestieSupplement.Apply = realApply
    ns.API = savedQA
    _G.ForeverDungeonJournal_NS = savedQJournal
    ns.SunkenUI = savedQUI
    PathlabAPI = savedQPathlab
    _G.DungeonPreflightDB = savedQDB
    ns.HearthHint = savedQHearth
    active, done, bag = {}, {}, {}
    combat = false
    ns.SunkenTemple.Cancel()
    ns.SunkenTemple.InvalidateReadCache()
end

-- Resume removal + preview-only persistence (P13/P14) end-to-end on real Nav,
-- LiveRoute and AutoReplan. Automatic resume, restored-goal adoption, bounded
-- retry chains and legacy migration are intentionally removed; detailed
-- per-character/nil-identity/secret/legacy/pin safety cases live in
-- dev/tests/preview_store.lua and the reload-adoption section of pathlab_nav.
-- This block keeps real-module reload scenarios: existing PathLab goal and
-- native pin untouched on load, preview progress beside a foreign goal, and
-- reload during async pricing.
do
    local savedAPI = ns.API
    local savedJournal = _G.ForeverDungeonJournal_NS
    local savedBest, savedPos = C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition
    local savedPinSet, savedPinClear, savedPinGet = C_Map.SetUserWaypoint, C_Map.ClearUserWaypoint, C_Map.GetUserWaypoint
    local savedVector = CreateVector2D
    local savedTravel = ns.Nav.TravelSeconds
    local savedUI = ns.SunkenUI
    local savedPathlab = PathlabAPI
    local savedTick = C_Timer.NewTicker
    local facade = ns.Nav.Facade()
    local savedFacadeNav = facade.NavigateRoute
    local spotMap, spotX, spotY = 102, .3, .4
    local pin = nil
    C_Map.GetBestMapForUnit = function() return spotMap end
    C_Map.GetPlayerMapPosition = function() return { GetXY = function() return spotX, spotY end } end
    local costs = {
        [102] = { [102] = 1, [104] = 100, [106] = 1 },
        [104] = { [104] = 1, [102] = 100, [106] = 100 },
        [106] = { [106] = 1, [102] = 1, [104] = 100 },
    }
    ns.Nav.TravelSeconds = function(from, to)
        if from.z == to.z then return 1 end
        local row = costs[from.z]
        return (row and row[to.z]) or 500
    end
    ns.SunkenUI = { IsOpen = function() return false end, Refresh = function() end }
    local sentRoutes = {}
    facade.NavigateRoute = function(who, stops, ...)
        sentRoutes[#sentRoutes + 1] = stops
        return savedFacadeNav(who, stops, ...)
    end
    ns.API = function() return facade end
    local function fixture()
        return { ADDON_VERSION = "4.0.1", DB = { ["Sunken Temple"] = { quests = {
            { id = 4101, name = "Alpha", faction = "Alliance", requires = 1, pickup = "Giver M", turnin = "Giver M" },
            { id = 4102, name = "Beta", faction = "Alliance", requires = 1, pickup = "Giver M", turnin = "Giver M" },
        } } }, QUEST_PREREQ_CHAINS = {}, QUEST_PREREQ_DETAILS = {
            [4101] = { name = "Alpha", requires = 1, pickup = "Giver M", turnin = "Giver M",
                routeGoals = { { 301, 1, spot = { mapID = 106, x = .5, y = .5, label = "Alpha objective" } } } },
        }, QUEST_START_MAPS = {
            [4101] = { mapID = 102, x = .3, y = .4, targetName = "Giver M" },
            [4102] = { mapID = 102, x = .3, y = .4, targetName = "Giver M" },
        }, MAP_QUEST_PINS = {} }
    end
    local function newP(initial)
        local P = { version = 3, current = initial, nextID = initial and initial.id or 0,
            setCalls = 0, clearCalls = 0, subs = {}, queue = {}, armed = false }
        local function tell(ev, id)
            P.queue[#P.queue + 1] = ev
            P.queue[#P.queue + 1] = id
            if not P.armed then
                P.armed = true
                C_Timer.After(0, function()
                    P.armed = false
                    local q = P.queue; P.queue = {}
                    for i = 1, #q, 2 do
                        for _, cb in ipairs(P.subs) do cb(q[i], q[i + 1]) end
                    end
                end)
            end
        end
        function P.SetGoal(map, x, y, title, opts)
            P.setCalls = P.setCalls + 1
            opts = opts or {}
            local prev = P.current
            if prev and prev.source == nil and prev.map == map and math.abs(prev.x - x) <= 0.017
                and math.abs(prev.y - y) <= 0.017 and prev.owner == opts.owner
                and (prev.held and true or nil) == (opts.hold and true or nil) then
                prev.title = title
                return true, prev.id
            end
            P.nextID = P.nextID + 1
            local g = { id = P.nextID, map = map, x = x, y = y, title = title,
                owner = opts.owner, held = opts.hold and true or nil, source = nil, state = "route" }
            P.current = g
            if prev then tell("replaced", prev.id) end
            return true, g.id
        end
        function P.ClearGoal(id)
            local goal = P.current
            if id == nil or (goal and goal.id == id) then
                if not goal or goal.source then return false end
                P.clearCalls = P.clearCalls + 1
                P.current = nil
                tell("cleared", goal.id)
                return true
            end
            return false
        end
        function P.GetGoal()
            local g = P.current
            if not g then return nil end
            return { id = g.id, owner = g.owner, title = g.title, source = g.source,
                held = g.held == true, map = g.map, x = g.x, y = g.y, state = g.state or "route",
                seconds = 30, steps = {} }
        end
        function P.Subscribe(cb)
            P.subs[#P.subs + 1] = cb
            return function()
                for i = #P.subs, 1, -1 do if P.subs[i] == cb then table.remove(P.subs, i) end end
            end
        end
        function P.emit(ev, id) for _, cb in ipairs(P.subs) do cb(ev, id) end end
        return P
    end
    local function copyRec(rec)
        if type(rec) ~= "table" then return rec end
        local o = {}
        for k, v in pairs(rec) do
            if type(v) == "table" then o[k] = copyRec(v) else o[k] = v end
        end
        return o
    end
    local function cleanupR6b()
        ns.AutoReplan.Stop(); ns.Nav.Reset(); ns.SunkenTemple.Cancel()
        pcall(facade.Cancel, "DungeonPreflight")
        _G.DungeonPreflightDB = {}
        active, done, bag = {}, {}, {}
        timers = {}; sentRoutes = {}; clock = 0
        spotMap, spotX, spotY = 102, .3, .4
        pin = nil
    end
    local function reloadR6b(pathlab)
        ns.AutoReplan.Stop(); ns.Nav.Reset()
        ns.SunkenTemple.lastPlan = nil; ns.SunkenTemple.lastActions = nil
        ns.SunkenTemple.lastForecast = nil; ns.SunkenTemple.lastHearth = nil
        timers = {}
        PathlabAPI = pathlab
        ns.SunkenTemple.RestoreSaved()
        ns.SunkenTemple.PreviewWatch()
        advance(2)
    end
    local function startReal(usePin)
        cleanupR6b()
        _G.ForeverDungeonJournal_NS = fixture()
        ns.SunkenTemple.SetDungeon("Sunken Temple")
        active = {}
        local P
        if usePin then
            PathlabAPI = nil
            C_Map.SetUserWaypoint = function(point)
                pin = { uiMapID = point.uiMapID, x = point.position.x, y = point.position.y }
                return true
            end
            C_Map.ClearUserWaypoint = function() pin = nil end
            C_Map.GetUserWaypoint = function() return pin end
            CreateVector2D = function(x, y) return { x = x, y = y } end
            C_Timer.NewTicker = function() local t = {}; function t:Cancel() end; return t end
        else
            P = newP(); PathlabAPI = P
        end
        ns.SunkenTemple.ReplanAndGo(); advance(.5)
        return P
    end

    -- A. PathLab restored own goal across reload is left untouched; preview
    -- only; manual Go takes it over safely and the pickup gate keeps working.
    local PA = startReal(false)
    assert(PA and PA.current and PA.current.owner == "DungeonPreflight" and PA.current.held == true,
        "r6b A initial journey goal")
    assert(facade.Journey() and ns.AutoReplan.IsWatching(), "r6b A watch and journey active")
    local sentGoalA = PA.current
    assert(charSlot() and charSlot().plan and charSlot().journeyActive == nil
        and charSlot().journeyGoal == nil, "r6b A saved record has no resume markers")
    local restoredA = { id = sentGoalA.id + 1000, map = sentGoalA.map, x = sentGoalA.x,
        y = sentGoalA.y, title = sentGoalA.title, owner = sentGoalA.owner,
        held = nil, source = nil, state = "route" }
    local P1 = newP(restoredA)
    local beforeA = #sentRoutes
    reloadR6b(P1)
    advance(60)
    assert(P1.setCalls == 0 and P1.clearCalls == 0 and P1.current == restoredA,
        "r6b A load never writes a restored PathLab goal")
    assert(#sentRoutes == beforeA and facade.Journey() == nil and not ns.AutoReplan.IsWatching(),
        "r6b A no automatic resume or watch")
    assert(ns.SunkenTemple.lastPlan ~= nil, "r6b A preview restored")
    ns.SunkenTemple.ReplanAndGo(); advance(1)
    assert(P1.current and P1.current.owner == "DungeonPreflight" and P1.current.held == true
        and P1.current.id ~= restoredA.id and P1.clearCalls == 0,
        "r6b A manual Go re-holds the restored own goal without clearing it")
    assert(#sentRoutes == beforeA + 1 and facade.Journey() and ns.AutoReplan.IsWatching(),
        "r6b A manual Go starts one journey and arms the watch")
    active = { { questID = 4101, isComplete = false } }
    event("QUEST_ACCEPTED"); advance(2)
    local takesA, sawBetaA = 0, false
    for _, a in ipairs(ns.SunkenTemple.lastActions and ns.SunkenTemple.lastActions.actions or {}) do
        if a.kind == "take" then
            takesA = takesA + 1
            if a.name == "Beta" then sawBetaA = true end
        end
    end
    assert(takesA == 1 and sawBetaA, "r6b A preview moves to the pending Beta pickup")
    print("ok   r6b A restored PathLab goal untouched on load; preview only; manual Go takes over")

    -- B. Native pin left by the client across reload is untouched; preview is
    -- restored and manual Go takes the pin over.
    startReal(true)
    assert(pin and pin.uiMapID == 102 and facade.Journey() and facade.Journey().mode == "pin",
        "r6b B pin journey started")
    local playerPinB = pin
    local pinSetsB, pinClearsB = 0, 0
    C_Map.SetUserWaypoint = function(point)
        pinSetsB = pinSetsB + 1
        pin = { uiMapID = point.uiMapID, x = point.position.x, y = point.position.y }
        return true
    end
    C_Map.ClearUserWaypoint = function() pin = nil; pinClearsB = pinClearsB + 1 end
    local beforeB = #sentRoutes
    reloadR6b(nil)
    advance(60)
    assert(pin == playerPinB and pinSetsB == 0 and pinClearsB == 0,
        "r6b B existing player pin untouched on load/wait")
    assert(#sentRoutes == beforeB and facade.Journey() == nil and not ns.AutoReplan.IsWatching(),
        "r6b B pin never auto-starts")
    assert(ns.SunkenTemple.lastPlan ~= nil, "r6b B preview restored in pin mode")
    ns.SunkenTemple.ReplanAndGo(); advance(1)
    assert(pinSetsB >= 1 and pin and facade.Journey() and facade.Journey().mode == "pin",
        "r6b B manual Go takes the pin over")
    ns.SunkenTemple.Cancel(); pcall(facade.Cancel, "DungeonPreflight")
    assert(pin == nil and pinClearsB >= 1, "r6b B cancel clears our own pin")
    print("ok   r6b B restored native pin untouched on load; preview restored; manual Go takes over")

    -- C. Foreign goal stays untouched while the preview follows quest progress.
    cleanupR6b()
    _G.ForeverDungeonJournal_NS = fixture()
    ns.SunkenTemple.SetDungeon("Sunken Temple")
    active = {}
    local PC = newP()
    PathlabAPI = PC
    ns.SunkenTemple.ReplanAndGo(); advance(.5)
    assert(facade.Journey() and ns.SunkenTemple.lastPlan, "r6b C fixture started")
    local foreignC = { id = 950, owner = "AnotherAddon", map = 104, x = .6, y = .7,
        held = false, source = nil, state = "route" }
    local P2 = newP(foreignC)
    local beforeC = #sentRoutes
    reloadR6b(P2)
    assert(ns.SunkenTemple.lastPlan ~= nil, "r6b C preview restored beside foreign goal")
    active = { { questID = 4101, isComplete = false } }
    event("QUEST_ACCEPTED"); advance(2)
    assert(P2.current == foreignC and P2.setCalls == 0 and P2.clearCalls == 0,
        "r6b C foreign PathLab goal untouched across preview progress")
    assert(#sentRoutes == beforeC and facade.Journey() == nil,
        "r6b C preview progress never sends a journey")
    local takesC, sawBetaC = 0, false
    for _, a in ipairs(ns.SunkenTemple.lastActions and ns.SunkenTemple.lastActions.actions or {}) do
        if a.kind == "take" then
            takesC = takesC + 1
            if a.name == "Beta" then sawBetaC = true end
        end
    end
    assert(takesC == 1 and sawBetaC, "r6b C preview updates to pending Beta")
    print("ok   r6b C foreign goal untouched while preview follows quest progress")

    -- D. Reload during async automatic pricing leaves no marker; preview is
    -- rebuilt silently and the player still presses Go pickups manually.
    local PD = startReal(false)
    assert(PD.current, "r6b D journey started")
    active = { { questID = 4101, isComplete = false } }
    local realStartD = ns.LiveRoute.Start
    local capturedD = nil
    ns.LiveRoute.Start = function(...)
        local cancel, err = realStartD(...)
        local s = charSlot()
        capturedD = s and copyRec(s) or nil
        return cancel, err
    end
    event("QUEST_ACCEPTED"); advance(.6)
    ns.LiveRoute.Start = realStartD
    assert(capturedD and capturedD.plan == nil and capturedD.v == 2
        and capturedD.journeyActive == nil and capturedD.journeyGoal == nil,
        "r6b D mid-pricing record has no priced plan and no resume markers")
    ns.AutoReplan.Stop(); ns.Nav.Reset(); ns.SunkenTemple.Cancel()
    pcall(facade.Cancel, "DungeonPreflight")
    timers = {}
    _G.DungeonPreflightDB = {
        dungeonByCharacter = { ["tester|testrealm"] = "Sunken Temple" },
        previewsByCharacterV2 = { ["tester|testrealm"] = capturedD },
    }
    ns.SunkenTemple.lastPlan = nil; ns.SunkenTemple.lastActions = nil
    ns.SunkenTemple.lastForecast = nil; ns.SunkenTemple.lastHearth = nil
    local P3 = newP(); PathlabAPI = P3
    local beforeD = #sentRoutes
    ns.SunkenTemple.RestoreSaved()
    ns.SunkenTemple.PreviewWatch()
    advance(5)
    assert(P3.setCalls == 0 and P3.clearCalls == 0 and facade.Journey() == nil
        and not ns.AutoReplan.IsWatching() and #sentRoutes == beforeD,
        "r6b D reload mid-pricing never auto-sends")
    assert(ns.SunkenTemple.lastPlan ~= nil, "r6b D preview rebuilt silently after reload")
    ns.SunkenTemple.ReplanAndGo(); advance(1)
    assert(P3.current and P3.current.owner == "DungeonPreflight",
        "r6b D manual Go starts after reload")
    print("ok   r6b D reload during async pricing: no markers, auto-send removed, preview rebuilt, manual Go")

    facade.NavigateRoute = savedFacadeNav
    ns.API = savedAPI
    C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition = savedBest, savedPos
    C_Map.SetUserWaypoint, C_Map.ClearUserWaypoint, C_Map.GetUserWaypoint = savedPinSet, savedPinClear, savedPinGet
    CreateVector2D = savedVector
    ns.Nav.TravelSeconds = savedTravel
    ns.SunkenUI = savedUI
    PathlabAPI = savedPathlab
    C_Timer.NewTicker = savedTick
    _G.ForeverDungeonJournal_NS = savedJournal
    ns.AutoReplan.Stop(); ns.SunkenTemple.Cancel(); pcall(facade.Cancel, "DungeonPreflight"); ns.Nav.Reset()
    timers = {}
end

print("ok   auto_flow: no automatic resume, preview-only reload, manual Go, ownership and pickup gating")
