local _, ns = ...

-- Travel: DungeonPreflight's own travel-cost engine over the vendored Shortest Path
-- Forever data (DungeonPreflight/Travel/{Routes,Transports,Taxi,Portals,Teleports,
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
-- Travel.Context() reads the character state once per invalidation: faction,
-- class, race, known flight nodes (learned from the flight master window
-- while TAXIMAP_OPENED and stored in DungeonPreflightDB.flightNodes), known ready
-- teleports (C_SpellBook / C_Item), the hearthstone bind point
-- (GetBindLocation name -> ns.Inns) and whether the stone is ready.
--
-- Travel.PlanWorld also returns the winning legs; Travel.EstimateWorld is the
-- cost-only call. Nothing here touches frames, route UI or PathLab.

local Travel = {}
ns.Travel = Travel

local MS = 1000
local RUN_SPEED = 7                 -- yards a second on foot
local FOOT_SWIM = 7 / 4.722222      -- a swum yard in foot-walking yards
local BAKED_SWIM = 3                -- the map-cost swim baked into Walks
local BOARDING_MS = 3000            -- talking to the flight master
local LOADING_MS = 5000             -- loading screen for a portal or teleport
local HEARTHSTONE, ASTRAL_RECALL = 8690, 556
local HEARTHSTONE_ITEM = 6948
local GCD_SECONDS = 1.5

local SPELL_TITLES = {
    [ASTRAL_RECALL] = "Astral Recall",
    [3561] = "Teleport: Stormwind",
    [3562] = "Teleport: Ironforge",
    [3563] = "Teleport: Undercity",
    [3565] = "Teleport: Darnassus",
    [3566] = "Teleport: Thunder Bluff",
    [3567] = "Teleport: Orgrimmar",
    [18960] = "Teleport: Moonglade",
}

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

-- Zone uiMapID for a world point. The client is authoritative when it can
-- project (GetMapPosFromWorldPos + GetMapInfoAtPosition); the vendored zone
-- regions overlap by design (Zones.lua says so), so the fallback takes the
-- containing region whose centre is nearest rather than the smallest box.
local function zoneAt(map, x, y)
    if C_Map and type(C_Map.GetMapPosFromWorldPos) == "function" and type(CreateVector2D) == "function" then
        local ok, uiMap, point = pcall(C_Map.GetMapPosFromWorldPos, map, CreateVector2D(x, y))
        if ok and type(uiMap) == "number" and point then
            local okXY, u, v = pcall(function()
                local vx, vy = point:GetXY()
                return vx, vy
            end)
            if okXY and type(u) == "number" and type(v) == "number" then
                if type(C_Map.GetMapInfoAtPosition) == "function" then
                    local okInfo, info = pcall(C_Map.GetMapInfoAtPosition, uiMap, u, v)
                    if okInfo and type(info) == "table" and type(info.mapID) == "number" then
                        return info.mapID
                    end
                end
                if ns.Zones and ns.Zones[uiMap] then return uiMap end
            end
        end
    end
    local bestId, bestDistance
    for id, zone in pairs(ns.Zones or {}) do
        if zone.map == map and x >= zone.minX and x <= zone.maxX and y >= zone.minY and y <= zone.maxY then
            local cx, cy = (zone.minX + zone.maxX) / 2, (zone.minY + zone.maxY) / 2
            local dx, dy = x - cx, y - cy
            local distance = dx * dx + dy * dy
            if not bestDistance or distance < bestDistance then
                bestId, bestDistance = id, distance
            end
        end
    end
    return bestId
end
Travel.ZoneAt = zoneAt

local function zoneNameAt(map, x, y)
    local id = zoneAt(map, x, y)
    if not id then return nil end
    if ns.ZoneNames and ns.ZoneNames[id] then return ns.ZoneNames[id] end
    if C_Map and type(C_Map.GetMapInfo) == "function" then
        local ok, info = pcall(C_Map.GetMapInfo, id)
        if ok and type(info) == "table" and type(info.name) == "string" and info.name ~= "" then
            return info.name
        end
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- Character context (cached; invalidated by client events or explicitly).
-- ---------------------------------------------------------------------------
local contextCache, contextDirty = nil, true
local scanFrame, taxiMapOpen = nil, false

local function isSecret(value)
    return type(issecretvalue) == "function" and issecretvalue(value)
end

local function readableNumber(value)
    return type(value) == "number" and value == value and not isSecret(value)
end

local function cooldownLeft(teleport)
    local startTime, duration
    local CItem, CSpell = C_Item, C_Spell
    if teleport.item and type(CItem) == "table" and type(CItem.GetItemCooldown) == "function" then
        local ok, start, dur = pcall(CItem.GetItemCooldown, teleport.item)
        if ok then startTime, duration = start, dur end
    elseif not teleport.item and type(CSpell) == "table" and type(CSpell.GetSpellCooldown) == "function" then
        local ok, info = pcall(CSpell.GetSpellCooldown, teleport.spell)
        if ok and type(info) == "table" then startTime, duration = info.startTime, info.duration end
    elseif teleport.item and type(GetItemCooldown) == "function" then
        local ok, start, dur = pcall(GetItemCooldown, teleport.item)
        if ok then startTime, duration = start, dur end
    end
    if not (readableNumber(startTime) and readableNumber(duration)) then
        return 0
    end
    if startTime > 0 and duration > 0 then
        local now = type(GetTime) == "function" and GetTime() or 0
        if startTime + duration <= now or duration <= GCD_SECONDS then
            return 0
        end
        return (startTime + duration) - now
    end
    return 0
end

local function itemCount(item)
    if type(C_Item) == "table" and type(C_Item.GetItemCount) == "function" then
        local ok, count = pcall(C_Item.GetItemCount, item)
        if ok and readableNumber(count) then return count end
    end
    return nil
end

local function innByName(name)
    local lower = name and name:lower()
    for _, inn in ipairs(ns.Inns or {}) do
        if inn.name == name or (lower and inn.name:lower() == lower) then
            return inn
        end
    end
end

-- GetBindLocation() names the PLACE ("Lakeshire", or "The Trade District"),
-- not the innkeeper (checked on the live client 2026-12-24). Resolve a bind
-- name to the inn it denotes: innkeeper name first, then the subzone name the
-- client reports at each inn's coordinates (GetMapInfoAtPosition, both strings
-- come from the client so the match survives localization), then the zone name.
local innPlaceCache = setmetatable({}, { __mode = "k" })

local function normalizedName(value)
    if type(value) ~= "string" or isSecret(value) then return nil end
    local trimmed = value:gsub("^%s+", ""):gsub("%s+$", "")
    if trimmed == "" then return nil end
    return trimmed:lower()
end

local function innPlaceName(inn)
    local cached = innPlaceCache[inn]
    if cached ~= nil then return cached or nil end
    local name
    if readableNumber(inn.z) and readableNumber(inn.x) and readableNumber(inn.y) then
        local map, wx, wy = Travel.WorldPoint(inn.z, inn.x / 100, inn.y / 100)
        if map and C_Map and type(C_Map.GetMapPosFromWorldPos) == "function"
            and type(CreateVector2D) == "function" and type(C_Map.GetMapInfoAtPosition) == "function" then
            local ok, uiMap, point = pcall(C_Map.GetMapPosFromWorldPos, map, CreateVector2D(wx, wy))
            if ok and readableNumber(uiMap) and point then
                local okXY, u, v = pcall(function()
                    local px, py = point:GetXY()
                    return px, py
                end)
                if okXY and readableNumber(u) and readableNumber(v) then
                    local okInfo, info = pcall(C_Map.GetMapInfoAtPosition, uiMap, u, v)
                    if okInfo and type(info) == "table" then
                        name = normalizedName(info.name) and info.name or nil
                    end
                end
            end
        end
    end
    innPlaceCache[inn] = name or false
    return name
end

function Travel.BindInn(name)
    local key = normalizedName(name)
    if not key then return nil end
    local inns = ns.Inns or {}
    for _, inn in ipairs(inns) do
        if normalizedName(inn.name) == key then return inn end
    end
    for _, inn in ipairs(inns) do
        if normalizedName(innPlaceName(inn)) == key then return inn end
    end
    local zoneNames = ns.ZoneNames or {}
    for _, inn in ipairs(inns) do
        if normalizedName(zoneNames[inn.z]) == key then return inn end
    end
    return nil
end

-- Test seam: drop the cached client subzone names (fixtures change C_Map).
function Travel.ResetBindNames()
    for inn in pairs(innPlaceCache) do innPlaceCache[inn] = nil end
end

-- The flight master window is the only client view that says which flight
-- nodes this character knows: slots 1..NumTaxiNodes whose TaxiNodeGetType is
-- CURRENT or REACHABLE (same rule SPF uses).
-- Borrow known flight nodes from addons that already track them (PathLab's
-- saved node ids, or SPF / RXP equivalently), so a character who used those
-- keeps its flight network without having to reopen a flight master.
local function importTaxiNodes(saved)
    saved.flightNodes = saved.flightNodes or {}
    local imported = false
    local function take(id)
        if type(id) == "number" and ns.TaxiNodes and ns.TaxiNodes[id] and not saved.flightNodes[id] then
            saved.flightNodes[id] = true
            imported = true
        end
    end
    local pathlab = rawget(_G, "PathlabSaved")
    if type(pathlab) == "table" and type(pathlab.nodes) == "table" then
        for _, learned in pairs(pathlab.nodes) do
            if type(learned) == "table" then
                for id, known in pairs(learned) do
                    if known == true then take(id) end
                end
            end
        end
    end
    local spf = rawget(_G, "ShortestPathForeverCharDB")
    if type(spf) == "table" and type(spf.taxi) == "table" then
        for id, known in pairs(spf.taxi) do
            if known == true then take(id) end
        end
    end
    local rxp = rawget(_G, "RXPCData")
    if type(rxp) == "table" and type(rxp.flightPaths) == "table" then
        for id, known in pairs(rxp.flightPaths) do
            if known == true then take(id) end
        end
    end
    if imported then contextDirty = true end
end

local function learnTaxiNodes()
    local saved = rawget(_G, "DungeonPreflightDB")
    if type(saved) ~= "table" then return end
    if type(C_TaxiMap) ~= "table" or type(C_TaxiMap.GetAllTaxiNodes) ~= "function"
            or type(GetTaxiMapID) ~= "function" then
        return
    end
    importTaxiNodes(saved)
    local okMap, uiMap = pcall(GetTaxiMapID)
    if not okMap or type(uiMap) ~= "number" then return end
    local okNodes, nodes = pcall(C_TaxiMap.GetAllTaxiNodes, uiMap)
    if not okNodes or type(nodes) ~= "table" then return end
    local states = Enum and Enum.FlightPathState
    local current = states and states.Current
    local reachable = states and states.Reachable
    local bySlot, stateBySlot = {}, {}
    for _, node in ipairs(nodes) do
        if type(node) == "table" and type(node.nodeID) == "number" and ns.TaxiNodes and ns.TaxiNodes[node.nodeID] then
            if type(node.slotIndex) == "number" then
                bySlot[node.slotIndex] = node.nodeID
                stateBySlot[node.slotIndex] = node.state
            elseif node.state ~= nil and (node.state == current or node.state == reachable) then
                -- No slot list: the new query's own reachable state is the best evidence.
                if not saved.flightNodes[node.nodeID] then contextDirty = true end
                saved.flightNodes[node.nodeID] = true
            end
        end
    end
    local okNum, count = pcall(NumTaxiNodes)
    if not okNum or not readableNumber(count) then return end
    local changed = false
    for slot = 1, count do
        local id = bySlot[slot]
        if id then
            local known = false
            local state = stateBySlot[slot]
            if state ~= nil and current ~= nil and reachable ~= nil then
                known = state == current or state == reachable
            elseif type(TaxiNodeGetType) == "function" then
                local okType, kind = pcall(TaxiNodeGetType, slot)
                known = okType and (kind == "CURRENT" or kind == "REACHABLE")
            end
            if known then
                if not saved.flightNodes[id] then changed = true end
                saved.flightNodes[id] = true
            end
        end
    end
    if changed then contextDirty = true end
end

local CONTEXT_EVENTS = {
    "TAXIMAP_OPENED", "TAXI_NODE_STATUS_CHANGED", "TAXIMAP_CLOSED",
    "SPELLS_CHANGED", "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED",
    "PLAYER_ENTERING_WORLD", "PLAYER_LEVEL_UP", "SPELL_UPDATE_COOLDOWN", "BAG_UPDATE_COOLDOWN",
}

local function ensureScanFrame()
    if scanFrame or type(CreateFrame) ~= "function" then return end
    local ok, frame = pcall(CreateFrame, "Frame")
    if not ok or type(frame) ~= "table" then return end
    scanFrame = frame
    if type(frame.RegisterEvent) == "function" then
        for _, event in ipairs(CONTEXT_EVENTS) do
            pcall(frame.RegisterEvent, frame, event)
        end
    end
    if type(frame.SetScript) == "function" then
        pcall(frame.SetScript, frame, "OnEvent", function(_, event)
            if event == "TAXIMAP_CLOSED" then
                taxiMapOpen = false
            elseif event == "TAXIMAP_OPENED" then
                taxiMapOpen = true
                learnTaxiNodes()
            elseif event == "TAXI_NODE_STATUS_CHANGED" then
                if taxiMapOpen then learnTaxiNodes() end
            else
                contextDirty = true
            end
        end)
    end
end

function Travel.Context()
    if contextCache and not contextDirty then
        return contextCache
    end
    ensureScanFrame()
    local ctx = { knownSpells = {}, equipped = {} }
    if type(UnitFactionGroup) == "function" then
        local ok, faction = pcall(UnitFactionGroup, "player")
        if ok and type(faction) == "string" then ctx.faction = faction end
    end
    if type(UnitClass) == "function" then
        local ok, _, token = pcall(UnitClass, "player")
        if ok and type(token) == "string" then ctx.class = token end
    end
    if type(UnitRace) == "function" then
        local ok, _, _, raceID = pcall(UnitRace, "player")
        if ok and readableNumber(raceID) then ctx.raceID = raceID end
    end

    -- Known flight nodes learned from the flight master window.
    local saved = rawget(_G, "DungeonPreflightDB")
    if type(saved) == "table" then
        saved.flightNodes = saved.flightNodes or {}
        if next(saved.flightNodes) == nil then importTaxiNodes(saved) end
        ctx.knownTaxis = saved.flightNodes
    end

    -- Known, equipped and off-cooldown teleports (non-bind ones become start edges).
    local CSpellBook, CItem = C_SpellBook, C_Item
    for _, teleport in ipairs(ns.Teleports or {}) do
        if not teleport.bind and teleport.spell then
            local known
            if teleport.item then
                local count = itemCount(teleport.item)
                known = count ~= nil and count > 0
            elseif type(CSpellBook) == "table" and type(CSpellBook.IsSpellKnown) == "function" then
                local ok, has = pcall(CSpellBook.IsSpellKnown, teleport.spell)
                known = ok and has == true
            end
            if known and teleport.requiresEquip and teleport.item then
                if not (type(CItem) == "table" and type(CItem.IsEquippedItem) == "function"
                        and CItem.IsEquippedItem(teleport.item) == true) then
                    known = false
                end
            end
            if known and cooldownLeft(teleport) <= 0 then
                ctx.knownSpells[teleport.spell] = true
            end
        end
    end

    -- Hearthstone bind point: name -> innkeeper -> world yards (needs C_Map).
    local bindName
    if type(GetBindLocation) == "function" then
        local ok, name = pcall(GetBindLocation)
        if ok and type(name) == "string" and name ~= "" and not isSecret(name) then bindName = name end
    end
    if bindName then
        local inn = innByName(bindName)
        if inn and inn.z and type(inn.x) == "number" and type(inn.y) == "number" then
            local map, wx, wy = Travel.WorldPoint(inn.z, inn.x / 100, inn.y / 100)
            if map then ctx.bind = { map = map, x = wx, y = wy } end
        end
    end

    -- Hearthstone: item in the bags and its cooldown.
    local hsItem = HEARTHSTONE_ITEM
    for _, teleport in ipairs(ns.Teleports or {}) do
        if teleport.spell == HEARTHSTONE and teleport.item then hsItem = teleport.item end
    end
    local hasStone = true
    local count = itemCount(hsItem)
    if count ~= nil then hasStone = count > 0 end
    ctx.hearthstoneReady = hasStone and cooldownLeft({ spell = HEARTHSTONE, item = hsItem }) <= 0

    contextCache, contextDirty = ctx, false
    return ctx
end

-- Test/reset seam: force the next Context() to rebuild.
function Travel.InvalidateContext()
    contextDirty = true
end

-- ---------------------------------------------------------------------------
-- Graph
-- ---------------------------------------------------------------------------
local function contextKey(ctx)
    local known, spells = {}, {}
    for id in pairs(ctx.knownTaxis or {}) do known[#known + 1] = id end
    for id in pairs(ctx.knownSpells or {}) do spells[#spells + 1] = id end
    table.sort(known)
    table.sort(spells)
    local bind = ctx.bind and string.format("%d:%.3f:%.3f", ctx.bind.map, ctx.bind.x, ctx.bind.y) or ""
    return table.concat({
        ctx.faction or "", ctx.class or "", ctx.raceID or "", ctx.walkSpeed or RUN_SPEED, ctx.waterCost or "",
        ctx.knownTaxis and "T" or "-", table.concat(known, ","),
        ctx.knownSpells and "S" or "-", table.concat(spells, ","),
        bind, tostring(ctx.hearthstoneReady ~= false),
    }, "|")
end

-- Node labels used for leg texts ("Walk to ...").
local function placeLabel(kind, id, map, x, y)
    if kind == "taxi" then
        local node = ns.TaxiNodes and ns.TaxiNodes[id]
        return node and node.name or "the flight master"
    elseif kind == "portal" then
        local portal = ns.Portals and ns.Portals[math.ceil(id / 2)]
        return portal and portal.name or "the portal"
    elseif kind == "teleport" then
        return SPELL_TITLES[id] or "the teleport"
    elseif kind == "bind" then
        return "your bind point"
    end
    local dock = ns.Docks and ns.Docks[id]
    if dock and dock.site then return dock.site end
    local zone = zoneNameAt(map, x, y)
    return zone and ("the dock in " .. zone) or "the dock"
end

local function buildGraph(ctx)
    local speed = ctx.walkSpeed or RUN_SPEED
    local waterCost = ctx.waterCost
    local nodes, edges, byMap, byName = {}, {}, {}, {}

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
            local numericId = tonumber(id) or id
            nodes[index] = {
                map = map, name = name, kind = kind, id = numericId,
                x = pos[1], y = pos[2], mass = landmassKey(landmark),
                label = placeLabel(kind, numericId, map, pos[1], pos[2]),
            }
            edges[index] = {}
            byMap[map][name] = index
            byName[name] = index
        end
    end

    -- Places outside WalkPlaces (the Deeprun Tram interior map 369): portal
    -- endpoints from ns.Portals and docks from ns.Docks; walking between them
    -- is straight-line inside the map's single landmass group.
    local function addPlace(map, name, x, y)
        if byMap[map] and byMap[map][name] then return end
        byMap[map] = byMap[map] or {}
        local kind, id = name:match("^(%a+)(%d+)$")
        local landmark = landmassOf(map, x, y)
        local index = #nodes + 1
        local numericId = tonumber(id) or id
        nodes[index] = {
            map = map, name = name, kind = kind, id = numericId,
            x = x, y = y, mass = landmassKey(landmark),
            label = placeLabel(kind, numericId, map, x, y),
        }
        edges[index] = {}
        byMap[map][name] = index
        byName[name] = index
    end
    for i, portal in ipairs(ns.Portals or {}) do
        local from, to = portal.from, portal.to
        if from and from.map and type(from.x) == "number" and type(from.y) == "number" then
            addPlace(from.map, "portal" .. (i * 2 - 1), from.x, from.y)
        end
        if to and to.map and type(to.x) == "number" and type(to.y) == "number" then
            addPlace(to.map, "portal" .. (i * 2), to.x, to.y)
        end
    end
    for dockId, dock in pairs(ns.Docks or {}) do
        if type(dockId) == "number" and dock.map and type(dock.x) == "number" and type(dock.y) == "number" then
            local spot = dock.walk or dock
            addPlace(dock.map, "dock" .. dockId, spot.x, spot.y)
        end
    end

    local function nodeOf(map, name)
        return byMap[map] and byMap[map][name] or nil
    end
    local function addEdge(from, to, ms, mode, title)
        local list = edges[from]
        list[#list + 1] = { to = to, ms = ms, mode = mode or "walk", title = title }
    end

    -- Bind point (the Hearthstone lands here) as a node on its landmass.
    local bindIndex
    if ctx.bind then
        local landmark = landmassOf(ctx.bind.map, ctx.bind.x, ctx.bind.y)
        bindIndex = #nodes + 1
        nodes[bindIndex] = {
            map = ctx.bind.map, name = "bind", kind = "bind",
            x = ctx.bind.x, y = ctx.bind.y, mass = landmassKey(landmark), label = "your bind point",
        }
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
                        addEdge(list[i], list[j], yardsAB / speed * MS, "walk",
                            "Walk to " .. tostring(b.label or "the next place"))
                    end
                    if yardsBA and yardsBA ~= false then
                        addEdge(list[j], list[i], yardsBA / speed * MS, "walk",
                            "Walk to " .. tostring(a.label or "the next place"))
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
            local from = nodeOf(ns.TaxiNodes[path.from].map, "taxi" .. path.from)
            local to = nodeOf(ns.TaxiNodes[path.to].map, "taxi" .. path.to)
            if from and to then
                addEdge(from, to, path.seconds * MS + BOARDING_MS, "flight",
                    "Fly to " .. tostring(ns.TaxiNodes[path.to].name or "the flight master"))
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
            addEdge(from, to, (portal.seconds or 5) * MS, "teleport", portal.name or "Take the portal")
        end
    end

    -- Boats, zeppelins, trams and lifts: each route connects its stops in
    -- order; an untimed ride waits half a period, then rides RideTime.
    for _, route in pairs(ns.Routes or {}) do
        if not route.faction or route.faction == ctx.faction then
            local stops, period = route.stops, route.period
            for index, stop in ipairs(stops) do
                local from = byName["dock" .. stop.dock]
                if from then
                    local seen = {}
                    for offset = 1, #stops - 1 do
                        local onward = stops[(index + offset - 1) % #stops + 1]
                        if onward.dock ~= stop.dock and not seen[onward.dock] then
                            seen[onward.dock] = true
                            local to = byName["dock" .. onward.dock]
                            if to then
                                local ride = (onward.arrive - stop.depart) % period
                                local target = nodes[to]
                                local where = zoneNameAt(target.map, target.x, target.y)
                                local title
                                if route.kind == "lift" then
                                    title = "Take the lift" .. (target.label and (" at " .. target.label) or "")
                                elseif route.kind == "tram" then
                                    title = "Take the Deeprun Tram" .. (where and (" to " .. where) or "")
                                elseif route.kind == "zeppelin" then
                                    title = "Take the zeppelin" .. (where and (" to " .. where) or "")
                                else
                                    title = "Take the ship" .. (where and (" to " .. where) or "")
                                end
                                addEdge(from, to, ride + period / 2, route.kind, title)
                            end
                        end
                    end
                end
            end
        end
    end

    -- Teleports that leave from where the player stands: stored as start
    -- edges (the graph itself has no start node).
    local startTeleports, startBindMs, startBindTitle = {}, nil, nil
    for _, teleport in ipairs(ns.Teleports or {}) do
        local cast = teleport.cast or 0
        if teleport.bind then
            if bindIndex then
                if teleport.spell == HEARTHSTONE and ctx.hearthstoneReady ~= false then
                    local ms = cast + LOADING_MS
                    if not startBindMs or ms < startBindMs then
                        startBindMs, startBindTitle = ms, "Use your Hearthstone"
                    end
                elseif teleport.spell == ASTRAL_RECALL and ctx.knownSpells and ctx.knownSpells[ASTRAL_RECALL] then
                    local ms = cast + LOADING_MS
                    if not startBindMs or ms < startBindMs then
                        startBindMs, startBindTitle = ms, "Cast Astral Recall"
                    end
                end
            end
        elseif teleport.to and ctx.knownSpells and ctx.knownSpells[teleport.spell] then
            local place = nodeOf(teleport.to.map, "teleport" .. teleport.spell)
            if place then
                startTeleports[#startTeleports + 1] = {
                    index = place, ms = cast + LOADING_MS,
                    title = SPELL_TITLES[teleport.spell] or "Teleport",
                }
            end
        end
    end

    return {
        nodes = nodes, edges = edges, groups = groups, index = byMap,
        startTeleports = startTeleports, startBindMs = startBindMs, startBindTitle = startBindTitle,
        bindIndex = bindIndex, speed = speed,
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

local function pointOf(node)
    return { map = node.map, x = node.x, y = node.y }
end

-- Merge adjacent walk legs and drop empty ones.
local function appendStep(steps, step)
    if type(step.seconds) ~= "number" or step.seconds < 0.001 then return end
    local last = steps[#steps]
    if last and last.mode == "walk" and step.mode == "walk" then
        last.seconds = last.seconds + step.seconds
        last.to = step.to
        last.title = step.title or last.title
        return
    end
    steps[#steps + 1] = step
end

-- Dijkstra over the cached graph with per-query start/goal attachments.
-- Returns best milliseconds; with wantSteps also the winning legs (world yards).
local function search(graph, fromMap, fx, fy, toMap, tx, ty, wantSteps)
    local nodes, edges, speed = graph.nodes, graph.edges, graph.speed
    local startMass = landmassKey(landmassOf(fromMap, fx, fy))
    local goalMass = landmassKey(landmassOf(toMap, tx, ty))
    local startGroup = graph.groups[fromMap] and graph.groups[fromMap][startMass]
    local goalGroup = graph.groups[toMap] and graph.groups[toMap][goalMass]

    local INF = math.huge
    local dist, heap = {}, {}
    local prevNode, prevEdge, seedStep, seedCost = {}, {}, {}, {}
    local best, bestNode = INF, nil
    if fromMap == toMap and startMass == goalMass then
        best = gapYards(fx, fy, tx, ty) / speed * MS
    end
    local function seed(index, ms, step)
        if ms < (dist[index] or INF) then
            dist[index] = ms
            prevNode[index], prevEdge[index] = -1, nil
            seedStep[index], seedCost[index] = step, ms
            heapPush(heap, ms, index)
        end
    end
    if startGroup then
        for _, index in ipairs(startGroup) do
            local node = nodes[index]
            local ms = gapYards(fx, fy, node.x, node.y) / speed * MS
            seed(index, ms, { mode = "walk" })
        end
    end
    for _, tele in ipairs(graph.startTeleports) do
        seed(tele.index, tele.ms, { mode = "teleport", title = tele.title })
    end
    if graph.bindIndex and graph.startBindMs then
        seed(graph.bindIndex, graph.startBindMs,
            { mode = "teleport", title = graph.startBindTitle or "Use your Hearthstone" })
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
                    best, bestNode = total, index
                end
            end
            for _, edge in ipairs(edges[index]) do
                if not settled[edge.to] then
                    local reach = ms + edge.ms
                    if reach < (dist[edge.to] or INF) then
                        dist[edge.to] = reach
                        prevNode[edge.to], prevEdge[edge.to] = index, edge
                        heapPush(heap, reach, edge.to)
                    end
                end
            end
        end
    end
    if best == INF then
        return nil
    end
    if not wantSteps then
        return best
    end
    local steps = {}
    local fromPoint = { map = fromMap, x = fx, y = fy }
    local toPoint = { map = toMap, x = tx, y = ty }
    if not bestNode then
        appendStep(steps, { mode = "walk", seconds = best / MS, from = fromPoint, to = toPoint })
        return best, steps
    end
    local order = {}
    local cursor = bestNode
    while cursor and cursor ~= -1 do
        order[#order + 1] = cursor
        cursor = prevNode[cursor]
    end
    local chain = {}
    for i = #order, 1, -1 do chain[#chain + 1] = order[i] end
    local firstIndex = chain[1]
    local firstNode = nodes[firstIndex]
    local firstSeed = seedStep[firstIndex]
    local seedMs = seedCost[firstIndex] or 0
    if firstSeed and firstSeed.mode ~= "walk" then
        appendStep(steps, { mode = firstSeed.mode, title = firstSeed.title,
            seconds = seedMs / MS, from = fromPoint, to = pointOf(firstNode) })
    else
        appendStep(steps, { mode = "walk", title = firstNode.label and ("Walk to " .. firstNode.label) or nil,
            seconds = seedMs / MS, from = fromPoint, to = pointOf(firstNode) })
    end
    for k = 2, #chain do
        local a, b = chain[k - 1], chain[k]
        local edge = prevEdge[b]
        local nodeA, nodeB = nodes[a], nodes[b]
        appendStep(steps, { mode = edge.mode, title = edge.title, seconds = edge.ms / MS,
            from = pointOf(nodeA), to = pointOf(nodeB) })
    end
    local lastNode = nodes[chain[#chain]]
    local finishMs = best - (dist[bestNode] or 0)
    if finishMs > 1 then
        appendStep(steps, { mode = "walk", seconds = finishMs / MS, from = pointOf(lastNode), to = toPoint })
    end
    return best, steps
end

-- Cost-only query in world yards on a continent map (the frame C_Map uses).
function Travel.EstimateWorld(fromMap, fx, fy, toMap, tx, ty, ctx)
    if type(fromMap) ~= "number" or type(toMap) ~= "number" or type(fx) ~= "number"
            or type(fy) ~= "number" or type(tx) ~= "number" or type(ty) ~= "number" then
        return nil, "invalid"
    end
    local best = search(graphFor(ctx or {}), fromMap, fx, fy, toMap, tx, ty, false)
    if not best then
        return nil, "unreachable"
    end
    return best / MS
end

-- Cost plus winning legs: steps = { {mode, title, seconds, from={map,x,y}, to={map,x,y}} }.
function Travel.PlanWorld(fromMap, fx, fy, toMap, tx, ty, ctx)
    if type(fromMap) ~= "number" or type(toMap) ~= "number" or type(fx) ~= "number"
            or type(fy) ~= "number" or type(tx) ~= "number" or type(ty) ~= "number" then
        return nil, "invalid"
    end
    local best, steps = search(graphFor(ctx or {}), fromMap, fx, fy, toMap, tx, ty, true)
    if not best then
        return nil, "unreachable"
    end
    return best / MS, steps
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

-- World yards back to a UI map and 0-100 percent coordinates (for leg pins on
-- the panel's map). nil when the point cannot be projected on a zone map.
function Travel.ZonePoint(map, x, y)
    if C_Map and type(C_Map.GetMapPosFromWorldPos) == "function" and type(CreateVector2D) == "function" then
        local ok, uiMap, point = pcall(C_Map.GetMapPosFromWorldPos, map, CreateVector2D(x, y))
        if ok and type(uiMap) == "number" and point then
            local okXY, u, v = pcall(function()
                local vx, vy = point:GetXY()
                return vx, vy
            end)
            if okXY and type(u) == "number" and type(v) == "number" and ns.Zones and ns.Zones[uiMap] then
                return uiMap, u * 100, v * 100
            end
        end
    end
    -- Fallback: the vendored zone region containing the point (linear inside
    -- the region). World x is northing and world y westing: a zone map's
    -- horizontal axis u runs against world y, its vertical axis v against
    -- world x (checked on Auberdine/Tanaris against the client taxi coords).
    local uiMapID = zoneAt(map, x, y)
    local rect = uiMapID and ns.Zones and ns.Zones[uiMapID]
    if not rect then return nil end
    local dx, dy = rect.maxX - rect.minX, rect.maxY - rect.minY
    if dx == 0 or dy == 0 then return nil end
    local u = (rect.maxY - y) / dy * 100
    local v = (rect.maxX - x) / dx * 100
    if u < 0 or u > 100 or v < 0 or v > 100 then return nil end
    return uiMapID, u, v
end

-- UI map coordinates on both ends: cost only.
function Travel.Estimate(uiMapA, xA, yA, uiMapB, xB, yB, ctx)
    local mapA, ax, ay = Travel.WorldPoint(uiMapA, xA, yA)
    local mapB, bx, by = Travel.WorldPoint(uiMapB, xB, yB)
    if not (mapA and mapB) then
        return nil, "invalid"
    end
    return Travel.EstimateWorld(mapA, ax, ay, mapB, bx, by, ctx)
end

-- UI map coordinates on both ends: cost plus legs.
function Travel.Plan(uiMapA, xA, yA, uiMapB, xB, yB, ctx)
    local mapA, ax, ay = Travel.WorldPoint(uiMapA, xA, yA)
    local mapB, bx, by = Travel.WorldPoint(uiMapB, xB, yB)
    if not (mapA and mapB) then
        return nil, "invalid"
    end
    return Travel.PlanWorld(mapA, ax, ay, mapB, bx, by, ctx)
end

-- Test/reset seam: drop the cached graph and context.
function Travel.Reset()
    cachedKey, cachedGraph = nil, nil
    contextCache, contextDirty, scanFrame, taxiMapOpen = nil, true, nil, false
end
