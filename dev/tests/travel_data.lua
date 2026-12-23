-- Vendored travel data loads in toc order and carries the expected tables.
-- Run: lua5.1 dev/tests/travel_data.lua (from the repo root)
local SRC = "DungeonPreflight"
local ORDER = {
    "Travel/Routes.lua", "Travel/Transports.lua", "Travel/Taxi.lua", "Travel/Portals.lua",
    "Travel/Teleports.lua", "Travel/Zones.lua", "Travel/Walks.lua", "Travel/TravelSpeeds.lua",
}
local ns = {}
for _, name in ipairs(ORDER) do
    local chunk = assert(loadfile(SRC .. "/" .. name))
    chunk("DungeonPreflight", ns)
end

local function count(t)
    local n = 0
    for _ in pairs(t or {}) do n = n + 1 end
    return n
end

local nodes, paths, docks, routes = count(ns.TaxiNodes), count(ns.TaxiPaths), count(ns.Docks), count(ns.Routes)
assert(nodes >= 60, "taxi nodes: " .. nodes)
assert(paths >= 200, "taxi paths: " .. paths)
assert(docks >= 30, "docks: " .. docks)
assert(routes >= 20, "routes: " .. routes)
assert(count(ns.Walks) >= 2, "walk maps")
local walkPairs = 0
for _, pairs in pairs(ns.Walks) do walkPairs = walkPairs + count(pairs) end
assert(walkPairs >= 1000, "walk pairs: " .. walkPairs)
assert(type(ns.Portals) == "table" and #ns.Portals >= 5, "portals")
assert(type(ns.Teleports) == "table" and #ns.Teleports >= 5, "teleports")
assert(ns.MountSkills and ns.MountSkills[86457] == 60, "mount skills")
assert(ns.TaxiPaths[1].from and ns.TaxiPaths[1].to and ns.TaxiPaths[1].seconds, "path shape")
-- every taxi path endpoint is a known node
local bad = 0
for _, p in ipairs(ns.TaxiPaths) do
    if not (ns.TaxiNodes[p.from] and ns.TaxiNodes[p.to]) then bad = bad + 1 end
end
assert(bad == 0, "paths with unknown nodes: " .. bad)
-- Routes.lua docks are the route stop docks; Transports.lua added lift docks
assert(ns.Docks[1] and ns.Docks[1001], "route dock and lift dock both present")
print(string.format("ok   travel data: %d nodes, %d paths, %d docks, %d routes, %d walk pairs",
    nodes, paths, docks, routes, walkPairs))
