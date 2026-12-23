
local SRC="DungeonPreflight"
local out={}
DEFAULT_CHAT_FRAME={AddMessage=function(_,m) out[#out+1]=m end}
local Z={[1436]="Westfall",[1453]="Stormwind City",[1455]="Ironforge",[1457]="Darnassus",[1440]="Ashenvale",[1439]="Darkshore",[1429]="Elwynn Forest",[1413]="The Barrens",[1437]="Wetlands",[1431]="Duskwood",[1442]="Stonetalon Mountains"}
C_Map={GetMapInfo=function(id) return {name=Z[id] or ("map"..id)} end,
 GetBestMapForUnit=function() return 1457 end,
 GetPlayerMapPosition=function() return {GetXY=function() return 0.55,0.25 end} end}
C_QuestLog={GetNumQuestLogEntries=function() return 0 end, GetInfo=function() return nil end}
UnitLevel=function() return 24 end
UnitFactionGroup = function() return FACTION end
UnitClass = function() return "Hunter", "HUNTER" end
UnitClass=function() return "Hunter","HUNTER" end
CreateFrame=function() local f={} f.RegisterEvent=function() end f.SetScript=function() end return f end
SlashCmdList={}
ShortestPathForever={API={version=2,minor=18,
 Estimate=function(a,ax,ay,b,bx,by) if not a then return nil end if a==b then return math.floor(math.sqrt(((ax-bx)/100)^2+((ay-by)/100)^2)*400) end return 420 end,
 NavigateRoute=function() return true end, Cancel=function() return true end}}
local ns={}
for _,f in ipairs{"Core.lua","Planner.lua","Data.lua"} do assert(loadfile(SRC.."/"..f))("DungeonPreflight",ns) end
ns.RefreshIdentity()
for _,key in ipairs{"bfd","deadmines"} do
  out={}
  ns.Plan(ns.FindDungeon(key))
  print(table.concat(out,"\n")); print("")
end
