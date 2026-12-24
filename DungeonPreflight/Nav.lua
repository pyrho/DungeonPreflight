local addonName, ns = ...

-- Nav: DungeonPreflight's routing backend.
--
-- One contract (the v2.x facade the planner, auto-replan and UI already
-- speak: Estimate, PlanRoute, NavigateRoute, Cancel, CurrentStop, Active,
-- Ended, Guidance, Journey, Subscribe):
--   * the cost oracle is DungeonPreflight's own travel engine (Travel/Engine.lua
--     over the vendored travel data: flights, boats, zeppelins, tram, lifts,
--     portals, teleports and baked walks). A zone-distance heuristic is the
--     last-resort fallback when the engine or C_Map cannot answer;
--   * PathLab (PathlabAPI v3+) is the preferred journey driver when the
--     addon is installed: DungeonPreflight keeps the stop list and sets PathLab
--     goals one stop at a time (hold=true), advancing on PathLab's "arrived"
--     event, clearing the goal on cancel/finish.
--   * Without PathLab the journey falls back to native map pins: one
--     C_Map.SetUserWaypoint pin per stop (the client pin shows on the map and
--     minimap), advancing by itself when the player comes within reach of
--     the stop (PROXIMITY_YARDS), clearing the pin on cancel/finish. No
--     navigation addon is required for that mode.

local Nav = {}
ns.Nav = Nav
local OWNER = "DungeonPreflight"
Nav.OWNER = OWNER

-- Own cost oracle (DungeonPreflight/Travel/Engine.lua over the vendored travel
-- data): prices stop pairs; a nil answer falls back to the zone heuristic.
-- Exposed on Nav.TravelSeconds, the one seam tests replace.
-- options.noHearth prices the trip without the hearthstone (its start edge is
-- the player's bind and cooldown state, which a caller simulating "after the
-- stone is spent" must not count).
local function travelContext(options)
    local ctx = ns.Travel.Context()
    if type(options) == "table" and options.noHearth then
        local clone = {}
        for k, v in pairs(ctx) do clone[k] = v end
        clone.hearthstoneReady = false
        clone.bind = nil
        return clone
    end
    return ctx
end

local function travelSeconds(from, to, options)
    local Travel = ns.Travel
    if not (Travel and type(Travel.WorldPoint) == "function" and type(Travel.Context) == "function") then
        return nil
    end
    local mapA, ax, ay = Travel.WorldPoint(from.z, from.x, from.y)
    local mapB, bx, by = Travel.WorldPoint(to.z, to.x, to.y)
    if not (mapA and mapB) then return nil end
    local ok, secs = pcall(Travel.EstimateWorld, mapA, ax, ay, mapB, bx, by, travelContext(options))
    if ok and type(secs) == "number" then return secs end
    return nil
end
Nav.TravelSeconds = travelSeconds

local FALLBACK_IN_ZONE = 240
local FALLBACK_CROSS = 300
local FALLBACK_CROSS_CONTINENT = 600
local MAX_STOPS = 64

local function isFraction(v)
    return type(v) == "number" and v == v and v >= 0 and v <= 1
end

-- TravelReady() reports whether the own travel engine can answer right now
-- (the journal probe and /dp probe print its state).
function Nav.TravelReady()
    local Travel = ns.Travel
    if not (Travel and type(Travel.WorldPoint) == "function" and type(Travel.Context) == "function") then
        return false
    end
    return C_Map ~= nil and type(C_Map.GetWorldPosFromMapPos) == "function"
end

-- PathLab addon API v3+ (the journey/navigation driver).
function Nav.PathLab()
    local P = PathlabAPI
    if type(P) ~= "table" then return nil end
    if type(P.version) == "number" and P.version < 3 then return nil end
    if type(P.SetGoal) ~= "function" or type(P.ClearGoal) ~= "function" then return nil end
    return P
end

local function mapInfo(z)
    if not (C_Map and type(C_Map.GetMapInfo) == "function") then return nil end
    local ok, info = pcall(C_Map.GetMapInfo, z)
    if ok and type(info) == "table" then return info end
    return nil
end

local function continentOf(z)
    local info = mapInfo(z)
    for _ = 1, 4 do
        if type(info) ~= "table" then return nil end
        if info.mapType == 1 then return info.mapID end   -- Enum.UIMapType.Continent
        if not info.parentMapID or info.parentMapID == 0 then return nil end
        info = mapInfo(info.parentMapID)
    end
    return nil
end

-- Zone-distance heuristic used only when the travel engine cannot answer:
-- seconds across one zone by map-percent distance, flat guess between zones,
-- more across continents.
local function heuristicSeconds(from, to)
    -- from/to use 0-1 map fractions on both axes.
    if from.z == to.z then
        local dx, dy = from.x - to.x, from.y - to.y
        return math.sqrt(dx * dx + dy * dy) * FALLBACK_IN_ZONE
    end
    local ca, cb = continentOf(from.z), continentOf(to.z)
    if ca and cb and ca ~= cb then return FALLBACK_CROSS_CONTINENT end
    return FALLBACK_CROSS
end
Nav.Heuristic = heuristicSeconds

local function estimate(mapOrPlayer, x, y, toMap, tx, ty, options)
    if type(toMap) ~= "number" or not (isFraction(tx) and isFraction(ty)) then
        return nil, "invalid"
    end
    local to = { z = toMap, x = tx, y = ty }
    if mapOrPlayer == "player" then
        local spot = ns.PlayerSpot and ns.PlayerSpot()
        if not (spot and type(spot.z) == "number") then return nil, "loading" end
        local from = { z = spot.z, x = spot.x / 100, y = spot.y / 100 }
        local own = Nav.TravelSeconds(from, to, options)
        if own then return own end
        return heuristicSeconds(from, to)
    end
    if type(mapOrPlayer) ~= "number" or not (isFraction(x) and isFraction(y)) then
        return nil, "invalid"
    end
    local from = { z = mapOrPlayer, x = x, y = y }
    local own = Nav.TravelSeconds(from, to, options)
    if own then return own end
    return heuristicSeconds(from, to)
end

local function zoneLabel(target)
    local z = target.map or target.z
    if ns.ZoneName then
        local ok, name = pcall(ns.ZoneName, z)
        if ok and type(name) == "string" and name ~= "" then return name end
    end
    return "zone " .. tostring(z)
end

local function planRoute(owner, from, to, cb)
    if type(cb) ~= "function" or type(to) ~= "table" then return nil, "invalid" end
    -- One priced leg (own travel engine, heuristic as last resort) so the
    -- preview cards still read.
    local fromTbl
    if from == "player" then
        local spot = ns.PlayerSpot and ns.PlayerSpot()
        if spot and type(spot.z) == "number" then
            fromTbl = { map = spot.z, x = spot.x / 100, y = spot.y / 100 }
        end
    elseif type(from) == "table" then
        fromTbl = { map = from.map or from.z, x = from.x, y = from.y }
    end
    local toMap, tx, ty = to.map or to.z, to.x, to.y
    if type(toMap) ~= "number" or not (isFraction(tx) and isFraction(ty)) then
        cb(nil, "invalid")
        return true
    end
    if not fromTbl or not (isFraction(fromTbl.x) and isFraction(fromTbl.y)) then
        cb(nil, "invalid")
        return true
    end
    local sameZone = fromTbl.map == toMap
    -- Own travel engine: priced multi-leg path (walk / flight / ship / zeppelin /
    -- tram / lift / portal / teleport) with map endpoints when C_Map projects them.
    local Travel = ns.Travel
    if Travel and type(Travel.WorldPoint) == "function" and type(Travel.PlanWorld) == "function" then
        local mapA, ax, ay = Travel.WorldPoint(fromTbl.map, fromTbl.x, fromTbl.y)
        local mapB, bx, by = Travel.WorldPoint(toMap, tx, ty)
        if mapA and mapB then
            local ctx = type(Travel.Context) == "function" and Travel.Context() or nil
            local okp, secs, steps = pcall(Travel.PlanWorld, mapA, ax, ay, mapB, bx, by, ctx)
            if okp and type(secs) == "number" and type(steps) == "table" and #steps > 0 then
                local legs = {}
                for _, step in ipairs(steps) do
                    local mode = step.mode or "walk"
                    local leg = {
                        mode = mode,
                        seconds = step.seconds,
                        text = step.title or ((mode == "walk" and "Walk to " or "Travel to ") .. zoneLabel(to)),
                    }
                    if type(Travel.ZonePoint) == "function" then
                        local function place(point)
                            if not point then return nil end
                            local m, u, v = Travel.ZonePoint(point.map, point.x, point.y)
                            if m then return { z = m, x = u, y = v } end
                            -- Interior maps (the Deeprun Tram's 369) do not
                            -- project onto a zone map: keep the map id with an
                            -- interior marker so the panel can collapse the leg
                            -- onto the surface passages it runs between.
                            return { z = point.map, interior = true }
                        end
                        leg.from = place(step.from)
                        leg.to = place(step.to)
                    end
                    legs[#legs + 1] = leg
                end
                cb({ legs = legs })
                return true
            end
        end
    end
    -- Last resort when C_Map cannot project: one synthetic leg.
    local secs = Nav.TravelSeconds({ z = fromTbl.map, x = fromTbl.x, y = fromTbl.y },
        { z = toMap, x = tx, y = ty })
    if not secs then
        secs = heuristicSeconds({ z = fromTbl.map, x = fromTbl.x, y = fromTbl.y },
            { z = toMap, x = tx, y = ty })
    end
    local leg = { mode = sameZone and "walk" or "flight", seconds = secs }
    leg.text = (sameZone and "Travel to " or "Fly to ") .. zoneLabel(to)
    leg.from = { map = fromTbl.map, x = fromTbl.x * 100, y = fromTbl.y * 100 }
    leg.to = { map = toMap, x = tx * 100, y = ty * 100 }
    cb({ legs = { leg } })
    return true
end

-- ---------------------------------------------------------------------------
-- Journey: our stop list. With PathLab: one held goal per stop, advanced on
-- PathLab's "arrived" event. Without PathLab: one native map pin per stop,
-- advanced when the player reaches the stop (proximity ticker).
-- ---------------------------------------------------------------------------
local journey            -- { owner, stops, index, goalID, startedAt } or nil
local lastEnded, lastEndedAt = nil, "none"
local subscribers = {}
local hookedPathlab
-- True while DungeonPreflight itself calls PathLab's SetGoal/ClearGoal.
-- PathLab emits its "replaced"/"cleared" events synchronously from inside
-- those calls; without this guard the echo of our own goal swap is handled
-- while `journey` still describes the previous stop (or is being replaced by
-- a replanned route), which killed the journey, suspended AutoReplan and
-- crashed the arrival advance.
local updatingGoal = false

local function now()
    return GetTime and GetTime() or 0
end

local function notify(changes)
    for i = #subscribers, 1, -1 do
        local cb = subscribers[i]
        if cb then pcall(cb, changes) end
    end
end

local function withGoalUpdate(fn)
    local previous = updatingGoal
    updatingGoal = true
    local a, b = fn()
    updatingGoal = previous
    return a, b
end

local function clearGoal(P, id)
    if not P then return end
    withGoalUpdate(function()
        return pcall(P.ClearGoal, id or journey and journey.goalID)
    end)
end

local function sendGoal(P, stop)
    if not (P and type(P.SetGoal) == "function") then return nil, "unavailable" end
    local map = stop.map or stop.z
    if type(map) ~= "number" or not (isFraction(stop.x) and isFraction(stop.y)) then
        return nil, "invalid stop"
    end
    local opts = { owner = OWNER, hold = true }
    local ok, sent, id = withGoalUpdate(function()
        return pcall(P.SetGoal, map, stop.x, stop.y, stop.title or "stop", opts)
    end)
    if not ok then return nil, "error" end
    if not sent then return nil, "refused" end
    if id == nil and type(P.GetGoal) == "function" then
        -- The documented API returns the id as a second value; recover it
        -- from GetGoal when a PathLab build answers only true.
        local okG, goal = pcall(P.GetGoal)
        if okG and type(goal) == "table" then id = goal.id end
    end
    return id or true
end

local function ensureHooked(P)
    if hookedPathlab == P then return end
    hookedPathlab = P
    if type(P.Subscribe) == "function" then
        pcall(P.Subscribe, function(event, id) Nav.OnPathLabEvent(event, id) end)
    end
end

-- Native map pin fallback (no PathLab): the client pin, proximity arrival.
local ARRIVE_YARDS = 40
local ARRIVE_FRACTION = 0.02   -- of the zone, when world yards cannot be computed
local PIN_TICK_SECONDS = 1
local pinTicker

local function pinAvailable()
    return C_Map ~= nil and type(C_Map.SetUserWaypoint) == "function"
            and type(CreateVector2D) == "function"
end
Nav.PinAvailable = pinAvailable

local function setPin(stop)
    if not pinAvailable() then return false end
    local map = stop and (stop.map or stop.z)
    if type(map) ~= "number" or not (isFraction(stop.x) and isFraction(stop.y)) then
        return false
    end
    local ok, res = pcall(C_Map.SetUserWaypoint,
        { uiMapID = map, position = CreateVector2D(stop.x, stop.y) })
    return ok and res ~= false
end

local function clearPin()
    if C_Map and type(C_Map.ClearUserWaypoint) == "function" then
        pcall(C_Map.ClearUserWaypoint)
    end
end

local function playerNearStop(stop)
    local spot = ns.PlayerSpot and ns.PlayerSpot()
    if not (spot and type(spot.z) == "number") then return false end
    local map = stop.map or stop.z
    if spot.z ~= map then return false end
    local sx, sy = spot.x / 100, spot.y / 100
    local Travel = ns.Travel
    if Travel and type(Travel.WorldPoint) == "function" then
        local m1, ax, ay = Travel.WorldPoint(map, sx, sy)
        local m2, bx, by = Travel.WorldPoint(map, stop.x, stop.y)
        if m1 and m2 and m1 == m2 then
            local dx, dy = ax - bx, ay - by
            return dx * dx + dy * dy <= ARRIVE_YARDS * ARRIVE_YARDS
        end
    end
    local dx, dy = sx - stop.x, sy - stop.y
    return dx * dx + dy * dy <= ARRIVE_FRACTION * ARRIVE_FRACTION
end

local function stopPinTicker()
    if pinTicker then
        pcall(pinTicker.Cancel, pinTicker)
        pinTicker = nil
    end
end

local function pinTick()
    if not journey or journey.mode ~= "pin" then
        stopPinTicker()
        return
    end
    local stop = journey.stops[journey.index]
    if not stop or not playerNearStop(stop) then return end
    if journey.index < #journey.stops then
        journey.index = journey.index + 1
        setPin(journey.stops[journey.index])
        notify({ advanced = true, started = true, stop = journey.index })
    else
        journey = nil
        stopPinTicker()
        clearPin()
        lastEnded, lastEndedAt = "arrived", now()
        notify({ ended = true })
    end
end

local function startPinTicker()
    stopPinTicker()
    if C_Timer and type(C_Timer.NewTicker) == "function" then
        pinTicker = C_Timer.NewTicker(PIN_TICK_SECONDS, pinTick)
    end
end

local function guidanceAvailable()
    return Nav.PathLab() ~= nil or pinAvailable()
end

local function goalIsOurs()
    local P = Nav.PathLab()
    if not (P and type(P.GetGoal) == "function") then return nil end
    local ok, goal = pcall(P.GetGoal)
    if not ok or type(goal) ~= "table" then return nil end
    return goal
end

function Nav.OnPathLabEvent(event, id)
    if updatingGoal then return end   -- echo of our own SetGoal/ClearGoal call
    if not journey then return end
    if journey.mode == "pin" then return end   -- pin journeys ignore PathLab events
    if id ~= nil and journey.goalID ~= nil and journey.goalID ~= true
        and id ~= true and id ~= journey.goalID then
        return   -- an older goal of ours (superseded by the next stop)
    end
    local P = Nav.PathLab()
    if event == "arrived" then
        local active = journey
        if active.index < #active.stops then
            local nextStop = active.stops[active.index + 1]
            local newID, why = sendGoal(P, nextStop)
            if journey ~= active then return end   -- journey replaced meanwhile
            if not newID then
                clearGoal(P, active.goalID)
                journey = nil
                lastEnded, lastEndedAt = "arrived", now()
                notify({ ended = true, reason = why })
                return
            end
            active.index = active.index + 1
            active.goalID = newID
            notify({ advanced = true, started = true, stop = active.index })
        else
            local oldID = active.goalID
            journey = nil
            lastEnded, lastEndedAt = "arrived", now()
            clearGoal(P, oldID)
            notify({ ended = true })
        end
    elseif event == "cleared" or event == "replaced" then
        -- A "replaced"/"cleared" event can be the echo of our own SetGoal for
        -- the next stop; only end the journey when PathLab's current goal is
        -- no longer ours.
        local goal = goalIsOurs()
        if goal then
            if goal.owner == OWNER and (journey.goalID == true or goal.id == journey.goalID) then
                return
            end
        end
        journey = nil
        lastEnded, lastEndedAt = event, now()
        notify({ ended = true })
    elseif event == "route" then
        notify({ route = true })
    end
end

local function navigateRoute(owner, stops, options)
    if owner ~= OWNER then return nil, "owner" end
    if type(stops) ~= "table" or #stops == 0 or #stops > MAX_STOPS then return nil, "invalid stop" end
    local P = Nav.PathLab()
    if P then
        ensureHooked(P)
        -- A replan calls NavigateRoute while our previous journey is still
        -- live: SetGoal replaces the old PathLab goal synchronously (and its
        -- "replaced" echo is swallowed by updatingGoal), then the journey state
        -- switches to the new stop list.
        local id, why = sendGoal(P, stops[1])
        if not id then return nil, why or "refused" end
        journey = { owner = OWNER, stops = stops, index = 1, goalID = id, startedAt = now(), mode = "pathlab" }
        lastEnded, lastEndedAt = nil, "none"
        notify({ started = true })
        return true, id
    end
    if not pinAvailable() then return nil, "guidance_unavailable" end
    if not setPin(stops[1]) then return nil, "guidance_unavailable" end
    journey = { owner = OWNER, stops = stops, index = 1, startedAt = now(), mode = "pin" }
    lastEnded, lastEndedAt = nil, "none"
    startPinTicker()
    notify({ started = true })
    return true
end

local function cancel(owner)
    if owner and owner ~= OWNER then return nil end
    local P = Nav.PathLab()
    if journey then
        local oldID = journey.goalID
        local mode = journey.mode
        journey = nil
        lastEnded, lastEndedAt = "cancelled", now()
        if mode == "pin" then
            stopPinTicker()
            clearPin()
        else
            clearGoal(P, oldID)
        end
        notify({ ended = true })
        return true
    end
    return P ~= nil or pinAvailable()
end

local function currentStop(owner)
    if owner ~= OWNER then return nil, "none" end
    if journey and journey.stops[journey.index] then
        local stop = journey.stops[journey.index]
        return {
            index = journey.index, total = #journey.stops,
            map = stop.map or stop.z, x = stop.x, y = stop.y,
            title = stop.title, stop = stop,
        }
    end
    if not guidanceAvailable() then return nil, "loading" end
    return nil, "none"
end

local function active()
    if journey then return true end
    local goal = goalIsOurs()
    if goal and goal.owner ~= nil and goal.owner ~= OWNER then return true end
    return false
end

local function ended(owner)
    if owner ~= OWNER then return nil, "none" end
    if journey then return nil, "none" end
    if lastEnded then return lastEnded, lastEndedAt end
    if not guidanceAvailable() then return nil, "loading" end
    return nil, "none"
end

local function guidance()
    if guidanceAvailable() then return true end
    return nil, "disabled"
end

local function journeyInfo()
    if not journey then return nil end
    return { owner = OWNER, guided = true, stop = journey.index, stops = #journey.stops, mode = journey.mode }
end

local function subscribe(cb)
    if type(cb) ~= "function" then return function() end end
    subscribers[#subscribers + 1] = cb
    return function()
        for i = #subscribers, 1, -1 do
            if subscribers[i] == cb then table.remove(subscribers, i) end
        end
    end
end

-- Test/reset seam: drop the active journey without touching PathLab.
function Nav.Reset()
    stopPinTicker()
    journey = nil
    lastEnded, lastEndedAt = nil, "none"
    hookedPathlab = nil
    subscribers = {}
end

local facade = {
    version = 2,
    minor = 18,
    backend = "Travel engine + PathLab or map pin route",
    Estimate = estimate,
    PlanRoute = planRoute,
    NavigateRoute = navigateRoute,
    Cancel = cancel,
    CurrentStop = currentStop,
    Active = active,
    Ended = ended,
    Guidance = guidance,
    Journey = journeyInfo,
    Subscribe = subscribe,
}

function Nav.Facade()
    return facade
end

-- ns.API is the one entry point every module reads; tests replace it with
-- their own fixture.
ns.API = function()
    return facade
end
