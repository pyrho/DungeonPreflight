-- HearthHint contract (0.8.75): prices the real post-run hand-in trip.
--   * baseline = better of "no hearthstone" and "hearth to the bind you have";
--   * a candidate inn costs the 15s cast + the hand-in tour from the inn + the
--     pickups detour to reach it;
--   * a re-bind is recommended only when it beats the baseline by 150s;
--   * hand-ins that get farther from the new bind are a cost, not a zero.
local ns = {}
ns.fmtTime = function(sec)
    local m = math.floor(sec / 60)
    return string.format("%dm%02ds", m, math.floor(sec - m * 60 + 0.5))
end
ns.ZoneName = function(z)
    return ({ [1444] = "Stormwind City", [1425] = "The Hinterlands", [1446] = "Tanaris" })[z]
        or ("Zone " .. tostring(z))
end
local prints = {}
ns.Print = function(fmt, ...) prints[#prints + 1] = string.format(fmt, ...) end
local api = {}
ns.API = function() return api end
local bindName, bindLeft = nil, nil
ns.BindInfo = function() return bindName, bindLeft end

-- Innkeeper data fixture (shape of DungeonPreflight/Inns.lua, QuestieDB Forever):
-- one Alliance inn and one Horde inn in Stormwind, one Horde-only inn in the
-- Hinterlands; Tanaris has no inn.
ns.Inns = {
    { name = "Innkeeper Fixture", z = 1444, x = 60.0, y = 50.0, wire = "A" },
    { name = "Innkeeper Horde", z = 1444, x = 30.0, y = 30.0, wire = "H" },
    { name = "Innkeeper Darkbriar", z = 1425, x = 20.0, y = 40.0, wire = "H" },
}
local faction = "Alliance"
UnitFactionGroup = function() return faction end

assert(loadfile("DungeonPreflight/HearthHint.lua"))("DungeonPreflight", ns)
local H = ns.HearthHint
assert(H and H.Compute and H.Lines, "HearthHint exports Compute/Lines")

-- Cost oracle stub: same-zone legs cost 2s per percent, cross-zone legs a
-- 300s base plus the same term; a pickup-leg penalty (opts == nil) lets a
-- test simulate a long detour to the inn.
local pickupPenalty, noHearthCalls, plainCalls = 0, 0, 0
local function legcost(z1, x1, y1, z2, x2, y2)
    local d = math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2) * 2
    if z1 == z2 then return d end
    return 300 + d
end
local function baseEstimate(m1, x1, y1, m2, x2, y2, opts)
    if type(opts) == "table" and opts.noHearth then noHearthCalls = noHearthCalls + 1
    else plainCalls = plainCalls + 1 end
    local s = legcost(m1, x1 * 100, y1 * 100, m2, x2 * 100, y2 * 100)
    if not (type(opts) == "table" and opts.noHearth) then s = s + pickupPenalty end
    return s
end
api.Estimate = baseEstimate

local function near(a, b, tol)
    return type(a) == "number" and math.abs(a - b) <= (tol or 0.05)
end
local function joined(lines)
    local out = {}
    for _, ln in ipairs(lines) do out[#out + 1] = ln.text end
    return table.concat(out, "\n")
end

local snapshot = {
    dungeon = "Sunken Temple",
    entrance = { z = 1446, x = 52, y = 46 },
    quests = {
        [1] = { id = 1, hand = { kind = "outside", z = 1444, x = 48.4, y = 50.2, npc = "Lord Grayson" } },
        [2] = { id = 2, hand = { kind = "outside", z = 1444, x = 69.5, y = 40.4, npc = "Brohann Caskbelly" } },
        [3] = { id = 3, hand = "inside" },
    },
}
local function planFor(originZ)
    return {
        origin = { z = originZ, x = 52.6, y = 45.8 },
        stops = {
            { z = 1444, x = 45.1, y = 25.4, npc = "Brohann Caskbelly", questIDs = { 2 } },
            { z = 1425, x = 57.6, y = 86.8, npc = "Ancient Egg", questIDs = { 1 } },
            { z = 1446, x = 52.6, y = 45.8, npc = "Marvon Rivetseeker", questIDs = { 3 } },
        },
    }
end

-- Expected numbers for planFor(1446), unresolved bind ("The Trade District"):
--   no hearth: entrance -> H1 (311.065) + H1 -> H2 (46.53) = 357.59
--   candidate Fixture inn (60,50): detour 5.96, tour from inn 69.73
local EXPECT_NONE, EXPECT_DETOUR, EXPECT_TOUR = 357.594, 5.9585, 69.7328

-- 1. Unresolved bind, standing in Tanaris: bind at stop 1 in Stormwind.
bindName, bindLeft = "The Trade District", 0
noHearthCalls, plainCalls = 0, 0
local hint = H.Compute(snapshot, planFor(1446))
assert(noHearthCalls == 5, "identical directed tour legs should be priced only once per hint; got " .. noHearthCalls)
assert(hint and hint.action == "bind", "suggests binding when the new inn beats no hearthstone")
assert(hint.zone == 1444 and hint.zoneName == "Stormwind City", "picks the pickup zone holding the hand-ins")
assert(hint.stopIndex == 1 and hint.when == "stop", "when: at stop 1")
assert(hint.sameZoneHands == 2, "counts the same-zone hand-ins")
assert(hint.inn and hint.inn.name == "Innkeeper Fixture", "suggests an Alliance innkeeper, not the Horde one")
assert(hint.priced and hint.baselineLabel == "none", "baseline is no hearthstone when the bind is unresolved")
assert(hint.keepInn == nil, "unresolved bind is not used as a keep baseline")
assert(near(hint.noHearth, EXPECT_NONE), "no-hearth tour priced: " .. tostring(hint.noHearth))
assert(near(hint.detour, EXPECT_DETOUR), "pickups detour priced: " .. tostring(hint.detour))
assert(near(hint.bindCost, 15 + EXPECT_TOUR + EXPECT_DETOUR), "bind cost = cast + tour + detour: " .. tostring(hint.bindCost))
assert(near(hint.saving, EXPECT_NONE - (15 + EXPECT_TOUR + EXPECT_DETOUR)), "saving is baseline - bind cost: " .. tostring(hint.saving))
assert(noHearthCalls > 0, "tour legs are priced with noHearth (the stone is spent on the landing)")
assert(plainCalls > 0, "detour legs are priced on the normal pickups oracle")
local lines = H.Lines(hint)
assert(lines[1].text:find("at stop 1", 1, true) and lines[1].text:find("Brohann Caskbelly", 1, true),
    "line says where and when")
assert(lines[1].text:find("Stormwind City", 1, true), "line names the zone")
assert(lines[1].text:find("Innkeeper Fixture", 1, true) and lines[1].text:find("60.0, 50.0", 1, true),
    "line names the innkeeper and its coordinates")
local text = joined(lines)
assert(text:find("about 4m27s saved vs no hearthstone", 1, true), "line quotes the net saving and baseline")
assert(text:find("bound to The Trade District", 1, true), "shows the current bind")
assert(text:find("hearthstone ready", 1, true), "shows the hearthstone cooldown")

-- 2. Already standing in the zone: bind now, before leaving.
hint = H.Compute(snapshot, planFor(1444))
assert(hint.action == "bind" and hint.stopIndex == 0 and hint.when == "now",
    "when already in the bind zone: set it now")
assert(H.Lines(hint)[1].text:find("in Stormwind City now, before you leave", 1, true), "line says now")

-- 3. Last stop of the route before the dungeon.
local lastPlan = planFor(1446)
lastPlan.stops = {
    { z = 1425, x = 57.6, y = 86.8, npc = "Ancient Egg", questIDs = { 3 } },
    { z = 1444, x = 45.1, y = 25.4, npc = "Brohann Caskbelly", questIDs = { 2, 1 } },
}
hint = H.Compute(snapshot, lastPlan)
assert(hint.action == "bind" and hint.stopIndex == 2 and hint.when == "last_stop",
    "when the bind stop is the final pickup: last stop before the dungeon")
assert(H.Lines(hint)[1].text:find("last stop before Sunken Temple", 1, true),
    "line says it is the last stop before the dungeon")

-- 4. Already bound at that inn: keep it, and the keep baseline is used.
bindName, bindLeft = "Innkeeper Fixture", 420
hint = H.Compute(snapshot, planFor(1446))
assert(hint.action == "keep" and hint.reason == "bound_there", "keep when already bound there")
assert(hint.keepInn == "Innkeeper Fixture", "bind name resolved to the inn")
assert(hint.baselineLabel == "keep" and hint.priced, "baseline is keeping the current bind")
assert(near(hint.keepBind, 15 + EXPECT_TOUR), "keep-bind baseline = cast + tour from the bind: " .. tostring(hint.keepBind))
text = joined(H.Lines(hint))
assert(text:find("Keep your bind", 1, true), "keep line")
assert(text:find("ready in 7m00s", 1, true), "cooldown shown as time left")

-- 4b. Travel.BindInn is the client-name resolver when the engine is loaded.
ns.Travel = { BindInn = function(name)
    if name == "Stormwind City" then return ns.Inns[1] end
    return nil
end }
bindName, bindLeft = "Stormwind City", 0
hint = H.Compute(snapshot, planFor(1446))
assert(hint.action == "keep" and hint.reason == "bound_there" and hint.keepInn == "Innkeeper Fixture",
    "place-name bind resolves through Travel.BindInn")
ns.Travel = nil

-- 5. Regression: the old score clipped losing hand-ins to zero, so two
--    hand-ins far apart looked like a 950s saving. The tour says 35s -> keep.
local oneStop = {
    origin = { z = 1446, x = 50, y = 50 },
    stops = { { z = 1444, x = 60, y = 50, npc = "Giver", questIDs = { 1, 2 } } },
}
local spread = {
    dungeon = "Sunken Temple",
    entrance = { z = 1446, x = 50, y = 50 },
    quests = {
        [1] = { id = 1, hand = { kind = "outside", z = 1444, x = 10, y = 10 } },
        [2] = { id = 2, hand = { kind = "outside", z = 1444, x = 90, y = 90 } },
    },
}
local function fkey(z, x, y) return string.format("%d:%.3f:%.3f", z, x, y) end
local function key(z, x, y) return fkey(z, x / 100, y / 100) end
local function matrixEstimate(costs)
    return function(m1, x1, y1, m2, x2, y2, opts)
        if type(opts) == "table" and opts.noHearth then noHearthCalls = noHearthCalls + 1
        else plainCalls = plainCalls + 1 end
        return costs[fkey(m1, x1, y1) .. ">" .. fkey(m2, x2, y2)]
    end
end
local A, B = key(1444, 10, 10), key(1444, 90, 90)
local ENTR, INN = key(1446, 50, 50), key(1444, 60, 50)
local costs = {
    [ENTR .. ">" .. A] = 100, [ENTR .. ">" .. B] = 1000,
    [A .. ">" .. B] = 50, [B .. ">" .. A] = 50,
    [INN .. ">" .. A] = 500, [INN .. ">" .. B] = 50,
    [INN .. ">" .. INN] = 0, [INN .. ">" .. key(1446, 50, 50)] = 300,
}
api.Estimate = matrixEstimate(costs)
bindName, bindLeft = "The Trade District", 0
hint = H.Compute(spread, oneStop)
assert(hint.action == "keep" and hint.reason == "small_saving",
    "a hand-in that gets farther from the new bind counts against it (old score said bind)")
assert(near(hint.saving, 35), "net saving is 150 - (15 + 100) = 35s: " .. tostring(hint.saving))
text = joined(H.Lines(hint))
assert(text:find("saves about 0m35s after the run - under the 2m30s bar", 1, true), "keep line quotes the real saving")

-- 5b. Binding that would lose time says so.
costs[INN .. ">" .. A] = 500
costs[INN .. ">" .. B] = 800
api.Estimate = matrixEstimate(costs)
hint = H.Compute(spread, oneStop)
assert(hint.action == "keep" and hint.reason == "small_saving" and hint.saving < 0, "negative saving keeps the bind")
text = joined(H.Lines(hint))
assert(text:find("would cost about", 1, true), "keep line says binding would cost time")

-- 6. The pickups detour is counted: the same inn with a long detour stops
--    being worth the re-bind.
api.Estimate = baseEstimate
bindName, bindLeft = "The Trade District", 0
pickupPenalty = 400
hint = H.Compute(snapshot, planFor(1446))
assert(hint.action == "keep" and hint.reason == "small_saving" and hint.saving < 0,
    "a 400s detour to the inn cancels the re-bind")
pickupPenalty = 0

-- 7. Nothing to hand in outside: bind does not matter.
local insideOnly = {
    dungeon = "Sunken Temple",
    entrance = { z = 1446, x = 52, y = 46 },
    quests = { [3] = { id = 3, hand = "inside" } },
}
local plan3 = planFor(1446)
plan3.stops = { { z = 1446, x = 52.6, y = 45.8, npc = "Marvon Rivetseeker", questIDs = { 3 } } }
hint = H.Compute(insideOnly, plan3)
assert(hint.action == "none" and hint.reason == "no_outside_handins", "no outside hand-ins: none")
assert(H.Lines(hint)[1].text:find("Nothing to hand in outside", 1, true), "none line")

-- 8. No pricing: falls back to the same-zone match and says so.
api.Estimate = nil
hint = H.Compute(snapshot, planFor(1446))
assert(hint.action == "bind" and hint.zone == 1444 and not hint.priced,
    "unpriced fallback still picks the hand-in zone on the route")
assert(joined(H.Lines(hint)):find("No travel estimate", 1, true), "says the saving is unpriced")
-- 9. No inn in the zones the route visits: keep the bind, say why.
ns.Inns = { { name = "Innkeeper Darkbriar", z = 1425, x = 20.0, y = 40.0, wire = "H" } }
api.Estimate = baseEstimate
hint = H.Compute(snapshot, planFor(1446))
assert(hint.action == "keep" and hint.reason == "no_inn", "no friendly inn on the route: keep the bind")
assert(joined(H.Lines(hint)):find("no innkeeper in the zones this route visits", 1, true), "explains the missing inn")
-- a Horde player does see the Horde inn in Stormwind.
faction = "Horde"
ns.Inns = { { name = "Innkeeper Horde", z = 1444, x = 30.0, y = 30.0, wire = "H" } }
bindName, bindLeft = "The Trade District", 0
hint = H.Compute(snapshot, planFor(1446))
assert(hint.action == "bind" and hint.inn and hint.inn.name == "Innkeeper Horde", "Horde player gets the Horde inn")
-- 10. Large hint calculations must yield between travel estimates and be
-- cancellable, while giving the same recommendation as synchronous Compute.
local pending = {}
C_Timer = { After = function(_, fn) pending[#pending + 1] = fn end }
local expected = H.Compute(snapshot, planFor(1446))
local expectedUnpriced
local savedTimer = C_Timer
C_Timer = nil
local noTimerCallback = false
local noTimerCancel, noTimerError = H.Start(snapshot, planFor(1446), function() noTimerCallback = true end)
assert(noTimerCancel == nil and noTimerError == "timer unavailable" and not noTimerCallback,
    "missing timer returns a start error without a synchronous callback")
C_Timer = savedTimer
local emptyHint, emptyErr
H.Start(insideOnly, plan3, function(result, why) emptyHint, emptyErr = result, why end)
while #pending > 0 do table.remove(pending, 1)() end
assert(emptyHint and emptyHint.reason == "no_outside_handins" and not emptyErr,
    "no-handins hint does not require bind validation")
local validEstimate = api.Estimate
api.Estimate = nil
expectedUnpriced = H.Compute(snapshot, planFor(1446))
api.Estimate = validEstimate
local finished, asyncHint
local cancel = H.Start(snapshot, planFor(1446), function(result)
    finished, asyncHint = true, result
end)
assert(type(cancel) == "function" and not finished, "Start queues a cancellable hint")
while #pending > 0 do
    local before = noHearthCalls + plainCalls
    table.remove(pending, 1)()
    assert(noHearthCalls + plainCalls - before <= 1, "one estimate at most per timer tick")
end
assert(finished and asyncHint and asyncHint.action == expected.action
    and asyncHint.inn.name == expected.inn.name and near(asyncHint.saving, expected.saving),
    "asynchronous hint matches synchronous tour scoring")
finished = false
cancel = H.Start(snapshot, planFor(1446), function() finished = true end)
assert(#pending > 0, "hint has pending work")
table.remove(pending, 1)() -- enter scoring and yield before its first estimate
cancel()
while #pending > 0 do table.remove(pending, 1)() end
assert(not finished, "cancelled hint must not call back")
api.Estimate = nil
finished, asyncHint = false, nil
H.Start(snapshot, planFor(1446), function(result) finished, asyncHint = true, result end)
while #pending > 0 do table.remove(pending, 1)() end
assert(finished and asyncHint and asyncHint.action == expectedUnpriced.action
    and asyncHint.priced == expectedUnpriced.priced, "async unpriced fallback matches synchronous")
api.Estimate = validEstimate

-- A transient failure for one shared tour leg must be retried by a later
-- candidate instead of poisoning that leg for the whole calculation.
faction = "Alliance"
ns.Inns = {
    { name = "One", z = 1444, x = 20, y = 20, wire = "A" },
    { name = "Two", z = 1444, x = 30, y = 30, wire = "A" },
}
local handAttempts = 0
api.Estimate = function(z1, x1, y1, z2, x2, y2, opts)
    if opts and opts.noHearth and z1 == 1444 and z2 == 1444
        and near(x1, .10, .0001) and near(x2, .90, .0001) then
        handAttempts = handAttempts + 1
        if handAttempts == 1 then return nil, "loading" end
    end
    if opts and opts.noHearth and z1 == 1444 and near(x1, .05, .0001)
        and near(x2, .10, .0001) then return 300 end
    if opts and opts.noHearth and z2 == 1444 and near(x2, .90, .0001) then return 200 end
    return 100
end
local transientPlan = {
    origin = { z = 1444, x = 50, y = 50 },
    stops = { { z = 1444, x = 60, y = 50, npc = "Giver", questIDs = { 1, 2 } } },
}
local transientSnapshot = {
    entrance = { z = 1444, x = 5, y = 5 },
    quests = spread.quests,
}
hint = H.Compute(transientSnapshot, transientPlan)
assert(handAttempts >= 2, "transient shared leg must be retried for another candidate (" .. handAttempts .. "; action=" .. tostring(hint and hint.action) .. "; priced=" .. tostring(hint and hint.priced) .. ")")
api.Estimate = validEstimate

-- A bind changed while the coroutine was yielding must not publish advice
-- based on the old inn.
bindName = "Innkeeper One"
local staleWhy, staleHint
H.Start(transientSnapshot, transientPlan, function(result, why) staleHint, staleWhy = result, why end)
table.remove(pending, 1)()
bindName = "Innkeeper Two"
while #pending > 0 do table.remove(pending, 1)() end
assert(staleHint == nil and staleWhy == "context changed", "changed bind invalidates the hint")
print("ok   hearthstone hint: post-run tour scoring, baseline, detour, keep/none cases and lines")
