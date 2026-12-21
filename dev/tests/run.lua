-- Offline harness for Quest Route: a fake client plus a fake Shortest Path Forever.
-- Run: lua5.1 tests/run.lua  (from the addon folder)

local SRC = arg[1] or "QuestRoute"

-- ---------- fake client ----------
local out = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) out[#out + 1] = msg end }

local ZONES = { [1436] = "Westfall", [1453] = "Stormwind City", [1455] = "Ironforge",
                [1457] = "Darnassus", [1440] = "Ashenvale", [1439] = "Darkshore",
                [1429] = "Elwynn Forest", [1413] = "The Barrens" }

C_Map = {
    GetMapInfo = function(id) return { name = ZONES[id] or ("map" .. id), mapID = id } end,
    GetBestMapForUnit = function() return 1453 end,
    GetPlayerMapPosition = function() return { GetXY = function() return 0.62, 0.34 end } end,
}

C_QuestLog = {
    GetNumQuestLogEntries = function() return 2 end,
    GetInfo = function(i)
        if i == 1 then return { title = "The Defias Brotherhood", isHeader = false } end
        return { title = "", isHeader = true }
    end,
}

local LEVEL, FACTION = 24, "Alliance"
UnitLevel = function() return LEVEL end
UnitFactionGroup = function() return FACTION end
UnitClass = function() return "Hunter", "HUNTER" end
UnitClass=function() return "Hunter","HUNTER" end

local frames = {}
CreateFrame = function()
    local f = { events = {} }
    f.RegisterEvent = function(self, e) self.events[e] = true end
    f.SetScript = function(self, s, fn) self[s] = fn end
    frames[#frames + 1] = f
    return f
end
SlashCmdList = {}

-- ---------- fake Shortest Path Forever ----------
local sent = nil
local playerCalls = 0
local function fakeEstimate(fromMap, fx, fy, toMap, tx, ty)
    if fromMap == "player" then
        playerCalls = playerCalls + 1
        return 90                      -- a hearthstone-shortened first leg
    end
    if not fromMap or not toMap then return nil end
    if fromMap == toMap then
        local dx, dy = (fx - tx) / 100, (fy - ty) / 100
        return math.floor(math.sqrt(dx * dx + dy * dy) * 400)   -- seconds, zone-scale
    end
    return 420
end
ShortestPathForever = {
    API = {
        version = 2, minor = 18,
        Estimate = fakeEstimate,
        NavigateRoute = function(owner, stops)
            sent = { owner = owner, stops = stops }
            return true
        end,
        Cancel = function() return true end,
    }
}

-- ---------- load the addon ----------
local ns = {}
local function loadf(name)
    local chunk = assert(loadfile(SRC .. "/" .. name))
    chunk("QuestRoute", ns)
end
loadf("Core.lua")
loadf("Planner.lua")
loadf("Data.lua")

-- ---------- assertions ----------
local fails, checks = 0, 0
local function ok(cond, what)
    checks = checks + 1
    if not cond then
        fails = fails + 1
        print("FAIL: " .. what)
    else
        print("ok   " .. what)
    end
end

ok(#ns.PLAN_DATA >= 33, "every generated dungeon is loaded (" .. #ns.PLAN_DATA .. ")")
LEVEL = 60
out = {}
ns.Plan(ns.FindDungeon("sunken-temple"))
local stj = table.concat(out, "\n")
LEVEL = 24
ok(stj:find("Haze of Evil") ~= nil, "Haze of Evil is in the Sunken Temple plan")
ok(stj:find("Gregan Brewspewer") ~= nil, "and it is picked up with its giver")
ok(stj:find("Muigin") ~= nil, "and turned in with its turn-in")
local bfd = ns.FindDungeon("bfd")
ok(bfd ~= nil, "Blackfathom Deeps is in the data")
ok(bfd and #bfd.q >= 12, "BFD carries its quest records (" .. (bfd and #bfd.q or 0) .. ")")
ok(bfd and bfd.ent and bfd.ent.z == 1440, "BFD entrance is on the Ashenvale map")

out = {}
ns.RefreshIdentity()
ns.Plan(bfd)
local text = table.concat(out, "\n")
ok(#out > 6, "plan printed " .. #out .. " lines")
ok(text:find("Before the door") ~= nil, "plan has a before-the-door section")
ok(text:find("dungeon entrance") ~= nil, "plan names the entrance stop")

-- the entrance must be the last pickup-phase stop
local last = ns.plan_last or nil
ok(ns.PLAN.orderBefore[#ns.PLAN.orderBefore] ~= nil, "pickup order is not empty")

-- collect the printed order to check the entrance is last
local nums = {}
for line in text:gmatch("(%d+)%. ") do nums[#nums + 1] = tonumber(line) end
local entranceIdx
for i, idx in ipairs(ns.PLAN.orderBefore) do
    if ns.PLAN.before[idx].entrance then entranceIdx = i end
end
ok(entranceIdx == #ns.PLAN.orderBefore, "entrance is the last pickup stop (idx " .. tostring(entranceIdx) .. ")")

-- every pickup stop must carry at least one quest
local emptyTake = 0
for _, idx in ipairs(ns.PLAN.orderBefore) do
    local st = ns.PLAN.before[idx]
    if not st.entrance and #st.take == 0 then emptyTake = emptyTake + 1 end
end
ok(emptyTake == 0, "no empty pickup stops")

-- all stops are on a real map with sane coordinates
local bad = 0
for _, idx in ipairs(ns.PLAN.orderBefore) do
    local st = ns.PLAN.before[idx]
    if not st.z or st.x < 0 or st.x > 100 or st.y < 0 or st.y > 100 then bad = bad + 1 end
end
ok(bad == 0, "every stop has a map id and 0-100 coordinates")

-- navigate: normalized coordinates, one stop per planned stop
out = {}
ns.Go()
ok(sent ~= nil and sent.owner == "QuestRoute", "/qr go sent a route owned by QuestRoute")
ok(sent and #sent.stops == #ns.PLAN.orderBefore, "route has one stop per pickup stop")
local norm = true
for _, s in ipairs(sent.stops) do
    if s.x > 1 or s.y > 1 then norm = false end
    if not s.map or not s.title then norm = false end
end
ok(norm, "stops use 0-1 coordinates and carry a title")

-- hand-ins
out = {}
ns.Back()
if #ns.PLAN.orderAfter > 0 then
    ok(sent and #sent.stops == #ns.PLAN.orderAfter, "hand-in route matches the after-the-run stops")
else
    ok(true, "no external hand-ins for this plan")
end

-- a class of plan with no SPF at all must refuse, not crash
local saved = ShortestPathForever
ShortestPathForever = nil
out = {}
ns.Go()
ok(out[1] and out[1]:find("not answering") ~= nil, "missing SPF API is reported, not crashed")
ShortestPathForever = saved

-- the first leg must be asked from the player position, so SPF counts the hearthstone
out = {}
playerCalls = 0
ns.Plan(ns.FindDungeon("bfd"))
ok(playerCalls > 0, "first leg asks SPF from the player position (" .. playerCalls .. " calls)")

-- hearthstone advice reads the bind point when the client can answer
GetBindLocation = function() return "Goldshire" end
GetItemCooldown = function() return 0, 0, 1 end
out = {}
ns.Plan(ns.FindDungeon("deadmines"))
ok(table.concat(out, "\n"):find("Goldshire") ~= nil, "plan names the current hearthstone bind")

-- class-gated quests are filtered out for the player's class
out = {}
ns.Plan(ns.FindDungeon("dm"))
local joined = table.concat(out, "\n")
ok(joined:find("not planned for a hunter") == nil, "sanity")
ok(joined:find("Not shown:") ~= nil, "plan lists what it left out")
ok(joined:find("The Test of Righteousness") ~= nil,
    "the paladin-only quest is listed as left out, not silently dropped: " .. tostring(joined:match("[^\n]*Righteousness[^\n]*")))
ok(not joined:find("%-%- take The Test of Righteousness"), "and it is not a pickup")

-- you standing in Un'Goro: the hand-in there must be first, not after a trip from the door
local realBest, realPos = C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition
C_Map.GetBestMapForUnit = function() return 1449 end
C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.429, 0.097 end } end
LEVEL = 60
out = {}
ns.Plan(ns.FindDungeon("sunken-temple"))
local stj2 = table.concat(out, "\n")
local hdr = stj2:find("After the run")
local muig = stj2:find("Muigin")
ok(hdr and muig and muig > hdr and not stj2:sub(hdr + 1, muig - 1):find("\n  %d+."),
    "with you in Un'Goro the Muigin hand-in is the first thing after the run")
ok(stj2:find("You: Un'Goro") ~= nil or stj2:find("You: map1449") ~= nil, "the plan says where you are")
local plain = stj2:gsub("|cff7f7f7f", ""):gsub("|r", "")
ok(plain:find("Muigin - map1449 43,10 -- hand in Haze of Evil (here)") ~= nil,
    "and it is marked as where you already are")
C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition = realBest, realPos
LEVEL = 24

-- probe
out = {}
ns.Probe()
ok(table.concat(out, "\n"):find("version 2") ~= nil, "probe reads the API version")

-- a dungeon without an entrance must not crash
out = {}
local plain = { key = "x", n = "No Entrance", lvl = { 20, 30 }, ent = nil,
                q = { { n = "Solo Quest", l = 20, s = "A", r = 1,
                        t = { z = 1436, x = 50, y = 50, n = "Someone" }, h = "same", p = nil } } }
ns.Plan(plain)
ok(#out > 0, "a dungeon without an entrance still plans")

print(string.format("\n%d checks, %d failures", checks, fails))
os.exit(fails == 0 and 0 or 1)