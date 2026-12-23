-- Own travel-cost engine over the vendored SPF data, and its Nav hook.
-- Run: lua5.1 dev/tests/travel_engine.lua (from the repo root)
local ns = {}
local ORDER = {
    "Travel/Routes.lua", "Travel/Transports.lua", "Travel/Taxi.lua", "Travel/Portals.lua",
    "Travel/Teleports.lua", "Travel/Zones.lua", "Travel/Walks.lua", "Travel/TravelSpeeds.lua",
    "Travel/Engine.lua",
}
for _, name in ipairs(ORDER) do
    assert(loadfile("DungeonPreflight/" .. name))("DungeonPreflight", ns)
end
local T = ns.Travel
assert(T and T.EstimateWorld and T.Estimate and T.WorldPoint, "Travel engine loaded")

-- 1. Same map, no obstacles in the line: straight-line walking yards / 7 yd/s.
local walk = T.EstimateWorld(0, -8833, 479, 0, -7833, 479, { faction = "Alliance" })
assert(math.abs(walk - 1000 / 7) < 0.01, "same-map walk " .. tostring(walk))

-- 2. Cross-continent Alliance route uses the Stormwind harbor boat:
--    Stormwind flight master -> Auberdine flight master (seconds, not hours).
local sw, au = ns.TaxiNodes[2], ns.TaxiNodes[26]
local alliance = T.EstimateWorld(sw.map, sw.x, sw.y, au.map, au.x, au.y, { faction = "Alliance" })
assert(type(alliance) == "number" and alliance > 240 and alliance < 600, "Stormwind->Auberdine Alliance " .. tostring(alliance))
-- Horde cannot use the Alliance boats; it must walk to a Horde zeppelin and fly.
local horde = T.EstimateWorld(sw.map, sw.x, sw.y, au.map, au.x, au.y, { faction = "Horde" })
assert(type(horde) == "number" and horde > alliance + 300, "Horde must be slower: " .. tostring(horde))

-- 3. Deeprun Tram: Ironforge -> Stormwind (walk to tram, wait, ride, walk).
local iron = ns.TaxiNodes[6]
local tram = T.EstimateWorld(iron.map, iron.x, iron.y, sw.map, sw.x, sw.y, { faction = "Alliance" })
assert(type(tram) == "number" and tram > 120 and tram < 360, "Ironforge->Stormwind tram " .. tostring(tram))

-- 4. Known flight nodes gate flight edges: a character who knows only Stormwind
--    can still take boats/tram but not fly from Ironforge, so one pair slows.
local knownAll, knownOne = {}, { [2] = true }
for id in pairs(ns.TaxiNodes) do knownAll[id] = true end
local ironToBB = ns.TaxiNodes[66]   -- Booty Bay (Alliance side)
assert(ironToBB, "Booty Bay node present")
local withAll = T.EstimateWorld(iron.map, iron.x, iron.y, ironToBB.map, ironToBB.x, ironToBB.y,
    { faction = "Alliance", knownTaxis = knownAll })
local withOne = T.EstimateWorld(iron.map, iron.x, iron.y, ironToBB.map, ironToBB.x, ironToBB.y,
    { faction = "Alliance", knownTaxis = knownOne })
assert(withAll and withOne and withAll < withOne - 60,
    "known flight nodes must matter: " .. tostring(withAll) .. " vs " .. tostring(withOne))

-- 5. Hearthstone to the bind point: a far-away origin gets quicker with a bind
--    near the goal (Stormwind) when the stone is ready.
local darnassus = ns.TaxiNodes[26]
local far = { map = 1, x = 9664.14, y = 2526.36 }   -- Darnassus
local noBind = T.EstimateWorld(far.map, far.x, far.y, sw.map, sw.x, sw.y, { faction = "Alliance" })
local bind = T.EstimateWorld(far.map, far.x, far.y, sw.map, sw.x, sw.y,
    { faction = "Alliance", bind = { map = sw.map, x = sw.x, y = sw.y } })
assert(noBind and bind and bind < noBind, "hearthstone bind must shorten: " .. tostring(noBind) .. " -> " .. tostring(bind))

-- 5b. Zone labels: overlapping vendored zone regions resolve to the right
--     zone (Theramore dock is Dustwallow Marsh, not Thousand Needles), and
--     the zone-percent fallback uses northing/westing axes correctly.
assert(ns.Travel.ZoneAt(1, -4016.4, -4740.6) == 1445, "Theramore dock zone is Dustwallow Marsh")
assert(ns.Travel.ZoneAt(1, -6933, -4951) == 1446, "Tanaris coast dock zone is Tanaris")
local zmap, zu, zv = ns.Travel.ZonePoint(1, -6827.2, -4779.9)
assert(zmap == 1446 and math.abs(zu - 66.1) < 0.3 and math.abs(zv - 20.7) < 0.3,
    string.format("ZonePoint fallback round-trip: %s %.1f,%.1f", tostring(zmap), zu or -1, zv or -1))
local htz = ns.Zones[1425]
local hx, hy = htz.maxX - 0.484 * (htz.maxX - htz.minX), htz.maxY - 0.268 * (htz.maxY - htz.minY)
local gz = ns.TaxiNodes[39]
local allTaxis = {}
for id in pairs(ns.TaxiNodes) do allTaxis[id] = true end
local _, trailSteps = ns.Travel.PlanWorld(gz.map, gz.x, gz.y, 0, hx, hy, { faction = "Alliance", knownTaxis = allTaxis })
local trailText = {}
for _, st in ipairs(trailSteps or {}) do trailText[#trailText + 1] = tostring(st.title or "") end
local joined = table.concat(trailText, " | ")
assert(joined:find("Dustwallow Marsh", 1, true), "Theramore dock named by its own zone: " .. joined)
assert(not joined:find("Thousand Needles", 1, true), "no Thousand Needles mislabel: " .. joined)

-- 6. Unreachable is reported, not guessed: a map outside the data.
T.Reset()
assert(T.EstimateWorld(0, 0, 0, 999, 0, 0, { faction = "Alliance" }) == nil, "unknown map is unreachable")
assert(select(2, T.EstimateWorld(0, 0, 0, 999, 0, 0, { faction = "Alliance" })) == "unreachable", "reason")

-- 7. UI map fractions -> world yards via C_Map, and Nav uses the engine when
--    SPF is absent (no claim to play-time accuracy: only that the oracle is ours).
local ZONES = {
    [1429] = { map = 0, minX = -10254, minY = -1935, maxX = -7940, maxY = 1535 },   -- Elwynn
    [1439] = { map = 1, minX = 3967, minY = -3608, maxX = 8333, maxY = 2942 },     -- Darkshore
}
CreateVector2D = function(x, y) return { GetXY = function() return x, y end } end
C_Map = {
    GetWorldPosFromMapPos = function(uiMap, v)
        local z = assert(ZONES[uiMap], "no zone fixture " .. tostring(uiMap))
        local u, vv = v:GetXY()
        return z.map, { GetXY = function()
            return z.minX + u * (z.maxX - z.minX), z.maxY - vv * (z.maxY - z.minY)
        end }
    end,
    GetMapInfo = function(id) return { mapID = id, mapType = id == 947 and 4 or 2, parentMapID = 947 } end,
}
UnitFactionGroup = function() return "Alliance" end
UnitClass = function() return "Hunter", "HUNTER" end
local map, wx, wy = T.WorldPoint(1429, 0.6142, 0.3047)
assert(map == 0 and math.abs(wx - (-8833)) < 3 and math.abs(wy - (479)) < 3, "WorldPoint " .. tostring(wx) .. "," .. tostring(wy))
T.Reset()
local ui = T.Estimate(1429, 0.6142, 0.3047, 1439, 0.5437, 0.3640, { faction = "Alliance" })
assert(type(ui) == "number" and math.abs(ui - alliance) < 15, "ui estimate " .. tostring(ui) .. " vs " .. tostring(alliance))

ns.API = function() return nil end
ns.PlayerSpot = function() return { z = 1429, x = 61.42, y = 30.47 } end
assert(loadfile("DungeonPreflight/Nav.lua"))("DungeonPreflight", ns)
local facade = ns.Nav.Facade()
local navSec = facade.Estimate(1429, 0.6142, 0.3047, 1439, 0.5437, 0.3640)
assert(type(navSec) == "number" and navSec > 240 and navSec < 600, "Nav own oracle " .. tostring(navSec))
local firstLeg = facade.Estimate("player", nil, nil, 1439, 0.5437, 0.3640)
assert(type(firstLeg) == "number" and firstLeg > 240 and firstLeg < 600, "Nav player origin " .. tostring(firstLeg))
-- A leftover SPF global is ignored: the own engine answers, not SPF.
ShortestPathForever = { API = { version = 2, Estimate = function() return 42 end,
    PlanRoute = function() error("SPF PlanRoute must not be called") end } }
local ownAgain = facade.Estimate(1429, 0.6142, 0.3047, 1439, 0.5437, 0.3640)
assert(type(ownAgain) == "number" and math.abs(ownAgain - alliance) < 15, "SPF ignored: " .. tostring(ownAgain))
-- Interior-map legs (Deeprun Tram 369) keep an interior marker instead of
-- dropping the endpoint: Ironforge -> Stormwind with no known flights rides it.
local ironNode = ns.TaxiNodes[6]
ZONES[1426] = { map = ironNode.map, minX = ironNode.x - 500, minY = ironNode.y - 500,
    maxX = ironNode.x + 500, maxY = ironNode.y + 500 }
DungeonPreflightDB = { flightNodes = {} }
T.InvalidateContext()
local tramLegs
facade.PlanRoute("DungeonPreflight", { map = 1426, x = 0.5, y = 0.5 }, { map = 1429, x = 0.6142, y = 0.3047 },
    function(route) tramLegs = route end)
DungeonPreflightDB = nil
T.InvalidateContext()
assert(tramLegs and type(tramLegs.legs) == "table", "tram route legs returned")
local sawTram, sawInterior = false, false
for _, leg in ipairs(tramLegs.legs) do
    if (leg.from and leg.from.interior) or (leg.to and leg.to.interior) then sawInterior = true end
    if leg.mode == "tram" then
        sawTram = true
        assert(leg.from and leg.from.interior and leg.from.z == 369, "tram from keeps interior marker")
        assert(leg.to and leg.to.interior and leg.to.z == 369, "tram to keeps interior marker")
    end
end
assert(sawTram and sawInterior, "Deeprun Tram leg carries interior map markers")
local planLegs
facade.PlanRoute("DungeonPreflight", { map = 1429, x = 0.6142, y = 0.3047 }, { map = 1439, x = 0.5437, y = 0.3640 },
    function(route) planLegs = route end)
assert(planLegs and type(planLegs.legs) == "table" and #planLegs.legs >= 2, "preview path is multi-leg")
local total, sawBoat, sawWalk = 0, false, false
for _, leg in ipairs(planLegs.legs) do
    total = total + leg.seconds
    assert(type(leg.text) == "string" and leg.text ~= "", "leg has text")
    assert(leg.from and leg.from.z and leg.from.x >= 0 and leg.from.x <= 100, "leg from is a zone percent point")
    assert(leg.to and leg.to.z and leg.to.x >= 0 and leg.to.x <= 100, "leg to is a zone percent point")
    if leg.mode == "boat" then sawBoat = true end
    if leg.mode == "walk" then sawWalk = true end
end
assert(math.abs(total - alliance) < 15, "preview legs sum to the estimate: " .. tostring(total))
assert(sawBoat and sawWalk, "boat path has walking and ship legs")
ShortestPathForever = nil

-- Multi-leg path: tram, flight, teleport, hearthstone steps.
local T_ = ns.Travel
local function modesOf(steps)
    local list = {}
    for _, st in ipairs(steps or {}) do list[#list + 1] = st.mode end
    return table.concat(list, ",")
end
local iron = ns.TaxiNodes[6]
local flightSec, flightSteps = T_.PlanWorld(iron.map, iron.x, iron.y, sw.map, sw.x, sw.y, { faction = "Alliance" })
assert(type(flightSec) == "number" and modesOf(flightSteps):find("flight", 1, true), "Ironforge->Stormwind flight leg")
local tramSec, tramSteps = T_.PlanWorld(iron.map, iron.x, iron.y, sw.map, sw.x, sw.y,
    { faction = "Alliance", knownTaxis = {} })
assert(type(tramSec) == "number" and modesOf(tramSteps):find("tram", 1, true),
    "Deeprun Tram leg when no flights are known: " .. modesOf(tramSteps))
local lake = ns.TaxiNodes[5]
local flySec, flySteps = T_.PlanWorld(sw.map, sw.x, sw.y, lake.map, lake.x, lake.y, { faction = "Alliance" })
local flyTitle
for _, st in ipairs(flySteps or {}) do if st.mode == "flight" then flyTitle = st.title end end
assert(flySec and flyTitle and flyTitle:find("Fly to Lakeshire", 1, true), "flight leg titled: " .. tostring(flyTitle))
-- Teleport: Stormwind teleport spell known from Darkshire.
local dark = ns.TaxiNodes[12]
local withoutTele = T_.PlanWorld(dark.map, dark.x, dark.y, sw.map, sw.x, sw.y, { faction = "Alliance" })
local withTeleSec, teleSteps =
    T_.PlanWorld(dark.map, dark.x, dark.y, sw.map, sw.x, sw.y, { faction = "Alliance", knownSpells = { [3561] = true } })
local teleTitle
for _, st in ipairs(teleSteps or {}) do if st.mode == "teleport" then teleTitle = st.title end end
assert(withoutTele and withTeleSec and withTeleSec < withoutTele, "matching teleport shortens the trip")
assert(teleTitle == "Teleport: Stormwind", "teleport leg titled: " .. tostring(teleTitle))
-- Hearthstone bind leg.
local far2 = { map = 1, x = 9664.14, y = 2526.36 }
local bindSec, bindSteps = T_.PlanWorld(far2.map, far2.x, far2.y, sw.map, sw.x, sw.y,
    { faction = "Alliance", bind = { map = sw.map, x = sw.x, y = sw.y } })
local bindTitle
for _, st in ipairs(bindSteps or {}) do if st.mode == "teleport" then bindTitle = st.title end end
assert(bindSec and bindTitle == "Use your Hearthstone", "hearthstone leg titled: " .. tostring(bindTitle))
-- Nav.TravelReady reports the engine when C_Map has the projection call.
assert(ns.Nav.TravelReady() == true, "TravelReady true with C_Map + Travel data")
print(string.format("ok   travel engine: Alliance SW->Aub %.0fs, Horde %.0fs, IF->SW flight %.0fs, bind %.0fs, ui %.0fs",
    alliance, horde, flightSec, bind, ui))
