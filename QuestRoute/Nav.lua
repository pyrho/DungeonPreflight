local addonName, ns = ...

-- Nav: QuestRoute's routing backend.
--
-- Two addons, one contract (the v2.x facade the planner, auto-replan and UI
-- already speak: Estimate, PlanRoute, NavigateRoute, Cancel, CurrentStop,
-- Active, Ended, Guidance, Journey, Subscribe):
--   * SPF (ShortestPathForever.API) is the hidden cost oracle ONLY: its
--     Estimate prices every stop pair for the ordering and the ETAs, its
--     PlanRoute paints the preview travel legs. SPF never receives
--     NavigateRoute, so it draws no tracker and owns no journey.
--   * PathLab (PathlabAPI v3+) does the journey: QuestRoute keeps the stop
--     list and sets PathLab goals one stop at a time (hold=true), advancing
--     on PathLab's "arrived" event, clearing the goal on cancel/finish.
-- Without SPF the estimate falls back to a zone-distance heuristic so the
-- panel still plans; PathLab is required to drive a journey.

local Nav = {}
ns.Nav = Nav
local OWNER = "QuestRoute"
Nav.OWNER = OWNER

-- Own cost oracle (QuestRoute/Travel/Engine.lua over the vendored travel
-- data): used whenever SPF is absent or cannot answer, before the zone
-- heuristic. Falls back silently when the travel data or C_Map is missing.
local function travelSeconds(from, to)
    local Travel = ns.Travel
    if not (Travel and type(Travel.WorldPoint) == "function" and type(Travel.Context) == "function") then
        return nil
    end
    local mapA, ax, ay = Travel.WorldPoint(from.z, from.x, from.y)
    local mapB, bx, by = Travel.WorldPoint(to.z, to.x, to.y)
    if not (mapA and mapB) then return nil end
    local ok, secs = pcall(Travel.EstimateWorld, mapA, ax, ay, mapB, bx, by, Travel.Context())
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

-- SPF v1/v2 API that answers Estimate (the cost oracle).
function Nav.Spf()
    local S = ShortestPathForever
    if type(S) ~= "table" then return nil end
    local A = S.API
    if type(A) ~= "table" then return nil end
    if A.version ~= 1 and A.version ~= 2 then return nil end
    if type(A.Estimate) ~= "function" then return nil end
    return A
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

-- Zone-distance heuristic used only when SPF cannot answer: seconds across
-- one zone by map-percent distance, flat flight guess between zones, more
-- across continents.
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

local function estimate(mapOrPlayer, x, y, toMap, tx, ty)
    if type(toMap) ~= "number" or not (isFraction(tx) and isFraction(ty)) then
        return nil, "invalid"
    end
    local to = { z = toMap, x = tx, y = ty }
    local S = Nav.Spf()
    if mapOrPlayer == "player" then
        if S then
            local ok, sec, why = pcall(S.Estimate, "player", nil, nil, toMap, tx, ty)
            if ok and type(sec) == "number" then return sec end
            if ok and (why == "combat" or why == "loading" or why == "invalid") then return nil, why end
        end
        local spot = ns.PlayerSpot and ns.PlayerSpot()
        if not (spot and type(spot.z) == "number") then return nil, "loading" end
        local from = { z = spot.z, x = spot.x / 100, y = spot.y / 100 }
        local own = travelSeconds(from, to)
        if own then return own end
        return heuristicSeconds(from, to)
    end
    if type(mapOrPlayer) ~= "number" or not (isFraction(x) and isFraction(y)) then
        return nil, "invalid"
    end
    if S then
        local ok, sec, why = pcall(S.Estimate, mapOrPlayer, x, y, toMap, tx, ty)
        if ok and type(sec) == "number" then return sec end
        if ok and (why == "combat" or why == "loading" or why == "invalid") then return nil, why end
        -- "unreachable" or a refused call: fall through to our own oracle
    end
    local from = { z = mapOrPlayer, x = x, y = y }
    local own = travelSeconds(from, to)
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
    local S = Nav.Spf()
    if S and type(S.PlanRoute) == "function" then
        local fired = false
        local function wrap(route, reason)
            if fired then return end
            fired = true
            cb(route, reason)
        end
        local ok, first = pcall(S.PlanRoute, owner, from, to, wrap)
        if ok then return first end
        return nil, "error"
    end
    -- No SPF: synthesise one heuristic leg so the preview cards still read.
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
    local secs = travelSeconds({ z = fromTbl.map, x = fromTbl.x, y = fromTbl.y },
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
-- PathLab journey: our stop list, one PathLab goal per stop, held until
-- PathLab says we arrived, then the next goal is set.
-- ---------------------------------------------------------------------------
local journey            -- { owner, stops, index, goalID, startedAt } or nil
local lastEnded, lastEndedAt = nil, "none"
local subscribers = {}
local hookedPathlab

local function now()
    return GetTime and GetTime() or 0
end

local function notify(changes)
    for i = #subscribers, 1, -1 do
        local cb = subscribers[i]
        if cb then pcall(cb, changes) end
    end
end

local function clearGoal(P, id)
    if not P then return end
    pcall(P.ClearGoal, id or journey and journey.goalID)
end

local function sendGoal(P, stop)
    if not (P and type(P.SetGoal) == "function") then return nil, "unavailable" end
    local map = stop.map or stop.z
    if type(map) ~= "number" or not (isFraction(stop.x) and isFraction(stop.y)) then
        return nil, "invalid stop"
    end
    local opts = { owner = OWNER, hold = true }
    local ok, sent, id = pcall(P.SetGoal, map, stop.x, stop.y, stop.title or "stop", opts)
    if not ok then return nil, "error" end
    if sent then return id or true end
    return nil, "refused"
end

local function ensureHooked(P)
    if hookedPathlab == P then return end
    hookedPathlab = P
    if type(P.Subscribe) == "function" then
        pcall(P.Subscribe, function(event, id) Nav.OnPathLabEvent(event, id) end)
    end
end

local function goalIsOurs()
    local P = Nav.PathLab()
    if not (P and type(P.GetGoal) == "function") then return nil end
    local ok, goal = pcall(P.GetGoal)
    if not ok or type(goal) ~= "table" then return nil end
    return goal
end

function Nav.OnPathLabEvent(event, id)
    if not journey then return end
    if id ~= nil and journey.goalID ~= nil and id ~= true and id ~= journey.goalID then
        return   -- an older goal of ours (superseded by the next stop)
    end
    local P = Nav.PathLab()
    if event == "arrived" then
        if journey.index < #journey.stops then
            local nextStop = journey.stops[journey.index + 1]
            local newID, why = sendGoal(P, nextStop)
            if not newID then
                clearGoal(P, journey.goalID)
                journey = nil
                lastEnded, lastEndedAt = "arrived", now()
                notify({ ended = true, reason = why })
                return
            end
            journey.index = journey.index + 1
            journey.goalID = newID
            notify({ advanced = true, started = true, stop = journey.index })
        else
            local oldID = journey.goalID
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
            if goal.id == journey.goalID and goal.owner == OWNER then return end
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
    if not P then return nil, "pathlab_unavailable" end
    ensureHooked(P)
    local id, why = sendGoal(P, stops[1])
    if not id then return nil, why or "refused" end
    journey = { owner = OWNER, stops = stops, index = 1, goalID = id, startedAt = now() }
    lastEnded, lastEndedAt = nil, "none"
    notify({ started = true })
    return true, id
end

local function cancel(owner)
    if owner and owner ~= OWNER then return nil end
    local P = Nav.PathLab()
    if journey then
        local oldID = journey.goalID
        journey = nil
        lastEnded, lastEndedAt = "cancelled", now()
        clearGoal(P, oldID)
        notify({ ended = true })
        return true
    end
    return P ~= nil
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
    if not Nav.PathLab() then return nil, "loading" end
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
    if not Nav.PathLab() then return nil, "loading" end
    return nil, "none"
end

local function guidance()
    if Nav.PathLab() then return true end
    return nil, "disabled"
end

local function journeyInfo()
    if not journey then return nil end
    return { owner = OWNER, guided = true, stop = journey.index, stops = #journey.stops }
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
    journey = nil
    lastEnded, lastEndedAt = nil, "none"
    hookedPathlab = nil
    subscribers = {}
end

local facade = {
    version = 2,
    minor = 18,
    backend = "SPF estimate + PathLab route",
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
