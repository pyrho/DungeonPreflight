
local SRC="DungeonPreflight"
local out={}
DEFAULT_CHAT_FRAME={AddMessage=function(_,m) out[#out+1]=m end}
local Z={[1436]="Westfall",[1453]="Stormwind City",[1455]="Ironforge",[1457]="Darnassus",[1440]="Ashenvale",
[1439]="Darkshore",[1429]="Elwynn Forest",[1413]="The Barrens",[1437]="Wetlands",[1431]="Duskwood",
[1442]="Stonetalon Mountains",[1435]="Stranglethorn Vale",[1444]="Feralas",[1425]="Hinterlands",[1446]="Tanaris",[1441]="Thousand Needles"}
C_Map={GetMapInfo=function(id) return {name=Z[id] or ("map"..id)} end,
 GetBestMapForUnit=function() return 1453 end,
 GetPlayerMapPosition=function() return {GetXY=function() return 0.62,0.34 end} end}
C_QuestLog={GetNumQuestLogEntries=function() return 0 end, GetInfo=function() return nil end}
UnitLevel=function() return 60 end
UnitFactionGroup=function() return "Alliance" end
UnitClass=function() return "Hunter","HUNTER" end
CreateFrame=function() local f={} f.RegisterEvent=function() end f.SetScript=function() end return f end
SlashCmdList={}
-- crude but zone-aware fake: 60s per 10% of a zone, 300s between zones (stands in for flights)
ShortestPathForever={API={version=2,minor=18,
 Estimate=function(a,ax,ay,b,bx,by) if not a or not b then return nil end
   if a==b then return math.floor(math.sqrt(((ax-bx))^2+((ay-by))^2)*6) end
   return 240 end,
 NavigateRoute=function() return true end, Cancel=function() return true end}}
local ns={}
for _,f in ipairs{"Core.lua","Planner.lua","Data.lua"} do assert(loadfile(SRC.."/"..f))("DungeonPreflight",ns) end
ns.RefreshIdentity()
out={}
ns.Plan(ns.FindDungeon("st"))
for _,l in ipairs(out) do print((l:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""))) end
