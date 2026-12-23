-- Own travel-oracle contract regression: the planner asks with 0-1 coordinates.
-- Run from project root: lua5.1 dev/tests/travel_contract.lua
local ns = {}
local messages, invalid, calls = {}, 0, 0
DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) messages[#messages + 1] = text end }
SlashCmdList = {}
CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
UnitFactionGroup = function() return "Alliance" end
UnitLevel = function() return 55 end
UnitClass = function() return "Hunter", "HUNTER" end
C_Map = {
    GetBestMapForUnit = function() return 100 end,
    GetPlayerMapPosition = function() return { GetXY = function() return 0.5, 0.5 end } end,
    GetMapInfo = function(id) return { name = "Map " .. id } end,
}
C_QuestLog = { GetNumQuestLogEntries = function() return 0 end }
local function fraction(v) return type(v) == "number" and v >= 0 and v <= 1 end
for _, file in ipairs({ "Core.lua", "Nav.lua", "Planner.lua" }) do
    assert(loadfile("DungeonPreflight/" .. file))("DungeonPreflight", ns)
end
-- Intercept the own oracle seam: planner coordinates must be 0-1 fractions.
ns.Nav.TravelSeconds = function(from, to)
    calls = calls + 1
    if not (to and fraction(to.x) and fraction(to.y)) or not (from and from.z and fraction(from.x) and fraction(from.y)) then
        invalid = invalid + 1
        return nil
    end
    return 120
end
ns.RefreshIdentity()
ns.Plan({ key = "fixture", n = "Fixture", lvl = { 1, 60 }, ent = { z = 102, x = 70, y = 30 }, q = {
    { n = "Pickup", l = 50, r = 1, s = "A", t = { z = 101, x = 25, y = 75, n = "Giver" }, h = "same" },
} })
assert(calls > 0, "planner must request own travel estimates")
assert(invalid == 0, "SPF rejected " .. invalid .. " estimates: coordinates must be normalized")
print("ok   travel oracle receives 0-1 coordinates (" .. calls .. " calls)")

C_Map.GetPlayerMapPosition=function() return {GetXY=function() return 0,0 end} end
assert(ns.PlayerSpot()==nil,'a client sentinel with zero coordinates cannot be used as player origin')
C_Map.GetPlayerMapPosition=function() return {GetXY=function() return 0,.5 end} end
assert(ns.PlayerSpot() and ns.PlayerSpot().x==0,'a single zero coordinate is not automatically invalid')
print('ok   invalid zero-zero player origin is rejected')
