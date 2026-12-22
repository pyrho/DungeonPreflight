local _, ns = ...

-- Travel: QuestRoute's own travel-cost engine over the vendored Shortest Path
-- Forever data (QuestRoute/Travel/{Routes,Transports,Taxi,Portals,Teleports,
-- Zones,Walks,TravelSpeeds}.lua, GPL-3.0-or-later; see THIRD_PARTY.md).
--
-- Model (same arithmetic as SPF's Transport/Model.lua):
--   * fixed places are read from ns.WalkPlaces: taxi<id>, dock<id>,
--     portal<2i-1 from / 2i to>, teleport<spell>;
--   * ns.Walks holds baked running yards between fixed places of one map,
--     three water costs (swim at the map's cost, on foot, water walking) and
--     optionally the reverse direction after them;
--   * places on the same map and landmass (ns.Landmasses, else mass 0) that
--     have no baked walk get a straight-line estimate;
--   * flights use TaxiPaths seconds + 3 s boarding, for faction/class/known
--     nodes only; routes (boat, zeppelin, tram, lift) wait period/2 then ride
--     RideTime; portals/teleports cost their seconds/cast + 5 s loading;
--   * the start and goal are attached to every place on their map and
--     landmass by straight line, walked on foot at 7 yd/s.
--
-- No state here: every Estimate is a pure query over a graph cached per
-- context key (faction, class, known spells, known taxi nodes, bind point).

local Travel = {}
ns.Travel = Travel

local MS = 1000
local RUN_SPEED = 7                 -- yards a second on foot
local FOOT_SWIM = 7 / 4.722222      -- a swum yard in foot-walking yards
local BAKED_SWIM = 3                -- the map-cost swim baked into Walks
local BOARDING_MS = 3000            -- talking to the flight master
local LOADING_MS = 5000             -- loading screen for a portal or teleport
local HEARTHSTONE, ASTRAL_RECALL = 8690, 556

-- Baked yards for one direction. pair = { swimAtMapCost, onFoot, waterWalking
-- [, reverse three] }. Forward is the lexicographically smaller place name to
-- the larger; `reversed` reads the reverse three when the data has them.
local function bakedYards(pair, reversed, waterCost)
    local at = reversed and pair[4] ~= nil and 4 or 1
    local swum, afoot, walked = pair[at], pair[at + 1], pair[at + 2]
    if waterCost == 1 then
        return walked
    end
    if not (swum and afoot and walked) then
        return swum
    end
    local swim = math.min(waterCost or FOOT_SWIM, BAKED_SWIM)
    if swim <= FOOT_SWIM then
        return walked + (afoot - walked) * (swim - 1) / (FOOT_SWIM - 1)
    end
    return afoot + (swum - afoot) * (swim - FOOT_SWIM) / (BAKED_SWIM - FOOT_SWIM)
end

local function landmassOf(map, x, y)
    for _, land in ipairs(ns.Landmasses or {}) do
        if map == land.map and x >= land.minX and x <= land.maxX and y >= land.minY and y <= land.maxY then
            return land
        end
    end
    return 0
end
Travel.Landmass = landmassOf

local function landmassKey(land)
    return type(land) == "table" and (land.name or land) or 0
end

local function gapYards(ax, ay, bx, by)
    local dx, dy = ax - bx, ay - by
    return math.sqrt(dx * dx + dy * dy)
end

local function contextKey(ctx)
    local known, spells = {}, {}
    for id in pairs(ctx.knownTaxis or {}) do known[#known + 1] = id end
    for id in pairs(ctx.knownSpells or {}) do spells[#spells + 1] = id end
    table.sort(known)
    table.sort(spells)
    local bind = ctx.bind and string.format("%d:%.3f:%.3f", ctx.bind.map, ctx.bind.x, ctx.bind.y) or ""
    return table.concat({
        ctx.faction or "", ctx.class or "", ctx.walkSpeed or RUN_SPEED, ctx.waterCost or "",
        table.concat(known, ","), table.concat(spells, ","), bind, tostring(ctx.hearthstoneReady ~= false),
    }, "|")
end

local function buildGraph(ctx)
    local speed = ctx.walkSpeed or RUN_SPEED
    local waterCost = ctx.waterCost
    local nodes, edges, byMap = {}, {}, {}

    -- Fixed places from the baked walk table coordinates.
    local maps = {}
    for map in pairs(ns.WalkPlaces or {}) do maps[#maps + 1] = map end
    table.sort(maps)
    for _, map in ipairs(maps) do
        byMap[map] = {}
        local names = {}
        for name in pairs(ns.WalkPlaces[map]) do names[#names + 1] = name end
        table.sort(names)
        for _, name in ipairs(names) do
            local pos = ns.WalkPlaces[map][name]
            local kind, id = name:match("^(%a+)(%d+)$")
            local landmark = landmassOf(map, pos[1], pos[2])
            local index = #nodes + 1
            nodes[index] = {map = map, name = name, kind = kind, id = tonumber(id) or id,
                            x = pos[1], y = pos[2], mass = landmassKey(landmark), massIndex = landmark == 0 and 0 or landmark.name}
            edges[index] = {}
            byMap[map][name] = index
        end
    end

    local function nodeOf(map, name)
        return byMap[map] and byMap[map][name] or nil
    end
    local function addEdge(from, to, ms)
        local list = edges[from]
        list[#list + 1] = {to = to, ms = ms}
    end

    -- Bind point (the Hearthstone lands here) as a node on its landmass.
    local bindIndex
    if ctx.bind then
        local landmark = landmassOf(ctx.bind.map, ctx.bind.x, ctx.bind.y)
        bindIndex = #nodes + 1
        nodes[bindIndex] = {map = ctx.bind.map, name = "bind", kind = "bind",
                            x = ctx.bind.x, y = ctx.bind.y, mass = landmassKey(landmark)}
        edges[bindIndex] = {}
        byMap[ctx.bind.map] = byMap[ctx.bind.map] or {}
        byMap[ctx.bind.map].bind = bindIndex
    end

    -- Walk edges: baked when the data has the pair, straight line otherwise,
    -- between every two places on the same map and landmass.
    local groups = {}
    for index, node in ipairs(nodes) do
        local byMass = groups[node.map]
        if not byMass then
            byMass = {}
            groups[node.map] = byMass
        end
        local list = byMass[node.mass]
        if not list then
            list = {}
            byMass[node.mass] = list
        end
        list[#list + 1] = index
    end
    for map, byMass in pairs(groups) do
        local baked = ns.Walks and ns.Walks[map]
        for _, list in pairs(byMass) do
            for i = 1, #list - 1 do
                for j = i + 1, #list do
                    local a, b = nodes[list[i]], nodes[list[j]]
                    local yardsAB, yardsBA
                    local pair = baked and a.name ~= "bind" and b.name ~= "bind"
                            and baked[(a.name < b.name and a.name or b.name) .. " " .. (a.name < b.name and b.name or a.name)]
                    if pair then
                        local reversed = a.name > b.name
                        yardsAB = bakedYards(pair, reversed, waterCost)
                        yardsBA = bakedYards(pair, not reversed, waterCost)
                    else
                        local yards = gapYards(a.x, a.y, b.x, b.y)
                        yardsAB, yardsBA = yards, yards
                    end
                    if yardsAB and yardsAB ~= false then
                        addEdge(list[i], list[j], yardsAB / speed * MS)
                    end
                    if yardsBA and yardsBA ~= false then
                        addEdge(list[j], list[i], yardsBA / speed * MS)
                    end
                end
            end
        end
    end

    -- Flight paths: faction, class and known nodes only.
    local function taxiEligible(nodeID)
        local data = ns.TaxiNodes and ns.TaxiNodes[nodeID]
        if not data then
            return false
        end
        if data.class and data.class ~= ctx.class then
            return false
        end
        if data.faction and data.faction ~= ctx.faction then
            return false
        end
        if ctx.knownTaxis then
            return ctx.knownTaxis[nodeID] == true or data.class ~= nil
        end
        return true
    end
    for _, path in ipairs(ns.TaxiPaths or {}) do
        if taxiEligible(path.from) and taxiEligible(path.to) then
            local from, to = nodeOf(ns.TaxiNodes[path.from].map, "taxi" .. path.from),
                    nodeOf(ns.TaxiNodes[path.to].map, "taxi" .. path.to)
            if from and to then
                addEdge(from, to, path.seconds * MS + BOARDING_MS)
            end
        end
    end

    -- Portals and passages: portal<2i-1> -> portal<2i>, seconds include the
    -- loading screen.
    for i, portal in ipairs(ns.Portals or {}) do
        local ok = (not portal.faction or portal.faction == ctx.faction)
                and (not portal.raceID or portal.raceID == ctx.raceID)
        local from = nodeOf(portal.from.map, "portal" .. (i * 2 - 1))
        local to = nodeOf(portal.to.map, "portal" .. (i * 2))
        if ok and from and to then
            addEdge(from, to, (portal.seconds or 5) * MS)
        end
    end

    -- Boats, zeppelins, trams and lifts: each route connects its stops in
    -- order; an untimed ride waits half a period, then rides RideTime.
    for _, route in pairs(ns.Routes or {}) do
        if not route.faction or route.faction == ctx.faction then
            local stops, period = route.stops, route.period
            for index, stop in ipairs(stops) do
                local from = nodeOf(0, "dock" .. stop.dock) or nodeOf(1, "dock" .. stop.dock)
                        or nodeOf(2991, "dock" .. stop.dock)
                if from then
                    local seen = {}
                    for offset = 1, #stops - 1 do
                        local onward = stops[(index + offset - 1) % #stops + 1]
                        if onward.dock ~= stop.dock and not seen[onward.dock] then
                            seen[onward.dock] = true
                            local to = nodeOf(0, "dock" .. onward.dock) or nodeOf(1, "dock" .. onward.dock)
                                    or nodeOf(2991, "dock" .. onward.dock)
                            if to then
                                local ride = (onward.arrive - stop.depart) % period
                                addEdge(from, to, ride + period / 2)
                            end
                        end
                    end
                end
            end
        end
    end

    -- Teleports that leave from where the player stands: stored as start
    -- edges (the graph itself has no start node).
    local startTeleports, startBindMs = {}, nil
    local function learnTeleport(entry, ms)
        local place = entry.to and nodeOf(entry.to.map, "teleport" .. entry.spell)
        if place then
            startTeleports[#startTeleports + 1] = {index = place, ms = ms}
        end
    end
    for _, teleport in ipairs(ns.Teleports or {}) do
        local cast = teleport.cast or 0
        if teleport.bind then
            if bindIndex then
                if teleport.spell == HEARTHSTONE and ctx.hearthstoneReady ~= false then
                    startBindMs = math.min(startBindMs or math.huge, cast + LOADING_MS)
                elseif teleport.spell == ASTRAL_RECALL and ctx.knownSpells and ctx.knownSpells[teleport.spell] then
                    startBindMs = math.min(startBindMs or math.huge, cast + LOADING_MS)
                end
            end
        elseif teleport.to and ctx.knownSpells and ctx.knownSpells[teleport.spell]
                and not (teleport.requiresEquip and ctx.equipped and not ctx.equipped[teleport.item]) then
            learnTeleport(teleport, cast + LOADING_MS)
        end
    end

    return {
        nodes = nodes, edges = edges, groups = groups, index = byMap,
        startTeleports = startTeleports, startBindMs = startBindMs, bindIndex = bindIndex,
        speed = speed,
    }
end

local cachedKey, cachedGraph

local function graphFor(ctx)
    local key = contextKey(ctx)
    if cachedKey ~= key then
        cachedKey, cachedGraph = key, buildGraph(ctx)
    end
    return cachedGraph
end

-- Small binary heap on {ms, index} keys.
local function heapPush(heap, ms, index)
    local n = #heap + 1
    heap[n] = {ms, index}
    while n > 1 do
        local parent = math.floor(n / 2)
        if heap[parent][1] <= heap[n][1] then
            break
        end
        heap[parent], heap[n] = heap[n], heap[parent]
        n = parent
    end
end

local function heapPop(heap)
    local top = heap[1]
    local last = table.remove(heap)
    if #heap > 0 then
        heap[1] = last
        local n, size = 1, #heap
        while true do
            local left, right = n * 2, n * 2 + 1
            local smallest = n
            if left <= size and heap[left][1] < heap[smallest][1] then smallest = left end
            if right <= size and heap[right][1] < heap[smallest][1] then smallest = right end
            if smallest == n then break end
            heap[n], heap[smallest] = heap[smallest], heap[n]
            n = smallest
        end
    end
    return top
end

-- Dijkstra over the cached graph with per-query start/goal attachments.
-- from/to are world yards on a continent map (the frame C_Map uses).
function Travel.EstimateWorld(fromMap, fx, fy, toMap, tx, ty, ctx)
    if type(fromMap) ~= "number" or type(toMap) ~= "number" or type(fx) ~= "number"
            or type(fy) ~= "number" or type(tx) ~= "number" or type(ty) ~= "number" then
        return nil, "invalid"
    end
    ctx = ctx or {}
    local graph = graphFor(ctx)
    local nodes, edges, speed = graph.nodes, graph.edges, graph.speed
    local startMass = landmassKey(landmassOf(fromMap, fx, fy))
    local goalMass = landmassKey(landmassOf(toMap, tx, ty))
    local startGroup = graph.groups[fromMap] and graph.groups[fromMap][startMass]
    local goalGroup = graph.groups[toMap] and graph.groups[toMap][goalMass]

    local INF = math.huge
    local dist = {}
    local heap = {}
    local best = INF
    if fromMap == toMap and startMass == goalMass then
        best = gapYards(fx, fy, tx, ty) / speed * MS
    end
    local function seed(index, ms)
        if ms < (dist[index] or INF) then
            dist[index] = ms
            heapPush(heap, ms, index)
        end
    end
    if startGroup then
        for _, index in ipairs(startGroup) do
            local node = nodes[index]
            seed(index, gapYards(fx, fy, node.x, node.y) / speed * MS)
        end
    end
    for _, tele in ipairs(graph.startTeleports) do
        seed(tele.index, tele.ms)
    end
    if graph.bindIndex and graph.startBindMs then
        seed(graph.bindIndex, graph.startBindMs)
    end
    local goalCost = {}
    if goalGroup then
        for _, index in ipairs(goalGroup) do
            local node = nodes[index]
            goalCost[index] = gapYards(node.x, node.y, tx, ty) / speed * MS
        end
    end
    local settled = {}
    while #heap > 0 do
        local top = heapPop(heap)
        local ms, index = top[1], top[2]
        if ms >= best then
            break
        end
        if not settled[index] and ms <= (dist[index] or INF) then
            settled[index] = true
            if goalCost[index] then
                local total = ms + goalCost[index]
                if total < best then
                    best = total
                end
            end
            for _, edge in ipairs(edges[index]) do
                if not settled[edge.to] then
                    local reach = ms + edge.ms
                    if reach < (dist[edge.to] or INF) then
                        dist[edge.to] = reach
                        heapPush(heap, reach, edge.to)
                    end
                end
            end
        end
    end
    if best == INF then
        return nil, "unreachable"
    end
    return best / MS
end

-- UI map coordinates (0-1 fractions on a zone map) to the continent map and
-- world yards the vendored data uses; same call SPF and PathLab make.
function Travel.WorldPoint(uiMap, x, y)
    if not (C_Map and type(C_Map.GetWorldPosFromMapPos) == "function") then
        return nil
    end
    local ok, map, point = pcall(C_Map.GetWorldPosFromMapPos, uiMap, CreateVector2D(x, y))
    if not ok or type(map) ~= "number" or not point then
        return nil
    end
    local okXY, wx, wy = pcall(function()
        local vx, vy = point:GetXY()
        return vx, vy
    end)
    if not okXY or type(wx) ~= "number" or type(wy) ~= "number" then
        return nil
    end
    return map, wx, wy
end

-- UI map coordinates on both ends.
function Travel.Estimate(uiMapA, xA, yA, uiMapB, xB, yB, ctx)
    local mapA, ax, ay = Travel.WorldPoint(uiMapA, xA, yA)
    local mapB, bx, by = Travel.WorldPoint(uiMapB, xB, yB)
    if not (mapA and mapB) then
        return nil, "invalid"
    end
    return Travel.EstimateWorld(mapA, ax, ay, mapB, bx, by, ctx)
end

-- Default context from the client when it is available.
function Travel.Context()
    local ctx = {}
    if type(UnitFactionGroup) == "function" then
        local ok, faction = pcall(UnitFactionGroup, "player")
        if ok then ctx.faction = faction end
    end
    if type(UnitClass) == "function" then
        local ok, _, token = pcall(UnitClass, "player")
        if ok then ctx.class = token end
    end
    return ctx
end

-- Test/reset seam: drop the cached graph.
function Travel.Reset()
    cachedKey, cachedGraph = nil, nil
end
