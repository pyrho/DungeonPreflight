-- Travel.Context(): client state (faction/class/race, flight nodes learned from
-- the flight master window, teleports, hearthstone bind + cooldown) and its
-- effect on the engine graph. Run: lua5.1 dev/tests/travel_context.lua
local ns = {}
local ORDER = {
    "Travel/Routes.lua", "Travel/Transports.lua", "Travel/Taxi.lua", "Travel/Portals.lua",
    "Travel/Teleports.lua", "Travel/Zones.lua", "Travel/Walks.lua", "Travel/TravelSpeeds.lua",
    "Inns.lua", "Travel/Engine.lua",
}
for _, name in ipairs(ORDER) do
    assert(loadfile("DungeonPreflight/" .. name))("DungeonPreflight", ns)
end
local T = ns.Travel

-- Fake client.
local ZONES = {
    [1429] = { map = 0, minX = -10254, minY = -1935, maxX = -7940, maxY = 1535 },   -- Elwynn
    [1439] = { map = 1, minX = 3967, minY = -3608, maxX = 8333, maxY = 2942 },     -- Darkshore
    [1433] = { map = 0, minX = -10800, minY = -3900, maxX = -8200, maxY = -1500 }, -- Redridge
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
}
C_Map.GetMapPosFromWorldPos = function(map, v)
    local x, y = v:GetXY()
    for uiMap, z in pairs(ZONES) do
        if z.map == map and x >= z.minX and x <= z.maxX and y >= z.minY and y <= z.maxY then
            local u = (x - z.minX) / (z.maxX - z.minX)
            local vv = (z.maxY - y) / (z.maxY - z.minY)
            return uiMap, CreateVector2D(u, vv)
        end
    end
    return nil
end
local NOW = 1000
GetTime = function() return NOW end
UnitFactionGroup = function() return "Alliance" end
UnitClass = function() return "Mage", "MAGE" end
UnitRace = function() return "Human", "Human", 1 end
GetBindLocation = function() return "Innkeeper Farley" end

local stoneStart, stoneDuration = 0, 0
local spellCdStart, spellCdDuration = 0, 0
local spellKnown = { [3561] = true, [3562] = true }
C_Item = {
    GetItemCount = function(id) return id == 6948 and 1 or 0 end,
    GetItemCooldown = function(id) if id == 6948 then return stoneStart, stoneDuration end return 0, 0 end,
    IsEquippedItem = function() return true end,
}
C_SpellBook = { IsSpellKnown = function(id) return spellKnown[id] == true end }
C_Spell = { GetSpellCooldown = function(id)
    if id == 3561 then return { startTime = spellCdStart, duration = spellCdDuration } end
    return { startTime = 0, duration = 0 }
end }

-- Fake frame to fire the engine's context events.
local frameHandler
CreateFrame = function()
    return {
        RegisterEvent = function() end,
        SetScript = function(_, name, fn) if name == "OnEvent" then frameHandler = fn end end,
    }
end
local function fire(event) assert(frameHandler, "event frame created"); frameHandler(nil, event) end

-- Fake flight master window (TAXIMAP_OPENED scan).
local slotKinds = { "REACHABLE", "CURRENT", "DISTANT" }   -- nodes 2, 4 known; 5 distant
local slotNodes = { [1] = 2, [2] = 4, [3] = 5 }
GetTaxiMapID = function() return 1429 end
NumTaxiNodes = function() return 3 end
TaxiNodeGetType = function(slot) return slotKinds[slot] or "NONE" end
C_TaxiMap = {
    GetAllTaxiNodes = function()
        local list = {}
        for slot, id in pairs(slotNodes) do list[#list + 1] = { slotIndex = slot, nodeID = id } end
        return list
    end,
}

DungeonPreflightDB = {}
T.Reset()

-- 1. Context reads class, race, spells, bind and hearthstone readiness.
local ctx = T.Context()
assert(ctx.faction == "Alliance" and ctx.class == "MAGE" and ctx.raceID == 1, "identity fields")
assert(ctx.knownSpells[3561] and ctx.knownSpells[3562] and not ctx.knownSpells[3567], "known mage teleports only")
assert(ctx.bind and ctx.bind.map == 0, "bind world map")
-- Innkeeper Farley (Elwynn 43.77, 65.80) maps into the Elwynn world region.
local bx, by = -10254 + 0.4377 * 2314, 1535 - 0.658 * 3470
assert(math.abs(ctx.bind.x - bx) < 2 and math.abs(ctx.bind.y - by) < 2,
    "bind world coords " .. tostring(ctx.bind.x) .. "," .. tostring(ctx.bind.y))
assert(ctx.hearthstoneReady == true, "hearthstone ready")

-- 2. Flight master window scan learns known nodes; closed window learns nothing.
assert(DungeonPreflightDB.flightNodes and next(DungeonPreflightDB.flightNodes) == nil, "no nodes before opening")
fire("TAXIMAP_OPENED")
assert(DungeonPreflightDB.flightNodes[2] and DungeonPreflightDB.flightNodes[4], "CURRENT and REACHABLE learned")
assert(not DungeonPreflightDB.flightNodes[5], "DISTANT not learned")
fire("TAXIMAP_CLOSED")
slotKinds = { "REACHABLE", "REACHABLE", "REACHABLE" }
fire("TAXI_NODE_STATUS_CHANGED")
assert(not DungeonPreflightDB.flightNodes[5], "status change outside the taxi map learns nothing")
fire("TAXIMAP_OPENED")
assert(DungeonPreflightDB.flightNodes[5], "reopened taxi map learns the new node")
local ctx2 = T.Context()
assert(ctx2.knownTaxis[5] == true, "context exposes the learned nodes")

-- 3. Learned nodes gate flights in the engine (Stormwind -> Lakeshire = node 5).
local sw, lake = ns.TaxiNodes[2], ns.TaxiNodes[5]
local withKnown = T.EstimateWorld(sw.map, sw.x, sw.y, lake.map, lake.x, lake.y, ctx2)
DungeonPreflightDB.flightNodes[5] = nil
T.InvalidateContext()
local withoutKnown = T.EstimateWorld(sw.map, sw.x, sw.y, lake.map, lake.x, lake.y, T.Context())
assert(withKnown and withoutKnown and withKnown < withoutKnown - 30,
    "learned flight node changes the price: " .. tostring(withKnown) .. " vs " .. tostring(withoutKnown))
DungeonPreflightDB.flightNodes[5] = true
T.InvalidateContext()

-- 3b. Import from PathLab's saved flight nodes when DungeonPreflightDB has none.
DungeonPreflightDB = {}
PathlabSaved = { nodes = { [1] = { [26] = true, [32] = true }, [0] = { [2] = true } } }
T.Reset()
local importedCtx = T.Context()
assert(importedCtx.knownTaxis[26] and importedCtx.knownTaxis[32] and importedCtx.knownTaxis[2],
    "PathLab known flight nodes imported")
-- 3c. New node.state scan (Enum.FlightPathState) when TaxiNodeGetType is absent.
DungeonPreflightDB = {}
PathlabSaved = nil
T.Reset()
TaxiNodeGetType = nil
Enum = { FlightPathState = { Current = 1, Reachable = 2, Distant = 3 } }
local statesBySlot = { [1] = 1, [2] = 2, [3] = 3 }
C_TaxiMap.GetAllTaxiNodes = function()
    local list = {}
    for slot, id in pairs(slotNodes) do list[#list + 1] = { slotIndex = slot, nodeID = id, state = statesBySlot[slot] } end
    return list
end
fire("TAXIMAP_OPENED")
assert(DungeonPreflightDB.flightNodes[2] and DungeonPreflightDB.flightNodes[4] and not DungeonPreflightDB.flightNodes[5],
    "node.state CURRENT/REACHABLE learned, DISTANT skipped")
-- restore the TaxiNodeGetType path for the remaining checks
Enum = nil
TaxiNodeGetType = function(slot) return slotKinds[slot] or "NONE" end
C_TaxiMap.GetAllTaxiNodes = function()
    local list = {}
    for slot, id in pairs(slotNodes) do list[#list + 1] = { slotIndex = slot, nodeID = id } end
    return list
end
DungeonPreflightDB = {}
T.Reset()
fire("TAXIMAP_OPENED")
DungeonPreflightDB = {}
T.Reset()
fire("TAXIMAP_OPENED")
assert(DungeonPreflightDB.flightNodes[2] and DungeonPreflightDB.flightNodes[5], "taxi scan restored")

-- 4. Cooldowns: the hearthstone on cooldown drops out of the context.
stoneStart, stoneDuration = NOW - 10, 1800
fire("SPELLS_CHANGED")
local ctx3 = T.Context()
assert(ctx3.hearthstoneReady == false, "hearthstone on cooldown")
stoneStart, stoneDuration = 0, 0
-- A teleport on cooldown drops from knownSpells.
spellCdStart, spellCdDuration = NOW - 10, 600
fire("SPELLS_CHANGED")
assert(not T.Context().knownSpells[3561], "teleport on cooldown excluded")
assert(T.Context().knownSpells[3562], "ready teleport kept")
spellCdStart, spellCdDuration = 0, 0
fire("SPELLS_CHANGED")

-- 5. Context teleports price the start: Darkshire -> Stormwind includes it.
local dark = ns.TaxiNodes[12]
local secs, steps = T.PlanWorld(dark.map, dark.x, dark.y, sw.map, sw.x, sw.y, T.Context())
local found
for _, st in ipairs(steps or {}) do if st.mode == "teleport" and st.title == "Teleport: Stormwind" then found = true end end
assert(secs and found, "context-provided teleport used in the plan")
-- 6. Bind name -> inn. GetBindLocation returns the PLACE name ("Lakeshire"),
--    not the innkeeper: the client's subzone name at the inn has to resolve.
local brianna
for _, inn in ipairs(ns.Inns) do if inn.name == "Innkeeper Brianna" then brianna = inn end end
assert(brianna and brianna.z == 1433, "Lakeshire innkeeper fixture present")
C_Map.GetMapInfoAtPosition = function(uiMap, u, v)
    if uiMap == 1433 then return { mapID = 1433, name = "Lakeshire" } end
    return nil
end
T.ResetBindNames()
assert(T.BindInn("Lakeshire") == brianna, "place name resolves to the Lakeshire inn")
assert(T.BindInn("  lakeshire ") == brianna, "match ignores case and padding")
assert(T.BindInn("Innkeeper Farley") and T.BindInn("Innkeeper Farley").name == "Innkeeper Farley",
    "innkeeper name still resolves")
assert(T.BindInn("Redridge Mountains") == brianna, "zone name resolves to its inn")
assert(T.BindInn("Nowhere At All") == nil, "unknown name resolves to nothing")
print("ok   travel context: identity, bind, hearthstone, teleport cooldowns, taxi scan gating, bind name -> inn")
