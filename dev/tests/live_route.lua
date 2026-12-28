-- Live SPF matrix: contract and ordering tests, with a deterministic timer queue.
-- Run: lua5.1 dev/tests/live_route.lua
local ns = {}
local pending, calls, answer = {}, {}, nil
C_Timer = { After = function(_, fn) pending[#pending + 1] = fn end }
local function pump()
    local count = 0
    while #pending > 0 do
        count = count + 1
        assert(count < 1000, "timer queue did not finish")
        local fn = table.remove(pending, 1)
        fn()
    end
end
local ids = { [0.1] = "A", [0.2] = "B", [0.3] = "E" }
local costs = { player = { A = 1, B = 2, E = 10 }, A = { B = 100, E = 1 }, B = { A = 1, E = 5 } }
local failReason
ns.API = function() return { version = 2, minor = 18, Estimate = function(map, x, y, target, tx, ty)
    assert(type(tx) == "number" and tx >= 0 and tx <= 1 and ty >= 0 and ty <= 1, "target not normalized")
    if map ~= "player" then assert(x >= 0 and x <= 1 and y >= 0 and y <= 1, "origin not normalized") end
    local from, to = map == "player" and "player" or ids[x], ids[tx]
    calls[#calls + 1] = from .. ">" .. to
    if failReason then return nil, failReason end
    return assert(costs[from][to], "unexpected edge " .. from .. ">" .. to)
end } end
assert(loadfile("DungeonPreflight/LiveRoute.lua"))("DungeonPreflight", ns)
local stops = { { z = 1, x = 10, y = 50, npc = "A" }, { z = 1, x = 20, y = 50, npc = "B" } }
local entrance = { z = 1, x = 30, y = 50, entrance = true }
local cancel = ns.LiveRoute.Start(stops, entrance, function(result, reason) answer = {result, reason} end)
assert(type(cancel) == "function", "must return cancellation function")
assert(#calls <= 1, "must not synchronously request a full matrix")
pump()
assert(answer and answer[1], "route was not returned")
assert(answer[1].stops[1] == stops[2] and answer[1].stops[2] == stops[1] and answer[1].stops[3] == entrance,
       "must use directed costs and include entrance as final stop")
assert(answer[1].seconds == 4, "incorrect total")
assert(#calls == 6, "each directed edge should be estimated once")
print("ok   directed live matrix, normalized coords, entrance last")

answer, failReason, calls = nil, "loading", {}
ns.LiveRoute.Start(stops, entrance, function(result, reason) answer = {result, reason} end)
pump()
assert(answer and answer[1] == nil and answer[2] == "loading", "loading must fail closed without fake costs")
print("ok   SPF refusal is propagated")

answer, failReason, calls = nil, nil, {}
cancel = ns.LiveRoute.Start(stops, entrance, function(result, reason) answer = {result, reason} end)
cancel(); cancel(); pump()
assert(answer == nil, "cancel must suppress callback")
print("ok   pending estimate job is cancellable")

answer = nil
cancel = ns.LiveRoute.Start({ stops[2] }, nil, function(result, reason) answer = {result, reason} end)
pump()
assert(answer and answer[1] and answer[1].seconds == 2 and #answer[1].stops == 1,
       "hand-in phase must start from the current player without an entrance")
print("ok   hand-ins start from the player")

answer = nil
ns.LiveRoute.Start({}, entrance, function(result, reason) answer = {result, reason} end)
pump()
assert(answer and answer[1] and answer[1].stops[1] == entrance, "entrance-only route must be supported")
print("ok   entrance-only pickup route")

answer = nil
local oldAPI = ns.API
ns.API = function() return { version = 2, minor = 12, Estimate = function() error("unsupported API was called") end } end
ns.LiveRoute.Start(stops, entrance, function(result, reason) answer = {result, reason} end)
assert(answer and answer[1] == nil and answer[2]:find("2.13"), "unsupported player origin must fail closed")
ns.API = oldAPI
print("ok   unsupported SPF versions are rejected")

answer = nil
local originalAfter, timerJobs = C_Timer.After, {}
C_Timer.After = function(_, fn) timerJobs[#timerJobs + 1] = fn end
local oldCallback = false
ns.LiveRoute.Start({ stops[1] }, entrance, function() oldCallback = true end)
local firstTick = table.remove(timerJobs, 1)
firstTick()
ns.LiveRoute.Start({ stops[2] }, nil, function(result, reason) answer = {result, reason} end)
while #timerJobs > 0 do table.remove(timerJobs, 1)() end
C_Timer.After = originalAfter
assert(not oldCallback and answer and answer[1] and answer[1].stops[1] == stops[2] and #answer[1].stops == 1,
       "starting a new plan must cancel the old plan")
print("ok   newer planning jobs replace older jobs")

answer = nil
local oldEstimate = ns.API
ns.API = function() return { version = 2, minor = 18, Estimate = function(map, x, y, target, tx)
    local from, to = map == "player" and "player" or ids[x], ids[tx]
    if from == "A" and to == "B" then return nil, "unreachable" end
    return costs[from][to]
end } end
ns.LiveRoute.Start(stops, entrance, function(result, reason) answer = {result, reason} end)
pump()
assert(answer and answer[1] and answer[1].stops[1] == stops[2], "one unreachable edge must not invalidate another legal route")
ns.API = oldEstimate
print("ok   unreachable edges are excluded without losing reachable routes")

answer = nil
ns.API = function() return { version = 2, minor = 18, Estimate = function() return nil, "unreachable" end } end
ns.LiveRoute.Start({}, entrance, function(result, reason) answer = {result, reason} end)
pump()
assert(answer and answer[1] == nil and answer[2] == "unreachable", "unreachable sole entrance is not a valid journey")
ns.API = oldEstimate
print("ok   unreachable sole entrance is reported")

answer = nil
ns.API = function() return { version = 2, minor = 18, Estimate = function(map, x, y, target, tx)
    if map == "player" then return nil, "unreachable" end
    return 3
end } end
ns.LiveRoute.Start({stops[1]}, entrance, function(result, reason) answer = {result, reason} end)
pump()
assert(answer and not answer[1] and answer[2]=="unreachable",
    "an unreachable origin must not be added to a finite exit cost")
ns.API=oldEstimate
print("ok   unreachable initial leg is never added to exit cost")

answer = nil
ns.API = function() return { version = 2, minor = 18, Estimate = function(map, x, y, target, tx)
    local from, to = map == "player" and "player" or ids[x], ids[tx]
    if to == "E" then return nil, "unreachable" end
    return costs[from][to]
end } end
ns.LiveRoute.Start(stops, entrance, function(result, reason) answer = {result, reason} end)
pump()
assert(answer and not answer[1] and answer[2]=="unreachable",
    "an unreachable final leg must not be added or silently omitted")
ns.API=oldEstimate
print("ok   unreachable final legs are reported")

answer = nil
local planCalls = {}
ns.API = function() return { version = 2, minor = 18,
    Estimate = function(map, x, y, target, tx, ty)
        local from, to = map == "player" and "player" or ids[x], ids[tx]
        return costs[from][to]
    end,
    PlanRoute = function(owner, from, to, cb)
        planCalls[#planCalls + 1] = { owner = owner, from = from, to = to }
        local dest = ids[to.x]
        C_Timer.After(0, function()
            if dest == "B" then
                cb({ seconds = 30, legs = {
                    { mode = "flight", text = "Fly to B", seconds = 25,
                      from = { map = 2, x = 0.1, y = 0.5 }, to = { map = 2, x = 0.2, y = 0.5 } },
                    { mode = "walk", text = "Walk to the flight master", seconds = 5 } } })
            elseif dest == "A" then
                cb({ seconds = 12, legs = {
                    { mode = "teleport", text = "Use Hearthstone", seconds = 12,
                      from = { map = 2, x = 0.2, y = 0.5 }, to = { map = 1, x = 10, y = 50 } },
                    { mode = "walk", text = "Walk to Deeprun Tram", seconds = 14,
                      from = { map = 369, interior = true }, to = { map = 369, interior = true } },
                    { mode = "tram", text = "Take the Deeprun Tram", seconds = 130,
                      from = { map = 369, interior = true }, to = { map = 369, interior = true } },
                } })
            else
                cb(nil, "unreachable")
            end
        end)
        return function() end
    end } end
ns.LiveRoute.Start(stops, entrance, function(result, reason) answer = { result, reason } end)
pump()
assert(answer and answer[1], "route with travel legs was returned")
assert(#planCalls == 3, "one PlanRoute call per hop")
assert(planCalls[1].from == "player" and ids[planCalls[1].to.x] == "B", "first hop starts at the player")
assert(ids[planCalls[2].from.x] == "B" and ids[planCalls[2].to.x] == "A", "second hop chains from the first stop")
assert(ids[planCalls[3].from.x] == "A" and ids[planCalls[3].to.x] == "E", "third hop ends at the entrance")
local travel = answer[1].travel
assert(travel and travel[1] and travel[1][1].mode == "flight" and travel[1][1].text == "Fly to B"
    and travel[1][2].text == "Walk to the flight master", "first hop legs collected in order")
assert(travel[2] and travel[2][1].mode == "teleport" and travel[2][1].seconds == 12, "second hop legs collected")
assert(travel[1][1].from and travel[1][1].from.z == 2 and travel[1][1].from.x == 10
    and travel[1][1].to and travel[1][1].to.z == 2 and travel[1][1].to.y == 50,
    "leg endpoints are retained in normalised point form")
assert(travel[2][1].to and travel[2][1].to.z == 1 and travel[2][1].to.x == 10,
    "teleport destination endpoint retained")
assert(travel[2][3] and travel[2][3].mode == "tram" and travel[2][3].from
    and travel[2][3].from.z == 369 and travel[2][3].from.interior == true
    and travel[2][3].to and travel[2][3].to.interior == true,
    "interior map endpoints keep their interior marker instead of vanishing")
assert(travel[3] == nil, "a failed hop leaves no travel lines but the route still returns")
ns.API = oldEstimate
print("ok   travel legs are collected sequentially per hop")

answer = nil
local exactStops = { { z = 1, x = 10, y = 10, npc = "A" }, { z = 1, x = 20, y = 10, npc = "B" },
    { z = 1, x = 30, y = 10, npc = "E" }, { z = 1, x = 40, y = 10, npc = "D" } }
ids[0.4] = "D"
local exactPlayer = { A = 1, B = 40, E = 32, D = 30 }
local exactDist = { A = { B = 16, E = 29, D = 49 }, B = { A = 40, E = 50, D = 53 },
    E = { A = 30, B = 54, D = 12 }, D = { A = 52, B = 31, E = 26 } }
ns.API = function() return { version = 2, minor = 18, Estimate = function(map, x, y, target, tx, ty)
    local from, to = map == "player" and "player" or ids[x], ids[tx]
    if from == "player" then return exactPlayer[to] end
    return exactDist[from][to]
end } end
ns.LiveRoute.Start(exactStops, nil, function(result, reason) answer = { result, reason } end)
pump()
assert(answer and answer[1], "exact route returned")
assert(answer[1].stops[1] == exactStops[1] and answer[1].stops[2] == exactStops[3]
    and answer[1].stops[3] == exactStops[4] and answer[1].stops[4] == exactStops[2],
    "exact optimum starts at the closest stop")
assert(answer[1].seconds == 73, "exact optimum beats greedy nearest-neighbour (79)")
ns.API = oldEstimate
print("ok   exact ordering beats greedy nearest-neighbour")

answer = nil
ns.API = function() return { version = 2, minor = 18, Estimate = function(map, x, y, target, tx, ty)
    local from, to = map == "player" and "player" or ids[x], ids[tx]
    return costs[from][to]
end } end
ns.LiveRoute.Start(stops, nil, function(result, reason) answer = { result, reason } end,
    nil, { forceFirst = 1 })
pump()
assert(answer and answer[1], "forced-first greedy route returned")
assert(answer[1].stops[1] == stops[1] and answer[1].stops[2] == stops[2],
    "forceFirst pins the chosen first stop even when another order is cheaper")
assert(answer[1].seconds == 101, "forced-first total follows the pinned first leg")
answer = nil
ns.LiveRoute.Start(stops, nil, function(result, reason) answer = { result, reason } end,
    nil, { forceFirst = 2 })
pump()
assert(answer and answer[1] and answer[1].stops[1] == stops[2] and answer[1].stops[2] == stops[1],
    "forceFirst=2 pins the second stop without reordering the input array")
assert(answer[1].seconds == 3, "unforced cheaper order remains available when not pinned")
ns.API = oldEstimate
print("ok   forced-first stop pins greedy ordering before scoring")

answer = nil
ns.API = function() return { version = 2, minor = 18, Estimate = function(map, x, y, target, tx, ty)
    local from, to = map == "player" and "player" or ids[x], ids[tx]
    if from == "player" then return exactPlayer[to] end
    return exactDist[from][to]
end } end
ns.LiveRoute.Start(exactStops, nil, function(result, reason) answer = { result, reason } end,
    nil, { forceFirst = 2 })
pump()
assert(answer and answer[1], "forced-first exact route returned")
assert(answer[1].stops[1] == exactStops[2] and answer[1].stops[2] == exactStops[1]
    and answer[1].stops[3] == exactStops[3] and answer[1].stops[4] == exactStops[4],
    "exact Held-Karp solver keeps the forced first stop")
assert(answer[1].seconds == 121, "forced-first exact total includes pinned origin-to-first leg")
ns.API = oldEstimate
print("ok   forced-first stop pins exact Held-Karp ordering")

answer = nil
local loadingCalls = 0
ns.API = function() return { version = 2, minor = 18, Estimate = function(map, x, y, target, tx, ty)
    loadingCalls = loadingCalls + 1
    if loadingCalls <= 3 then return nil, "loading" end
    local from, to = map == "player" and "player" or ids[x], ids[tx]
    return costs[from][to]
end } end
ns.LiveRoute.Start(stops, entrance, function(result, reason) answer = { result, reason } end)
pump()
assert(answer and answer[1] and answer[1].seconds == 4, "loading estimates are retried until SPF answers")
assert(loadingCalls >= 4, "the refused estimates were actually retried")
ns.API = oldEstimate
print("ok   loading estimates are retried instead of aborting pricing")

answer = nil
local progressEvents = {}
ns.LiveRoute.Start(stops, entrance, function(result, reason) answer = { result, reason } end,
    function(mode, doneCount, totalCount)
        progressEvents[#progressEvents + 1] = { mode, doneCount, totalCount }
    end)
pump()
assert(answer and answer[1], "progress route returned")
local estimateEvents = 0
for _, e in ipairs(progressEvents) do
    if e[1] == "estimate" then estimateEvents = estimateEvents + 1 end
end
assert(estimateEvents == 6, "one progress event per estimate job")
local lastEvent = progressEvents[#progressEvents]
assert(lastEvent and lastEvent[1] == "estimate" and lastEvent[2] == 6 and lastEvent[3] == 6,
    "final progress reports completion")
print("ok   pricing progress is reported per job")

-- Twelve stops: a known optimum (18) that greedy nearest-neighbour misses
-- badly (~2014). The exact DP must finish the same optimum in bounded slices
-- across several timer ticks instead of one long solve callback.
local function drainTimed()
    local stats = { ticks = 0, max = 0 }
    while #pending > 0 do
        stats.ticks = stats.ticks + 1
        assert(stats.ticks < 5000, "timer queue did not finish")
        local fn = table.remove(pending, 1)
        local t0 = os.clock()
        fn()
        local dt = os.clock() - t0
        if dt > stats.max then stats.max = dt end
    end
    return stats
end
local stops12, stops13 = {}, {}
for i = 1, 12 do stops12[i] = { z = 1, x = i, y = 50, npc = "N" .. i } end
for i = 1, 13 do stops13[i] = { z = 1, x = i, y = 50, npc = "M" .. i } end
local finish12 = { z = 1, x = 50, y = 50, entrance = true }
local function cost12(map, x, y, target, tx, ty)
    local from = map == "player" and "player" or math.floor(x * 100 + 0.5)
    local to = math.floor(tx * 100 + 0.5)
    if from == "player" then return to == 1 and 1 or 100 end
    if to == 50 then return from == 12 and 2 or 1000 end
    if from == 1 and to == 2 then return 5 end
    if from == 1 and to == 3 then return 4 end
    if to == from + 1 then return 1 end
    return 1000
end
local function cost13(map, x, y, target, tx, ty)
    return 1
end
local baselineAPI = ns.API
ns.API = function() return { version = 2, minor = 18, Estimate = cost12 } end
answer = nil
ns.LiveRoute.Start(stops12, finish12, function(result, reason) answer = { result, reason } end)
local timed = drainTimed()
assert(answer and answer[1], "12-stop exact route returned")
assert(answer[1].seconds == 18, "12-stop exact optimum must be preserved (got " .. tostring(answer[1].seconds) .. ")")
assert(#answer[1].stops == 13 and answer[1].stops[12] == stops12[12] and answer[1].stops[13] == finish12,
    "12-stop exact order visits stops 1..12 then the entrance")
for i = 1, 12 do
    assert(answer[1].stops[i] == stops12[i], "12-stop exact order at position " .. i)
end
assert(timed.ticks > 157, "12-stop exact solver must be split across ticks (ticks=" .. timed.ticks .. ")")
print(string.format("ok   12-stop exact optimum (18) sliced across %d ticks, max callback %.4fs",
    timed.ticks, timed.max))

-- Cancellation after the estimate matrix and during the sliced exact phase.
answer = nil
local cancelExact = ns.LiveRoute.Start(stops12, finish12, function(result, reason)
    answer = { result, reason }
end)
for _ = 1, 156 do
    assert(#pending > 0, "expected estimate ticks")
    table.remove(pending, 1)()
end
assert(#pending > 0, "exact phase should be queued after the estimate matrix")
table.remove(pending, 1)() -- first exact slice; schedules the next one
cancelExact(); cancelExact()
while #pending > 0 do table.remove(pending, 1)() end
assert(answer == nil, "cancelling during the sliced exact solve must suppress callback")
print("ok   sliced exact solve is cancellable")

-- A newer Start during the sliced exact phase takes ownership from the old job.
answer = nil
local oldExactFired = false
ns.LiveRoute.Start(stops12, finish12, function() oldExactFired = true end)
for _ = 1, 157 do
    assert(#pending > 0, "expected ticks through first exact slice")
    table.remove(pending, 1)()
end
assert(#pending > 0, "old exact job still in progress")
ns.API = function() return { version = 2, minor = 18, Estimate = cost13 } end
ns.LiveRoute.Start(stops13, finish12, function(result, reason) answer = { result, reason } end)
pump()
assert(not oldExactFired, "newer job must cancel the old sliced exact solve")
assert(answer and answer[1] and #answer[1].stops == 14, "13-stop fallback route returned")
print("ok   newer job replaces an in-progress sliced exact solve")

-- n > 12 keeps the greedy fallback and never queues exact slices.
answer = nil
ns.LiveRoute.Start(stops13, finish12, function(result, reason) answer = { result, reason } end)
local timed13 = drainTimed()
assert(answer and answer[1] and answer[1].seconds == 14, "13 stops uses greedy fallback total")
assert(timed13.ticks == 183, "n>12 fallback has one solve tick after its 182 estimate jobs (ticks=" .. timed13.ticks .. ")")
print("ok   13 stops keeps the n>12 greedy fallback without exact slices")
ns.API = baselineAPI
