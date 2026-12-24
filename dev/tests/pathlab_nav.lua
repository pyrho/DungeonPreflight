-- Nav facade: the own travel engine prices pairs, PathLab v3 drives the
-- journey goal by goal. Run: lua5.1 dev/tests/pathlab_nav.lua
local ns = {}
ns.ZoneName = function(z)
    return ({ [1] = "Zone One", [2] = "Zone Two", [3] = "Zone Three" })[z] or ("Zone " .. tostring(z))
end
local spot = { z = 1, x = 50, y = 50 }
ns.PlayerSpot = function() return spot end
local clock = 100
GetTime = function() return clock end
C_Map = { GetMapInfo = function(id) return { name = "Map " .. tostring(id) } end }

assert(loadfile("DungeonPreflight/Nav.lua"))("DungeonPreflight", ns)
local Nav = ns.Nav
local A = ns.API()
assert(A and A.version == 2 and A.minor >= 13 and A.Estimate and A.PlanRoute, "facade exposes the 2.x contract")

-- 1. Heuristic estimate (no SPF, no PathLab): 0-1 fractions, same zone vs cross zone.
local same = A.Estimate(1, 0.5, 0.5, 1, 0.5, 0.5)
assert(type(same) == "number" and same == 0, "same point costs 0")
local inZone = A.Estimate(1, 0.25, 0.5, 1, 0.75, 0.5)
assert(inZone == 120, "in-zone half-width costs half the zone width (" .. tostring(inZone) .. ")")
local cross = A.Estimate(1, 0.5, 0.5, 2, 0.5, 0.5)
assert(cross == 300, "cross-zone uses the flat flight guess (" .. tostring(cross) .. ")")
local bad, why = A.Estimate(1, 5, 0.5, 2, 0.5, 0.5)
assert(bad == nil and why == "invalid", "non-fraction coordinates are rejected with 'invalid'")
local fromPlayer = A.Estimate("player", nil, nil, 2, 0.5, 0.5)
assert(fromPlayer == 300, "player origin falls back to the player spot")
local savedSpot = spot
spot = nil
local loading, lwhy = A.Estimate("player", nil, nil, 2, 0.5, 0.5)
assert(loading == nil and lwhy == "loading", "player origin without a position reports loading")
spot = savedSpot
print("ok   heuristic estimate: 0-1 contract, same-zone vs cross-zone, player origin")

-- 2. No PathLab and no map pin support (no C_Map.SetUserWaypoint here):
--    PlanRoute synthesises one leg; NavigateRoute refuses; guidance disabled.
local legs
A.PlanRoute("DungeonPreflight", "player", { map = 2, x = 0.5, y = 0.5 }, function(route) legs = route end)
assert(legs and #legs.legs == 1 and legs.legs[1].mode == "flight", "cross-zone fallback leg is a flight")
assert(legs.legs[1].seconds == 300 and legs.legs[1].text:find("Zone Two", 1, true), "fallback leg carries time and zone")
assert(legs.legs[1].to and legs.legs[1].to.x == 50 and legs.legs[1].to.map == 2, "leg endpoints are percent coords")
local ok, reason = A.NavigateRoute("DungeonPreflight", { { map = 1, x = 0.5, y = 0.5 } })
assert(not ok and reason == "guidance_unavailable", "without PathLab or map pins a journey is refused")
assert(A.Guidance() == nil and select(2, A.Guidance()) == "disabled", "guidance reports disabled without PathLab or pins")
assert(A.Ended("DungeonPreflight") == nil and select(2, A.Ended("DungeonPreflight")) == "loading", "ended reports loading without PathLab or pins")
print("ok   no PathLab/no pins: fallback legs, refused journey, guidance/ended report it")


-- 2b. No PathLab but native map pins: journey sets a pin per stop and
--     advances when the player comes near the stop; cancel clears the pin.
CreateVector2D = function(x, y) return { x = x, y = y } end
local pin, pinWrites, pinCleared, tickerFn, tickerCancelled = nil, {}, 0, nil, false
C_Map.SetUserWaypoint = function(point)
    pin = { uiMapID = point.uiMapID, x = point.position.x, y = point.position.y }
    pinWrites[#pinWrites + 1] = pin
    return true
end
C_Map.ClearUserWaypoint = function() pin = nil; pinCleared = pinCleared + 1 end
C_Map.GetUserWaypoint = function() return pin end
C_Timer = { NewTicker = function(seconds, fn)
    tickerFn = fn
    return { Cancel = function() tickerCancelled = true end }
end }
assert(A.Guidance() == true, "guidance available via native pins without PathLab")
local pinStops = {
    { map = 1, x = 0.2, y = 0.2, title = "Pin One" },
    { map = 1, x = 0.6, y = 0.6, title = "Pin Two" },
}
local pinStarted = A.NavigateRoute("DungeonPreflight", pinStops)
assert(pinStarted and pin and pin.uiMapID == 1 and math.abs(pin.x - 0.2) < 0.0001, "first stop pinned")
assert(A.CurrentStop("DungeonPreflight").index == 1 and A.Active() == true, "pin journey is active")
assert(A.Journey() and A.Journey().mode == "pin", "journey reports pin mode")
-- far away: no advance
spot = { z = 1, x = 90, y = 90 }
tickerFn()
assert(A.CurrentStop("DungeonPreflight").index == 1 and #pinWrites == 1, "far player does not advance")
-- near stop one: pin moves to stop two
spot = { z = 1, x = 20.5, y = 20.2 }
tickerFn()
assert(A.CurrentStop("DungeonPreflight").index == 2, "near stop one advances")
assert(math.abs(pin.x - 0.6) < 0.0001 and pin.uiMapID == 1, "second stop pinned")
-- near stop two: journey ends arrived and the pin is cleared
spot = { z = 1, x = 60.2, y = 60.2 }
tickerFn()
assert(A.Active() == false and tickerCancelled, "last stop ends the journey and stops the ticker")
assert(pin == nil and pinCleared >= 1, "pin cleared at the end")
local pinEnded, pinEndedAt = A.Ended("DungeonPreflight")
assert(pinEnded == "arrived" and pinEndedAt == clock, "Ended reports arrived with its timestamp")
-- cancel mid-journey clears the pin and stops the ticker
tickerCancelled = false
C_Timer.NewTicker = function(seconds, fn)
    tickerFn = fn
    return { Cancel = function() tickerCancelled = true end }
end
assert(A.NavigateRoute("DungeonPreflight", pinStops) and pin ~= nil, "pin journey restarts")
tickerCancelled = false
assert(A.Cancel("DungeonPreflight") == true and pin == nil and tickerCancelled, "cancel clears the pin and ticker")
assert(A.Ended("DungeonPreflight") == "cancelled", "cancel is reported as cancelled")
spot = savedSpot
print("ok   no PathLab: native pin per stop, proximity advance, cancel clears pin")

-- 3. Own travel engine: Estimate and PlanRoute use Nav.TravelSeconds with
--    0-1 fractions; a nil answer falls back to the zone heuristic.
local ownCalls = {}
local realTravelSeconds = Nav.TravelSeconds
Nav.TravelSeconds = function(from, to)
    ownCalls[#ownCalls + 1] = { from = from, to = to }
    assert(from.z and from.x >= 0 and from.x <= 1 and from.y >= 0 and from.y <= 1, "engine from fractions")
    assert(to.z and to.x >= 0 and to.x <= 1 and to.y >= 0 and to.y <= 1, "engine to fractions")
    return 77
end
assert(A.Estimate(1, 0.1, 0.1, 2, 0.9, 0.9) == 77, "Estimate uses the own travel engine")
assert(A.Estimate("player", nil, nil, 2, 0.9, 0.9) == 77, "player origin uses the own engine too")
local playerFrom = ownCalls[#ownCalls].from
assert(playerFrom.z == 1 and math.abs(playerFrom.x - 0.5) < 0.011, "player origin converted from PlayerSpot percent")
legs = nil
A.PlanRoute("DungeonPreflight", { map = 1, x = 0.1, y = 0.1 }, { map = 2, x = 0.9, y = 0.9 },
    function(route) legs = route end)
assert(legs and #legs.legs == 1 and legs.legs[1].seconds == 77, "PlanRoute leg priced by the own engine")
Nav.TravelSeconds = function() return nil end
assert(A.Estimate(1, 0.5, 0.5, 2, 0.5, 0.5) == 300, "nil engine answer falls back to the heuristic")
Nav.TravelSeconds = realTravelSeconds
print("ok   own travel engine prices Estimate and PlanRoute, heuristic last resort")

-- 4. PathLab v3 journey: goals set one stop at a time, advancing on "arrived".
local goals, nextID, setCalls, cleared = {}, 0, {}, {}
local subscribers = {}
local lastGoal
PathlabAPI = {
    version = 3,
    SetGoal = function(map, x, y, title, options)
        nextID = nextID + 1
        local g = { id = nextID, map = map, x = x, y = y, title = title,
            owner = options and options.owner, hold = options and options.hold }
        goals[#goals + 1] = g
        setCalls[#setCalls + 1] = g
        lastGoal = g
        return true, g.id
    end,
    ClearGoal = function(id)
        cleared[#cleared + 1] = id
        if lastGoal and (id == nil or lastGoal.id == id) then lastGoal = nil end
    end,
    GetGoal = function() return lastGoal end,
    Subscribe = function(cb) subscribers[#subscribers + 1] = cb end,
}
local function emit(event, id)
    for _, cb in ipairs(subscribers) do cb(event, id) end
end
local stops = {
    { map = 1, x = 0.2, y = 0.3, title = "Stop One" },
    { map = 2, x = 0.4, y = 0.5, title = "Stop Two" },
    { map = 3, x = 0.6, y = 0.7, title = "Stop Three" },
}
local events = {}
A.Subscribe(function(changes) events[#events + 1] = changes end)
local started, goalID = A.NavigateRoute("DungeonPreflight", stops)
assert(started and #goals == 1, "starting the journey sets the first PathLab goal")
assert(goals[1].map == 1 and goals[1].x == 0.2 and goals[1].title == "Stop One"
    and goals[1].owner == "DungeonPreflight" and goals[1].hold == true, "goal carries stop, owner and hold")
local cur = A.CurrentStop("DungeonPreflight")
assert(cur and cur.index == 1 and cur.title == "Stop One", "CurrentStop reports the active stop")
assert(A.Active() == true, "Active while the journey runs")
assert(select(2, A.CurrentStop("DungeonPreflight")) == nil, "no failure reason while active")
clock = 130
emit("arrived", goalID)
assert(#goals == 2 and goals[2].map == 2, "arrival sets the next stop's goal")
assert(A.CurrentStop("DungeonPreflight").index == 2, "CurrentStop advances")
-- the replaced echo of our own previous goal must not end the journey
emit("replaced", goalID)
assert(A.Active() == true, "stale replaced echo for the old goal is ignored")
local secondID = goals[2].id
emit("arrived", secondID)
assert(#goals == 3 and goals[3].map == 3 and A.CurrentStop("DungeonPreflight").index == 3, "second arrival sets the third stop")
emit("arrived", goals[3].id)
assert(A.CurrentStop("DungeonPreflight") == nil and select(2, A.CurrentStop("DungeonPreflight")) == "none",
    "after the last arrival no stop is current")
local endedReason, endedAt = A.Ended("DungeonPreflight")
assert(endedReason == "arrived" and endedAt == 130, "Ended reports arrived with its timestamp")
assert(A.Active() == false, "no journey active after the last stop")
assert(lastGoal == nil, "the final goal is cleared")
local sawStart, sawAdvance, sawEnd = false, 0, false
for _, e in ipairs(events) do
    if e.started then sawStart = true end
    if e.advanced then sawAdvance = sawAdvance + #tostring(e.stop) end
    if e.ended then sawEnd = true end
end
assert(sawStart and sawEnd and sawAdvance > 0, "subscribers hear start, advance and end")
print("ok   PathLab journey chains goals on arrival and reports ownership")

-- 5. Cancel clears the goal and ended says cancelled; foreign owner counts as active.
started = A.NavigateRoute("DungeonPreflight", stops)
assert(started, "journey restarts")
local thirdGoalID = goals[#goals].id
assert(A.Cancel("DungeonPreflight") == true, "Cancel succeeds")
assert(cleared[#cleared] == thirdGoalID, "Cancel clears the current PathLab goal")
local cancelled, at = A.Ended("DungeonPreflight")
assert(cancelled == "cancelled" and at == 130, "ended reports cancelled")
emit("cleared", thirdGoalID)
assert(A.Ended("DungeonPreflight") == "cancelled", "the cleared echo after our own Cancel is ignored")
lastGoal = { id = 99, owner = "AnotherAddon" }
assert(A.Active() == true, "another addon's PathLab goal counts as someone else's journey")
assert(A.CurrentStop("DungeonPreflight") == nil, "a foreign goal is not our stop")
lastGoal = { id = 100, owner = nil }
assert(A.Active() == false, "a plain player goal is not a blocking journey")
print("ok   cancel, foreign ownership and player goals")

-- 6. External cleared/replaced of our live goal ends the journey honestly.
lastGoal = nil
assert(A.NavigateRoute("DungeonPreflight", stops), "journey restarts again")
local liveID = lastGoal.id
lastGoal = nil   -- PathLab dropped our goal
emit("cleared", liveID)
local whyEnded = A.Ended("DungeonPreflight")
assert(whyEnded == "cleared", "an external clear ends the journey as cleared")
print("ok   external clear ends the journey")

-- 7. PathLab fires its "replaced"/"cleared" events synchronously from inside
--    SetGoal/ClearGoal (PathLab 3.0.x). Our own goal swap must not be mistaken
--    for a foreign takeover: arrival advances without crashing, and a replan
--    re-send (NavigateRoute while the journey is live) updates the goal and
--    keeps the journey without an ended notification.
do
    Nav.Reset()
    local goals2, syncSubs, syncLast, nextSync = {}, {}, nil, 0
    local function syncEmit(event, id)
        for _, cb in ipairs(syncSubs) do cb(event, id) end
    end
    local onlyTrue = false
    PathlabAPI = {
        version = 3,
        SetGoal = function(map, x, y, title, options)
            local previous = syncLast
            nextSync = nextSync + 1
            local g = { id = nextSync, map = map, x = x, y = y, title = title,
                owner = options and options.owner, held = options and options.hold }
            goals2[#goals2 + 1] = g
            syncLast = g
            if previous then syncEmit("replaced", previous.id) end
            if onlyTrue then return true end
            return true, g.id
        end,
        ClearGoal = function(id)
            local g = syncLast
            if g and (id == nil or g.id == id) then
                syncLast = nil
                syncEmit("cleared", id or g.id)
            end
        end,
        GetGoal = function() return syncLast end,
        Subscribe = function(cb) syncSubs[#syncSubs + 1] = cb end,
    }
    local syncEvents = {}
    A.Subscribe(function(changes) syncEvents[#syncEvents + 1] = changes end)
    local s1 = {
        { map = 1, x = 0.2, y = 0.3, title = "Sync One" },
        { map = 2, x = 0.4, y = 0.5, title = "Sync Two" },
    }
    local okStart, firstID = A.NavigateRoute("DungeonPreflight", s1)
    assert(okStart and firstID == 1 and syncLast and syncLast.title == "Sync One",
        "sync PathLab: first goal set")
    local callOK, callErr = pcall(syncEmit, "arrived", firstID)
    assert(callOK, "synchronous replaced echo during arrival advance must not error: " .. tostring(callErr))
    local cur2 = A.CurrentStop("DungeonPreflight")
    assert(cur2 and cur2.index == 2 and cur2.title == "Sync Two" and syncLast.title == "Sync Two",
        "arrival advances past the synchronous replaced echo")
    local endedBefore = 0
    for _, e in ipairs(syncEvents) do if e.ended then endedBefore = endedBefore + 1 end end
    local newList = {
        { map = 1, x = 0.7, y = 0.7, title = "New One" },
        { map = 3, x = 0.8, y = 0.8, title = "New Two" },
    }
    local okRe, reID = A.NavigateRoute("DungeonPreflight", newList)
    assert(okRe and reID and syncLast.title == "New One", "re-send replaces the PathLab goal")
    local curNew = A.CurrentStop("DungeonPreflight")
    assert(curNew and curNew.index == 1 and curNew.title == "New One",
        "re-sent plan restarts at its first stop")
    local endedAfter = 0
    for _, e in ipairs(syncEvents) do if e.ended then endedAfter = endedAfter + 1 end end
    assert(endedAfter == endedBefore,
        "a plan update must not report the journey ended (owned goal replaced by our own SetGoal)")
    local whyNow, atNow = A.Ended("DungeonPreflight")
    assert(whyNow == nil and atNow == "none", "Ended stays clear after a replan re-send")
    assert(A.Active() == true, "journey stays active after a replan re-send")

    -- SetGoal answering only true: the id is recovered from GetGoal so arrival
    -- events still match and advance.
    onlyTrue = true
    Nav.Reset()
    local okT, idT = A.NavigateRoute("DungeonPreflight", s1)
    assert(okT and idT == syncLast.id, "SetGoal returning only true recovers the goal id from GetGoal")
    local arrivedOK = pcall(syncEmit, "arrived", idT)
    assert(arrivedOK and A.CurrentStop("DungeonPreflight").index == 2,
        "arrival advances with the recovered goal id")
    onlyTrue = false
end
print("ok   synchronous PathLab replaced/cleared echoes during SetGoal are ignored")
print("ok   Nav facade: heuristic fallback, own travel engine, PathLab goal chain")
