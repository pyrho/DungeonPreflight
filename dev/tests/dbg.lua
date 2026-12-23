
local SRC="DungeonPreflight"
local out={}
DEFAULT_CHAT_FRAME={AddMessage=function(_,m) out[#out+1]=m end}
C_Map={GetMapInfo=function(id) return {name="z"..id} end, GetBestMapForUnit=function() return 1453 end,
 GetPlayerMapPosition=function() return {GetXY=function() return 0.5,0.5 end} end}
C_QuestLog={GetNumQuestLogEntries=function() return 0 end, GetInfo=function() return nil end}
UnitLevel=function() return 60 end; UnitFactionGroup=function() return "Alliance" end
UnitClass=function() return "Hunter","HUNTER" end
CreateFrame=function() local f={} f.RegisterEvent=function() end f.SetScript=function() end return f end
SlashCmdList={}
ShortestPathForever=nil
local ns={}
for _,f in ipairs{"Core.lua","Planner.lua","Data.lua"} do assert(loadfile(SRC.."/"..f))("DungeonPreflight",ns) end
local d=ns.FindDungeon("st")
for _,q in ipairs(d.q) do
  if q.p == "The Stone Circle" or q.n == "The Stone Circle" then
    print(q.n, "p=", q.p, "t=", q.t and q.t.n, "h=", tostring(q.h), "chain=", tostring(q.chain), "s=", q.s, "l=", q.l, "r=", q.r)
  end
end
