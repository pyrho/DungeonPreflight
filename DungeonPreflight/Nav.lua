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
--     goals one stop at a time (hold=true). Pickup stops carrying acceptIDs
--     advance only after every take quest at the stop is accepted in the quest
--     log; legacy/hand-in/objective stops advance on PathLab's "arrived"
--     event. The goal is cleared on cancel/finish.
--   * Without PathLab the journey falls back to native map pins: one
--     C_Map.SetUserWaypoint pin per stop (the client pin shows on the map and
--     minimap), advancing by proximity (PROXIMITY_YARDS) for legacy/hand-in/
--     objective stops and by quest acceptance for gated pickup stops, clearing
--     the pin on cancel/finish. No navigation addon is required for that mode.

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
local ensureHooked
function Nav.PathLab()
    local P = PathlabAPI
    if type(P) ~= "table" then return nil end
    if type(P.version) == "number" and P.version < 3 then return nil end
    if type(P.SetGoal) ~= "function" or type(P.ClearGoal) ~= "function" then return nil end
    if ensureHooked then ensureHooked(P) end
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
-- Journey: our stop list. With PathLab: one held goal per stop. Pickup stops
-- carrying acceptIDs advance on quest acceptance (QUEST_ACCEPTED/log update);
-- legacy, hand-in and objective stops advance on PathLab's "arrived" event.
-- Without PathLab: one native map pin per stop, advanced by proximity for
-- legacy stops and by acceptance for gated pickups.
-- ---------------------------------------------------------------------------
local journey            -- { owner, stops, index, goalID, startedAt } or nil
local lastEnded, lastEndedAt = nil, "none"
local subscribers = {}
local hookedPathlab, hookedOff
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
    local a, b, c = fn()
    updatingGoal = previous
    return a, b, c
end

local function isSecretValue(value)
    if type(issecretvalue) ~= "function" then return false end
    local ok, secret = pcall(issecretvalue, value)
    if not ok then return true end -- secret predicate failed: fail closed
    return secret == true or (secret ~= false and secret ~= nil)
end

-- Pickup gate probe. A stop's acceptIDs are the take substeps that must be in
-- the quest log (or already flagged complete) before the journey may advance.
-- Repeatable ids listed in activeAcceptIDs require a current active log entry,
-- not a historical completion flag. Legacy stops without acceptIDs derive take
-- ids from their substeps; hand-in/objective substeps never gate. Invalid,
-- hidden, secret or unreadable log state fails closed instead of advancing on
-- a guess.
local function validQuestID(id)
    if isSecretValue(id) then return false end
    return type(id) == "number" and id == id and id % 1 == 0 and id > 0
end

-- true = visible active entry found, false = readable log without it,
-- nil = missing/unreadable/secret log API (caller fails closed).
local function questLogContains(id)
    local qlog = C_QuestLog
    if type(qlog) ~= "table" then return nil end
    if not (type(qlog.GetNumQuestLogEntries) == "function" and type(qlog.GetInfo) == "function") then
        return nil
    end
    local okN, n = pcall(qlog.GetNumQuestLogEntries)
    if not okN or isSecretValue(n) or type(n) ~= "number" or n ~= n or n < 0 or n % 1 ~= 0 then
        return nil
    end
    for i = 1, n do
        local okI, info = pcall(qlog.GetInfo, i)
        if not okI or type(info) ~= "table" or isSecretValue(info) then return nil end
        if isSecretValue(info.isHeader) or isSecretValue(info.isHidden) then return nil end
        if not info.isHeader then
            local qid = info.questID
            if isSecretValue(qid) then return nil end
            if type(qid) ~= "number" or qid ~= qid then return nil end
            if qid == id then
                if info.isHidden == true then return false end
                return true
            end
        end
    end
    return false
end

local function questAccepted(id)
    if not validQuestID(id) then return false end
    local contains = questLogContains(id)
    if contains == nil then return false end -- missing/unreadable/secret log state
    if contains == true then return true end
    local qlog = C_QuestLog
    if type(qlog) == "table" and type(qlog.IsQuestFlaggedCompleted) == "function" then
        local ok, done = pcall(qlog.IsQuestFlaggedCompleted, id)
        if not ok or isSecretValue(done) then return false end
        if done == true then return true end
        if done ~= false and done ~= nil then return false end
    end
    return false
end

-- Validated array of positive integer quest IDs; nil means malformed/secret.
local function validateIDList(raw)
    if isSecretValue(raw) or type(raw) ~= "table" then return nil end
    local count = 0
    for key in pairs(raw) do
        if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then return nil end
        count = count + 1
    end
    if count ~= #raw then return nil end
    local ids, seen = {}, {}
    for i = 1, count do
        local id = raw[i]
        if not validQuestID(id) then return nil end
        if not seen[id] then seen[id] = true; ids[#ids + 1] = id end
    end
    return ids
end

-- nil = no gate (legacy/hand-in/objective); table = validated gate descriptor
-- { ids = required IDs, active = set of ids needing an active log entry };
-- false = malformed gate (fail closed).
local function stopAcceptanceGate(stop)
    if type(stop) ~= "table" then return nil end
    local ids
    local raw = stop.acceptIDs
    if raw ~= nil then
        ids = validateIDList(raw)
        if not ids then return false end
    end
    local derivedActive
    local substeps = stop.substeps
    if substeps ~= nil then
        if isSecretValue(substeps) or type(substeps) ~= "table" then return false end
        local count = 0
        for key in pairs(substeps) do
            if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then return false end
            count = count + 1
        end
        if count ~= #substeps then return false end
        local derived, derivedSeen = {}, {}
        for i = 1, count do
            local sub = substeps[i]
            if type(sub) ~= "table" or isSecretValue(sub) then return false end
            if isSecretValue(sub.kind) then return false end
            if sub.kind == "take" then
                local id = sub.id
                if not validQuestID(id) then return false end
                if isSecretValue(sub.repeatable) or isSecretValue(sub.requireActive) then return false end
                if not derivedSeen[id] then derivedSeen[id] = true; derived[#derived + 1] = id end
                if sub.repeatable == true or sub.requireActive == true then
                    derivedActive = derivedActive or {}
                    derivedActive[id] = true
                end
            end
        end
        if not ids or #ids == 0 then
            if #derived > 0 then ids = derived end
        end
    end
    if not ids or #ids == 0 then
        if stop.activeAcceptIDs ~= nil then
            local activeOnly = validateIDList(stop.activeAcceptIDs)
            if not activeOnly or #activeOnly > 0 then return false end
        end
        return nil
    end
    local gateSeen = {}
    for _, id in ipairs(ids) do gateSeen[id] = true end
    local activeSet = {}
    if stop.activeAcceptIDs ~= nil then
        local activeIDs = validateIDList(stop.activeAcceptIDs)
        if not activeIDs then return false end
        for _, id in ipairs(activeIDs) do
            if not gateSeen[id] then return false end
            activeSet[id] = true
        end
    end
    if derivedActive then
        for id, flag in pairs(derivedActive) do
            if flag and gateSeen[id] then activeSet[id] = true end
        end
    end
    return { ids = ids, active = activeSet }
end

local function stopIsGated(stop)
    return stopAcceptanceGate(stop) ~= nil
end

local function stopAcceptanceMet(stop)
    local gate = stopAcceptanceGate(stop)
    if gate == nil then return true end
    if gate == false then return false end
    for _, id in ipairs(gate.ids) do
        if not validQuestID(id) then return false end
        if gate.active[id] then
            if questLogContains(id) ~= true then return false end
        elseif not questAccepted(id) then
            return false
        end
    end
    return true
end

local questFrame
local function ensureQuestFrame()
    if questFrame then return questFrame end
    if type(CreateFrame) ~= "function" then return nil end
    local ok, f = pcall(CreateFrame, "Frame")
    if not ok or not f then return nil end
    pcall(f.SetScript, f, "OnEvent", function(_, event) Nav.OnQuestEvent(event) end)
    for _, event in ipairs({ "QUEST_ACCEPTED", "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "QUEST_REMOVED" }) do
        pcall(f.RegisterEvent, f, event)
    end
    questFrame = f
    return f
end

-- One ownership boundary for every PathLab goal write. Policies:
--   manual  - explicit player Go; may take over any readable current goal;
--   free    - active in-session automatic watch with no own stop yet: only an
--             observed empty goal / free client pin, never ownerless or foreign;
--   replan  - only replaces the exact observed own numeric goal of this session.
-- There is no resume/adoption policy: saved goals are never adopted or
-- replaced on load; the player presses Go pickups manually.
local function normalizePolicy(policy)
    if policy == nil or policy == "manual" then return "manual" end
    if policy == "free" then return "free" end
    if policy == "replan" or policy == "auto-replace" then return "replan" end
    return nil
end
Nav.NormalizePolicy = normalizePolicy

-- Observed PathLab state: "empty" | "unknown" (unreadable/malformed/secret) |
-- "goal", table. The observation is read at the final side effect, never
-- inferred from a stale event or cached ownership flag.
local function observeGoal(P)
    if not (P and type(P.GetGoal) == "function") then return "unknown" end
    local ok, goal = pcall(P.GetGoal)
    if not ok then return "unknown" end
    if goal == nil then return "empty" end
    if type(goal) ~= "table" then return "unknown" end
    if type(goal.id) ~= "number" or goal.id ~= goal.id then return "unknown" end
    return "goal", goal
end

local function safeFiniteNumber(value)
    if isSecretValue(value) then return false end
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function safeEquals(a, b)
    if isSecretValue(a) or isSecretValue(b) then return false end
    return a == b
end

-- Read-only client waypoint inspection. The returned position may be a table
-- or a userdata Vector2D; both field access and GetXY are pcall-guarded so a
-- foreign/unknown shape fails closed instead of throwing inside dispatch checks.
local function waypointCoords(waypoint)
    if type(waypoint) ~= "table" or isSecretValue(waypoint) then return nil end
    local okMap, map = pcall(function() return waypoint.uiMapID end)
    if not okMap then return nil end
    local okPos, pos = pcall(function() return waypoint.position end)
    if not okPos then return nil end
    local x, y
    if pos ~= nil and not isSecretValue(pos) then
        local okGet, getXY = pcall(function() return pos.GetXY end)
        if okGet and type(getXY) == "function" then
            local okXY, px, py = pcall(getXY, pos)
            if okXY then x, y = px, py end
        end
        if x == nil then
            local okX, px = pcall(function() return pos.x end)
            local okY, py = pcall(function() return pos.y end)
            if okX and okY then x, y = px, py end
        end
    end
    if x == nil then
        local okX, px = pcall(function() return waypoint.x end)
        local okY, py = pcall(function() return waypoint.y end)
        if okX and okY then x, y = px, py end
    end
    if not (safeFiniteNumber(map) and safeFiniteNumber(x) and safeFiniteNumber(y)) then return nil end
    return map, x, y
end

local function policyAllowed(P, policy)
    local state, goal = observeGoal(P)
    if policy == "manual" then
        if state == "unknown" then return false, "ownership" end
        return true
    end
    if policy == "free" then
        -- Free-only start for an active automatic watch without an own stop:
        -- never foreign, ownerless, same-owner or unreadable, and never adopts
        -- a restored goal.
        if state == "unknown" then return false, "ownership" end
        if state == "empty" then return true end
        return false, "ownership"
    end
    if policy == "replan" then
        if state == "goal" and goal.owner == OWNER and journey ~= nil
            and journey.mode == "pathlab" and type(journey.goalID) == "number"
            and goal.id == journey.goalID then
            return true
        end
        -- Only a *confirmed* different, non-nil owner is real evidence that
        -- another journey took the goal. Anything else here (unreadable,
        -- empty, ownerless, or our own owner tag with a numeric id we don't
        -- recognise) means we merely lost track of our own state and must
        -- not be reported to the player as a hijack by someone else.
        if state == "goal" and goal.owner ~= nil and goal.owner ~= OWNER then
            return false, "foreign"
        end
        return false, "ownership"
    end
    return false, "policy"
end

local pinAvailable, pinOccupied, pinState

-- Clear only the exact observed own numeric goal id. Never passes nil/true and
-- never clears a foreign, ownerless or unreadable goal.
local function clearGoal(P, id)
    if type(id) ~= "number" or id ~= id then return false end
    local state, goal = observeGoal(P)
    if state ~= "goal" or goal.owner ~= OWNER or goal.id ~= id then return false end
    local okCall, cleared = withGoalUpdate(function()
        return pcall(P.ClearGoal, id)
    end)
    if not okCall or cleared == false then return false end
    local afterState, afterGoal = observeGoal(P)
    if afterState == "goal" and afterGoal.owner == OWNER and afterGoal.id == id then
        return false
    end
    return true
end

local function sendGoal(P, stop, policy)
    if not (P and type(P.SetGoal) == "function") then return nil, "unavailable" end
    local norm = normalizePolicy(policy)
    if not norm then return nil, "policy" end
    local map = stop.map or stop.z
    if type(map) ~= "number" or not (isFraction(stop.x) and isFraction(stop.y)) then
        return nil, "invalid stop"
    end
    local opts = { owner = OWNER, hold = true }
    local allowed, why = policyAllowed(P, norm)
    if not allowed then
        return nil, why or "ownership"
    end
    local ok, sent, id = withGoalUpdate(function()
        return pcall(P.SetGoal, map, stop.x, stop.y, stop.title or "stop", opts)
    end)
    if not ok then return nil, "error" end
    if not sent then return nil, "refused" end
    if id == nil then
        -- The documented API returns the id as a second value; recover it
        -- from GetGoal when a PathLab build answers only true.
        local state, goal = observeGoal(P)
        if state == "goal" then id = goal.id end
    end
    if type(id) ~= "number" or id ~= id then return nil, "identity unavailable" end
    -- Post-return validation catches reentrant foreign takeovers and any
    -- build that accepted the call but reports a different goal.
    local state, goal = observeGoal(P)
    if state ~= "goal" or goal.owner ~= OWNER or goal.id ~= id then
        return nil, "ownership"
    end
    return id
end

ensureHooked = function(P)
    if hookedPathlab == P then return end
    if hookedOff then
        pcall(hookedOff)
        hookedOff = nil
    end
    if hookedPathlab ~= nil and hookedOff == nil then
        -- A previous PathLab object without an unsubscribe handle: keep the
        -- old hook inert by switching the object we track; its callbacks
        -- still route through Nav and validate observed state as hints.
    end
    hookedPathlab = P
    if type(P.Subscribe) == "function" then
        local okSub, off = pcall(P.Subscribe, function(event, id) Nav.OnPathLabEvent(event, id) end)
        if okSub and type(off) == "function" then hookedOff = off end
    end
end

-- Native map pin fallback (no PathLab): the client pin, proximity arrival.
local ARRIVE_YARDS = 40
local ARRIVE_FRACTION = 0.02   -- of the zone, when world yards cannot be computed
local PIN_TICK_SECONDS = 1
local pinTicker

pinAvailable = function()
    return C_Map ~= nil and type(C_Map.SetUserWaypoint) == "function"
            and type(CreateVector2D) == "function"
end
Nav.PinAvailable = pinAvailable

-- "unknown" (cannot inspect: missing/unreadable getter or malformed value),
-- "free" (GetUserWaypoint answered nil/false), "occupied" + waypoint table.
-- Fail closed on anything else.
pinState = function()
    if not (C_Map and type(C_Map.GetUserWaypoint) == "function") then return "unknown" end
    local ok, waypoint = pcall(C_Map.GetUserWaypoint)
    if not ok or isSecretValue(waypoint) then return "unknown" end
    if waypoint == nil or waypoint == false then return "free" end
    if type(waypoint) ~= "table" then return "unknown" end
    -- Validate the shape read-only; a malformed/secret waypoint is unknown.
    if not waypointCoords(waypoint) then return "unknown" end
    return "occupied", waypoint
end

-- nil = cannot inspect the client pin (fail closed), false = free, true = set.
pinOccupied = function()
    local state = pinState()
    if state == "unknown" then return nil end
    if state == "free" then return false end
    return true
end
Nav.PinOccupied = pinOccupied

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

local function advancePin(active, reason)
    if journey ~= active then return end
    if active.index < #active.stops then
        active.index = active.index + 1
        setPin(active.stops[active.index])
        notify({ advanced = true, started = true, stop = active.index, reason = reason })
    else
        journey = nil
        stopPinTicker()
        clearPin()
        lastEnded, lastEndedAt = "arrived", now()
        notify({ ended = true })
    end
end

local function pinTick()
    if not journey or journey.mode ~= "pin" then
        stopPinTicker()
        return
    end
    local stop = journey.stops[journey.index]
    if not stop or not playerNearStop(stop) then return end
    if stopIsGated(stop) and not stopAcceptanceMet(stop) then return end
    advancePin(journey, "arrived")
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

local function advancePathlab(active, P, reason)
    if journey ~= active then return end
    if active.index < #active.stops then
        local nextStop = active.stops[active.index + 1]
        local newID, why = sendGoal(P, nextStop, "auto-replace")
        if journey ~= active then return end   -- journey replaced meanwhile
        if not newID then
            journey = nil
            clearGoal(P, active.goalID)
            -- Only a confirmed different owner is reported as "replaced" (a
            -- real hijack). Any other advance failure (an unreadable or
            -- empty observed goal, or our own owner tag with an id we don't
            -- recognise) is reported as "lost": we failed to confirm our own
            -- state, which is not evidence that another journey took over.
            lastEnded, lastEndedAt = (why == "foreign" and "replaced" or "lost"), now()
            notify({ ended = true, reason = why })
            return
        end
        active.index = active.index + 1
        active.goalID = newID
        notify({ advanced = true, started = true, stop = active.index, reason = reason })
    else
        local oldID = active.goalID
        journey = nil
        lastEnded, lastEndedAt = "arrived", now()
        clearGoal(P, oldID)
        notify({ ended = true })
    end
end

local function scheduleGateRecheck(active)
    if active.gateRecheck then return end
    if not (C_Timer and type(C_Timer.After) == "function") then return end
    active.gateRecheck = true
    C_Timer.After(1.5, function()
        active.gateRecheck = false
        if journey ~= active then return end
        Nav.OnQuestEvent("QUEST_ACCEPTED", true)
    end)
end

function Nav.OnPathLabEvent(event, id)
    if updatingGoal then return end   -- echo of our own SetGoal/ClearGoal call
    if not journey then
        -- Nothing is pending: with no own journey there is no saved-journey
        -- resume or adoption to trigger. Foreign goal events change nothing.
        return
    end
    if journey.mode == "pin" then return end   -- pin journeys ignore PathLab events
    local P = Nav.PathLab()
    if event == "arrived" then
        if id ~= nil and id ~= true and id ~= journey.goalID then return end
        -- Callback is a hint only: the actual observed goal must still be our
        -- numeric goal for this session, otherwise a stale/batched arrival
        -- must not advance or overwrite anything.
        local state, goal = observeGoal(P)
        if state ~= "goal" or goal.owner ~= OWNER or goal.id ~= journey.goalID then return end
        local active = journey
        local stop = active.stops[active.index]
        if stopIsGated(stop) and not stopAcceptanceMet(stop) then return end
        advancePathlab(active, P, "arrived")
    elseif event == "cleared" or event == "replaced" then
        -- A "replaced"/"cleared" event can be the echo of our own SetGoal for
        -- the next stop; only end the journey when PathLab's actual goal is
        -- no longer our exact current goal. Never clear anything here.
        local state, goal = observeGoal(P)
        if state == "goal" and goal.owner == OWNER and goal.id == journey.goalID then
            return
        end
        journey = nil
        lastEnded, lastEndedAt = event, now()
        notify({ ended = true })
    elseif event == "route" then
        if id ~= nil and id ~= true and id ~= journey.goalID then return end
        local state, goal = observeGoal(P)
        if state ~= "goal" or goal.owner ~= OWNER or goal.id ~= journey.goalID then return end
        notify({ route = true })
    end
end

local function sameStopTarget(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    local am, bm = a.map or a.z, b.map or b.z
    if am ~= bm or a.x ~= b.x or a.y ~= b.y then return false end
    local at = a.title or "stop"
    local bt = b.title or "stop"
    return at == bt
end

-- Quest events are the authoritative acceptance signal: a gated pickup stop
-- advances as soon as every take quest at the stop is accepted, even when the
-- player is outside proximity and no PathLab "arrived"/pin tick ever fired.
-- Re-check once after 1.5s for a client log flag that settles late, guarded by
-- the same journey identity so cancel/replan makes the timer inert.
function Nav.OnQuestEvent(event, isRecheck)
    local active = journey
    if not active then return end
    local stop = active.stops[active.index]
    if not stop or not stopIsGated(stop) then return end
    if not stopAcceptanceMet(stop) then
        if not isRecheck then scheduleGateRecheck(active) end
        return
    end
    if active.mode == "pathlab" then
        local P = Nav.PathLab()
        if not P then return end
        local guard = 0
        while journey == active and guard <= #active.stops do
            local current = active.stops[active.index]
            if not current or not stopIsGated(current) or not stopAcceptanceMet(current) then return end
            -- A foreign or replaced PathLab goal must win; never write over it
            -- because a batched "replaced" event has not arrived yet.
            local state, goal = observeGoal(P)
            if state ~= "goal" then return end
            if goal.owner ~= OWNER or goal.id ~= active.goalID then return end
            local before = active.index
            advancePathlab(active, P, "accepted")
            if journey ~= active or active.index == before then return end
            guard = guard + 1
        end
    elseif active.mode == "pin" then
        local guard = 0
        while journey == active and guard <= #active.stops do
            local current = active.stops[active.index]
            if not current or not stopIsGated(current) or not stopAcceptanceMet(current) then return end
            local before = active.index
            advancePin(active, "accepted")
            if journey ~= active or active.index == before then return end
            guard = guard + 1
        end
    end
end

local function navigateRoute(owner, stops, options)
    if owner ~= OWNER then return nil, "owner" end
    if type(stops) ~= "table" or #stops == 0 or #stops > MAX_STOPS then return nil, "invalid stop" end
    local policy = normalizePolicy(type(options) == "table" and options.policy or nil)
    if not policy then return nil, "policy" end
    local P = Nav.PathLab()
    if P then
        ensureHooked(P)
        -- A replan calls NavigateRoute while our previous journey is still
        -- live. If the new first stop is the exact active stop and the actual
        -- observed goal is still our numeric goal for this session, reuse it
        -- instead of re-sending an identical goal.
        local previous = journey
        local previousStop = previous and previous.mode == "pathlab"
            and previous.stops[previous.index] or nil
        local id, why
        if policy ~= "free" and previousStop and sameStopTarget(previousStop, stops[1]) then
            local state, goal = observeGoal(P)
            if state == "goal" and goal.owner == OWNER and type(previous.goalID) == "number"
                and goal.id == previous.goalID then
                id = previous.goalID
            end
        end
        if not id then
            id, why = sendGoal(P, stops[1], policy)
            if not id then return nil, why or "refused" end
        end
        journey = { owner = OWNER, stops = stops, index = 1, goalID = id, startedAt = now(), mode = "pathlab" }
        lastEnded, lastEndedAt = nil, "none"
        ensureQuestFrame()
        notify({ started = true })
        return true, id
    end
    if not pinAvailable() then return nil, "guidance_unavailable" end
    if policy == "replan" then
        if not (journey and journey.mode == "pin") then return nil, "ownership" end
    elseif policy == "free" then
        if journey then return nil, "ownership" end
        local state = pinState()
        -- Pins carry no ownership token: only a provably free pin may start;
        -- any occupied pin belongs to the player and unreadable state fails closed.
        if state == "unknown" then return nil, "guidance_unavailable" end
        if state ~= "free" then
            return nil, "ownership"
        end
    end
    local previous = journey
    local previousStop = previous and previous.mode == "pin"
        and previous.stops[previous.index] or nil
    if not (previousStop and sameStopTarget(previousStop, stops[1])) then
        if not setPin(stops[1]) then return nil, "guidance_unavailable" end
    end
    journey = { owner = OWNER, stops = stops, index = 1, startedAt = now(), mode = "pin" }
    lastEnded, lastEndedAt = nil, "none"
    ensureQuestFrame()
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
    if journey then
        if journey.mode == "pathlab" then
            local state, goal = observeGoal(Nav.PathLab())
            if state == "unknown" then return nil, "loading" end
            if state ~= "goal" or goal.owner ~= OWNER or goal.id ~= journey.goalID then
                return nil, "none"
            end
        end
        if journey.stops[journey.index] then
            local stop = journey.stops[journey.index]
            return {
                index = journey.index, total = #journey.stops,
                map = stop.map or stop.z, x = stop.x, y = stop.y,
                title = stop.title, stop = stop,
            }
        end
    end
    if not guidanceAvailable() then return nil, "loading" end
    return nil, "none"
end

local function active()
    if journey then
        if journey.mode == "pin" then return true end
        local state, goal = observeGoal(Nav.PathLab())
        if state == "goal" then
            if goal.owner ~= nil and goal.owner ~= OWNER then return true end
            if goal.owner == OWNER and goal.id == journey.goalID then return true end
        end
        return false
    end
    local P = Nav.PathLab()
    if P then
        local state, goal = observeGoal(P)
        if state == "goal" and goal.owner ~= nil and goal.owner ~= OWNER then return true end
    end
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

-- Test/reset seam: drop the active journey without touching PathLab. Unhook
-- our PathLab callback when the build returned an unsubscribe handle so a
-- re-hook cannot stack duplicate callbacks.
function Nav.Reset()
    stopPinTicker()
    journey = nil
    lastEnded, lastEndedAt = nil, "none"
    if hookedOff then
        pcall(hookedOff)
        hookedOff = nil
        hookedPathlab = nil
    end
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
