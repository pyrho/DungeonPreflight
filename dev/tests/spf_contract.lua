-- SPF integration regression: fake API enforces the published 0-1 coordinate contract.
-- Run from project root: lua5.1 dev/tests/spf_contract.lua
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
ShortestPathForever = { API = { version = 2, minor = 18,
    Estimate = function(from, x, y, to, tx, ty)
        calls = calls + 1
        if not (fraction(tx) and fraction(ty)) or (from ~= "player" and not (fraction(x) and fraction(y))) then
            invalid = invalid + 1
            return nil, "invalid"
        end
        return 120
    end,
} }
for _, file in ipairs({ "Core.lua", "Nav.lua", "Planner.lua" }) do
    assert(loadfile("QuestRoute/" .. file))("QuestRoute", ns)
end
ns.RefreshIdentity()
ns.Plan({ key = "fixture", n = "Fixture", lvl = { 1, 60 }, ent = { z = 102, x = 70, y = 30 }, q = {
    { n = "Pickup", l = 50, r = 1, s = "A", t = { z = 101, x = 25, y = 75, n = "Giver" }, h = "same" },
} })
assert(calls > 0, "planner must request SPF estimates")
assert(invalid == 0, "SPF rejected " .. invalid .. " estimates: coordinates must be normalized")
print("ok   SPF Estimate receives 0-1 coordinates (" .. calls .. " calls)")

C_Map.GetPlayerMapPosition=function() return {GetXY=function() return 0,0 end} end
assert(ns.PlayerSpot()==nil,'a client sentinel with zero coordinates cannot be used as player origin')
C_Map.GetPlayerMapPosition=function() return {GetXY=function() return 0,.5 end} end
assert(ns.PlayerSpot() and ns.PlayerSpot().x==0,'a single zero coordinate is not automatically invalid')
print('ok   invalid zero-zero player origin is rejected')
