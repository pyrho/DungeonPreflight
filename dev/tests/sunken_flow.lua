-- End-to-end Sunken Temple prototype dispatch against fake QuestieDB/SPF.
local ns, messages, sent = {}, {}, nil
DEFAULT_CHAT_FRAME = { AddMessage=function(_, s) messages[#messages+1]=s end }
UnitFactionGroup=function() return "Alliance" end
UnitLevel=function() return 55 end
UnitClass=function() return "Hunter", "HUNTER", 3 end
UnitRace=function() return "Human", "Human", 1 end
local modelTime = 0
GetTime = function() return modelTime end
C_Map={GetBestMapForUnit=function() return 1435 end,GetPlayerMapPosition=function() return {GetXY=function() return .1,.2 end} end,
    GetMapInfo=function(id) return {name="Map "..id} end}
local ready = false
C_QuestLog={IsQuestFlaggedCompleted=function() return false end, GetNumQuestLogEntries=function() return ready and 1 or 0 end,
    GetInfo=function() return {questID=1446,isComplete=true,isHeader=false} end}
local frame = {RegisterEvent=function() end,SetScript=function() end}
CreateFrame=function() return frame end
SlashCmdList={}
local queue={}
C_Timer={After=function(_,f) queue[#queue+1]=f end}
local function pump() while #queue>0 do table.remove(queue,1)() end end
local q={Exists=function(id) return id == 1446 end, name=function() return "Jammal'an the Prophet" end,
    requiredLevel=function() return 38 end, requiredRaces=function() return 0 end, requiredClasses=function() return 0 end,
    preQuestSingle=function() end, preQuestGroup=function() end,
    startedBy=function() return {{5598}} end, finishedBy=function() return {{5598}} end }
local npc={name=function() return "Atal'ai Exile" end,spawns=function() return {[47]={{33.75,75.21}}} end}
local db={contractVersion=6,Quest=q,Npc=npc,Object={name=function() end,spawns=function() end},Enum={raceMaskById={[1]=1}},Support={Get=function() return {private={areaIdToUiMapId="return {[47]=1425}"}} end}}
GetLibQuestieDB=function() return db end
ShortestPathForever={API={version=2,minor=18,Estimate=function() return 60 end,
    NavigateRoute=function(owner,stops) sent={owner=owner,stops=stops}; return true end,Cancel=function() return true end}}
for _,f in ipairs({"Core.lua","Planner.lua","Data.lua","LiveRoute.lua","SunkenTemple.lua","Round.lua","SunkenUI.lua"}) do assert(loadfile("DungeonPreflight/"..f))("DungeonPreflight",ns) end
ns.API=function() return ShortestPathForever and ShortestPathForever.API or nil end
ns.SunkenTemple.candidates={1446}
SlashCmdList.DUNGEONPREFLIGHT("st")
pump()
assert(ns.SunkenTemple.lastPlan and ns.SunkenTemple.lastPlan.phase=="before", "/dp st must calculate a live pickup plan")
assert(ns.SunkenTemple.lastPlan.stops[1].npc=="Atal'ai Exile", "pickup must come from QuestieDB")
SlashCmdList.DUNGEONPREFLIGHT("go")
assert(sent and sent.owner=="DungeonPreflight" and #sent.stops==2, "Go must send pickup and entrance in one SPF journey")
assert(sent.stops[1].x==.3375 and sent.stops[1].map==1425, "journey coordinates must be normalized")
assert(sent.stops[2].title:find("entrance"), "entrance must be last")
print("ok   /dp st and /dp go build and send the QuestieDB-backed journey")
ready=true; sent=nil
SlashCmdList.DUNGEONPREFLIGHT("back"); pump()
assert(sent and #sent.stops==1 and sent.stops[1].map==1425, "back must replan live and send completed hand-in")
print("ok   /dp back recomputes and sends completed hand-ins")

sent=nil
ready=false
SlashCmdList.DUNGEONPREFLIGHT("st"); pump()
SlashCmdList.DUNGEONPREFLIGHT("deadmines")
SlashCmdList.DUNGEONPREFLIGHT("go"); pump()
assert(sent == nil, "choosing an unsupported dungeon must not send an older Sunken Temple plan")
print("ok   unsupported dungeons cannot dispatch a stale prototype journey")

SlashCmdList.DUNGEONPREFLIGHT("st"); pump()
local available = true
UnitAffectingCombat = function() return false end
C_Map.GetPlayerMapPosition = function() if not available then return nil end return {GetXY=function() return .1,.2 end} end
available = false
sent=nil
SlashCmdList.DUNGEONPREFLIGHT("go")
assert(sent == nil, "missing current position must refuse a stale journey")
print("ok   stale or unreadable player location cannot start a journey")

available=true
local oldEstimate = ShortestPathForever.API.Estimate
local moved = false
ShortestPathForever.API.Estimate = function(...)
    local v = oldEstimate(...)
    if not moved then moved=true; available=false end
    return v
end
SlashCmdList.DUNGEONPREFLIGHT("st"); pump()
assert(ns.SunkenTemple.lastPlan == nil, "moving while pricing must discard the mixed-origin plan")
ShortestPathForever.API.Estimate = oldEstimate
print("ok   movement while estimating discards the plan")

assert(ns.SunkenTemple.Open, "prototype must provide a player-facing window")
print("ok   prototype exposes a player-facing window")

available=true
ready=false
SlashCmdList.DUNGEONPREFLIGHT("st"); pump()
ready=true
sent=nil
SlashCmdList.DUNGEONPREFLIGHT("go"); pump()
assert(sent == nil, "changed quest log must not start a stale pickup route")
print("ok   quest-log changes invalidate the preview")

ready=false
SlashCmdList.DUNGEONPREFLIGHT("st"); pump()
local different = true
C_Map.GetPlayerMapPosition=function() return {GetXY=function() return different and .9 or .1,.2 end} end
sent=nil
SlashCmdList.DUNGEONPREFLIGHT("go"); pump()
assert(sent == nil, "moving before starting must not send an old route")
print("ok   moving after preview invalidates the plan")

different=false
SlashCmdList.DUNGEONPREFLIGHT("st"); pump()
modelTime=60
sent=nil
SlashCmdList.DUNGEONPREFLIGHT("go"); pump()
assert(sent == nil, "old transport and cooldown estimates must expire")
print("ok   stale transport snapshots expire")

modelTime=0
SlashCmdList.DUNGEONPREFLIGHT("st")
local tick = table.remove(queue, 1)
if tick then tick() end
ns.SunkenTemple.Cancel()
pump()
assert(ns.SunkenTemple.lastPlan == nil, "cancelling must discard pending work even after a synchronous refusal")
print("ok   cancel discards pending plans")

messages={}
SlashCmdList.DUNGEONPREFLIGHT("probe")
local probeText=table.concat(messages,"\n")
assert(probeText:find("QR PROBE",1,true) and probeText:find("2.18",1,true), "diagnostic must show SPF API and build context")
assert(probeText:find("QuestieDB=contract6 provider=6",1,true), "diagnostic must identify the accepted contract and provider")
print("ok   prototype diagnostic runs without the old data set")

local a = { z=1425, x=33, y=75, npc="same", npcID=1, actions={"take A"}, questIDs={1} }
local b = { z=1425, x=33, y=75, npc="same", npcID=1, actions={"take A"}, questIDs={2} }
local differentIDs = { stops={b}, notes={} }
local starts = 0
local savedRead, savedActions = ns.SunkenTemple.Read, ns.SunkenTemple.Actions
ns.SunkenTemple.Read = function() return {} end
ns.SunkenTemple.Actions = function() starts=starts+1; if starts==1 then return {stops={a},notes={}} end return differentIDs end
ShortestPathForever.API.Estimate=function() return 30 end
modelTime=0
ns.SunkenTemple.Begin("before",false); pump()
sent=nil
ns.SunkenTemple.Send()
assert(sent == nil, "changed quest ids at the same stop invalidate the plan")
ns.SunkenTemple.Read, ns.SunkenTemple.Actions = savedRead, savedActions
print("ok   same-stop action changes invalidate the plan")

messages={}
SlashCmdList.DUNGEONPREFLIGHT("st"); pump()
assert(table.concat(messages,"\n"):find("incomplete",1,true), "prototype must warn that candidate coverage is incomplete")
print("ok   incomplete prototype coverage is surfaced")

local tested = nil
local savedBegin = ns.SunkenTemple.Begin
ns.SunkenTemple.Begin = function(phase, send) tested = {phase,send} end
assert(ns.SunkenTemple.ReplanAndGo, "pickup start should be exposed")
ns.SunkenTemple.ReplanAndGo()
assert(tested and tested[1] == "before" and tested[2] == true, "pickup button must use a fresh calculation")
ns.SunkenTemple.Begin = savedBegin
print("ok   pickup start requests a fresh calculation")

local supported = {version=2,minor=12,Estimate=function() error("unsupported player-origin call") end}
local old = ShortestPathForever.API
ShortestPathForever.API=supported
messages={}
SlashCmdList.DUNGEONPREFLIGHT("probe")
assert(table.concat(messages,"\n"):find("unsupported",1,true), "diagnostic must not call unsupported live-player origin")
ShortestPathForever.API=old
print("ok   probe handles older SPF versions safely")

ShortestPathForever.API.Cancel = function() return false end
messages={}
SlashCmdList.DUNGEONPREFLIGHT("clear")
assert(not table.concat(messages,"\n"):find("Journey cancelled",1,true), "false cancel must not be reported as success")
print("ok   failed cancellation is reported accurately")

local snapshots = {}
local contextGeneration = 1
local savedAfter = C_Timer.After
C_Timer.After=function(_,fn) queue[#queue+1]=function() fn(); contextGeneration=contextGeneration+1 end end
ShortestPathForever.API.Cancel = function() return true end
ShortestPathForever.API.Estimate=function() snapshots[#snapshots+1]=contextGeneration; return 60 end
messages={}
SlashCmdList.DUNGEONPREFLIGHT("st"); pump()
assert(table.concat(messages,"\n"):find("estimate",1,true), "planning should visibly label the travel costs as estimates")
C_Timer.After=savedAfter
print("ok   time-varying SPF calculations are labelled estimates")
