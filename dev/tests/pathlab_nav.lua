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

-- 8. Accepted-quest gating (PathLab v3 batched callbacks, event-driven).
do
    local frames, timers, pinTickerFn = {}, {}, nil
    local function advance(dt)
        local target = clock + dt
        for _ = 1, 10000 do
            local ix
            for i, t in ipairs(timers) do
                if t.at <= target and (not ix or t.at < timers[ix].at) then ix = i end
            end
            if not ix then clock = target; return end
            local t = table.remove(timers, ix)
            clock = t.at
            t.fn()
        end
        error("timer loop")
    end
    local function fire(e, ...)
        for _, f in ipairs(frames) do
            if f.events[e] and f.scripts.OnEvent then f.scripts.OnEvent(f, e, ...) end
        end
    end
    CreateFrame = function()
        local f = { events = {}, scripts = {} }
        function f:RegisterEvent(e) self.events[e] = true end
        function f:UnregisterEvent(e) self.events[e] = nil end
        function f:SetScript(k, v) self.scripts[k] = v end
        frames[#frames+1] = f
        return f
    end
    C_Timer = {
        After = function(delay, fn) timers[#timers+1] = { at = clock + delay, fn = fn } end,
        NewTicker = function(sec, fn)
            local t = { fn = fn, cancelled = false }
            pinTickerFn = function() if not t.cancelled then fn() end end
            return { Cancel = function() t.cancelled = true end }
        end,
    }
    local activeQ, doneQ = {}, {}
    local function questInfo(id)
        for _, q in ipairs(activeQ) do if q.questID == id then return q end end
    end
    C_QuestLog = {
        IsQuestFlaggedCompleted = function(id) return doneQ[id] == true end,
        GetNumQuestLogEntries = function() return #activeQ end,
        GetInfo = function(i) return activeQ[i] end,
        IsComplete = function(id) local q = questInfo(id); return q and q.isComplete == true or false end,
    }
    local function newPathlab()
        local P = { version = 3, goals = {}, setCalls = {}, clearCalls = {},
            subscribers = {}, current = nil, nextID = 0 }
        local function emit(ev, id)
            for _, cb in ipairs(P.subscribers) do cb(ev, id) end
        end
        function P.emitAfter(delay, ev, id)
            C_Timer.After(delay or 0, function() emit(ev, id) end)
        end
        function P.SetGoal(map, x, y, title, options)
            if type(options) ~= "table" then return false end
            if options.hold and not options.owner then return false end
            local previous = P.current
            if previous and previous.map == map and previous.x == x and previous.y == y
                and previous.owner == options.owner and previous.held == options.hold then
                previous.title = title
                P.setCalls[#P.setCalls+1] = { map = map, x = x, y = y, title = title,
                    owner = options.owner, held = options.hold, reused = previous.id }
                return true, previous.id
            end
            P.nextID = P.nextID + 1
            local g = { id = P.nextID, map = map, x = x, y = y, title = title,
                owner = options.owner, held = options.hold, state = "planning", seconds = 30 }
            P.current = g
            P.goals[#P.goals+1] = g
            P.setCalls[#P.setCalls+1] = { map = map, x = x, y = y, title = title,
                owner = options.owner, held = options.hold, id = g.id }
            if previous then P.emitAfter(0, "replaced", previous.id) end
            return true, g.id
        end
        function P.ClearGoal(id)
            local g = P.current
            if g and (id == nil or id == g.id) then
                P.current = nil
                P.clearCalls[#P.clearCalls+1] = id or g.id
                P.emitAfter(0, "cleared", id or g.id)
            end
        end
        function P.GetGoal() return P.current end
        function P.Subscribe(cb)
            P.subscribers[#P.subscribers+1] = cb
            return function()
                for i = #P.subscribers, 1, -1 do
                    if P.subscribers[i] == cb then table.remove(P.subscribers, i) end
                end
            end
        end
        function P.arrive(id)
            local g = P.current
            if g and (id == nil or id == g.id) then
                g.state = "arrived"
                g.seconds = 0
            end
            P.emitAfter(0, "arrived", id or (g and g.id))
        end
        return P
    end
    local function startJourney(stops)
        Nav.Reset()
        timers = {}
        activeQ, doneQ = {}, {}
        local P = newPathlab()
        PathlabAPI = P
        spot = { z = 1, x = 50, y = 50 }
        assert(A.NavigateRoute("DungeonPreflight", stops))
        advance(0.05)
        return P
    end
    local tagged = function()
        return {
            { map = 1, x = 0.2, y = 0.3, title = "Pick One", acceptIDs = { 501 } },
            { map = 2, x = 0.4, y = 0.5, title = "Pick Two", acceptIDs = { 502 } },
            { map = 3, x = 0.6, y = 0.7, title = "Pick Three", acceptIDs = { 503 } },
        }
    end

    -- 8a. Arrival alone waits; held goal stays arrived; accept advances; spam dedupes.
    local P = startJourney(tagged())
    local firstID = P.goals[1].id
    local cur = A.CurrentStop("DungeonPreflight")
    assert(cur and cur.index == 1 and cur.stop and cur.stop.acceptIDs and cur.stop.acceptIDs[1] == 501,
        "tagged stop exposes its acceptIDs to CurrentStop")
    P.arrive()
    advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 1 and #P.goals == 1,
        "arrival alone does not advance a tagged pickup stop")
    assert(P.current and P.current.state == "arrived" and P.current.held == true,
        "held PathLab goal stays at the arrived stop while waiting")
    activeQ = { { questID = 501, isComplete = false } }
    fire("QUEST_ACCEPTED")
    advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 2 and #P.goals == 2
        and P.current.map == 2, "QUEST_ACCEPTED advances a waiting pickup stop")
    assert(#P.setCalls == 2, "acceptance advance sets exactly one next goal")
    -- Duplicate/spam events must not send duplicate goals or skip stop 2.
    fire("QUEST_ACCEPTED"); fire("QUEST_LOG_UPDATE"); fire("QUEST_ACCEPTED")
    advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 2 and #P.goals == 2
        and #P.setCalls == 2, "repeated quest events do not duplicate goals or skip pending pickups")
    -- Delayed arrived for the superseded goal id must be ignored.
    P.emitAfter(0, "arrived", firstID)
    advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 2 and #P.goals == 2,
        "delayed arrived for the old goal id is ignored after acceptance advance")
    P.arrive()
    advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 2,
        "arrival at stop 2 still waits for its own pickup acceptance")
    activeQ = { { questID = 501 }, { questID = 502 } }
    fire("QUEST_ACCEPTED"); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 3 and P.current.map == 3,
        "second acceptance advances to stop 3")
    activeQ = { { questID = 501 }, { questID = 502 }, { questID = 503 } }
    fire("QUEST_ACCEPTED"); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight") == nil and A.Ended("DungeonPreflight") == "arrived"
        and P.current == nil, "last stop ends arrived and clears only after its quest is accepted")
    assert(#P.clearCalls == 1, "final held goal is cleared once")

    -- 8b. Acceptance before arrival/outside proximity advances immediately.
    P = startJourney(tagged())
    firstID = P.goals[1].id
    activeQ = { { questID = 501 } }
    fire("QUEST_ACCEPTED")
    advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 2 and #P.goals == 2
        and P.current.map == 2, "acceptance outside proximity advances without an arrived callback")
    P.emitAfter(0, "arrived", firstID)
    advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 2 and #P.goals == 2,
        "delayed old arrived after outside-proximity advancement is ignored")
    activeQ = { { questID = 501 }, { questID = 502 }, { questID = 503 } }
    fire("QUEST_ACCEPTED"); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight") == nil and P.current == nil,
        "acceptance can finish gated stops without any arrival events")

    -- 8c. Arrival-before-accept explicitly (delayed acceptance after arrived).
    P = startJourney(tagged())
    P.arrive(); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 1, "arrival-before-accept waits")
    activeQ = { { questID = 501 } }
    fire("QUEST_ACCEPTED"); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 2 and P.current.map == 2,
        "late acceptance after arrival advances")

    -- 8d. Grouped stop waits for ALL pickup IDs; partial events are inert.
    local grouped = {
        { map = 1, x = 0.2, y = 0.3, title = "Grouped", acceptIDs = { 601, 602 } },
        { map = 2, x = 0.4, y = 0.5, title = "After Group", acceptIDs = { 603 } },
    }
    P = startJourney(grouped)
    P.arrive(); advance(0.05)
    activeQ = { { questID = 601 } }
    fire("QUEST_ACCEPTED"); fire("QUEST_LOG_UPDATE"); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 1 and #P.goals == 1,
        "partial grouped acceptance waits for every pickup at the NPC")
    activeQ = { { questID = 601 }, { questID = 602 } }
    fire("QUEST_ACCEPTED"); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 2 and P.current.map == 2,
        "grouped stop advances only when all its pickups are accepted")

    -- 8e. Last stop waits for acceptance; single stop acceptance finishes without arrival.
    local single = { { map = 1, x = 0.2, y = 0.3, title = "Only", acceptIDs = { 701 } } }
    P = startJourney(single)
    P.arrive(); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 1 and A.Active() == true,
        "single tagged stop stays active after arrival before acceptance")
    activeQ = { { questID = 701 } }
    fire("QUEST_ACCEPTED"); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight") == nil and A.Ended("DungeonPreflight") == "arrived",
        "single tagged stop ends only after acceptance")
    P = startJourney(single)
    activeQ = { { questID = 701 } }
    fire("QUEST_ACCEPTED"); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight") == nil and A.Ended("DungeonPreflight") == "arrived",
        "single tagged stop accepted before arrival ends without an arrived callback")

    -- 8f. Legacy/untagged and hand-in/objective (empty acceptIDs) keep arrival advance.
    local legacyStops = {
        { map = 1, x = 0.2, y = 0.3, title = "Legacy Objective" },
        { map = 2, x = 0.4, y = 0.5, title = "Legacy Handin", acceptIDs = {} },
    }
    P = startJourney(legacyStops)
    P.arrive(); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 2 and P.current.map == 2,
        "untagged/objective stop advances on arrival (legacy semantics)")
    -- quest events must not advance a legacy hand-in stop
    activeQ = { { questID = 999 } }
    fire("QUEST_ACCEPTED"); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 2,
        "quest event does not move an untagged hand-in stop")
    P.arrive(); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight") == nil and A.Ended("DungeonPreflight") == "arrived",
        "empty acceptIDs hand-in stop advances on arrival (current semantics preserved)")
    -- Direct legacy stop without acceptIDs but with take substeps derives the gate.
    local derivedStops = {
        { map = 1, x = 0.2, y = 0.3, title = "Derived Gate",
            substeps = { { id = 1001, kind = "take", label = "take Derived" } } },
        { map = 2, x = 0.4, y = 0.5, title = "Derived Next" },
    }
    P = startJourney(derivedStops)
    P.arrive(); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 1,
        "take substeps without acceptIDs still gate arrival")
    activeQ = { { questID = 1001 } }
    fire("QUEST_ACCEPTED"); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 2 and P.current.map == 2,
        "derived take substep gate advances on acceptance")
    P = startJourney({ { map = 1, x = 0.2, y = 0.3, title = "Derived Handin",
        substeps = { { id = 1002, kind = "handin", label = "hand in Derived" } } } })
    P.arrive(); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight") == nil,
        "handin substeps never derive an acceptance gate")

    -- 8g. Invalid/secret IDs and hidden/unreadable entries fail closed.
    P = startJourney({ { map = 1, x = 0.2, y = 0.3, title = "Invalid", acceptIDs = { 801, "bad" } } })
    P.arrive(); advance(0.05)
    activeQ = { { questID = 801 } }
    fire("QUEST_ACCEPTED"); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 1 and #P.goals == 1,
        "invalid acceptIDs fail closed even when valid co-ids are accepted")
    local SECRET = setmetatable({}, { __tostring = function() return "secret" end })
    issecretvalue = function(v) return v == SECRET end
    P = startJourney({ { map = 1, x = 0.2, y = 0.3, title = "Secret", acceptIDs = { SECRET } } })
    P.arrive(); advance(0.05)
    activeQ = { { questID = 801 } }
    local okSecret = pcall(fire, "QUEST_ACCEPTED")
    advance(0.05)
    assert(okSecret and A.CurrentStop("DungeonPreflight").index == 1,
        "secret acceptID fails closed without error")
    P = startJourney({ { map = 1, x = 0.2, y = 0.3, title = "Hidden", acceptIDs = { 802 } } })
    P.arrive(); advance(0.05)
    activeQ = { { questID = 802, isHidden = true } }
    local okHidden = pcall(fire, "QUEST_ACCEPTED")
    advance(0.05)
    assert(okHidden and A.CurrentStop("DungeonPreflight").index == 1,
        "hidden quest log entry does not satisfy acceptance")
    P = startJourney({ { map = 1, x = 0.2, y = 0.3, title = "SecretEntry", acceptIDs = { 803 } } })
    P.arrive(); advance(0.05)
    activeQ = { { questID = SECRET, isHidden = false } }
    local okEntry = pcall(fire, "QUEST_ACCEPTED")
    advance(0.05)
    assert(okEntry and A.CurrentStop("DungeonPreflight").index == 1,
        "secret quest log fields fail closed without error")
    issecretvalue = nil
    local savedQLog = C_QuestLog
    C_QuestLog = nil
    local okMissing = pcall(fire, "QUEST_ACCEPTED")
    advance(0.05)
    assert(okMissing and A.CurrentStop("DungeonPreflight").index == 1,
        "missing C_QuestLog fails closed without error")
    C_QuestLog = savedQLog
    P = startJourney({ { map = 1, x = 0.2, y = 0.3, title = "PredicateThrow", acceptIDs = { 804 } } })
    P.arrive(); advance(0.05)
    activeQ = { { questID = 804 } }
    issecretvalue = function() error("secret predicate unavailable") end
    local okThrow = pcall(fire, "QUEST_ACCEPTED")
    advance(0.05)
    assert(okThrow and A.CurrentStop("DungeonPreflight").index == 1,
        "throwing secret predicate fails closed without error")
    issecretvalue = nil
    P = startJourney({ { map = 1, x = 0.2, y = 0.3, title = "MalformedArray",
        acceptIDs = { [1] = 805, extra = true } } })
    P.arrive(); advance(0.05)
    activeQ = { { questID = 805 } }
    local okMalformed = pcall(fire, "QUEST_ACCEPTED")
    advance(0.05)
    assert(okMalformed and A.CurrentStop("DungeonPreflight").index == 1,
        "non-array acceptIDs table fails closed")
    P = startJourney({ { map = 1, x = 0.2, y = 0.3, title = "MalformedType", acceptIDs = true } })
    P.arrive(); advance(0.05)
    activeQ = { { questID = 806 } }
    local okType = pcall(fire, "QUEST_ACCEPTED")
    advance(0.05)
    assert(okType and A.CurrentStop("DungeonPreflight").index == 1,
        "non-table acceptIDs fails closed")
    -- Concurrent acceptance events advance each already-accepted gated stop once.
    P = startJourney(tagged())
    activeQ = { { questID = 501 }, { questID = 502 }, { questID = 503 } }
    local okConcurrent = pcall(function()
        fire("QUEST_ACCEPTED")
        fire("QUEST_ACCEPTED")
        fire("QUEST_LOG_UPDATE")
    end)
    advance(0.05)
    assert(okConcurrent and A.CurrentStop("DungeonPreflight") == nil
        and A.Ended("DungeonPreflight") == "arrived" and #P.goals == 3 and #P.setCalls == 3,
        "concurrent acceptance events advance consecutive gated stops once without duplicates")

    -- 8h. Replan re-sending the same current stop reuses its goal (no duplicate SetGoal).
    P = startJourney(tagged())
    activeQ = { { questID = 501 } }
    fire("QUEST_ACCEPTED"); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 2 and #P.setCalls == 2,
        "acceptance advance set stop 2 goal")
    local goal2 = P.current.id
    local callsBeforeReplan = #P.setCalls
    local replanSame = {
        { map = 2, x = 0.4, y = 0.5, title = "Pick Two", acceptIDs = { 502 } },
        { map = 3, x = 0.6, y = 0.7, title = "Pick Three", acceptIDs = { 503 } },
    }
    assert(A.NavigateRoute("DungeonPreflight", replanSame))
    advance(0.05)
    assert(#P.setCalls == callsBeforeReplan and P.current.id == goal2,
        "replan whose first stop is the current stop does not duplicate the PathLab goal")
    local curRe = A.CurrentStop("DungeonPreflight")
    assert(curRe and curRe.index == 1 and curRe.title == "Pick Two",
        "reused replan goal reports the new plan's stop 1")
    P.emitAfter(0, "arrived", goal2)
    advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 1,
        "arrival at reused held goal waits for pickup acceptance")

    -- 8i. Cancel while waiting; external foreign takeover; batched replace echo.
    P = startJourney(tagged())
    P.arrive(); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 1, "waiting before cancel")
    assert(A.Cancel("DungeonPreflight") == true)
    advance(0.05)
    assert(A.CurrentStop("DungeonPreflight") == nil and A.Ended("DungeonPreflight") == "cancelled"
        and P.current == nil and #P.clearCalls == 1, "cancel clears the held goal and reports cancelled")
    activeQ = { { questID = 501 } }
    local callsAfterCancel = #P.setCalls
    fire("QUEST_ACCEPTED"); advance(0.05)
    assert(#P.setCalls == callsAfterCancel and A.CurrentStop("DungeonPreflight") == nil,
        "later acceptance cannot resurrect a cancelled journey")
    P = startJourney(tagged())
    P.arrive(); advance(0.05)
    local ownID = P.current.id
    P.current = { id = 900, owner = "AnotherAddon", map = 9, x = 0.5, y = 0.5, held = false, state = "route" }
    activeQ = { { questID = 501 } }
    local callsBeforeForeign = #P.setCalls
    fire("QUEST_ACCEPTED"); advance(0.05)
    assert(#P.setCalls == callsBeforeForeign and P.current.owner == "AnotherAddon"
        and A.CurrentStop("DungeonPreflight") == nil and A.Active() == true,
        "foreign PathLab goal is not exposed as our CurrentStop or overwritten by an acceptance event")
    P.emitAfter(0, "replaced", ownID)
    advance(0.05)
    assert(A.CurrentStop("DungeonPreflight") == nil and A.Ended("DungeonPreflight") == "replaced",
        "batched replaced echo after foreign takeover ends our journey honestly")

    -- 8j. Pin mode: proximity alone waits; acceptance outside proximity advances; legacy still advances.
    Nav.Reset()
    PathlabAPI = nil
    C_Timer = {
        After = function(delay, fn) timers[#timers+1] = { at = clock + delay, fn = fn } end,
        NewTicker = function(sec, fn)
            local t = { fn = fn, cancelled = false }
            pinTickerFn = function() if not t.cancelled then fn() end end
            return { Cancel = function() t.cancelled = true end }
        end,
    }
    local spotPin
    C_Map.SetUserWaypoint = function(point)
        spotPin = { uiMapID = point.uiMapID, x = point.position.x, y = point.position.y }
        return true
    end
    C_Map.ClearUserWaypoint = function() spotPin = nil end
    C_Map.GetUserWaypoint = function() return spotPin end
    CreateVector2D = function(x, y) return { x = x, y = y } end
    activeQ, doneQ = {}, {}
    local pinStops = {
        { map = 1, x = 0.2, y = 0.2, title = "Pin Gated", acceptIDs = { 901 } },
        { map = 2, x = 0.6, y = 0.6, title = "Pin Legacy" },
    }
    assert(A.NavigateRoute("DungeonPreflight", pinStops))
    assert(A.CurrentStop("DungeonPreflight").index == 1 and spotPin.uiMapID == 1, "gated pin journey starts")
    spot = { z = 1, x = 20.5, y = 20.2 }
    pinTickerFn()
    assert(A.CurrentStop("DungeonPreflight").index == 1 and spotPin.uiMapID == 1,
        "pin proximity alone does not advance a gated pickup stop")
    spot = { z = 3, x = 90, y = 90 }  -- far away / outside proximity
    activeQ = { { questID = 901 } }
    fire("QUEST_ACCEPTED"); advance(0.05)
    assert(A.CurrentStop("DungeonPreflight").index == 2 and spotPin.uiMapID == 2,
        "pin journey advances on acceptance outside proximity")
    -- Legacy untagged second stop still advances on proximity/arrival.
    spot = { z = 2, x = 60.2, y = 60.2 }
    pinTickerFn()
    assert(A.CurrentStop("DungeonPreflight") == nil and A.Ended("DungeonPreflight") == "arrived",
        "legacy untagged pin stop still advances on proximity")
    print("ok   accepted-quest gating: PathLab batched events, pin mode, mixed stops, invalid/secret/hidden, cancel/replan")
end

-- 9. Ownership boundary: explicit dispatch policy, observed goal identity,
--    fail-closed free/replan dispatch, no false clearing, hint-only callbacks.
do
    local function newP(initial)
        local P = { version = 3, goals = {}, nextID = 0, current = initial, writes = 0,
            clearCalls = 0, clearArgs = {}, subs = {} }
        function P.SetGoal(map, x, y, title, opts)
            P.writes = P.writes + 1
            if type(opts) ~= "table" then return false end
            local prev = P.current
            if prev and prev.map == map and prev.x == x and prev.y == y
                and prev.owner == opts.owner and prev.held == opts.hold then
                prev.title = title
                return true, prev.id
            end
            P.nextID = P.nextID + 1
            local g = { id = P.nextID, map = map, x = x, y = y, title = title,
                owner = opts.owner, held = opts.hold, state = "route" }
            P.current = g
            P.goals[#P.goals + 1] = g
            return true, g.id
        end
        function P.ClearGoal(id)
            P.clearCalls = P.clearCalls + 1
            P.clearArgs[#P.clearArgs + 1] = id
            local useful = type(id) == "number" and id or nil
            if P.current and (useful == nil or P.current.id == useful) then P.current = nil end
        end
        function P.GetGoal()
            if P.throw then error("unreadable goal") end
            return P.current
        end
        function P.Subscribe(cb)
            P.subs[#P.subs + 1] = cb
            return function()
                for i = #P.subs, 1, -1 do if P.subs[i] == cb then table.remove(P.subs, i) end end
            end
        end
        function P.emit(ev, id)
            local copy = {}
            for i, cb in ipairs(P.subs) do copy[i] = cb end
            for _, cb in ipairs(copy) do cb(ev, id) end
        end
        return P
    end
    local OWNER = "DungeonPreflight"
    local stops = {
        { map = 1, x = 0.2, y = 0.3, title = "One" },
        { map = 1, x = 0.4, y = 0.5, title = "Two" },
    }
    local function fresh(initial)
        Nav.Reset()
        local P = newP(initial)
        PathlabAPI = P
        return P, A
    end

    local P = fresh({ id = 90, owner = "AnotherAddon", map = 3, x = 0.5, y = 0.5 })
    local ok, why = A.NavigateRoute(OWNER, stops, { policy = "manual" })
    assert(ok and P.current.owner == OWNER and type(P.current.id) == "number",
        "manual explicit Go may take over a foreign PathLab goal")

    -- free (active in-session automatic watch with no own stop yet) only
    -- accepts an observed empty goal; it never adopts a restored goal.
    P = fresh({ id = 91, owner = "AnotherAddon", map = 3, x = 0.5, y = 0.5 })
    local foreign = P.current
    ok, why = A.NavigateRoute(OWNER, stops, { policy = "free" })
    assert(not ok and why == "ownership" and P.writes == 0 and P.current == foreign,
        "free refuses a foreign goal at dispatch")
    P = fresh({ id = 92 })
    ok = A.NavigateRoute(OWNER, stops, { policy = "free" })
    assert(not ok and P.writes == 0 and P.current.id == 92,
        "free refuses an ownerless goal at dispatch")
    P = fresh({ id = 93, owner = OWNER, map = 3, x = 0.5, y = 0.5 })
    ok = A.NavigateRoute(OWNER, stops, { policy = "free" })
    assert(not ok and P.writes == 0 and P.current.id == 93,
        "free refuses a same-owner goal not owned by this session (no adoption)")
    P = fresh()
    P.throw = true
    ok = A.NavigateRoute(OWNER, stops, { policy = "free" })
    assert(not ok and P.writes == 0, "throwing GetGoal blocks free dispatch")
    P = fresh()
    local startedFree, freeID = A.NavigateRoute(OWNER, stops, { policy = "free" })
    assert(startedFree and type(freeID) == "number" and P.writes == 1 and P.current.id == freeID,
        "free starts an empty goal and validates its post-return identity")
    P = fresh()
    ok, why = A.NavigateRoute(OWNER, stops, { policy = "resume" })
    assert(not ok and why == "policy" and P.writes == 0,
        "removed resume policy is rejected")
    P = fresh()
    ok, why = A.NavigateRoute(OWNER, stops, { policy = "auto-start" })
    assert(not ok and why == "policy" and P.writes == 0,
        "removed auto-start alias is rejected")

    -- replan (auto-replace) only replaces the exact observed own session goal.
    P = fresh()
    ok = A.NavigateRoute(OWNER, stops, { policy = "replan" })
    assert(not ok and P.writes == 0 and P.current == nil,
        "replan cannot acquire an empty goal")
    P = fresh()
    local startedOK, sid = A.NavigateRoute(OWNER, stops, { policy = "manual" })
    assert(startedOK and type(sid) == "number")
    local foreignGoal = { id = 900, owner = "AnotherAddon", map = 3, x = 0.5, y = 0.5 }
    P.current = foreignGoal
    local writes = P.writes
    ok = A.NavigateRoute(OWNER, stops, { policy = "replan" })
    assert(not ok and P.writes == writes and P.current == foreignGoal,
        "replan refuses a foreign goal even while a stale journey exists")
    local ownerless = { id = 901 }
    P.current = ownerless
    ok = A.NavigateRoute(OWNER, stops, { policy = "replan" })
    assert(not ok and P.writes == writes and P.current == ownerless,
        "replan refuses an ownerless goal")
    local sameOwner = { id = 902, owner = OWNER, map = 3, x = 0.5, y = 0.5 }
    P.current = sameOwner
    ok = A.NavigateRoute(OWNER, stops, { policy = "replan" })
    assert(not ok and P.writes == writes and P.current == sameOwner,
        "replan refuses a same-owner goal whose numeric id is not this session")
    P.current = { id = sid, owner = OWNER, map = 1, x = 0.2, y = 0.3, title = "One", held = true }
    ok = A.NavigateRoute(OWNER, stops, { policy = "auto-replace" })
    assert(ok and P.writes == writes, "replan reuses the exact observed matching goal")
    ok = A.NavigateRoute(OWNER, { { map = 2, x = 0.7, y = 0.8, title = "Other" } }, { policy = "replan" })
    assert(ok and P.writes == writes + 1 and P.current.owner == OWNER,
        "replan may replace the exact observed own session goal")
    P.emit("arrived", sid) -- stale arrival for the replaced goal id is a hint only
    assert(P.current.owner == OWNER, "stale arrival for a superseded id changes nothing")

    -- Stale arrival with a foreign current goal never advances or clears.
    P = fresh()
    local ownID = assert(A.NavigateRoute(OWNER, stops, { policy = "manual" }))
    local foreignNow = { id = 910, owner = "AnotherAddon", map = 3, x = 0.5, y = 0.5 }
    P.current = foreignNow
    writes = P.writes
    P.emit("arrived", ownID)
    assert(P.current == foreignNow and P.writes == writes and P.clearCalls == 0,
        "stale arrival with a foreign actual goal does not overwrite or clear it")
    assert(A.CurrentStop(OWNER) == nil and A.Active() == true,
        "CurrentStop does not expose a stale own stop over a foreign goal")

    -- Cancel and final clear never pass nil/true or clear a foreign goal.
    P = fresh()
    local origSet = P.SetGoal
    P.SetGoal = function(...) origSet(...); return true end
    local origGet = P.GetGoal
    P.GetGoal = function() return nil end
    ok = A.NavigateRoute(OWNER, stops, { policy = "manual" })
    assert(not ok, "navigation cannot claim success without a validated numeric identity")
    P.GetGoal = origGet
    local keptForeign = { id = 911, owner = "AnotherAddon", map = 3, x = 0.5, y = 0.5 }
    P.current = keptForeign
    A.Cancel(OWNER)
    assert(P.current == keptForeign and P.clearCalls == 0,
        "cancel cannot clear a foreign goal after an unknown identity")
    P = fresh()
    local cancelOK, cancelID = A.NavigateRoute(OWNER, stops, { policy = "manual" })
    assert(cancelOK and type(cancelID) == "number")
    A.Cancel(OWNER)
    assert(P.clearCalls == 1 and P.clearArgs[1] == cancelID and type(P.clearArgs[1]) == "number"
        and P.current == nil, "cancel clears exactly its own numeric goal id")
    P = fresh()
    assert(A.NavigateRoute(OWNER, { { map = 1, x = 0.2, y = 0.3, title = "Only" } }, { policy = "manual" }))
    local onlyID = P.current.id
    P.emit("arrived", onlyID)
    assert(A.Ended(OWNER) == "arrived" and P.clearCalls == 1
        and P.clearArgs[1] == onlyID and type(P.clearArgs[1]) == "number",
        "finishing a journey clears its own numeric goal id only")

    -- Reentrant foreign takeover during SetGoal must not be reported as success.
    P = fresh()
    local realSet = P.SetGoal
    P.SetGoal = function(m, x, y, t, o)
        local sent, id = realSet(m, x, y, t, o)
        P.current = { id = 912, owner = "AnotherAddon", map = 3, x = 0.5, y = 0.5 }
        return sent, id
    end
    ok = A.NavigateRoute(OWNER, stops, { policy = "manual" })
    assert(not ok and P.current.id == 912 and P.current.owner == "AnotherAddon"
        and A.CurrentStop(OWNER) == nil,
        "reentrant foreign takeover during SetGoal fails closed and is not overwritten")

    -- Nav.Reset unsubscribes the old PathLab callback before re-hooking.
    P = fresh()
    Nav.PathLab()
    local subsBefore = #P.subs
    Nav.Reset()
    PathlabAPI = P
    Nav.PathLab(); Nav.PathLab()
    assert(#P.subs == subsBefore, "Nav.Reset unsubscribes the old PathLab callback before re-hooking")
    local goalNotes = 0
    A.Subscribe(function(changes) if changes.goal_event then goalNotes = goalNotes + 1 end end)
    P.emit("route", 900)
    assert(goalNotes == 0, "foreign PathLab events no longer emit a resume goal_event hook")
    Nav.Reset(); PathlabAPI = nil
    print("ok   ownership boundary: explicit policy, observed goal identity, no false clearing, reset dedupe")
end

-- 10. Canonical pickup gate: malformed substeps, repeatable active-log gates,
--     throwing/missing quest-log APIs fail closed; arrival clears numeric only.
do
    local activeQ, doneQ = {}, {}
    local function installLog(act, dne)
        activeQ, doneQ = act or {}, dne or {}
        C_QuestLog = {
            IsQuestFlaggedCompleted = function(id) return doneQ[id] == true end,
            GetNumQuestLogEntries = function() return #activeQ end,
            GetInfo = function(i) return activeQ[i] end,
            IsComplete = function(id)
                for _, q in ipairs(activeQ) do if q.questID == id then return q.isComplete == true end end
                return false
            end,
        }
    end
    C_Timer = { After = function() end }
    local function newP()
        local P = { version = 3, nextID = 0, current = nil, clearCalls = 0, clearArgs = {}, subs = {} }
        function P.SetGoal(map, x, y, title, opts)
            P.nextID = P.nextID + 1
            P.current = { id = P.nextID, map = map, x = x, y = y, title = title,
                owner = opts.owner, held = opts.hold, state = "route" }
            return true, P.nextID
        end
        function P.ClearGoal(id)
            P.clearCalls = P.clearCalls + 1
            P.clearArgs[#P.clearArgs + 1] = id
            local useful = type(id) == "number" and id or nil
            if P.current and (useful == nil or P.current.id == useful) then P.current = nil end
        end
        function P.GetGoal() return P.current end
        function P.Subscribe(cb) P.subs[#P.subs + 1] = cb; return function() end end
        function P.arrive()
            if P.current then P.current.state = "arrived" end
            for _, cb in ipairs(P.subs) do cb("arrived", P.current and P.current.id) end
        end
        return P
    end
    local OWNER = "DungeonPreflight"
    local function startGate(stopList)
        Nav.Reset()
        local P = newP()
        PathlabAPI = P
        assert(A.NavigateRoute(OWNER, stopList, { policy = "manual" }))
        return P
    end
    local function twoStop(first)
        return { first, { map = 2, x = 0.4, y = 0.5, title = "Next" } }
    end

    installLog()
    local P = startGate(twoStop({ map = 1, x = 0.2, y = 0.3, title = "NonArray", substeps = { foo = "bad" } }))
    P.arrive()
    assert(A.CurrentStop(OWNER).index == 1, "non-array substeps fail closed instead of dropping the gate")
    installLog({ { questID = 701, isComplete = false } })
    Nav.OnQuestEvent("QUEST_ACCEPTED")
    assert(A.CurrentStop(OWNER).index == 1, "quest event cannot bypass a malformed substep gate")

    installLog()
    P = startGate(twoStop({ map = 1, x = 0.2, y = 0.3, title = "Garbage", substeps = { "garbage" } }))
    P.arrive()
    assert(A.CurrentStop(OWNER).index == 1, "non-table substep entries fail closed")
    installLog({ { questID = 702, isComplete = false } })
    Nav.OnQuestEvent("QUEST_ACCEPTED")
    assert(A.CurrentStop(OWNER).index == 1, "quest event cannot bypass a garbage substep gate")

    installLog()
    P = startGate(twoStop({ map = 1, x = 0.2, y = 0.3, title = "ExtraKey",
        substeps = { { id = 703, kind = "take", label = "take Extra" }, extra = true } }))
    P.arrive()
    assert(A.CurrentStop(OWNER).index == 1, "non-array substeps with extra keys fail closed")

    -- Repeatable quests require a current active log entry, not a historical flag.
    installLog({}, { [801] = true })
    P = startGate(twoStop({ map = 1, x = 0.2, y = 0.3, title = "Repeatable",
        acceptIDs = { 801 }, activeAcceptIDs = { 801 } }))
    P.arrive()
    assert(A.CurrentStop(OWNER).index == 1, "historical completion flag does not satisfy a repeatable pickup")
    Nav.OnQuestEvent("QUEST_ACCEPTED")
    assert(A.CurrentStop(OWNER).index == 1, "quest event does not satisfy a repeatable pickup without active log entry")
    installLog({ { questID = 801, isComplete = false } }, { [801] = true })
    Nav.OnQuestEvent("QUEST_ACCEPTED")
    assert(A.CurrentStop(OWNER).index == 2, "active repeatable quest in the log satisfies the pickup gate")

    installLog({}, { [802] = true })
    P = startGate(twoStop({ map = 1, x = 0.2, y = 0.3, title = "BadActive",
        acceptIDs = { 802 }, activeAcceptIDs = { 999 } }))
    P.arrive()
    assert(A.CurrentStop(OWNER).index == 1, "activeAcceptIDs outside acceptIDs fail closed")
    installLog({ { questID = 802, isComplete = false } }, { [802] = true })
    Nav.OnQuestEvent("QUEST_ACCEPTED")
    assert(A.CurrentStop(OWNER).index == 1, "malformed activeAcceptIDs stays fail-closed")

    installLog()
    P = startGate(twoStop({ map = 1, x = 0.2, y = 0.3, title = "ThrowingInfo", acceptIDs = { 803 } }))
    P.arrive()
    local savedInfo = C_QuestLog.GetInfo
    C_QuestLog.GetInfo = function() error("quest log read failed") end
    local okErr = pcall(Nav.OnQuestEvent, "QUEST_ACCEPTED")
    assert(okErr and A.CurrentStop(OWNER).index == 1, "throwing GetInfo fails closed without error")
    C_QuestLog.GetInfo = savedInfo
    installLog({ { questID = 803, isComplete = false } })
    Nav.OnQuestEvent("QUEST_ACCEPTED")
    assert(A.CurrentStop(OWNER).index == 2, "readable quest log advances after restoration")

    installLog()
    P = startGate(twoStop({ map = 1, x = 0.2, y = 0.3, title = "ThrowingCount", acceptIDs = { 804 } }))
    P.arrive()
    local savedCount = C_QuestLog.GetNumQuestLogEntries
    C_QuestLog.GetNumQuestLogEntries = function() error("count failed") end
    okErr = pcall(Nav.OnQuestEvent, "QUEST_ACCEPTED")
    assert(okErr and A.CurrentStop(OWNER).index == 1, "throwing log count fails closed without error")
    C_QuestLog.GetNumQuestLogEntries = savedCount
    installLog({ { questID = 804, isComplete = false } })
    Nav.OnQuestEvent("QUEST_ACCEPTED")
    assert(A.CurrentStop(OWNER).index == 2, "count recovery advances once readable")

    installLog()
    P = startGate(twoStop({ map = 1, x = 0.2, y = 0.3, title = "ThrowingFlag", acceptIDs = { 805 } }))
    P.arrive()
    C_QuestLog.IsQuestFlaggedCompleted = function() error("flag failed") end
    okErr = pcall(Nav.OnQuestEvent, "QUEST_ACCEPTED")
    assert(okErr and A.CurrentStop(OWNER).index == 1, "throwing completion flag fails closed without error")

    C_QuestLog = { IsQuestFlaggedCompleted = function() return true end }
    P = startGate(twoStop({ map = 1, x = 0.2, y = 0.3, title = "MissingLogAPI", acceptIDs = { 806 } }))
    local okArrive = pcall(P.arrive)
    assert(okArrive and A.CurrentStop(OWNER).index == 1,
        "missing quest log entry APIs fail closed even when the completion flag is true")

    installLog()
    P = startGate({ { map = 1, x = 0.2, y = 0.3, title = "LegacyClear" } })
    local legacyID = P.current.id
    P.arrive()
    assert(A.Ended(OWNER) == "arrived" and P.clearCalls == 1
        and P.clearArgs[1] == legacyID and type(P.clearArgs[1]) == "number",
        "legacy arrival clear passes the numeric owned goal id")

    -- Advancing to the NEXT stop (quest acceptance or arrival) can fail to
    -- confirm our own goal for reasons that are not a foreign takeover: an
    -- unreadable PathLab read, an empty observed goal, or our own owner tag
    -- on a numeric id we don't recognise. Only a *confirmed different owner*
    -- is reported as "replaced" (a real hijack); everything else is "lost",
    -- so AutoReplan's message never falsely accuses another addon.
    installLog()
    P = startGate(twoStop({ map = 1, x = 0.2, y = 0.3, title = "First", acceptIDs = { 810 } }))
    P.arrive()
    assert(A.CurrentStop(OWNER).index == 1, "arrived and waiting on the gate")
    installLog({ { questID = 810, isComplete = false } })
    -- The acceptance handler's own pre-check (first read) still confirms our
    -- current goal; only the *second* read, inside the advance-to-next-stop
    -- attempt itself, goes unreadable. Nothing else runs between these two
    -- reads, so this is the only way a transient read failure can reach
    -- advancePathlab's own ownership check through the real call chain.
    local savedGetGoal = P.GetGoal
    local reads = 0
    P.GetGoal = function()
        reads = reads + 1
        if reads == 1 then return savedGetGoal() end
        error("transient PathLab read failure")
    end
    local okErr = pcall(Nav.OnQuestEvent, "QUEST_ACCEPTED")
    assert(okErr, "an unreadable goal during an automatic advance never throws")
    assert(A.Ended(OWNER) == "lost",
        "an unreadable observed goal during an automatic advance is lost, not a reported hijack")
    P.GetGoal = savedGetGoal

    -- Same two-read shape: the acceptance handler's own pre-check passes on
    -- the real current goal; only the second read, inside the advance
    -- attempt, observes the perturbed state.
    local function advanceWithSecondRead(acceptID, perturbed)
        installLog()
        local P2 = startGate(twoStop({ map = 1, x = 0.2, y = 0.3, title = "First", acceptIDs = { acceptID } }))
        P2.arrive()
        assert(A.CurrentStop(OWNER).index == 1, "arrived and waiting on the gate")
        installLog({ { questID = acceptID, isComplete = false } })
        local real = P2.GetGoal
        local n = 0
        P2.GetGoal = function()
            n = n + 1
            if n == 1 then return real() end
            return perturbed
        end
        local ok2 = pcall(Nav.OnQuestEvent, "QUEST_ACCEPTED")
        return ok2, A.Ended(OWNER)
    end

    local ok2, endedAs = advanceWithSecondRead(811, nil) -- empty: PathLab briefly reports no goal at all
    assert(ok2 and endedAs == "lost",
        "an empty observed goal during an automatic advance is lost, not a reported hijack")

    ok2, endedAs = advanceWithSecondRead(812, { id = 950 }) -- same numeric shape, no owner: ambiguous, not confirmed foreign
    assert(ok2 and endedAs == "lost",
        "an ownerless observed goal during an automatic advance is lost, not a reported hijack")

    ok2, endedAs = advanceWithSecondRead(813, { id = 999, owner = "AnotherAddon", map = 9, x = 0.1, y = 0.1 })
    assert(ok2 and endedAs == "replaced",
        "a confirmed different owner during an automatic advance is still reported as replaced")

    Nav.Reset(); PathlabAPI = nil
    print("ok   canonical pickup gate: malformed substeps, repeatable active gate, throwing/missing APIs fail closed")
end

-- 11. Native pin journeys obey the same dispatch policies: manual takeover,
--     replan only over the active own pin journey, free only with a free pin.
do
    Nav.Reset(); PathlabAPI = nil
    local waypoint, pinCalls = nil, 0
    C_Map = {
        GetMapInfo = function(id) return { name = "Map " .. tostring(id) } end,
        SetUserWaypoint = function(point)
            pinCalls = pinCalls + 1
            waypoint = { uiMapID = point.uiMapID, x = point.position.x, y = point.position.y }
            return true
        end,
        ClearUserWaypoint = function() waypoint = nil end,
        GetUserWaypoint = function() return waypoint end,
    }
    CreateVector2D = function(x, y) return { x = x, y = y } end
    C_Timer = {
        After = function() end,
        NewTicker = function() return { Cancel = function() end } end,
    }
    local OWNER = "DungeonPreflight"
    local pinStops = {
        { map = 1, x = 0.2, y = 0.3, title = "Pin One" },
        { map = 1, x = 0.4, y = 0.5, title = "Pin Two" },
    }
    assert(A.NavigateRoute(OWNER, pinStops, { policy = "free" }), "free starts a free native pin goal")
    local beforeReplan = pinCalls
    assert(A.NavigateRoute(OWNER, { { map = 1, x = 0.6, y = 0.6, title = "Pin Replan" } }, { policy = "replan" }),
        "replan may replace the active own pin journey")
    assert(pinCalls == beforeReplan + 1, "active pin replan set one pin")
    assert(not A.NavigateRoute(OWNER, pinStops, { policy = "free" }),
        "free refuses while a native pin already exists")
    -- A manual Go may take over the existing pin goal.
    assert(A.NavigateRoute(OWNER, pinStops, { policy = "manual" }), "manual Go may take over a native pin")
    A.Cancel(OWNER)
    assert(waypoint == nil, "cancel clears the own native pin")
    assert(A.NavigateRoute(OWNER, pinStops, { policy = "free" }), "free is allowed once the pin is free")
    A.Cancel(OWNER)
    local savedGet = C_Map.GetUserWaypoint
    C_Map.GetUserWaypoint = nil
    local freeOK, freeWhy = A.NavigateRoute(OWNER, pinStops, { policy = "free" })
    assert(not freeOK and freeWhy == "guidance_unavailable",
        "free fails closed when the client pin state cannot be inspected")
    C_Map.GetUserWaypoint = savedGet
    Nav.Reset()
    print("ok   native pin dispatch policy: manual takeover, own-pin replan, free-pin start, fail-closed unknown")
end

-- 12. Removed reload adoption: Nav has no resume/adoption policy, CanDispatch
--     or GoalIdentity seam. A PathLab goal restored by PathLab itself (our
--     owner tag, foreign, ownerless, same-owner, Follow source, unreadable) is
--     never adopted, replaced or cleared by free dispatch; manual Go may
--     intentionally take over any readable goal. Native pins have no
--     ownership token: free only starts on a provably free pin and leaves any
--     occupied/unreadable pin untouched; manual Go takes over an existing pin.
do
    Nav.Reset(); PathlabAPI = nil
    local OWNER = "DungeonPreflight"
    assert(A.CanDispatch == nil and A.GoalIdentity == nil,
        "removed resume seams CanDispatch/GoalIdentity are gone")
    local stops = {
        { map = 1, x = 0.2, y = 0.3, title = "One" },
        { map = 1, x = 0.4, y = 0.5, title = "Two" },
    }
    local function newP(initial)
        local P = { version = 3, current = initial, nextID = 500, writes = 0, clearCalls = 0, subs = {} }
        function P.SetGoal(map, x, y, title, opts)
            P.writes = P.writes + 1
            local prev = P.current
            if prev and prev.source == nil and prev.map == map and math.abs(prev.x - x) <= 0.017
                and math.abs(prev.y - y) <= 0.017 and prev.owner == opts.owner
                and (prev.held and true or nil) == (opts.hold and true or nil) then
                prev.title = title
                return true, prev.id
            end
            P.nextID = P.nextID + 1
            local g = { id = P.nextID, map = map, x = x, y = y, title = title,
                owner = opts.owner, held = opts.hold, source = nil, state = "route" }
            P.current = g
            return true, g.id
        end
        function P.ClearGoal(id)
            P.clearCalls = P.clearCalls + 1
            if P.current and (id == nil or P.current.id == id) then P.current = nil end
        end
        function P.GetGoal()
            if P.throw then error("unreadable goal") end
            return P.current
        end
        function P.Subscribe(cb) P.subs[#P.subs + 1] = cb; return function() end end
        function P.emit(ev, id) for _, cb in ipairs(P.subs) do cb(ev, id) end end
        return P
    end
    local restoredCases = {
        { "exact restored own goal", { id = 601, owner = OWNER, map = 1, x = 0.2, y = 0.3, title = "One", held = false, source = nil, state = "route" } },
        { "same-owner other goal", { id = 602, owner = OWNER, map = 1, x = 0.42, y = 0.52, title = "Two", held = false, source = nil, state = "route" } },
        { "foreign goal", { id = 604, owner = "AnotherAddon", map = 1, x = 0.2, y = 0.3, title = "One", held = false, source = nil, state = "route" } },
        { "ownerless goal", { id = 605, map = 1, x = 0.2, y = 0.3, title = "One", held = false, source = nil, state = "route" } },
        { "Follow-source goal", { id = 606, owner = OWNER, map = 1, x = 0.2, y = 0.3, title = "One", held = false, source = "Follow", state = "route" } },
    }
    for _, case in ipairs(restoredCases) do
        local P = newP(case[2]); PathlabAPI = P
        local ok, why = A.NavigateRoute(OWNER, stops, { policy = "free" })
        assert(not ok and why == "ownership", "free never adopts " .. case[1])
        assert(P.writes == 0 and P.clearCalls == 0 and P.current == case[2] and A.Journey() == nil,
            "free leaves " .. case[1] .. " untouched, no journey")
    end
    -- removed resume/auto-start rejected even on an empty client goal
    local PReject = newP(); PathlabAPI = PReject
    for _, policy in ipairs({ "resume", "auto-start" }) do
        local ok, why = A.NavigateRoute(OWNER, stops, { policy = policy })
        assert(not ok and why == "policy" and PReject.writes == 0,
            "removed policy " .. policy .. " is rejected")
    end
    -- Manual Go intentionally takes over any readable existing goal.
    for _, case in ipairs({ restoredCases[1], restoredCases[3], restoredCases[4] }) do
        local P = newP(case[2]); PathlabAPI = P
        local ok, id = A.NavigateRoute(OWNER, stops, { policy = "manual" })
        assert(ok and type(id) == "number" and P.writes == 1 and P.current.owner == OWNER
            and P.current.held == true and P.current.id == id and P.clearCalls == 0,
            "manual Go intentionally takes over " .. case[1] .. " without clearing")
        assert(A.CurrentStop(OWNER) and A.CurrentStop(OWNER).index == 1,
            "manual takeover starts our own journey")
        Nav.Reset()
    end
    -- Unreadable existing goal fails closed for manual Go too.
    local PThrow = newP(); PThrow.throw = true; PathlabAPI = PThrow
    local okThrow, whyThrow = A.NavigateRoute(OWNER, stops, { policy = "manual" })
    assert(not okThrow and whyThrow == "ownership" and PThrow.writes == 0 and A.Journey() == nil,
        "manual Go refuses to overwrite an unreadable goal")
    -- Stale arrival for a foreign actual goal never advances or clears.
    local PStale = newP(); PathlabAPI = PStale
    local ownID = assert(A.NavigateRoute(OWNER, stops, { policy = "manual" }))
    local foreignNow = { id = 910, owner = "AnotherAddon", map = 3, x = 0.5, y = 0.5 }
    PStale.current = foreignNow
    local writesBefore = PStale.writes
    PStale.emit("arrived", ownID)
    assert(PStale.current == foreignNow and PStale.writes == writesBefore and PStale.clearCalls == 0,
        "stale arrival with a foreign actual goal does not overwrite or clear it")
    assert(A.CurrentStop(OWNER) == nil and A.Active() == true,
        "CurrentStop does not expose a stale own stop over a foreign goal")

    -- Native pins: no ownership token.
    Nav.Reset(); PathlabAPI = nil
    local waypoint, pinCalls, pinClears = nil, 0, 0
    C_Map = {
        GetMapInfo = function(id) return { name = "Map " .. tostring(id) } end,
        SetUserWaypoint = function(point)
            pinCalls = pinCalls + 1
            waypoint = { uiMapID = point.uiMapID, x = point.position.x, y = point.position.y }
            return true
        end,
        ClearUserWaypoint = function() waypoint = nil; pinClears = pinClears + 1 end,
        GetUserWaypoint = function() return waypoint end,
    }
    CreateVector2D = function(x, y) return { x = x, y = y } end
    C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end }
    local pinStops = {
        { map = 1, x = 0.2, y = 0.3, title = "Pin One" },
        { map = 1, x = 0.4, y = 0.5, title = "Pin Two" },
    }
    -- free starts on a free pin
    assert(A.NavigateRoute(OWNER, pinStops, { policy = "free" }), "free starts a free pin")
    assert(waypoint and waypoint.uiMapID == 1 and pinCalls == 1, "free sets first stop pin")
    Nav.Reset()
    -- occupied pin at same/other target: free refuses, pin untouched
    local sameTargetPin = waypoint
    local callsAfterStart = pinCalls
    local okPin = A.NavigateRoute(OWNER, pinStops, { policy = "free" })
    assert(not okPin and waypoint == sameTargetPin and pinCalls == callsAfterStart and pinClears == 0,
        "free leaves an occupied pin untouched and writes nothing")
    waypoint = { uiMapID = 2, x = 0.7, y = 0.8 }
    local playerPin = waypoint
    local okPin2, whyPin2 = A.NavigateRoute(OWNER, pinStops, { policy = "free" })
    assert(not okPin2 and whyPin2 == "ownership" and waypoint == playerPin
        and pinClears == 0 and pinCalls == callsAfterStart,
        "free preserves a foreign pin and writes nothing")
    waypoint = { uiMapID = 1, x = 0.25, y = 0.3 }
    assert(not A.NavigateRoute(OWNER, pinStops, { policy = "free" })
        and waypoint.uiMapID == 1 and waypoint.x == 0.25, "a nearby pin target is not adopted")
    -- Vector2D can be table or userdata; GetXY must be pcall-guarded.
    local function userdataVector(x, y)
        local v = newproxy(true)
        getmetatable(v).__index = function(_, k)
            if k == "GetXY" then return function() return x, y end end
        end
        return v
    end
    waypoint = { uiMapID = 1, position = userdataVector(0.2, 0.3) }
    local userPin = waypoint
    assert(Nav.PinOccupied() == true, "userdata Vector2D pin is read as occupied")
    assert(not A.NavigateRoute(OWNER, pinStops, { policy = "free" })
        and waypoint == userPin and pinClears == 0, "userdata pin is untouched by free")
    waypoint = { uiMapID = 1, position = { GetXY = function() return 0.2, 0.3 end } }
    assert(Nav.PinOccupied() == true, "table Vector2D GetXY pin is read as occupied")
    waypoint = { uiMapID = 1, position = { GetXY = function() error("bad vector") end } }
    local throwPin = waypoint
    assert(Nav.PinOccupied() == nil, "throwing GetXY fails closed as unreadable pin state")
    local tOk, tWhy = A.NavigateRoute(OWNER, pinStops, { policy = "free" })
    assert(not tOk and tWhy == "guidance_unavailable" and waypoint == throwPin,
        "unreadable Vector2D fails closed as guidance_unavailable, pin untouched")
    waypoint = { uiMapID = 1, position = {} }
    assert(Nav.PinOccupied() == nil, "malformed pin without coordinates fails closed")
    local savedGet = C_Map.GetUserWaypoint
    C_Map.GetUserWaypoint = nil
    local gOk, gWhy = A.NavigateRoute(OWNER, pinStops, { policy = "free" })
    assert(not gOk and gWhy == "guidance_unavailable",
        "missing GetUserWaypoint fails closed")
    C_Map.GetUserWaypoint = savedGet
    -- manual Go intentionally takes over a set pin
    waypoint = { uiMapID = 2, x = 0.7, y = 0.8 }
    local manualPinCalls = pinCalls
    assert(A.NavigateRoute(OWNER, pinStops, { policy = "manual" }),
        "manual Go may take over an occupied native pin")
    assert(pinCalls == manualPinCalls + 1 and waypoint and waypoint.uiMapID == 1,
        "manual pin takeover sets the first stop pin")
    A.Cancel(OWNER)
    assert(waypoint == nil and pinClears == 1, "cancel clears the own pin")
    waypoint = nil
    assert(A.NavigateRoute(OWNER, pinStops, { policy = "free" }), "free pin allows a free start")
    Nav.Reset()
    print("ok   reload adoption removed: free never adopts existing goals; manual takeover only; pins fail closed")
end

-- 13. PathLab write boundary under reentrant / post-observe failures: SetGoal
--     may return an id while the goal it returned is already cleared, taken
--     over by a foreign owner, or reports a different id. Never claim ownership,
--     never clear or write a foreign goal, start no journey. Cancel never clears
--     a goal observed to be foreign.
do
    Nav.Reset(); PathlabAPI = nil
    local OWNER = "DungeonPreflight"
    local stops = {
        { map = 1, x = 0.2, y = 0.3, title = "One" },
        { map = 1, x = 0.4, y = 0.5, title = "Two" },
    }
    local function newP13(mode)
        local P = { version = 3, current = nil, nextID = 700, writes = 0,
            clearGoalCalls = 0, subs = {} }
        function P.SetGoal(map, x, y, title, opts)
            P.writes = P.writes + 1
            P.nextID = P.nextID + 1
            local g = { id = P.nextID, map = map, x = x, y = y, title = title,
                owner = opts.owner, held = opts.hold and true or nil, source = nil, state = "route" }
            P.current = g
            if mode == "clear_returned" then
                P.current = nil
            elseif mode == "foreign_takeover" then
                P.nextID = P.nextID + 1
                P.current = { id = P.nextID, map = 9, x = 0.9, y = 0.9, title = "Other",
                    owner = "AnotherAddon", held = false, source = nil, state = "route" }
            elseif mode == "different_id" then
                P.nextID = P.nextID + 1
                P.current = { id = P.nextID, map = map, x = x, y = y, title = title,
                    owner = opts.owner, held = opts.hold and true or nil, source = nil, state = "route" }
            elseif mode == "no_id_cleared" then
                P.current = nil
                return true, nil
            end
            return true, g.id
        end
        function P.ClearGoal(id)
            P.clearGoalCalls = P.clearGoalCalls + 1
        end
        function P.GetGoal()
            return P.current
        end
        function P.Subscribe(cb)
            P.subs[#P.subs + 1] = cb
            return function() end
        end
        return P
    end
    local function checkRefusal(mode, expectedReason, label)
        local P = newP13(mode); PathlabAPI = P
        local ok, reason = A.NavigateRoute(OWNER, stops, { policy = "manual" })
        assert(not ok, label .. ": NavigateRoute refuses after post-observe failure")
        assert(reason == expectedReason,
            label .. ": reason is " .. tostring(expectedReason) .. " (got " .. tostring(reason) .. ")")
        assert(P.writes == 1, label .. ": SetGoal called once")
        assert(P.clearGoalCalls == 0, label .. ": never calls ClearGoal")
        assert(A.Journey() == nil and A.CurrentStop(OWNER) == nil,
            label .. ": no journey / current stop is claimed")
        return P
    end
    local P1 = checkRefusal("clear_returned", "ownership", "own returned goal cleared reentrantly")
    assert(P1.current == nil, "own returned goal cleared reentrantly: goal stays cleared")
    local P2 = checkRefusal("foreign_takeover", "ownership", "foreign reentrant takeover")
    assert(P2.current and P2.current.owner == "AnotherAddon" and P2.current.map == 9,
        "foreign reentrant takeover: foreign goal untouched")
    local P3 = checkRefusal("different_id", "ownership", "post-observe different id")
    assert(P3.current and P3.current.owner == OWNER and P3.current.id ~= 700,
        "post-observe different id: reported goal is not claimed as ours")
    local P4 = checkRefusal("no_id_cleared", "identity unavailable", "SetGoal true without observable id")
    assert(P4.current == nil, "SetGoal true without id: goal stays empty")
    -- A foreign goal observed at Cancel time is never cleared through PathLab.
    local P5 = newP13("none"); PathlabAPI = P5
    assert(A.NavigateRoute(OWNER, stops, { policy = "manual" }), "manual journey starts on own goal")
    local ownGoal = P5.current
    local foreign = { id = 999, map = 9, x = 0.9, y = 0.9, title = "Other",
        owner = "AnotherAddon", held = false, source = nil, state = "route" }
    P5.current = foreign
    A.Cancel(OWNER)
    assert(P5.clearGoalCalls == 0 and P5.current == foreign,
        "Cancel never clears a goal observed to belong to a foreign owner")
    assert(A.Journey() == nil, "Cancel still drops the own journey marker")
    -- Restored own goal must never be adopted by the removed resume policy;
    -- free dispatch fails closed and leave the unreadable client goal alone.
    local P6 = newP13("clear_returned"); PathlabAPI = P6
    local ok6, why6 = A.NavigateRoute(OWNER, stops, { policy = "free" })
    assert(not ok6 and why6 == "ownership",
        "free of a reentrantly cleared goal is refused as ownership (got " .. tostring(why6) .. ")")
    assert(P6.writes == 1 and P6.clearGoalCalls == 0 and A.Journey() == nil,
        "free of a reentrantly cleared goal starts nothing and clears nothing")
    Nav.Reset()
    print("ok   PathLab write boundary: reentrant clear/takeover/post-observe failures refused; Cancel never clears foreign")
end
