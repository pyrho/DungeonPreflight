-- End-to-end automatic replan: synthetic journal and SPF only.
local ns, messages, frames, timers = {}, {}, {}, {}
local clock=0
DEFAULT_CHAT_FRAME={AddMessage=function(_,s) messages[#messages+1]=s end}
UnitLevel=function() return 50 end
UnitFactionGroup=function() return 'Alliance' end
UnitClass=function() return 'Test','HUNTER',3 end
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
assert(ns.SunkenTemple.lastPlan and _G.DungeonPreflightDB.savedState
  and _G.DungeonPreflightDB.savedState.plan==ns.SunkenTemple.lastPlan,
  'priced plan is persisted to SavedVariables')
local savedPlan=ns.SunkenTemple.lastPlan
ns.SunkenTemple.lastPlan=nil;ns.SunkenTemple.lastActions=nil;ns.SunkenTemple.lastForecast=nil
ns.SunkenTemple.RestoreSaved()
assert(ns.SunkenTemple.lastPlan==savedPlan,'saved plan restored after reload')
print('ok   priced plan persists across reloads and restores')

-- A running journey is resumed automatically after /reload or relog:
-- savedState.journeyActive is set on Send; AutoResume re-prices from the
-- current position and re-arms AutoReplan without a manual Go pickups. A
-- mere preview plan has no marker and is never auto-sent.
_G.DungeonPreflightDB={}
ns.AutoReplan.Stop()
ns.SunkenTemple.Cancel(); owner=nil; lastEnd=nil; done={}; active={}; bag={}; px,py=.1,.2
active={{questID=1000,isComplete=false}}
ns.SunkenTemple.Begin('before', false); advance(.5)
assert(_G.DungeonPreflightDB.savedState and not _G.DungeonPreflightDB.savedState.journeyActive,
    'preview plan is saved without a journey marker')
assert(ns.SunkenTemple.AutoResume()==false, 'AutoResume ignores a preview-only plan')
ns.SunkenTemple.ReplanAndGo(); advance(.3)
assert(owner=='DungeonPreflight' and _G.DungeonPreflightDB.savedState.journeyActive==true,
    'sending a journey marks savedState.journeyActive')
local reloadSaved = _G.DungeonPreflightDB.savedState
local reloadSubs = #submissions
-- simulate /reload: in-memory journey, watch and plan are gone, saved file stays
ns.AutoReplan.Stop(); owner=nil; lastEnd=nil
ns.SunkenTemple.lastPlan=nil; ns.SunkenTemple.lastActions=nil
ns.SunkenTemple.lastForecast=nil; ns.SunkenTemple.lastHearth=nil
_G.DungeonPreflightDB.savedState=reloadSaved
ns.SunkenTemple.RestoreSaved()
assert(ns.SunkenTemple.lastPlan, 'saved plan restored after reload')
assert(ns.SunkenTemple.AutoResume()==true, 'AutoResume arms for a journey that was running')
advance(3)
assert(#submissions==reloadSubs+1 and owner=='DungeonPreflight',
    'reload auto-resumes the running journey without a manual Go')
assert(ns.AutoReplan.IsWatching(), 'auto-replan re-armed after the resume send')
assert(_G.DungeonPreflightDB.savedState and _G.DungeonPreflightDB.savedState.journeyActive==true,
    'resumed journey keeps the active marker')
-- journey end clears the marker so the next login stays a preview
for _,f in ipairs(subscribers) do f({ended=true}) end
assert(_G.DungeonPreflightDB.savedState and _G.DungeonPreflightDB.savedState.journeyActive==nil,
    'ended journey clears the resume marker')
ns.AutoReplan.Stop()
print('ok   running journey auto-resumes after reload; preview plans are not auto-sent')
