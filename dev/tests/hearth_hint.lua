-- HearthHint contract: picks the bind zone from the pickup zones the route
-- already stands in, judged by the outside hand-ins after the dungeon run,
-- and says when to set it (now or at stop N, the last stop being the one
-- before the dungeon).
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

-- SPF stub: same-zone legs cost 2s per percent of distance, cross-zone legs
-- cost a 300s base plus the same distance term (roughly flight time).
api.Estimate = function(m1, x1, y1, m2, x2, y2)
    local d = math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2) * 200
    if m1 == m2 then return d end
    return 300 + d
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

-- 1. Standing in Tanaris (a pickup zone, no hand-ins there): bind later, at
--    stop 1 in Stormwind where both outside hand-ins are.
bindName, bindLeft = "The Trade District", 0
local hint = H.Compute(snapshot, planFor(1446))
assert(hint and hint.action == "bind", "suggests binding when the bind zone is on the route")
assert(hint.zone == 1444 and hint.zoneName == "Stormwind City", "picks the pickup zone holding the hand-ins")
assert(hint.stopIndex == 1 and hint.when == "stop", "when: at stop 1")
assert(hint.sameZoneHands == 2, "counts the same-zone hand-ins")
assert(hint.saving and hint.saving > 150, "prices the hearth saving from the dungeon exit")
local lines = H.Lines(hint)
assert(lines[1].text:find("at stop 1", 1, true) and lines[1].text:find("Brohann Caskbelly", 1, true),
    "line says where and when")
assert(lines[1].text:find("Stormwind City", 1, true), "line names the zone")
assert(lines[1].text:find("Innkeeper Fixture", 1, true) and lines[1].text:find("60.0, 50.0", 1, true),
    "line names the innkeeper and its coordinates")
assert(hint.inn and hint.inn.name == "Innkeeper Fixture", "suggests an Alliance innkeeper, not the Horde one")
local joined = ""
for _, ln in ipairs(lines) do joined = joined .. ln.text .. "\n" end
assert(joined:find("about ", 1, true) and joined:find("saved", 1, true), "line quotes the saving")
assert(joined:find("bound to The Trade District", 1, true), "shows the current bind")
assert(joined:find("hearthstone ready", 1, true), "shows the hearthstone cooldown")

-- 2. Already standing in the right zone: bind now, before leaving.
hint = H.Compute(snapshot, planFor(1444))
assert(hint.action == "bind" and hint.stopIndex == 0 and hint.when == "now",
    "when already in the bind zone: set it now")
assert(H.Lines(hint)[1].text:find("now", 1, true), "line says now")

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

-- 4. Already bound in the hand-in zone: keep it.
bindName, bindLeft = "Stormwind City", 420
hint = H.Compute(snapshot, planFor(1446))
assert(hint.action == "keep" and hint.reason == "bound_there", "keep when already bound there")
joined = ""
for _, ln in ipairs(H.Lines(hint)) do joined = joined .. ln.text .. "\n" end
assert(joined:find("Keep your bind", 1, true), "keep line")
assert(joined:find("ready in 7m00s", 1, true), "cooldown shown as time left")

-- 5. Saving below threshold: keep.
bindName, bindLeft = "The Trade District", 0
api.Estimate = function() return 100 end
hint = H.Compute(snapshot, planFor(1446))
assert(hint.action == "keep" and hint.reason == "small_saving", "keep when a re-bind saves too little")

-- 6. Nothing to hand in outside: bind does not matter.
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

-- 7. No SPF pricing: falls back to the same-zone match and says so.
api.Estimate = nil
hint = H.Compute(snapshot, planFor(1446))
assert(hint.action == "bind" and hint.zone == 1444 and not hint.priced,
    "unpriced fallback still picks the hand-in zone on the route")
joined = ""
for _, ln in ipairs(H.Lines(hint)) do joined = joined .. ln.text .. "\n" end
assert(joined:find("No travel estimate", 1, true), "says the saving is unpriced")
-- 8. No inn in the zones the route visits: keep the bind, say why.
ns.Inns = { { name = "Innkeeper Darkbriar", z = 1425, x = 20.0, y = 40.0, wire = "H" } }
api.Estimate = function(m1, x1, y1, m2, x2, y2)
    local d = math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2) * 200
    if m1 == m2 then return d end
    return 300 + d
end
hint = H.Compute(snapshot, planFor(1446))
assert(hint.action == "keep" and hint.reason == "no_inn", "no friendly inn on the route: keep the bind")
joined = ""
for _, ln in ipairs(H.Lines(hint)) do joined = joined .. ln.text .. "\n" end
assert(joined:find("no innkeeper in the zones this route visits", 1, true), "explains the missing inn")
-- a Horde player does see the Horde inn in Stormwind.
faction = "Horde"
ns.Inns = { { name = "Innkeeper Horde", z = 1444, x = 30.0, y = 30.0, wire = "H" } }
bindName, bindLeft = "The Trade District", 0
hint = H.Compute(snapshot, planFor(1446))
assert(hint.action == "bind" and hint.inn and hint.inn.name == "Innkeeper Horde", "Horde player gets the Horde inn")
print("ok   hearthstone hint: place, timing, keep/none cases and lines")
