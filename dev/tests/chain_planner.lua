-- ChainPlanner contract tests. Pure Lua 5.1, synthetic fixtures only.
-- Run from the project root: lua5.1 dev/tests/chain_planner.lua

local ns = {}
local chunk = assert(loadfile("DungeonPreflight/ChainPlanner.lua"))
chunk("DungeonPreflight", ns)
local CP = assert(ns.ChainPlanner, "ChainPlanner was not exported")

local checks, fails = 0, 0
local function ok(cond, what)
    checks = checks + 1
    if cond then
        print("ok   " .. what)
    else
        fails = fails + 1
        print("FAIL: " .. what)
    end
end

local function loc(kind, z, x, y, npc, npcID)
    return { kind = kind, z = z, x = x, y = y, npc = npc, npcID = npcID }
end

local function quest(id, name, opts)
    opts = opts or {}
    return {
        id = id,
        name = name,
        required = opts.required,
        faction = opts.faction ~= nil and opts.faction or "B",
        classOnly = opts.classOnly,
        gateUnknown = opts.gateUnknown,
        pre = opts.pre or {},
        preGroups = opts.preGroups,
        optional = opts.optional,
        breadcrumb = opts.breadcrumb,
        doneBy = opts.doneBy,
        doneByLog = opts.doneByLog,
        suppressedBy = opts.suppressedBy,
        optionalIDs = opts.optionalIDs,
        take = opts.take,
        hand = opts.hand,
        objective = opts.objective,
        objectivePoints = opts.objectivePoints,
        repeatable = opts.repeatable,
        missing = opts.missing,
    }
end

local function snap(quests, candidates, name, entrance)
    local map = {}
    for _, q in ipairs(quests) do map[q.id] = q end
    return {
        name = name or "Test Dungeon",
        quests = map,
        candidates = candidates,
        entrance = entrance,
    }
end

local function state(opts)
    opts = opts or {}
    return {
        level = opts.level ~= nil and opts.level or 60,
        faction = opts.faction ~= nil and opts.faction or "Alliance",
        class = opts.class ~= nil and opts.class or "HUNTER",
        quests = opts.quests or {},
        completed = opts.completed,
        active = opts.active,
        activeComplete = opts.activeComplete,
        unknown = opts.unknown,
        insideDungeon = opts.insideDungeon,
        position = opts.position,
        itemCounts = opts.itemCounts,
    }
end

local function run(snapshot, phase, live)
    local result, err = CP.Actions(snapshot, phase, live)
    if not result then
        error("Actions returned nil: " .. tostring(err), 2)
    end
    return result
end

local function action(result, id, kind)
    for _, a in ipairs(result.actions or {}) do
        if a.id == id and (not kind or a.kind == kind) then return a end
    end
end

local function stopWith(result, id)
    for _, st in ipairs(result.stops or {}) do
        for _, qid in ipairs(st.questIDs or {}) do
            if qid == id then return st end
        end
    end
end

local function blocked(result, id)
    for _, b in ipairs(result.blocked or {}) do
        if b.id == id then return b end
    end
end

local function unavailable(result, id)
    for _, u in ipairs(result.unavailable or {}) do
        if u.id == id then return u end
    end
end

local function inProgress(result, id)
    for _, p in ipairs(result.inProgress or {}) do
        if p.id == id then return p end
    end
end

local function priorTrip(result, id)
    for _, p in ipairs(result.priorTrips or {}) do
        if p.id == id then return p end
    end
end

local function inside(result, id)
    for _, p in ipairs(result.inside or {}) do
        if p.id == id then return p end
    end
end

local function skipped(result, id)
    for _, p in ipairs(result.skipped or {}) do
        if p.id == id then return p end
    end
end

local function itemStep(result, id)
    for _, p in ipairs(result.itemSteps or {}) do
        if p.id == id then return p end
    end
end

local function notesContain(result, text)
    for _, n in ipairs(result.notes or {}) do
        if n:find(text, 1, true) then return true end
    end
    return false
end

local function frontierHas(result, id)
    for _, qid in ipairs(result.frontier or {}) do
        if qid == id then return true end
    end
    return false
end

-- 1. Contract and invalid input -------------------------------------------------
do
    ok(type(CP.Actions) == "function", "Actions(snapshot, phase, state) is exported")

    local r, err = CP.Actions(nil, "before", state())
    ok(r == nil and type(err) == "string", "nil snapshot is refused with a reason")

    local s = snap({ quest(1, "Only", { take = loc("outside", 1446, 10, 10, "Giver") }) }, { 1 })
    r, err = CP.Actions(s, "sideways", state())
    ok(r == nil and type(err) == "string", "unknown phase is refused with a reason")

    r, err = CP.Actions(s, "before", nil)
    ok(r == nil and type(err) == "string", "missing live state is refused with a reason")

    local bad = snap({ quest(2, "Bad", { take = loc("outside", 1446, 101, 50, "Giver") }) }, { 2 })
    local out = run(bad, "before", state())
    local b = blocked(out, 2)
    ok(action(out, 2) == nil and b and b.code == "pickup_invalid",
        "out-of-range coordinates are refused, not clamped")
    ok(notesContain(out, "coordinates"), "invalid coordinates are surfaced in notes")
end

-- 2. Ordered chain: only the first unmet stage is a frontier --------------------
do
    local a = quest(101, "Alpha", {
        take = loc("outside", 1446, 10, 20, "Giver A", 5001),
        objective = loc("outside", 1446, 12, 22, "Spot A"),
        hand = loc("outside", 1446, 11, 21, "Turn A", 5001),
    })
    local b = quest(102, "Beta", {
        pre = { 101 },
        take = loc("outside", 1446, 30, 40, "Giver B", 5002),
    })
    local c = quest(103, "Gamma", {
        pre = { 102 },
        take = loc("outside", 1446, 50, 60, "Giver C", 5003),
    })
    local out = run(snap({ a, b, c }, { 101, 102, 103 }), "before", state())
    ok(action(out, 101, "take") ~= nil, "first chain stage is a pickup frontier")
    ok(action(out, 102) == nil and action(out, 103) == nil,
        "later chain stages are not presented as available pickups")
    ok(blocked(out, 102) and blocked(out, 102).code == "prerequisite_pending",
        "second stage is explicitly blocked on its prerequisite")
    ok(blocked(out, 103) and blocked(out, 103).code == "prerequisite_pending",
        "third stage is explicitly blocked too")
    ok(frontierHas(out, 101) and not frontierHas(out, 102) and not frontierHas(out, 103),
        "frontier contains only the actually available stage")
    ok(out.complete == false, "an actionable chain plan is not complete")
    ok(#out.stops == 1 and stopWith(out, 101) and stopWith(out, 101).actions[1] == "take Alpha",
        "pickup stop uses the project unit shape and an action label")
    ok(stopWith(out, 101).z == 1446 and stopWith(out, 101).x == 10 and stopWith(out, 101).y == 20,
        "project stop coordinates are passed through unchanged")
end

-- 3. Same display name is never merged; IDs are separate ------------------------
do
    local a = quest(201, "Alpha", { take = loc("outside", 1446, 10, 10, "Giver") })
    local b = quest(202, "Twin Name", {
        pre = { 201 },
        take = loc("outside", 1446, 20, 20, "Twin One", 6001),
    })
    local c = quest(203, "Twin Name", {
        pre = { 201 },
        take = loc("outside", 1446, 30, 30, "Twin Two", 6002),
    })
    local s = snap({ a, b, c }, { 202, 203 })
    local out = run(s, "before", state({ completed = { 201 } }))
    ok(action(out, 202, "take") and action(out, 203, "take"),
        "two quests with the same name both become frontiers")
    ok(action(out, 202).location.npcID == 6001 and action(out, 203).location.npcID == 6002,
        "same-name quests keep their distinct structured locations")
    ok(#out.stops == 2, "same-name quests remain distinct stops")
    ok(out.complete == false, "two pickups are not a complete candidate set")
end

-- 4. Active incomplete quests use objective coordinates, never the pickup ------
do
    local q1 = quest(301, "Active Outside", {
        required = 60,
        faction = "H",
        classOnly = "WARRIOR",
        take = loc("outside", 1446, 1, 1, "Pickup"),
        objective = loc("outside", 1446, 70, 80, "Objective", 7001),
        hand = loc("outside", 1446, 90, 10, "Turn-in"),
    })
    local out = run(snap({ q1 }, { 301 }), "before",
        state({ level = 10, faction = "Alliance", class = "HUNTER", quests = { [301] = "active" } }))
    local a = action(out, 301, "objective")
    ok(a ~= nil, "active incomplete quest yields an objective step")
    ok(a and a.location.z == 1446 and a.location.x == 70 and a.location.y == 80,
        "objective uses its own trusted coordinates")
    ok(stopWith(out, 301) and stopWith(out, 301).x == 70 and stopWith(out, 301).y == 80,
        "the route stop is the objective, not the pickup")
    ok(unavailable(out, 301) == nil and blocked(out, 301) == nil,
        "an already-accepted quest is not re-gated by current level/faction/class")
end

do
    local missing = quest(311, "No Objective Data", {
        take = loc("outside", 1446, 2, 2, "Pickup"),
        hand = loc("outside", 1446, 3, 3, "Turn-in"),
    })
    local unknown = quest(312, "Unknown Objective", {
        take = loc("outside", 1446, 4, 4, "Pickup"),
        objective = { kind = "unknown", z = 1446, x = 5, y = 5 },
    })
    local invalid = quest(313, "Invalid Objective", {
        take = loc("outside", 1446, 6, 6, "Pickup"),
        objective = { kind = "outside", z = 1446 },
    })
    local insideQ = quest(314, "Inside Objective", {
        take = loc("outside", 1446, 7, 7, "Pickup"),
        objective = { kind = "inside" },
    })
    local itemQ = quest(315, "Item Objective", {
        take = loc("outside", 1446, 8, 8, "Pickup"),
        objective = { kind = "item" },
    })
    local out = run(snap({ missing, unknown, invalid, insideQ, itemQ }, { 311, 312, 313, 314, 315 }),
        "before", state({ quests = {
            [311] = "active", [312] = "active", [313] = "active", [314] = "active", [315] = "active",
        } }))

    ok(action(out, 311) == nil and blocked(out, 311) and blocked(out, 311).code == "objective_missing",
        "missing objective data blocks the active quest instead of using the pickup")
    ok(action(out, 312) == nil and blocked(out, 312).code == "objective_unknown",
        "unknown objective is surfaced")
    ok(action(out, 313) == nil and blocked(out, 313).code == "objective_invalid",
        "invalid objective coordinates are surfaced")
    ok(inProgress(out, 311) ~= nil, "active incomplete quest is listed in progress")
    ok(stopWith(out, 311) == nil and stopWith(out, 312) == nil and stopWith(out, 313) == nil,
        "untrusted objectives never become stops")
    ok(inside(out, 314) ~= nil and action(out, 314) == nil,
        "inside objective is surfaced separately, not as an outside stop")
    ok(action(out, 315) == nil and blocked(out, 315).code == "objective_item",
        "item objective is explicit and not navigable")
    ok(notesContain(out, "not the pickup") or notesContain(out, "objective"),
        "objective problems are explained in notes")
end

-- 5. Active completed hand-ins route despite current eligibility mismatch ------
do
    local hand = quest(401, "Ready", {
        required = 60,
        faction = "H",
        classOnly = "WARRIOR",
        take = loc("outside", 1446, 1, 1, "Pickup"),
        hand = loc("outside", 1446, 90, 10, "Turn-in", 8001),
    })
    local same = quest(402, "Same Spot", {
        take = loc("outside", 1446, 5, 6, "Giver", 8002),
        hand = "same",
    })
    local insideHand = quest(403, "Inside Hand-in", {
        take = loc("outside", 1446, 7, 7, "Pickup"),
        hand = { kind = "inside" },
    })
    local unknownHand = quest(404, "Unknown Hand-in", {
        take = loc("outside", 1446, 8, 8, "Pickup"),
        hand = { kind = "unknown", z = 1446, x = 9, y = 9 },
    })
    local invalidHand = quest(405, "Invalid Hand-in", {
        take = loc("outside", 1446, 10, 10, "Pickup"),
        hand = { kind = "outside", z = 1446, x = 150, y = 10 },
    })
    local untrustedHand = quest(406, "Untrusted Hand-in", {
        take = loc("outside", 1446, 11, 11, "Pickup"),
        hand = { kind = "outside", z = 1446, x = 12, y = 12, trusted = false },
    })
    local out = run(snap({ hand, same, insideHand, unknownHand, invalidHand, untrustedHand },
        { 401, 402, 403, 404, 405, 406 }), "after",
        state({ level = 10, faction = "Alliance", class = "HUNTER",
            quests = { [401] = "active_complete", [402] = "active_complete",
                [403] = "active_complete", [404] = "active_complete",
                [405] = "active_complete", [406] = "active_complete" } }))

    local a = action(out, 401, "handin")
    ok(a ~= nil and a.location.x == 90 and a.location.y == 10,
        "completed hand-in routes even when level/faction/class now mismatch")
    ok(unavailable(out, 401) == nil, "hand-in is not suppressed by current gates")
    ok(action(out, 402, "handin") and action(out, 402).location.x == 5,
        "hand='same' resolves to the trusted pickup location")
    ok(inside(out, 403) ~= nil and action(out, 403) == nil,
        "inside hand-in is surfaced separately")
    ok(action(out, 404) == nil and blocked(out, 404).code == "handin_unknown",
        "unknown hand-in location is not invented")
    ok(action(out, 405) == nil and blocked(out, 405).code == "handin_invalid",
        "invalid hand-in coordinates are refused")
    ok(action(out, 406) == nil and blocked(out, 406).code == "handin_invalid",
        "untrusted hand-in coordinates are refused")
    ok(#out.stops == 2, "only trustworthy outside hand-ins become stops")
end

-- 6. Gates on pickups: level, faction, class, unknown, gateUnknown --------------
do
    local low = quest(501, "Low", { required = 50, take = loc("outside", 1446, 10, 10, "Giver") })
    local wrongFaction = quest(502, "Wrong Faction", { faction = "H",
        take = loc("outside", 1446, 20, 20, "Giver") })
    local unknownFaction = quest(503, "Unknown Faction", { faction = "?",
        take = loc("outside", 1446, 30, 30, "Giver") })
    local wrongClass = quest(504, "Wrong Class", { classOnly = "WARRIOR",
        take = loc("outside", 1446, 40, 40, "Giver") })
    local unknownGate = quest(505, "Unknown Gate", { gateUnknown = true,
        take = loc("outside", 1446, 50, 50, "Giver") })
    local both = quest(506, "Both Sides", { faction = "B",
        take = loc("outside", 1446, 60, 60, "Giver") })
    local classID = quest(507, "Class ID", { classOnly = "HUNTER",
        take = loc("outside", 1446, 70, 70, "Giver") })
    local out = run(snap({ low, wrongFaction, unknownFaction, wrongClass, unknownGate, both, classID },
        { 501, 502, 503, 504, 505, 506, 507 }), "before",
        state({ level = 40, faction = "Alliance", class = 3 }))

    ok(unavailable(out, 501) and unavailable(out, 501).code == "level_too_low",
        "below-minimum level is unavailable")
    ok(unavailable(out, 501).requiredLevel == 50 and unavailable(out, 501).level == 40,
        "level refusal reports the required and current level")
    ok(action(out, 501) == nil and notesContain(out, "level"), "level refusal is explained")
    ok(unavailable(out, 502) and unavailable(out, 502).code == "faction_mismatch",
        "wrong faction is unavailable")
    ok(blocked(out, 503) and blocked(out, 503).code == "faction_unknown",
        "unknown quest faction blocks the pickup instead of silently allowing it")
    ok(unavailable(out, 504) and unavailable(out, 504).code == "class_mismatch",
        "wrong class is unavailable")
    ok(blocked(out, 505) and blocked(out, 505).code == "gate_unknown",
        "unknown extra gate blocks the pickup")
    ok(action(out, 506, "take") ~= nil, "faction B is allowed for either side")
    ok(action(out, 507, "take") ~= nil, "class token matches a numeric live class id")
    ok(#out.unavailable >= 3 and #out.blocked >= 2, "structured refusal lists are populated")
end

do
    local noLevel = quest(511, "No Level Data", { required = 50,
        take = loc("outside", 1446, 10, 10, "Giver") })
    local live = state()
    live.level = nil
    local out = run(snap({ noLevel }, { 511 }), "before", live)
    ok(blocked(out, 511) and blocked(out, 511).code == "level_unknown",
        "unknown player level blocks a level-gated pickup")

    local unknownClass = quest(512, "Unknown Class", { classOnly = "WARRIOR",
        take = loc("outside", 1446, 10, 10, "Giver") })
    live = state()
    live.class = nil
    out = run(snap({ unknownClass }, { 512 }), "before", live)
    ok(blocked(out, 512) and blocked(out, 512).code == "class_unknown",
        "unknown player class blocks a class-restricted pickup")

    local flagOnly = quest(513, "Flag Only", { classOnly = true,
        take = loc("outside", 1446, 10, 10, "Giver") })
    out = run(snap({ flagOnly }, { 513 }), "before",
        state({ class = "HUNTER" }))
    ok(blocked(out, 513) and blocked(out, 513).code == "class_unknown",
        "an unresolved class restriction cannot be treated as eligible")

    local noFaction = quest(514, "No Faction Data", { faction = "?",
        take = loc("outside", 1446, 10, 10, "Giver") })
    out = run(snap({ noFaction }, { 514 }), "before",
        state({ faction = nil }))
    ok(blocked(out, 514) and blocked(out, 514).code == "faction_unknown",
        "unknown player faction also blocks")
end

-- 7. Inside locations and prior dungeon trips -----------------------------------
do
    local prep = quest(601, "Prep", {
        take = loc("outside", 1446, 10, 10, "Giver"),
        objective = { kind = "inside" },
        hand = loc("outside", 1446, 20, 20, "Turn-in"),
    })
    local locked = quest(602, "Locked", {
        pre = { 601 },
        take = loc("outside", 1446, 30, 30, "Giver"),
    })
    local s = snap({ prep, locked }, { 602 }, "Test Dungeon")
    local out = run(s, "before", state({ quests = { [601] = "active" }, insideDungeon = false }))
    ok(inside(out, 601) ~= nil, "prerequisite inside objective is surfaced")
    ok(blocked(out, 602) and blocked(out, 602).code == "prior_dungeon_trip",
        "dependent stage is marked as needing a prior dungeon trip")
    ok(priorTrip(out, 601) ~= nil, "prior trip record names the prerequisite")
    ok(notesContain(out, "dungeon trip") or notesContain(out, "inside"),
        "prior trip is explained")
    ok(#out.stops == 0 and out.complete == false,
        "no outside stops is not reported as complete")

    out = run(s, "before", state({ quests = { [601] = "active" }, insideDungeon = true }))
    ok(blocked(out, 602) and blocked(out, 602).code == "prerequisite_pending",
        "when already inside, the gate is ordinary prerequisite progress")
    ok(#out.priorTrips == 0, "no prior trip is claimed while inside the dungeon")
end

do
    local insideTake = quest(611, "Inside Pickup", { take = { kind = "inside" } })
    local out = run(snap({ insideTake }, { 611 }), "before", state())
    ok(inside(out, 611) ~= nil and action(out, 611) == nil,
        "inside pickup is surfaced without an outside stop")
    ok(out.complete == false, "inside-only pickup is not complete")

    local insideHand = quest(612, "Inside Turn-in", {
        take = loc("outside", 1446, 1, 1, "Giver"),
        hand = { kind = "inside" },
    })
    out = run(snap({ insideHand }, { 612 }), "after",
        state({ quests = { [612] = "active_complete" } }))
    ok(inside(out, 612) ~= nil and action(out, 612) == nil,
        "inside hand-in is surfaced without an outside stop")
end

-- 8. Phase after plans only ready hand-ins --------------------------------------
do
    local ready = quest(701, "Ready", {
        take = loc("outside", 1446, 1, 1, "Giver"),
        hand = loc("outside", 1446, 2, 2, "Turn-in"),
    })
    local active = quest(702, "Still Working", {
        take = loc("outside", 1446, 3, 3, "Giver"),
        objective = loc("outside", 1446, 4, 4, "Objective"),
        hand = loc("outside", 1446, 5, 5, "Turn-in"),
    })
    local notStarted = quest(703, "Not Started", {
        take = loc("outside", 1446, 6, 6, "Giver"),
    })
    local done = quest(704, "Done", {
        take = loc("outside", 1446, 7, 7, "Giver"),
    })
    local s = snap({ ready, active, notStarted, done }, { 701, 702, 703, 704 })
    local out = run(s, "after", state({
        quests = { [701] = "active_complete", [702] = "active", [704] = "completed" },
    }))
    ok(action(out, 701, "handin") ~= nil, "after phase routes a ready hand-in")
    ok(action(out, 702) == nil and action(out, 703) == nil,
        "after phase does not emit objectives or pickups")
    ok(inProgress(out, 702) ~= nil, "active quest is still reported in progress")
    ok(#out.stops == 1 and stopWith(out, 701) ~= nil,
        "after phase produces only the ready hand-in stop")
    ok(out.complete == false, "a partial after-run plan is not complete")
end

-- 9. No stops must not masquerade as complete -----------------------------------
do
    local a = quest(801, "Cycle A", { pre = { 802 }, take = loc("outside", 1446, 1, 1, "Giver") })
    local b = quest(802, "Cycle B", { pre = { 801 }, take = loc("outside", 1446, 2, 2, "Giver") })
    local out = run(snap({ a, b }, { 801, 802 }), "before", state())
    ok(#out.stops == 0, "cyclic chain produces no stops")
    ok(out.complete == false and out.status == "blocked", "cyclic chain is blocked, not complete")
    ok(blocked(out, 801) and blocked(out, 801).code == "prerequisite_cycle",
        "cycle is reported for the first quest")
    ok(blocked(out, 802) and blocked(out, 802).code == "prerequisite_cycle",
        "cycle is reported for the second quest")
    ok(notesContain(out, "not complete"), "empty blocked plan says it is not complete")

    local empty = run(snap({}, {}), "before", state())
    ok(#empty.stops == 0 and empty.complete == false and empty.status == "empty",
        "an empty snapshot is empty, not complete")
    ok(notesContain(empty, "not") and notesContain(empty, "complete"),
        "empty snapshot says the plan is not complete")

    local done = quest(803, "Done", { take = loc("outside", 1446, 3, 3, "Giver") })
    local complete = run(snap({ done }, { 803 }), "before",
        state({ quests = { [803] = "completed" } }))
    ok(#complete.stops == 0 and complete.complete == true and complete.status == "complete",
        "all candidate quests completed is the only no-stop complete case")
    ok(notesContain(complete, "complete"), "completed plan says so explicitly")

    local missing = snap({}, { 999 })
    out = run(missing, "before", state())
    ok(blocked(out, 999) and blocked(out, 999).code == "candidate_missing",
        "a candidate absent from the snapshot is surfaced")
    ok(out.complete == false and out.status == "blocked", "missing candidate is not complete")
end

-- 10. Unknown and missing prerequisite state -----------------------------------
do
    local missingPre = quest(901, "Missing Pre", { pre = { 999 },
        take = loc("outside", 1446, 1, 1, "Giver") })
    local out = run(snap({ missingPre }, { 901 }), "before", state())
    ok(blocked(out, 901) and blocked(out, 901).code == "prerequisite_missing",
        "missing prerequisite record blocks the pickup")
    ok(action(out, 901) == nil, "no pickup is emitted for a missing prerequisite")
    ok(notesContain(out, "999"), "missing prerequisite id is named")

    local unknownQ = quest(902, "Unknown State", {
        take = loc("outside", 1446, 2, 2, "Giver"),
    })
    local dependent = quest(903, "Dependent", { pre = { 902 },
        take = loc("outside", 1446, 3, 3, "Giver") })
    out = run(snap({ unknownQ, dependent }, { 903 }), "before",
        state({ quests = { [902] = "unknown" } }))
    ok(blocked(out, 902) and blocked(out, 902).code == "state_unknown",
        "unknown live state is explicit")
    ok(blocked(out, 903) and blocked(out, 903).code == "prerequisite_state_unknown",
        "dependent stage cannot assume an unknown prerequisite is done")

    local impossible = quest(904, "Impossible Pre", { required = 99,
        take = loc("outside", 1446, 4, 4, "Giver") })
    local waiting = quest(905, "Waiting", { pre = { 904 },
        take = loc("outside", 1446, 5, 5, "Giver") })
    out = run(snap({ impossible, waiting }, { 905 }), "before", state({ level = 10 }))
    ok(blocked(out, 905) and blocked(out, 905).code == "prerequisite_unavailable",
        "dependent of an unavailable prerequisite is blocked")

    local first = quest(906, "First", {
        take = loc("outside", 1446, 6, 6, "Giver"),
    })
    local second = quest(907, "Second", {
        take = loc("outside", 1446, 7, 7, "Giver"),
    })
    local allPre = quest(908, "All Pre", { pre = { 906, 907 },
        take = loc("outside", 1446, 8, 8, "Giver") })
    out = run(snap({ first, second, allPre }, { 908 }), "before",
        state({ completed = { 906 } }))
    local b = blocked(out, 908)
    ok(b and b.code == "prerequisite_pending" and #b.waitingOn == 1 and b.waitingOn[1] == 907,
        "ordered prerequisites are all required; only the unmet one is waiting")
end

-- 11. Pickup locations: strict, no invention ------------------------------------
do
    local valid = quest(1001, "Valid", { take = loc("outside", 1446, 25, 75, "Giver", 9001) })
    local tooHigh = quest(1002, "Too High", { take = loc("outside", 1446, 101, 50, "Giver") })
    local noMap = quest(1003, "No Map", { take = { kind = "outside", x = 10, y = 10 } })
    local stringCoord = quest(1004, "String Coord", {
        take = { kind = "outside", z = 1446, x = "25", y = 10 },
    })
    local untrusted = quest(1005, "Untrusted", {
        take = { kind = "outside", z = 1446, x = 10, y = 10, trusted = false },
    })
    local kindless = quest(1006, "Kindless", { take = { z = 1446, x = 10, y = 10 } })
    local noTake = quest(1007, "No Take", { hand = loc("outside", 1446, 10, 10, "Turn-in") })
    local out = run(snap({ valid, tooHigh, noMap, stringCoord, untrusted, kindless, noTake },
        { 1001, 1002, 1003, 1004, 1005, 1006, 1007 }), "before", state())

    local a = action(out, 1001, "take")
    ok(a and a.location.z == 1446 and a.location.x == 25 and a.location.y == 75,
        "valid project coordinates pass through exactly")
    ok(blocked(out, 1002).code == "pickup_invalid", "x > 100 is invalid")
    ok(blocked(out, 1003).code == "pickup_invalid", "missing map id is invalid")
    ok(blocked(out, 1004).code == "pickup_invalid", "string coordinates are invalid")
    ok(blocked(out, 1005).code == "pickup_invalid", "untrusted coordinates are invalid")
    ok(blocked(out, 1006).code == "pickup_unknown", "missing location kind is unknown")
    ok(blocked(out, 1007).code == "pickup_unknown", "missing pickup is unknown, not the hand-in")
    ok(#out.stops == 1, "only the valid pickup becomes a stop")
end

-- 12. Item starts are explicit, never routed ------------------------------------
do
    local itemTake = quest(1101, "Item Start", { take = { kind = "item" } })
    local itemObjective = quest(1102, "Item Objective", {
        take = loc("outside", 1446, 1, 1, "Giver"),
        objective = { kind = "item" },
    })
    local itemHand = quest(1103, "Item Hand-in", {
        take = loc("outside", 1446, 2, 2, "Giver"),
        hand = { kind = "item" },
    })
    local out = run(snap({ itemTake, itemObjective, itemHand }, { 1101, 1102, 1103 }),
        "before", state({ quests = { [1102] = "active", [1103] = "active_complete" } }))
    ok(blocked(out, 1101) and blocked(out, 1101).code == "pickup_item",
        "item-start pickup is explicit")
    ok(blocked(out, 1102) and blocked(out, 1102).code == "objective_item",
        "item objective is explicit")
    ok(blocked(out, 1103) and blocked(out, 1103).code == "handin_item",
        "item hand-in is explicit")
    ok(#out.stops == 0, "item steps never fabricate a location")
end

-- 13. Candidate closure and unrelated records -----------------------------------
do
    local third = quest(1203, "Third", { take = loc("outside", 1446, 1, 1, "Giver") })
    local second = quest(1202, "Second", { pre = { 1203 },
        take = loc("outside", 1446, 2, 2, "Giver") })
    local first = quest(1201, "First", { pre = { 1202 },
        take = loc("outside", 1446, 3, 3, "Giver") })
    local unrelated = quest(1299, "Unrelated", { take = loc("outside", 1446, 4, 4, "Giver") })
    local out = run(snap({ first, second, third, unrelated }, { 1201 }), "before", state())
    ok(action(out, 1203, "take") ~= nil, "prerequisite closure expands beyond candidates")
    ok(action(out, 1201) == nil and action(out, 1202) == nil,
        "closed prerequisite stages are not all presented as pickups")
    ok(action(out, 1299) == nil and blocked(out, 1299) == nil,
        "unrelated quests outside the candidate closure are ignored")
    ok(out.counts.quests == 3, "counts reflect the candidate closure only")

    local allOut = run(snap({ first, second, third, unrelated }, nil), "before", state())
    ok(action(allOut, 1299, "take") ~= nil,
        "candidates=nil plans every known quest")
end

-- 14. Grouping at one location and stop ordering --------------------------------
do
    local one = quest(1301, "One", { take = loc("outside", 1446, 50, 50, "Shared", 9500) })
    local two = quest(1302, "Two", { take = loc("outside", 1446, 50, 50, "Shared", 9500) })
    local other = quest(1303, "Other", { take = loc("outside", 1446, 50, 50, "Different", 9501) })
    local out = run(snap({ one, two, other }, { 1301, 1302, 1303 }), "before", state())
    ok(#out.stops == 2, "same NPC/coords group; different NPC does not")
    local shared = stopWith(out, 1301)
    ok(shared and #shared.actions == 2 and #shared.questIDs == 2,
        "shared stop keeps both actions and both quest IDs")
    ok(shared and shared.questIDs[1] == 1301 and shared.questIDs[2] == 1302,
        "grouped quest IDs stay separate and ordered")
    ok(shared and type(shared.acceptIDs) == "table" and #shared.acceptIDs == 2
        and shared.acceptIDs[1] == 1301 and shared.acceptIDs[2] == 1302,
        "shared pickup stop lists every take quest in acceptIDs")

    local readyHand = quest(1332, "Ready Hand", {
        take = loc("outside", 1446, 50, 50, "Shared", 9500),
        hand = loc("outside", 1446, 50, 50, "Shared", 9500),
    })
    local activeObj = quest(1333, "Active Obj", {
        take = loc("outside", 1446, 50, 50, "Shared", 9500),
        objective = loc("outside", 1446, 50, 50, "Shared", 9500),
    })
    local mixedTake = quest(1331, "Mixed Take", {
        take = loc("outside", 1446, 50, 50, "Shared", 9500),
    })
    local mixedOut = run(snap({ mixedTake, readyHand, activeObj }, { 1331, 1332, 1333 }), "before",
        state({ quests = { [1332] = "active_complete", [1333] = "active" } }))
    local mixedStop = stopWith(mixedOut, 1332)
    ok(mixedStop and mixedStop == stopWith(mixedOut, 1331)
        and mixedStop == stopWith(mixedOut, 1333),
        "mixed take/hand-in/objective actions at one location share a stop")
    ok(mixedStop and #mixedStop.acceptIDs == 1 and mixedStop.acceptIDs[1] == 1331,
        "acceptIDs includes only the take substep, never hand-in or objective IDs")
    ok(mixedStop and #mixedStop.handins == 1 and mixedStop.handins[1] == 1332
        and #mixedStop.questIDs == 3,
        "hand-in metadata and full questIDs stay unchanged beside acceptIDs")
    local handOnly = run(snap({ readyHand }, { 1332 }), "before",
        state({ quests = { [1332] = "active_complete" } }))
    ok(handOnly.stops[1] and type(handOnly.stops[1].acceptIDs) == "table"
        and #handOnly.stops[1].acceptIDs == 0,
        "hand-in-only stop has no acceptIDs gate")

    local a = quest(1311, "A", { take = loc("outside", 1446, 10, 10, "A", 9101) })
    local b = quest(1312, "B", { pre = { 1311 }, take = loc("outside", 1446, 20, 20, "B", 9102) })
    local firstRun = run(snap({ a, b }, { 1311, 1312 }), "before",
        state({ completed = { 1311 } }))
    local secondRun = run(snap({ a, b }, { 1311, 1312 }), "before",
        state({ completed = { 1311 } }))
    ok(firstRun.stops[1].questIDs[1] == secondRun.stops[1].questIDs[1],
        "identical input produces deterministic stop order")
end

-- 15. State normalization aliases ----------------------------------------------
do
    local a = quest(1401, "Ready One", {
        take = loc("outside", 1446, 1, 1, "Giver"),
        hand = loc("outside", 1446, 2, 2, "Turn-in"),
    })
    local b = quest(1402, "Ready Two", {
        take = loc("outside", 1446, 3, 3, "Giver"),
        hand = loc("outside", 1446, 4, 4, "Turn-in"),
    })
    local c = quest(1403, "Ready Three", {
        take = loc("outside", 1446, 5, 5, "Giver"),
        hand = loc("outside", 1446, 6, 6, "Turn-in"),
    })
    local d = quest(1404, "Active Objective", {
        take = loc("outside", 1446, 7, 7, "Giver"),
        objective = loc("outside", 1446, 8, 8, "Objective"),
    })
    local e = quest(1405, "Completed Alias", {
        take = loc("outside", 1446, 9, 9, "Giver"),
    })
    local s = snap({ a, b, c, d, e }, { 1401, 1402, 1403, 1404, 1405 })
    local out = run(s, "after", state({
        active = { [1401] = { isComplete = true }, [1402] = { isComplete = 1 },
            [1403] = { complete = true }, [1404] = { isComplete = false } },
        completed = { 1405 },
    }))
    ok(action(out, 1401, "handin") and action(out, 1402, "handin") and action(out, 1403, "handin"),
        "active.isComplete/complete aliases are recognized as ready hand-ins")
    ok(action(out, 1404) == nil and inProgress(out, 1404) ~= nil,
        "active.isComplete=false stays in progress")
    ok(action(out, 1405) == nil, "completed alias suppresses action")

    local unknown = quest(1406, "Unknown Alias", {
        take = loc("outside", 1446, 10, 10, "Giver"),
    })
    out = run(snap({ unknown }, { 1406 }), "before", state({ unknown = { 1406 } }))
    ok(blocked(out, 1406) and blocked(out, 1406).code == "state_unknown",
        "unknown set alias blocks pickup")
end

-- 16. Replan cleanly as live state changes --------------------------------------
do
    local a = quest(1501, "Step One", {
        take = loc("outside", 1446, 1, 1, "Giver"),
        objective = loc("outside", 1446, 2, 2, "Objective"),
        hand = loc("outside", 1446, 3, 3, "Turn-in"),
    })
    local b = quest(1502, "Step Two", {
        pre = { 1501 },
        take = loc("outside", 1446, 4, 4, "Giver"),
        objective = loc("outside", 1446, 5, 5, "Objective"),
        hand = loc("outside", 1446, 6, 6, "Turn-in"),
    })
    local s = snap({ a, b }, { 1501, 1502 })

    local out = run(s, "before", state())
    ok(action(out, 1501, "take") and action(out, 1502) == nil,
        "replan 1: first pickup only")

    out = run(s, "before", state({ completed = { 1501 } }))
    ok(action(out, 1502, "take") ~= nil and action(out, 1501) == nil,
        "replan 2: completed pickup unlocks the second pickup and is not repeated")

    out = run(s, "before", state({ completed = { 1501 }, quests = { [1502] = "active" } }))
    ok(action(out, 1502, "objective") ~= nil and action(out, 1502, "take") == nil,
        "replan 3: active quest advances to its objective")

    out = run(s, "before", state({ completed = { 1501 }, quests = { [1502] = "active_complete" } }))
    ok(action(out, 1502, "handin") ~= nil and action(out, 1502, "objective") == nil,
        "replan 4: completed objectives advance to the hand-in")

    out = run(s, "before", state({ completed = { 1501, 1502 } }))
    ok(#out.stops == 0 and out.complete == true,
        "replan 5: all turned in is complete with no stops")
end

-- 17. Entrance pass-through and no mutation ------------------------------------
do
    local q = quest(1601, "Entrance Quest", { take = loc("outside", 1446, 10, 10, "Giver") })
    local entrance = { z = 1477, x = 69.9, y = 53.5, npc = "Door", unverified = true }
    local s = snap({ q }, { 1601 }, "Test Dungeon", entrance)
    local out = run(s, "before", state())
    ok(out.entrance == entrance, "entrance is passed through unchanged")
    ok(stopWith(out, 1601) ~= nil and #out.stops == 1,
        "entrance is not added as a quest stop by the chain planner")
    ok(notesContain(out, "unverified"), "an unverified entrance is surfaced as a note")

    local takeX = s.quests[1601].take.x
    local preCount = #s.quests[1601].pre
    run(s, "before", state())
    ok(s.quests[1601].take.x == takeX and #s.quests[1601].pre == preCount,
        "planner does not mutate the snapshot")
end

-- 18. Active state with an unmet prerequisite is surfaced as a conflict --------
do
    local pre = quest(1701, "Not Done Pre", {
        take = loc("outside", 1446, 1, 1, "Giver"),
    })
    local active = quest(1702, "Odd Active", {
        pre = { 1701 },
        take = loc("outside", 1446, 2, 2, "Giver"),
        objective = loc("outside", 1446, 3, 3, "Objective"),
    })
    local out = run(snap({ pre, active }, { 1702 }), "before",
        state({ quests = { [1702] = "active" } }))
    ok(action(out, 1702, "objective") ~= nil,
        "active quest still advances to its objective")
    ok(notesContain(out, "active") and notesContain(out, "prerequisite"),
        "active-but-unmet-prerequisite conflict is surfaced, not hidden")
end

-- 19. Both phase, before-phase hand-ins, and remaining state aliases ----------
do
    local takeQ = quest(1801, "Take Me", { take = loc("outside", 1446, 10, 10, "Giver") })
    local objectiveQ = quest(1802, "Objective Me", {
        take = loc("outside", 1446, 20, 20, "Giver"),
        objective = loc("outside", 1446, 21, 21, "Objective"),
    })
    local readyQ = quest(1803, "Ready Me", {
        take = loc("outside", 1446, 30, 30, "Giver"),
        hand = loc("outside", 1446, 31, 31, "Turn-in"),
    })
    local s = snap({ takeQ, objectiveQ, readyQ }, { 1801, 1802, 1803 })
    local live = state({ quests = { [1802] = "active", [1803] = "active_complete" } })
    local out = run(s, "both", live)
    ok(action(out, 1801, "take") and action(out, 1802, "objective") and action(out, 1803, "handin"),
        "both phase exposes pickup, objective and ready hand-in frontiers")
    ok(#out.stops == 3 and out.complete == false, "both phase keeps all three distinct stops")

    out = run(s, "before", live)
    ok(action(out, 1803, "handin") ~= nil,
        "before phase still routes an already-completed outside hand-in")

    local unknownActive = quest(1804, "Unknown Active", {
        take = loc("outside", 1446, 40, 40, "Giver"),
    })
    out = run(snap({ unknownActive }, { 1804 }), "before",
        state({ active = { [1804] = { state = "unknown" } } }))
    ok(blocked(out, 1804) and blocked(out, 1804).code == "state_unknown",
        "an active-map entry marked unknown is not silently treated as active")

    local completedString = quest(1805, "Completed String", {
        take = loc("outside", 1446, 50, 50, "Giver"),
    })
    out = run(snap({ completedString }, { 1805 }), "before",
        state({ completed = { "1805" } }))
    ok(action(out, 1805) == nil and out.complete == true and out.status == "complete",
        "a string-id completion array is recognized")

    local allowedClasses = quest(1806, "Allowed Classes", {
        classOnly = { 3, "PALADIN" },
        take = loc("outside", 1446, 60, 60, "Giver"),
    })
    out = run(snap({ allowedClasses }, { 1806 }), "before", state({ class = 3 }))
    ok(action(out, 1806, "take") ~= nil,
        "a class allow-list accepts a numeric live class id")

    local stringLevel = quest(1807, "String Level", {
        required = "50",
        take = loc("outside", 1446, 70, 70, "Giver"),
    })
    out = run(snap({ stringLevel }, { 1807 }), "before", state({ level = 50 }))
    ok(action(out, 1807, "take") ~= nil, "a numeric-string level requirement is normalized")

    local tableSame = quest(1808, "Table Same", {
        take = loc("outside", 1446, 80, 80, "Giver", 9800),
        hand = { kind = "same" },
    })
    out = run(snap({ tableSame }, { 1808 }), "after",
        state({ quests = { [1808] = "active_complete" } }))
    ok(action(out, 1808, "handin") and action(out, 1808).location.x == 80,
        "hand={kind='same'} resolves to the trusted pickup location")

    local malformedPre = quest(1809, "Malformed Pre", {
        take = loc("outside", 1446, 90, 90, "Giver"),
    })
    malformedPre.pre = { [101] = true }
    out = run(snap({ malformedPre }, { 1809 }), "before", state())
    ok(blocked(out, 1809) and blocked(out, 1809).code == "prerequisite_missing",
        "a non-array prerequisite field is refused as missing data")

    local noNpc = quest(1810, "No Npc", {
        take = { kind = "outside", z = 1446, x = 95, y = 95 },
    })
    out = run(snap({ noNpc }, { 1810 }), "before", state())
    ok(stopWith(out, 1810) and stopWith(out, 1810).npc == "Quest stop",
        "a missing NPC name gets a neutral stop label, not a fabricated NPC")
end

-- 20. CharacterState shape, JournalData snapshot fields, inside item steps ------
do
    local ready = quest(1901, "Client Ready", {
        take = loc("outside", 1446, 1, 1, "Giver"),
        hand = loc("outside", 1446, 2, 2, "Turn-in"),
    })
    local done = quest(1902, "Client Done", { take = loc("outside", 1446, 3, 3, "Giver") })
    local active = quest(1903, "Client Active", {
        take = loc("outside", 1446, 4, 4, "Giver"),
        objective = loc("outside", 1446, 5, 5, "Objective"),
    })
    local available = quest(1904, "Client Available", { take = loc("outside", 1446, 6, 6, "Giver") })
    local failed = quest(1905, "Client Failed", { take = loc("outside", 1446, 7, 7, "Giver") })
    local s = snap({ ready, done, active, available, failed }, { 1901, 1902, 1903, 1904, 1905 })
    local live = {
        level = 60, faction = "Alliance", class = "HUNTER",
        quest = {
            [1901] = "complete",   -- active, objectives complete: ready to hand in
            [1902] = "done",       -- turned in
            [1903] = "active",     -- in log, incomplete
            [1904] = "available",  -- not started
            [1905] = "failed",     -- unusable live state
        },
    }
    local out = run(s, "before", live)
    ok(action(out, 1901, "handin") ~= nil,
        "CharacterState 'complete' is a ready hand-in, not a turned-in quest")
    ok(action(out, 1902) == nil and #out.completed == 1,
        "CharacterState 'done' is completed")
    ok(action(out, 1903, "objective") ~= nil, "CharacterState 'active' advances the objective")
    ok(action(out, 1904, "take") ~= nil, "CharacterState 'available' is a pickup frontier")
    ok(blocked(out, 1905) and blocked(out, 1905).code == "state_unknown",
        "CharacterState 'failed' is explicit unknown, not eligible")
    ok(#out.stops == 3, "CharacterState-shaped live state produces the expected frontiers")

    out = run(snap({ ready }, { 1901 }), "after",
        state({ quests = { [1901] = "complete" } }))
    ok(action(out, 1901, "handin") ~= nil,
        "an ambiguous canonical 'complete' token is a ready hand-in, never turned in")

    local journalName = quest(1911, "Named", { take = loc("outside", 1446, 8, 8, "Giver") })
    local journalSnapshot = {
        dungeon = "Synthetic Dungeon",
        candidates = { 1911 },
        quests = { [1911] = journalName },
        entrance = { z = 1477, x = 10, y = 20, npc = "Door" },
        warnings = { "adapter warning" },
    }
    out = run(journalSnapshot, "before", state())
    ok(out.dungeonName == "Synthetic Dungeon" and out.dungeon == "Synthetic Dungeon",
        "JournalData snapshot.dungeon is used as the display name")
    ok(out.snapshotWarnings == journalSnapshot.warnings,
        "adapter warnings are passed through for the UI")

    local sideQuest = quest(1912, "Side Alias", { take = loc("outside", 1446, 13, 13, "Giver") })
    sideQuest.faction = nil
    sideQuest.side = "A"
    out = run(snap({ sideQuest }, { 1912 }), "before", state())
    ok(action(out, 1912, "take") ~= nil, "a side alias is accepted when faction is absent")

    local itemTakeInside = quest(1921, "Item Take Inside", {
        take = { kind = "item", inside = true },
    })
    out = run(snap({ itemTakeInside }, { 1921 }), "before", state())
    ok(inside(out, 1921) and inside(out, 1921).item == true and action(out, 1921) == nil,
        "an item start explicitly inside the dungeon is surfaced as an inside step")
    ok(blocked(out, 1921) == nil, "an inside item start is not mislabeled as an unknown pickup")

    local itemObjectiveInside = quest(1922, "Item Objective Inside", {
        take = loc("outside", 1446, 9, 9, "Giver"),
        objective = { kind = "item", inside = true },
    })
    out = run(snap({ itemObjectiveInside }, { 1922 }), "before",
        state({ quests = { [1922] = "active" } }))
    ok(inside(out, 1922) ~= nil and inProgress(out, 1922) ~= nil,
        "an inside item objective is surfaced as an inside step")

    local itemHandInside = quest(1923, "Item Hand Inside", {
        take = loc("outside", 1446, 10, 10, "Giver"),
        hand = { kind = "item", inside = true },
    })
    out = run(snap({ itemHandInside }, { 1923 }), "after",
        state({ quests = { [1923] = "active_complete" } }))
    ok(inside(out, 1923) ~= nil and action(out, 1923) == nil,
        "an inside item hand-in is surfaced without an outside stop")

    local preItem = quest(1931, "Pre Item", {
        take = loc("outside", 1446, 11, 11, "Giver"),
        objective = { kind = "item", inside = true },
    })
    local dependent = quest(1932, "After Item", {
        pre = { 1931 },
        take = loc("outside", 1446, 12, 12, "Giver"),
    })
    out = run(snap({ preItem, dependent }, { 1932 }), "before",
        state({ quests = { [1931] = "active" }, insideDungeon = false }))
    ok(blocked(out, 1932) and blocked(out, 1932).code == "prior_dungeon_trip",
        "an active inside item objective counts as a prior dungeon-trip dependency")
    ok(priorTrip(out, 1931) ~= nil, "inside item prerequisite is recorded as a prior trip")
end

do
    local q = quest(1990, "Gather multiple items", {})
    q.objectiveGoals = {
        {itemID=301,count=3,location=loc("outside", 10, 20, 30, "A")},
        {itemID=302,count=4,location=loc("outside", 11, 40, 50, "B")},
    }
    local live = state({quests={[1990]="active"}})
    live.itemCounts={[301]=3,[302]=1}
    local out = run(snap({q},{1990}), "before", live)
    ok(#out.stops==1 and out.stops[1].npc=="B", "skip completed journal item goals and route remaining goals")
    ok(out.stops[1] and out.stops[1].actions[1]:find("B", 1, true),
        "goal action says what to collect, not just the quest name")
    live.itemCounts={}
    out = run(snap({q},{1990}), "before", live)
    ok(#out.stops==2, "unreadable item counts retain every journal goal")
    live.itemCounts={[301]=3,[302]=4}
    out = run(snap({q},{1990}), "before", live)
    ok(#out.stops==0 and #out.notes>0, "all items held does not pretend the quest is turned in")
end

do
    local q=quest(1991,"Before",{take=loc("outside",1,10,10,"A")})
    local later=quest(1992,"After",{pre={1991},take=loc("outside",2,20,20,"B")})
    local forecast=assert(CP.Forecast(snap({q,later},{1992}),"before",state()))
    local function future(id,kind)
        for _,x in ipairs(forecast.steps) do if x.id==id and x.kind==kind and x.future then return true end end
    end
    ok(future(1992,"take"),"forecast includes locked pickup")
    ok(not future(1991,"take"),"forecast does not duplicate current action")
    local denied=quest(1993,"Mage target",{classOnly="MAGE",pre={1991},take=loc("outside",3,30,30,"C")})
    forecast=assert(CP.Forecast(snap({q,denied},{1993}),"before",state()))
    ok(#forecast.steps==0,"ineligible dungeon quest cannot leak prerequisite work")
    local illegal=run(snap({q,denied},{1993}),"before",state())
    ok(#illegal.stops==0,"planner does not route prerequisites of an ineligible dungeon quest")
end

-- 21. Choice-group OR chains: singleton -> choice(two alts) -> singleton ---------
do
    local altA = quest(8420, "Hot Alternative", { take = loc("outside", 1446, 1, 1, "Alt A"), doneBy = { 8419 } })
    local altB = quest(8419, "Imp Alternative", { take = loc("outside", 1446, 2, 2, "Alt B"), doneBy = { 8420 } })
    local mid = quest(8421, "Middle", {
        preGroups = { { mode = "any", ids = { 8420, 8419 }, choice = "felcloth" } },
        take = loc("outside", 1446, 3, 3, "Middle"),
    })
    local final = quest(8422, "Final", {
        preGroups = { { mode = "any", ids = { 8420, 8419 }, choice = "felcloth" },
            { mode = "all", ids = { 8421 } } },
        take = loc("outside", 1446, 4, 4, "Final"),
    })
    local s = snap({ altA, altB, mid, final }, { 8422 })
    local savedIDs = s.quests[8422].preGroups[1].ids[1]

    local out = run(s, "before", state())
    ok(not action(out, 8419, "take") and not action(out, 8420, "take")
        and notesContain(out, "Choose one"),
        "unselected alternatives are shown as a choice, not both routed")
    ok(action(out, 8421) == nil and blocked(out, 8421)
        and blocked(out, 8421).code == "prerequisite_pending",
        "the singleton after the choice waits for either alternative")
    ok(action(out, 8422) == nil and blocked(out, 8422)
        and blocked(out, 8422).code == "prerequisite_pending",
        "the final stage does not flatten the choice into an impossible AND")
    ok(not out.complete, "unresolved choices do not pretend the chain is complete")

    out = run(s, "before", state({ completed = { 8420 } }))
    ok(action(out, 8421, "take") ~= nil,
        "completing either alternative unlocks the singleton after the choice")
    ok(action(out, 8419) == nil and action(out, 8420) == nil,
        "a completed alternative suppresses both side pickups")
    local b = blocked(out, 8422)
    ok(b and b.code == "prerequisite_pending" and #b.waitingOn == 1 and b.waitingOn[1] == 8421,
        "the final stage waits only on the last singleton")

    out = run(s, "before", state({ completed = { 8419 } }))
    ok(action(out, 8421, "take") ~= nil and action(out, 8420) == nil,
        "the other alternative symmetrically unlocks the singleton")

    out = run(s, "before", state({ quests = { [8419] = "active" } }))
    ok(action(out, 8420, "take") == nil,
        "an active choice suppresses the other alternative without faking completion")
    b = blocked(out, 8421)
    ok(b and b.code == "prerequisite_pending" and #b.waitingOn == 1 and b.waitingOn[1] == 8419,
        "an active alternative leaves the singleton pending on that alternative")

    out = run(s, "before", state({ completed = { 8420, 8421, 8422 } }))
    ok(out.complete == true and out.status == "complete",
        "one alternative plus the following singletons completes the whole choice chain")
    ok(s.quests[8422].preGroups[1].ids[1] == savedIDs,
        "OR-chain planning does not mutate the snapshot")
end

-- Mutually exclusive alternatives are options, never mandatory route stops.
do
    local a = quest(9301, "Alternative A", { take=loc("outside", 1446, 10, 10, "A") })
    local b = quest(9302, "Alternative B", { take=loc("outside", 1446, 20, 20, "B") })
    local final = quest(9303, "Final", {
        preGroups={{mode="any",ids={9301,9302},choice="one"}},
        take=loc("outside",1446,30,30,"Final"),
    })
    local out = run(snap({a,b,final},{9303}), "before", state())
    local routed = 0
    for _, stop in ipairs(out.stops) do
        for _, id in ipairs(stop.questIDs) do
            if id == 9301 or id == 9302 then routed = routed + 1 end
        end
    end
    ok(routed < 2, "a choice group must not route the player to both exclusive options")
    local forecast = assert(CP.Forecast(snap({a,b,final},{9303}), "before", state()))
    local alternatives = 0
    for _, step in ipairs(forecast.steps) do
        if step.id == 9301 or step.id == 9302 then alternatives = alternatives + 1 end
    end
    ok(alternatives == 0, "an unresolved choice is not shown as two mandatory future pickups")
    out = run(snap({a,b,final},{9303}), "before", state({completed={9301,9303}}))
    ok(out.complete, "one completed branch satisfies choice completion without extra doneBy metadata")
    out = run(snap({a,b,final},{9302,9303}), "before", state({completed={9301,9303}}))
    ok(not out.complete, "a separate candidate still requires completion even when it is also a choice")
    local other = quest(9304, "Other target", {
        preGroups={{mode="all",ids={9302}}},take=loc("outside",1446,40,40,"Other"),
    })
    out = run(snap({a,b,final,other},{9303,9304}), "before",
        state({completed={9301,9303,9304}}))
    ok(not out.complete, "a choice alternative independently required elsewhere is not marked completed")
    out = run(snap({a,b,final,other},{9303,9304}), "before", state({completed={9301,9303}}))
    ok(action(out,9302,"take") ~= nil,
        "a completed choice must not suppress a separately mandatory prerequisite")
    local c = quest(9305,"Third",{take=loc("outside",1446,50,50,"C")})
    local another = quest(9306,"Another choice",{
        preGroups={{mode="any",ids={9302,9305},choice="other"}},
        take=loc("outside",1446,60,60,"Another"),
    })
    out = run(snap({a,b,c,final,another},{9303,9306}), "before",
        state({completed={9301,9303,9306}}))
    ok(not out.complete, "one fulfilled OR group cannot satisfy an overlapping unfulfilled group")
    out = run(snap({a,b,c,final,another},{9303,9306}), "before",
        state({completed={9301,9305,9303,9306}}))
    ok(out.complete, "each completed overlapping OR group is sufficient without completing the shared option")
    out = run(snap({a,b,c,final,another},{9303,9306}), "before",
        state({completed={9301,9302,9303,9306}}))
    ok(out.complete, "a shared completed option satisfies both overlapping OR groups")
end

-- Item counts may be unreadable/secret even when GetItemCount exists.
do
    local q = quest(9401, "Counted objective", { objective = loc("inside") })
    q.objectiveGoals = {{itemID=777,count=2,location=loc("outside",1446,20,20,"Goal")}}
    local player = state({quests={[9401]="active"}})
    player.itemCounts = {[777]=42}
    local previous = issecretvalue
    issecretvalue = function(value) return value == 42 end
    local out = run(snap({q},{9401}), "before", player)
    issecretvalue = previous
    ok(action(out, 9401, "objective") ~= nil,
        "secret item counts must not be compared or treated as complete")
end

do
    local q = quest(9501, "Malformed grouped prerequisite", {
        preGroups={{mode="all",ids={[2]=9502}}},
        take=loc("outside",1446,20,20,"Giver"),
    })
    local out = run(snap({q},{9501}), "before", state())
    ok(not action(out,9501,"take") and blocked(out,9501),
        "sparse prerequisite IDs fail closed rather than becoming an empty group")
    local prior = quest(9502,"Completed first",{take=loc("outside",1446,10,10,"First")})
    q.preGroups = {{mode="all",ids={[1]=9502,[3]=9503}}}
    out = run(snap({q,prior},{9501}), "before", state({completed={9502}}))
    ok(not action(out,9501,"take") and blocked(out,9501),
        "a sparse group with a completed first ID must not hide a later prerequisite")
end

-- 22. Breadcrumbs are optional and never gate the following quest ----------------
do
    local first = quest(9001, "First Step", { take = loc("outside", 1446, 10, 10, "First") })
    local crumb = quest(9003, "Crumb Lead", {
        optional = true, breadcrumb = true,
        doneBy = { 9004 }, doneByLog = { 9004 }, suppressedBy = { 9004 },
        take = loc("outside", 1446, 11, 11, "Crumb"),
    })
    local final = quest(9004, "Chain Final", {
        preGroups = { { mode = "all", ids = { 9001 } } },
        optionalIDs = { 9003 },
        take = loc("outside", 1446, 12, 12, "Final"),
    })
    local s = snap({ first, crumb, final }, { 9004 })

    local out = run(s, "before", state())
    ok(action(out, 9001, "take") ~= nil and action(out, 9003) == nil
        and stopWith(out, 9003) == nil,
        "a breadcrumb is never routed as a pickup or stop, even unsuppressed")
    ok(skipped(out, 9003) ~= nil and skipped(out, 9003).breadcrumb == true
        and skipped(out, 9003).optional == true,
        "an unsuppressed breadcrumb is recorded as an optional skip")
    ok(action(out, 9004) == nil and blocked(out, 9004)
        and blocked(out, 9004).code == "prerequisite_pending",
        "the breadcrumb is not required before the following quest")

    local fc = CP.Forecast(s, "before", state())
    local crumbFuture = false
    for _, step in ipairs(fc.steps) do if step.id == 9003 then crumbFuture = true end end
    ok(not crumbFuture, "a breadcrumb never appears in the locked future forecast")

    -- A breadcrumb that is already in the quest log is still not routed.
    out = run(s, "before", state({ quests = { [9003] = "active" } }))
    ok(stopWith(out, 9003) == nil and action(out, 9003) == nil
        and skipped(out, 9003) ~= nil,
        "an active breadcrumb is skipped instead of planned for its objective or hand-in")

    out = run(s, "before", state({ completed = { 9001 } }))
    ok(action(out, 9004, "take") ~= nil,
        "the following quest is available even though the breadcrumb was never done")

    out = run(s, "before", state({ quests = { [9004] = "active" } }))
    ok(skipped(out, 9003) ~= nil and action(out, 9003) == nil,
        "a breadcrumb is skipped once its follower is active in the log")

    out = run(s, "before", state({ completed = { 9001, 9004 } }))
    ok(out.complete == true,
        "optional breadcrumbs never prevent a completed plan from being complete")
    ok(skipped(out, 9003) ~= nil or action(out, 9003) == nil,
        "a completed follower suppresses the breadcrumb pickup")
end

-- 23. itemStep pseudo-ids are explicit item blockers, never phantom quests ------
do
    local item = quest(9102, "Item Started", {
        preGroups = { { mode = "item", id = 9101, name = "Token",
            item = { id = 555, name = "Token" }, inside = true } },
        take = loc("outside", 1446, 20, 20, "Giver"),
        objective = loc("outside", 1446, 21, 21, "Objective"),
    })
    local out = run(snap({ item }, { 9102 }), "before", state())
    local b = blocked(out, 9102)
    ok(b and b.code == "item_step_required",
        "an unsolved item step blocks the dependent quest explicitly")
    ok(itemStep(out, 9101) and itemStep(out, 9101).item.id == 555
        and itemStep(out, 9101).inside == true,
        "the item step is surfaced with its item metadata")
    ok(action(out, 9101) == nil and stopWith(out, 9101) == nil,
        "the item pseudo-id is never turned into a fake quest stop")
    ok(#out.completed == 0 and out.complete == false,
        "an item pseudo-id is never counted as a completed quest")
    ok(b.items and b.items[1] and b.items[1].item.id == 555,
        "the blocker keeps the required item instead of dropping it")

    out = run(snap({ item }, { 9102 }), "before", state({ quests = { [9102] = "active" } }))
    ok(action(out, 9102, "objective") ~= nil and #out.itemSteps == 0,
        "once the item-started quest is active, the item stage is satisfied")
    ok(blocked(out, 9102) == nil, "the satisfied item stage no longer blocks")

    out = run(snap({ item }, { 9102 }), "before", state({ completed = { 9102 } }))
    ok(out.complete == true and #out.itemSteps == 0,
        "a completed item-started quest completes without querying a phantom item quest")

    out = run(snap({ item }, { 9102 }), "before", state({ itemCounts = { [555] = 1 } }))
    ok(action(out, 9102, "take") ~= nil and #out.itemSteps == 0,
        "possessing the step item satisfies it before the quest is taken")
    ok(blocked(out, 9102) == nil, "a satisfied item step no longer blocks the pickup")

    out = run(snap({ item }, { 9102 }), "before", state({ itemCounts = { [555] = 0 } }))
    ok(blocked(out, 9102) and blocked(out, 9102).code == "item_step_required",
        "a zero bag count never satisfies the item step")

    local counted = quest(9103, "Counted Item Started", {
        preGroups = { { mode = "item", id = 9101, name = "Token",
            item = { id = 555, name = "Token", count = 2 } } },
        take = loc("outside", 1446, 22, 22, "Giver"),
    })
    out = run(snap({ counted }, { 9103 }), "before", state({ itemCounts = { [555] = 1 } }))
    ok(blocked(out, 9103) and blocked(out, 9103).code == "item_step_required",
        "an explicit required count is not met by a partial bag count")
    out = run(snap({ counted }, { 9103 }), "before", state({ itemCounts = { [555] = 2 } }))
    ok(action(out, 9103, "take") ~= nil and #out.itemSteps == 0,
        "an explicit required count is met by a full bag count")
end

-- 24. Group cycles are still refused --------------------------------------------
do
    local x = quest(9201, "Group X", {
        preGroups = { { mode = "any", ids = { 9202 } } },
        take = loc("outside", 1446, 30, 30, "X"),
    })
    local y = quest(9202, "Group Y", {
        preGroups = { { mode = "all", ids = { 9201 } } },
        take = loc("outside", 1446, 31, 31, "Y"),
    })
    local out = run(snap({ x, y }, { 9201 }), "before", state())
    ok(blocked(out, 9201) and blocked(out, 9201).code == "prerequisite_cycle",
        "a cycle through an OR group is detected")
    ok(#out.stops == 0 and out.complete == false,
        "a cyclic OR group produces no invented stops")
end

-- 25. Supplementary multi-target objectives route every known outside point ---
do
    local q = quest(9301, "Multi Target", {
        objective = { kind = "unknown", reason = "multiple QuestieDB objective targets", multi = true },
        objectivePoints = {
            loc("outside", 1436, 44.6, 20.0, "Kobold Digger"),
            loc("outside", 1436, 28.9, 48.7, "Riverpaw Miner"),
        },
        hand = { kind = "unknown", reason = "no structured turn-in location" },
    })
    local out = run(snap({ q }, { 9301 }), "before", state({ quests = { [9301] = "active" } }))
    local count = 0
    for _, a in ipairs(out.actions) do
        if a.id == 9301 and a.kind == "objective" then count = count + 1 end
    end
    ok(count == 2, "every known outside objective point becomes an objective action")
    ok(#out.stops == 2, "each distinct objective point is its own stop")
    ok(inProgress(out, 9301) and inProgress(out, 9301).routable == true,
        "the multi-point objective stays in progress and routeable")
    ok(blocked(out, 9301) == nil, "a routeable multi-point objective is not blocked")

    local inside = quest(9302, "Inside Multi", {
        objective = { kind = "inside", space = "instance" },
        objectivePoints = { loc("outside", 1436, 44.6, 20.0, "Outside Target") },
    })
    local out2 = run(snap({ inside }, { 9302 }), "before", state({ quests = { [9302] = "active" } }))
    ok(#out2.actions == 0 and #out2.inside == 1,
        "an explicit journal inside objective is not replaced by outside points")

    local bad = quest(9303, "Bad Points", {
        objective = { kind = "unknown", reason = "no structured objective location" },
        objectivePoints = { { kind = "unknown", reason = "no data" } },
    })
    local out3 = run(snap({ bad }, { 9303 }), "before", state({ quests = { [9303] = "active" } }))
    ok(#out3.actions == 0 and blocked(out3, 9303) and blocked(out3, 9303).code == "objective_unknown",
        "points without coordinates fall back to an unknown-objective blocker")
end

-- 26. Repeatable pickup stops carry an active-log gate marker ------------------
do
    local q = quest(9401, "Repeatable Pickup", {
        repeatable = true,
        take = loc("outside", 1436, 44.6, 20.0, "Repeat Giver"),
    })
    local out = run(snap({ q }, { 9401 }), "before", state({ quests = { [9401] = "available" } }))
    local a = action(out, 9401, "take")
    ok(a ~= nil, "repeatable take action is planned when live state says available")
    ok(a and a.repeatable == true, "take action marks repeatable quests")
    ok(#out.stops == 1 and out.stops[1].acceptIDs and out.stops[1].acceptIDs[1] == 9401,
        "repeatable pickup stop still records its take quest id")
    ok(out.stops[1].activeAcceptIDs and out.stops[1].activeAcceptIDs[1] == 9401,
        "repeatable pickup stop marks the id as requiring an active log entry")
    local normal = quest(9402, "Normal Pickup", {
        take = loc("outside", 1436, 45.0, 20.0, "Normal Giver"),
    })
    local out2 = run(snap({ normal }, { 9402 }), "before", state({ quests = { [9402] = "available" } }))
    ok(#out2.stops == 1 and out2.stops[1].acceptIDs and out2.stops[1].acceptIDs[1] == 9402,
        "normal pickup stop records its take quest id")
    ok(not out2.stops[1].activeAcceptIDs or #out2.stops[1].activeAcceptIDs == 0,
        "normal pickup stops do not require an active log entry")
end

print(string.format("\n%d checks, %d failures", checks, fails))
os.exit(fails == 0 and 0 or 1)
