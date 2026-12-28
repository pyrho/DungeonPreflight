-- Preview persistence + no-auto-resume contract (P13/P14 approved).
-- Real addon modules (toc-loaded), real Nav/LiveRoute/AutoReplan, stub PathLab
-- and native pin clients. Covers:
--   * P13: saved journeyActive/journeyGoal markers (legacy db.savedState or a
--     character slot) never start a journey, set/clear a PathLab goal or touch
--     a native pin after login / PLAYER_ENTERING_WORLD / reload; after /reload
--     the preview is restored and the player presses Go pickups manually
--     (manual Go takes over a readable existing goal safely);
--   * P14 YES: legacy db.savedState is never imported or displayed and stays
--     byte-for-byte; the player rebuilds the preview once with Plan pickups;
--     legacy db.dungeon selection and unrelated account UI settings survive;
--   * per-character preview storage: hydrated keyed slot, identity nil/secret
--     makes no reads/writes, no identity timers, identity switch never leaks
--     or writes another character's slot, other slot + legacy record stay
--     byte-for-byte intact, secret/malformed records fail closed;
--   * held pickup IDs are inert preview hints only (never a start cause) and
--     still anchor a pending group first on manual Go;
--   * cancellation with identity nil writes nothing, then restoring identity
--     shows the old preview again as a preview only;
--   * stale timers after cancel are inert;
--   * no race / infinite resume chain and no gameplay automation.
-- Run from the repo root: lua5.1 dev/tests/preview_store.lua

local ns, messages, frames, timers = {}, {}, {}, {}
local clock = 0
local identity = { name = "Tester", realm = "TestRealm" }
local secretSentinel = { secret = true }
local failSecretPredicate = false
local function issecretvalue(v)
    if failSecretPredicate then error("issecretvalue exploded") end
    return v == secretSentinel
end
rawset(_G, "issecretvalue", issecretvalue)
DEFAULT_CHAT_FRAME = { AddMessage = function(_, s) messages[#messages + 1] = s end }
UnitLevel = function() return 50 end
UnitFactionGroup = function() return "Alliance" end
UnitClass = function() return "Test", "HUNTER", 3 end
UnitName = function(unit)
    if unit ~= "player" then return nil end
    if not identity then return nil end
    return identity.name
end
GetRealmName = function()
    if not identity then return nil end
    return identity.realm
end
GetTime = function() return clock end
local combat = false
InCombatLockdown = function() return combat end
C_AddOns = { GetAddOnMetadata = function(addon, field)
    if addon == "DungeonPreflight" and field == "Version" then return "0.8.92-test" end
    return "4.0.1"
end }
GetAddOnMetadata = nil
local spotMap, spotX, spotY = 102, .3, .4
C_Map = {
    GetMapInfo = function(id) return { name = "Map " .. tostring(id) } end,
    GetBestMapForUnit = function() return spotMap end,
    GetPlayerMapPosition = function() return { GetXY = function() return spotX, spotY end } end,
}
local done, active, bag = {}, {}, {}
C_QuestLog = {
    IsQuestFlaggedCompleted = function(id) return done[id] or false end,
    GetNumQuestLogEntries = function() return #active end,
    GetInfo = function(i)
        local e = active[i]
        if not e then return nil end
        return { questID = e.questID, isHeader = false, isComplete = e.isComplete == true }
    end,
}
C_Item = { GetItemCount = function(id) return bag[id] or 0 end }
CreateFrame = function(kind)
    local f = { events = {}, scripts = {}, kind = kind }
    function f:RegisterEvent(e) self.events[e] = true end
    function f:UnregisterEvent(e) self.events[e] = nil end
    function f:SetScript(k, v) self.scripts[k] = v end
    frames[#frames + 1] = f
    return f
end
SlashCmdList = {}
local tickers = {}
C_Timer = {
    After = function(delay, fn) timers[#timers + 1] = { at = clock + delay, fn = fn } end,
    NewTicker = function(delay, fn)
        local t = { delay = delay, fn = fn, cancelled = false }
        function t:Cancel() self.cancelled = true; for i, x in ipairs(tickers) do if x == self then table.remove(tickers, i); break end end end
        tickers[#tickers + 1] = t
        return t
    end,
}
local function advance(dt)
    local target = clock + dt
    for n = 1, 20000 do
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
local function fire(e, arg1)
    for _, f in ipairs(frames) do
        if f.events[e] and f.scripts.OnEvent then f.scripts.OnEvent(f, e, arg1) end
    end
end

-- PathLab v3 stub (real 3.4.2 shape; batched callbacks via C_Timer.After(0)).
local function newPathLab(initial)
    local P = { version = 3, current = initial, nextID = initial and initial.id or 0,
        setCalls = 0, clearCalls = 0, subs = {}, queue = {}, flushArmed = false }
    local function tell(ev, id)
        P.queue[#P.queue + 1] = ev
        P.queue[#P.queue + 1] = id
        if not P.flushArmed then
            P.flushArmed = true
            C_Timer.After(0, function()
                P.flushArmed = false
                local q = P.queue; P.queue = {}
                for i = 1, #q, 2 do
                    for _, cb in ipairs(P.subs) do cb(q[i], q[i + 1]) end
                end
            end)
        end
    end
    P.tell = tell
    function P.SetGoal(map, x, y, title, opts)
        P.setCalls = P.setCalls + 1
        opts = opts or {}
        local prev = P.current
        if prev and prev.source == nil and prev.map == map
            and math.abs(prev.x - x) <= 0.017 and math.abs(prev.y - y) <= 0.017
            and prev.owner == opts.owner
            and (prev.held and true or nil) == (opts.hold and true or nil) then
            prev.title = title
            return true, prev.id
        end
        P.nextID = P.nextID + 1
        local g = { id = P.nextID, map = map, x = x, y = y, title = title,
            owner = opts.owner, held = opts.hold and true or nil, source = nil, state = "route" }
        P.current = g
        if prev then tell("replaced", prev.id) end
        return true, g.id
    end
    function P.ClearGoal(id)
        local goal = P.current
        if id == nil or (goal and goal.id == id) then
            if not goal or goal.source then return false end
            P.clearCalls = P.clearCalls + 1
            P.current = nil
            tell("cleared", goal.id)
            return true
        end
        return false
    end
    function P.GetGoal()
        if P.throw then error("goal read failed") end
        local g = P.current
        if not g then return nil end
        return { id = g.id, owner = g.owner, title = g.title, source = g.source,
            held = g.held == true, map = g.map, x = g.x, y = g.y,
            state = g.state or "route", seconds = 30, steps = {} }
    end
    function P.Subscribe(cb)
        P.subs[#P.subs + 1] = cb
        return function()
            for i = #P.subs, 1, -1 do if P.subs[i] == cb then table.remove(P.subs, i) end end
        end
    end
    function P.emit(ev, id) for _, cb in ipairs(P.subs) do cb(ev, id) end end
    return P
end

-- Native pin client stub.
local pin, pinSets, pinClears = nil, 0, 0
C_Map.SetUserWaypoint = function(point)
    pinSets = pinSets + 1
    pin = { uiMapID = point.uiMapID, x = point.position.x, y = point.position.y }
    return true
end
C_Map.ClearUserWaypoint = function() pin = nil; pinClears = pinClears + 1 end
C_Map.GetUserWaypoint = function() return pin end
CreateVector2D = function(x, y) return { x = x, y = y } end

local toc = assert(io.open("DungeonPreflight/DungeonPreflight.toc"))
for line in toc:lines() do
    line = line:match("^%s*(.-)%s*$")
    if line ~= "" and line:sub(1, 1) ~= "#" then
        assert(loadfile("DungeonPreflight/" .. line:gsub("\\", "/")))("DungeonPreflight", ns)
    end
end
toc:close()

-- Deterministic, real-oracle seam (real Nav/LiveRoute/AutoReplan above it).
ns.Nav.TravelSeconds = function(from, to)
    if from.z == to.z then return 1 end
    local d = math.abs((from.x or 0) - (to.x or 0)) + math.abs((from.y or 0) - (to.y or 0))
    return 10 + d * 10
end
ns.SunkenUI = { IsOpen = function() return false end, Refresh = function() end }

local function baseJournal()
    return { ADDON_VERSION = "4.0.1", DB = { ["Sunken Temple"] = { quests = {
        { id = 4101, name = "Alpha", faction = "Alliance", requires = 1, pickup = "Giver M", turnin = "Giver M" },
        { id = 4102, name = "Beta", faction = "Alliance", requires = 1, pickup = "Giver M", turnin = "Giver M" },
        { id = 4103, name = "Gamma", faction = "Alliance", requires = 1, pickup = "Giver G", turnin = "Giver G" },
    } } }, QUEST_PREREQ_CHAINS = {}, QUEST_PREREQ_DETAILS = {
        [4101] = { name = "Alpha", requires = 1, pickup = "Giver M", turnin = "Giver M",
            routeGoals = { { 301, 1, spot = { mapID = 106, x = .5, y = .5, label = "Alpha objective" } } } },
        [4102] = { name = "Beta", requires = 1, pickup = "Giver M", turnin = "Giver M",
            routeGoals = { { 302, 1, spot = { mapID = 106, x = .56, y = .56, label = "Beta objective" } } } },
    }, QUEST_START_MAPS = {
        [4101] = { mapID = 102, x = .3, y = .4, targetName = "Giver M" },
        [4102] = { mapID = 102, x = .3, y = .4, targetName = "Giver M" },
        [4103] = { mapID = 103, x = .55, y = .6, targetName = "Giver G" },
    }, MAP_QUEST_PINS = {} }
end
_G.ForeverDungeonJournal_NS = baseJournal()

local function deep(v, seen)
    if type(v) ~= "table" then return v end
    local o = {}
    for k, x in pairs(v) do o[k] = deep(x) end
    return o
end
local function same(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for k, v in pairs(a) do if not same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end
local function keyA() return "tester|testrealm" end
local function keyB() return "betachar|testrealm" end
local function slotOf(db, k) return db and db.previewsByCharacterV2 and db.previewsByCharacterV2[k or keyA()] end

local checks = 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then error("FAIL: " .. msg .. " (check " .. checks .. ")", 2) end
end
local function clearRouteState()
    ns.AutoReplan.Stop()
    ns.SunkenTemple.Cancel()
    ns.Nav.Reset()
    timers = {}
    tickers = {}
    messages = {}
    active, done, bag = {}, {}, {}
    combat = false
    spotMap, spotX, spotY = 102, .3, .4
    clock = 0
end
-- A simulated /reload or relog: fresh in-memory route state, fresh DB table,
-- PathLab client (usually with a restored goal), Core lifecycle events.
local function boot(db, opts)
    opts = opts or {}
    ns.AutoReplan.Stop()
    ns.Nav.Reset()
    ns.SunkenTemple.lastPlan = nil
    ns.SunkenTemple.lastActions = nil
    ns.SunkenTemple.lastForecast = nil
    ns.SunkenTemple.lastHearth = nil
    ns.SunkenTemple.pricing = nil
    ns.SunkenTemple.currentDungeon = nil
    _G.DungeonPreflightDB = deep(db or {})
    timers = {}
    messages = {}
    active, done, bag = {}, {}, {}
    spotMap, spotX, spotY = opts.spotMap or 102, opts.spotX or .3, opts.spotY or .4
    if opts.identity ~= nil then identity = opts.identity end
    if opts.pathlab ~= nil then PathlabAPI = opts.pathlab
    elseif opts.pin == true then PathlabAPI = nil
    elseif opts.keepPathlab then -- leave as set by caller
    else PathlabAPI = nil end
    fire("ADDON_LOADED", "DungeonPreflight")
    if opts.login ~= false then
        fire("PLAYER_LOGIN")
        fire("PLAYER_ENTERING_WORLD")
    end
    return _G.DungeonPreflightDB
end

-- Build one real priced preview plan + own slot through the real modules.
local function capturePreview(activeQuests)
    clearRouteState()
    identity = { name = "Tester", realm = "TestRealm" }
    _G.ForeverDungeonJournal_NS = baseJournal()
    _G.DungeonPreflightDB = {}
    ns.SunkenTemple.currentDungeon = nil
    PathlabAPI = newPathLab()
    ns.SunkenTemple.SetDungeon("Sunken Temple")
    active = activeQuests or {}
    ns.SunkenTemple.Begin("before", false)
    advance(1)
    assert(ns.SunkenTemple.lastPlan, "fixture: preview plan built")
    return deep(_G.DungeonPreflightDB)
end

-- ---------------------------------------------------------------------------
-- 1. A running journey from before /reload does not restart automatically.
--    Slot retains journeyActive/journeyGoal and legacy db.savedState retains
--    them too; login + PEW + reload must not SetGoal/ClearGoal/set a pin or
--    dispatch travel. Preview is restored; manual Go starts it.
-- ---------------------------------------------------------------------------
do
    local db = capturePreview({})
    local savedPreview = ns.SunkenTemple.lastPlan
    check(savedPreview and #savedPreview.stops >= 2, "fixture preview has multi-stop route")
    -- Mark a running journey in the own slot + legacy record (old .92 data).
    local slot = slotOf(db)
    check(slot and slot.plan and slot.dungeon == "Sunken Temple", "fixture: own slot plan saved")
    slot.journeyActive = true
    slot.journeyCharacter = { name = "Tester", realm = "TestRealm" }
    slot.journeyGoal = { mode = "pathlab", owner = "DungeonPreflight", map = 102,
        x = .3, y = .4, title = "Giver M", id = 9 }
    db.savedState = { dungeon = "Sunken Temple", plan = savedPreview,
        journeyActive = true, journeyCharacter = { name = "Tester", realm = "TestRealm" },
        journeyGoal = { mode = "pathlab", owner = "DungeonPreflight", map = 102,
            x = .3, y = .4, title = "Giver M", id = 8 } }
    db.dungeon = "Sunken Temple"
    -- PathLab 3.4.2 may restore the old goal (owner-tagged, hold dropped).
    local restored = { id = 77, map = 102, x = .3, y = .4, title = "Giver M",
        owner = "DungeonPreflight", held = nil, source = nil, state = "route" }
    local P = newPathLab(restored)
    local live = boot(db, { pathlab = P, identity = { name = "Tester", realm = "TestRealm" } })
    local before = deep(live)
    check(P.setCalls == 0 and P.clearCalls == 0, "load must not SetGoal/ClearGoal")
    check(P.current == restored, "existing client PathLab goal is left alone on load")
    check(ns.Nav.Facade().Journey() == nil and not ns.AutoReplan.IsWatching(),
        "no journey or watch armed by load")
    check(#timers >= 0, "sanity")
    advance(600)
    -- preview watch refreshes only the preview (own slot may be normalised);
    -- the client goal and no-send invariants must hold.
    check(P.setCalls == 0 and P.clearCalls == 0 and P.current == restored,
        "advancing time after load never writes the existing PathLab goal")
    check(ns.Nav.Facade().Journey() == nil and not ns.AutoReplan.IsWatching(),
        "no auto-resume after long advance")
    check(ns.SunkenTemple.lastPlan ~= nil, "preview plan restored after reload")
    check(slotOf(live) and slotOf(live).journeyActive == nil
        and slotOf(live).journeyGoal == nil,
        "stale marker fields are never re-persisted")
    check(same(live.savedState, db.savedState), "legacy db.savedState record untouched byte-for-byte")
    -- Manual Go pickups intentionally takes over the restored existing goal.
    ns.AutoReplan.Stop()
    ns.SunkenTemple.ReplanAndGo()
    advance(2)
    check(P.current and P.current.owner == "DungeonPreflight" and P.current.held == true,
        "manual Go takes over the existing goal and holds it")
    check(P.clearCalls == 0, "manual takeover never clears the existing goal first")
    check(ns.Nav.Facade().CurrentStop("DungeonPreflight") ~= nil and ns.AutoReplan.IsWatching(),
        "manual Go starts the journey and arms the watch")
    check(ns.SunkenTemple.lastPlan and #ns.SunkenTemple.lastPlan.stops >= 2,
        "multi-stop plan preserved")
    clearRouteState()
end

-- ---------------------------------------------------------------------------
-- 2. Native pin mode: an old active marker never touches an existing pin on
--    load; manual Go intentionally takes the pin over; cancel clears ours.
-- ---------------------------------------------------------------------------
do
    local db = capturePreview({})
    local slot = slotOf(db)
    slot.journeyActive = true
    slot.journeyCharacter = { name = "Tester", realm = "TestRealm" }
    local playerPin = { uiMapID = 104, x = .6, y = .7 }
    pin, pinSets, pinClears = deep(playerPin), 0, 0
    local P = nil
    local live = boot(db, { pin = true, identity = { name = "Tester", realm = "TestRealm" } })
    check(pin ~= nil and same(pin, playerPin) and pinSets == 0 and pinClears == 0,
        "load leaves an existing native pin untouched")
    check(ns.Nav.Facade().Journey() == nil and not ns.AutoReplan.IsWatching(),
        "no pin journey starts automatically")
    advance(600)
    check(pinSets == 0 and pinClears == 0 and same(pin, playerPin),
        "long advance never sets/clears the player's pin")
    check(ns.SunkenTemple.lastPlan ~= nil, "preview restored in pin mode")
    -- manual Go takes the pin over
    ns.SunkenTemple.ReplanAndGo(); advance(2)
    check(pinSets >= 1 and pin ~= nil and ns.Nav.Facade().Journey() ~= nil
        and ns.Nav.Facade().Journey().mode == "pin",
        "manual Go sets the first stop pin")
    ns.SunkenTemple.Cancel()
    ns.Clear()
    check(pin == nil and pinClears >= 1, "explicit cancel clears our own pin")
    clearRouteState()
end

-- ---------------------------------------------------------------------------
-- 3. Reload at multi-stop + partially accepted grouped pickup: preview shows,
--    no auto send; held IDs are restored as inert hints; manual Go anchors the
--    pending pickup group first and keeps the pickup acceptance gate.
-- ---------------------------------------------------------------------------
do
    -- pre-accept Alpha (4101) so the grouped stop has Beta (4102) pending.
    local db = capturePreview({ { questID = 4101, isComplete = false } })
    local slot = slotOf(db)
    slot.journeyActive = true
    slot.journeyCharacter = { name = "Tester", realm = "TestRealm" }
    slot.heldPickup = { dungeon = "Sunken Temple", ids = { 4101, 4102 } }
    local P = newPathLab()
    local live = boot(db, { pathlab = P, identity = { name = "Tester", realm = "TestRealm" } })
    check(P.setCalls == 0 and P.clearCalls == 0 and P.current == nil,
        "reload with held group sends nothing")
    check(ns.SunkenTemple.lastPlan ~= nil, "reload restores the preview")
    -- Some preview watch ticks may run; no goal must be written.
    advance(30)
    check(P.setCalls == 0 and P.clearCalls == 0 and P.current == nil,
        "held IDs alone never start a journey")
    check(not ns.AutoReplan.IsWatching(), "no watch armed by held preview hint")
    -- player presses Go pickups: pending Beta anchored first, gate forwarded.
    active = { { questID = 4101, isComplete = false } }
    ns.SunkenTemple.ReplanAndGo(); advance(2)
    check(P.setCalls == 1 and P.current and P.current.owner == "DungeonPreflight",
        "manual Go after reload sends one journey")
    local plan = ns.SunkenTemple.lastPlan
    check(plan and plan.stops[1].z == 102 and plan.stops[1].actions[1] == "take Beta",
        "manual Go forces the pending group stop first")
    check(plan.stops[1].acceptIDs and #plan.stops[1].acceptIDs == 1
        and plan.stops[1].acceptIDs[1] == 4102,
        "manual Go keeps the pending acceptance gate for Beta")
    check(plan.stops[1].doneSubsteps and plan.stops[1].doneSubsteps[1].id == 4101,
        "done Alpha remains visible on the group card")
    local sent = slotOf(live)
    check(sent and sent.heldPickup and sent.heldPickup.dungeon == "Sunken Temple"
        and #sent.heldPickup.ids == 2 and sent.heldPickup.ids[1] == 4101
        and sent.heldPickup.ids[2] == 4102,
        "original held group identity stays persisted until the group resolves")
    check(sent.journeyActive == nil and sent.journeyGoal == nil,
        "no journeyActive/journeyGoal markers are written")
    clearRouteState()
end

-- ---------------------------------------------------------------------------
-- 4. Identity late, identity secret/throwing, identity switch: no destructive
--    reads/writes without identity, no identity timers; a later lifecycle
--    event hydrates; switching characters never reads/writes the other slot.
-- ---------------------------------------------------------------------------
do
    local db = capturePreview({})
    db.dungeon = "Sunken Temple"
    db.dungeonByCharacter = { [keyB()] = "Sunken Temple" }
    db.previewsByCharacterV2[keyB()] = { v = 2, dungeon = "Sunken Temple",
        plan = { stops = { { z = 103, x = 55, y = 60, actions = { "take B" }, questIDs = { 9 }, acceptIDs = { 9 } } } },
        actions = nil, forecast = nil, hearth = nil }
    local legacy = { dungeon = "Sunken Temple", plan = db.previewsByCharacterV2[keyA()].plan,
        journeyActive = true, journeyGoal = { mode = "pathlab", map = 102 } }
    db.savedState = deep(legacy)
    local before = deep(db)
    -- identity unavailable (nil): no read, no write, no timer.
    identity = nil
    local P = newPathLab()
    local live = boot(db, { pathlab = P, keepPathlab = true })
    check(same(live, before), "nil identity: DB byte-identical after ADDON_LOADED/LOGIN/PEW")
    check(ns.SunkenTemple.lastPlan == nil and ns.SunkenTemple.currentDungeon == nil,
        "nil identity: no slot read/hydration")
    check(#timers == 0, "nil identity: no identity-restore timer scheduled")
    advance(120)
    check(#timers == 0 and P.setCalls == 0 and P.clearCalls == 0,
        "nil identity: no timer chain, no PathLab writes")
    check(same(live, before), "nil identity: still byte-identical after waiting")
    -- identity becomes secret: still no read/write/timer.
    identity = { name = secretSentinel, realm = "TestRealm" }
    before = deep(live)
    fire("PLAYER_LOGIN"); fire("PLAYER_ENTERING_WORLD")
    advance(30)
    check(same(live, before) and #timers == 0 and ns.SunkenTemple.lastPlan == nil,
        "secret identity: no reads/writes/timers")
    -- identity late: next lifecycle event hydrates A's own slot, preview only.
    identity = { name = "Tester", realm = "TestRealm" }
    live = boot(deep(before), { pathlab = P, keepPathlab = true })
    check(ns.SunkenTemple.currentDungeon == "Sunken Temple",
        "late identity lifecycle restores selected dungeon")
    check(ns.SunkenTemple.lastPlan ~= nil and slotOf(live) ~= nil,
        "late identity lifecycle hydrates own preview")
    check(slotOf(live).plan ~= nil, "own preview record present for A")
    advance(30)
    check(P.setCalls == 0 and P.clearCalls == 0 and ns.Nav.Facade().Journey() == nil,
        "late identity hydration never starts a journey")
    -- identity switch A -> B through a lifecycle event: A's slot & legacy stay
    -- byte-for-byte, B's preview loads, never A's plan.
    local dbAlt = deep(live)
    dbAlt.previewsByCharacterV2[keyA()] = slotOf(dbAlt) -- snapshot A
    local aSlotBefore = deep(dbAlt.previewsByCharacterV2[keyA()])
    local legacyBefore = deep(dbAlt.savedState)
    local bRecBefore = deep(dbAlt.previewsByCharacterV2[keyB()])
    identity = { name = "BetaChar", realm = "TestRealm" }
    ns.AutoReplan.Stop(); ns.Nav.Reset()
    ns.SunkenTemple.lastPlan = nil; ns.SunkenTemple.lastActions = nil
    ns.SunkenTemple.lastForecast = nil; ns.SunkenTemple.lastHearth = nil
    ns.SunkenTemple.currentDungeon = nil
    _G.DungeonPreflightDB = dbAlt
    timers = {}
    local PB = newPathLab()
    PathlabAPI = PB
    fire("PLAYER_ENTERING_WORLD")
    check(ns.SunkenTemple.currentDungeon == "Sunken Temple", "B selection restored")
    check(ns.SunkenTemple.lastPlan and ns.SunkenTemple.lastPlan.stops[1].z == 103,
        "B reads only B's own preview")
    check(same(dbAlt.previewsByCharacterV2[keyA()], aSlotBefore),
        "B login leaves A's slot byte-for-byte untouched")
    check(same(dbAlt.savedState, legacyBefore), "B login leaves legacy record untouched")
    check(same(dbAlt.previewsByCharacterV2[keyB()], bRecBefore),
        "B login leaves B's own slot untouched (hydration never writes)")
    advance(30)
    check(same(dbAlt.previewsByCharacterV2[keyB()], bRecBefore),
        "B login leaves B's own slot untouched after waiting")
    check(PB.setCalls == 0 and PB.clearCalls == 0, "B login never writes PathLab")
    -- B selects another dungeon: only B's selection/slot change.
    check(ns.SunkenTemple.SetDungeon("Deadmines"), "B can select another dungeon")
    check(same(dbAlt.previewsByCharacterV2[keyA()], aSlotBefore),
        "B SetDungeon leaves A's slot untouched")
    check(same(dbAlt.savedState, legacyBefore), "B SetDungeon leaves legacy untouched")
    check(dbAlt.dungeonByCharacter[keyB()] == "Deadmines"
        and dbAlt.dungeonByCharacter[keyA()] == nil,
        "per-character selection stored under B only")
    check(dbAlt.dungeon == "Sunken Temple", "legacy db.dungeon untouched")
    check(slotOf(dbAlt, keyB()).dungeon == "Deadmines" and slotOf(dbAlt, keyB()).plan == nil,
        "B's cleared preview scoped to B's dungeon")
    -- Identity flips without a lifecycle event then the player cancels:
    -- must never write A's preview into B or erase A's slot.
    local dbFlip = deep(db)
    dbFlip.previewsByCharacterV2[keyA()] = deep(db.previewsByCharacterV2[keyA()])
    dbFlip.previewsByCharacterV2[keyA()].dungeon = "Sunken Temple"
    dbFlip.dungeonByCharacter = { [keyA()] = "Sunken Temple", [keyB()] = "Sunken Temple" }
    local aBeforeFlip = deep(dbFlip.previewsByCharacterV2[keyA()])
    local bBeforeFlip = deep(dbFlip.previewsByCharacterV2[keyB()])
    local legacyBeforeFlip = deep(dbFlip.savedState)
    identity = { name = "Tester", realm = "TestRealm" }
    ns.SunkenTemple.lastPlan = nil; ns.SunkenTemple.lastActions = nil
    ns.SunkenTemple.currentDungeon = nil
    ns.AutoReplan.Stop(); ns.Nav.Reset(); PathlabAPI = newPathLab()
    timers = {}
    _G.DungeonPreflightDB = dbFlip
    fire("ADDON_LOADED", "DungeonPreflight")
    fire("PLAYER_ENTERING_WORLD")
    advance(2)
    check(ns.SunkenTemple.lastPlan and ns.SunkenTemple.lastPlan.stops
        and ns.SunkenTemple.lastPlan.stops[1].z == 102,
        "A preview loaded (not B's stop 103)")
    -- switch identity mid-session (no lifecycle event), then cancel
    identity = { name = "BetaChar", realm = "TestRealm" }
    ns.SunkenTemple.Cancel()
    check(same(dbFlip.previewsByCharacterV2[keyA()], aBeforeFlip),
        "identity flip + cancel never modifies A's slot")
    -- Cancel operates on the now-current character (B): it legitimately
    -- clears B's own in-progress plan (that is what Cancel does), it must
    -- just never import or persist A's plan into B's slot.
    local bAfterFlip = dbFlip.previewsByCharacterV2[keyB()]
    check(bAfterFlip ~= nil and bAfterFlip.v == 2, "B's own slot still exists after cancel")
    check(bAfterFlip.plan == nil, "cancel clears the now-current character's own plan")
    check(not (bAfterFlip.plan and bAfterFlip.plan.stops and bAfterFlip.plan.stops[1]
        and bAfterFlip.plan.stops[1].z == 102),
        "identity flip + cancel never writes A's plan into B")
    check(same(dbFlip.savedState, legacyBeforeFlip),
        "identity flip + cancel leaves the legacy record untouched")
    clearRouteState()
end

-- ---------------------------------------------------------------------------
-- 5. Explicit manual Go with foreign / ownerless goals; automatic path never
--    replaces foreign or ownerless goals.
-- ---------------------------------------------------------------------------
do
    local db = capturePreview({})
    db.dungeon = "Sunken Temple"
    local foreign = { id = 900, owner = "AnotherAddon", map = 104, x = .6, y = .7,
        held = false, source = nil, state = "route" }
    local P = newPathLab(deep(foreign))
    local live = boot(db, { pathlab = P, identity = { name = "Tester", realm = "TestRealm" } })
    advance(60)
    check(P.setCalls == 0 and P.clearCalls == 0
        and P.current and P.current.owner == "AnotherAddon" and P.current.id == 900,
        "load never auto-replaces a foreign goal")
    check(ns.SunkenTemple.lastPlan ~= nil, "preview still restored beside foreign goal")
    -- manual Go intentionally takes it over safely.
    ns.SunkenTemple.ReplanAndGo(); advance(2)
    check(P.current and P.current.owner == "DungeonPreflight" and P.current.held == true
        and ns.Nav.Facade().CurrentStop("DungeonPreflight") ~= nil,
        "manual Go takes over a readable foreign goal")
    check(P.clearCalls == 0, "manual takeover does not call ClearGoal on the foreign goal")
    -- ownerless goal: also never auto-replaced, manual Go may take it over.
    clearRouteState()
    local ownerless = { id = 901, owner = nil, map = 104, x = .6, y = .7,
        held = false, source = nil, state = "route" }
    local P2 = newPathLab(deep(ownerless))
    local live2 = boot(db, { pathlab = P2, identity = { name = "Tester", realm = "TestRealm" } })
    advance(60)
    check(P2.setCalls == 0 and P2.clearCalls == 0
        and P2.current and P2.current.owner == nil and P2.current.id == 901,
        "load never auto-replaces an ownerless goal")
    ns.SunkenTemple.ReplanAndGo(); advance(2)
    check(P2.current and P2.current.owner == "DungeonPreflight" and P2.current.held == true,
        "manual Go takes over a readable ownerless goal")
    -- unreadable goal: manual Go fails closed too (no blind overwrite).
    clearRouteState()
    local P3 = newPathLab(nil)
    P3.throw = true
    local live3 = boot(db, { pathlab = P3, identity = { name = "Tester", realm = "TestRealm" } })
    advance(10)
    check(P3.setCalls == 0 and P3.clearCalls == 0, "load never writes an unreadable goal")
    ns.SunkenTemple.ReplanAndGo(); advance(2)
    check(P3.setCalls == 0 and ns.Nav.Facade().Journey() == nil,
        "manual Go refuses to overwrite an unreadable goal")
    clearRouteState()
end

-- ---------------------------------------------------------------------------
-- 6. Active automatic replan keeps its final ownership validation: a foreign
--    or ownerless goal that appears during an automatic replan is preserved.
-- ---------------------------------------------------------------------------
do
    local db = capturePreview({})
    -- start a real journey in-session with manual Go
    clearRouteState()
    identity = { name = "Tester", realm = "TestRealm" }
    _G.ForeverDungeonJournal_NS = baseJournal()
    _G.DungeonPreflightDB = deep(db)
    local P = newPathLab()
    PathlabAPI = P
    active = {}
    -- fake a plan already restored into memory, then manual Go
    ns.SunkenTemple.lastPlan = deep(slotOf(db).plan)
    ns.SunkenTemple.lastActions = deep(slotOf(db).actions)
    ns.SunkenTemple.lastForecast = deep(slotOf(db).forecast)
    ns.SunkenTemple.currentDungeon = "Sunken Temple"
    fire("ADDON_LOADED", "DungeonPreflight")
    fire("PLAYER_ENTERING_WORLD")
    advance(2)
    check(P.setCalls == 0, "restored preview does not send")
    ns.SunkenTemple.ReplanAndGo(); advance(2)
    check(P.current and P.current.owner == "DungeonPreflight" and ns.AutoReplan.IsWatching(),
        "manual Go starts active automatic replan fixture")
    local ownGoal = P.current
    -- foreign goal takes over before quest progress; automatic replan must not
    -- overwrite it even with a stale own stop.
    local foreign = { id = 950, owner = "AnotherAddon", map = 104, x = .6, y = .7,
        held = false, source = nil, state = "route" }
    P.current = foreign
    local writes = P.setCalls
    active = { { questID = 4101, isComplete = false } }
    fire("QUEST_ACCEPTED")
    advance(3)
    check(P.current and P.current.owner == "AnotherAddon" and P.current.id == 950
        and P.setCalls == writes,
        "automatic replan never overwrites a foreign goal that appeared")
    check(P.clearCalls == 0, "automatic replan never clears a foreign goal")
    clearRouteState()
end

-- ---------------------------------------------------------------------------
-- 7. Cancellation when identity is nil then restore; explicit cancel with
--    identity clears only the own record (empty, not nil); stale timers inert.
-- ---------------------------------------------------------------------------
do
    local db = capturePreview({})
    db.dungeon = "Sunken Temple"
    local ownBefore = deep(slotOf(db))
    -- hydrate the preview with identity, arm the preview watch timer chain
    local P = newPathLab()
    local live = boot(db, { pathlab = P, identity = { name = "Tester", realm = "TestRealm" } })
    advance(0.1) -- previewChanged 0.5 timer still pending
    check(ns.SunkenTemple.lastPlan ~= nil, "preview present before cancel")
    -- identity disappears, then player cancels: no write, no erase.
    identity = nil
    local snap = deep(live)
    ns.SunkenTemple.Cancel()
    check(same(live, snap) and slotOf(live) ~= nil and slotOf(live).plan ~= nil,
        "cancel with nil identity writes nothing and keeps the record")
    advance(5)
    check(same(live, snap), "stale preview timers after cancel with nil identity write nothing")
    check(P.setCalls == 0 and P.clearCalls == 0, "stale timers never touch PathLab")
    -- identity returns via lifecycle: the old preview shows again, preview only.
    identity = { name = "Tester", realm = "TestRealm" }
    local live2 = boot(deep(snap), { pathlab = P, keepPathlab = true })
    check(ns.SunkenTemple.lastPlan ~= nil and same(slotOf(live2), ownBefore),
        "restored identity shows old preview; record untouched by load")
    advance(30)
    check(P.setCalls == 0 and P.clearCalls == 0 and ns.Nav.Facade().Journey() == nil,
        "restored old preview does not start")
    -- explicit cancel with identity: own record cleared explicitly (empty, not nil)
    ns.SunkenTemple.Cancel()
    local rec = slotOf(live2)
    check(rec ~= nil and rec.plan == nil and rec.actions == nil and rec.dungeon == "Sunken Temple"
        and rec.journeyActive == nil and rec.journeyGoal == nil,
        "explicit cancel clears own record explicitly (not nil, no markers)")
    local afterCancel = deep(live2)
    advance(30)
    check(same(live2, afterCancel) and P.setCalls == 0 and P.clearCalls == 0,
        "no timer rewrites or restarts after explicit cancel")
    -- reload after explicit cancel: no preview, nothing starts.
    local live3 = boot(deep(afterCancel), { pathlab = P, keepPathlab = true })
    check(ns.SunkenTemple.lastPlan == nil, "cancelled preview stays cleared after reload")
    advance(30)
    check(P.setCalls == 0 and P.clearCalls == 0, "cancelled preview never auto-starts")
    clearRouteState()
end

-- ---------------------------------------------------------------------------
-- 8. Old selected dungeon fallback + per-character isolation of selections;
--    legacy fields and other slots stay byte-for-byte across all actions.
-- ---------------------------------------------------------------------------
do
    local db = capturePreview({})
    -- Replace selections with legacy-only selection (no per-character map).
    db.dungeonByCharacter = nil
    db.dungeon = "Sunken Temple"
    local legacyBefore = deep(db.savedState)
    local otherSlot = { v = 2, dungeon = "Sunken Temple", plan = { marker = "other" },
        journeyActive = true, journeyGoal = { mode = "pathlab", map = 99 } }
    db.previewsByCharacterV2[keyB()] = deep(otherSlot)
    local otherBefore = deep(db.previewsByCharacterV2[keyB()])
    local P = newPathLab()
    local live = boot(db, { pathlab = P, identity = { name = "Tester", realm = "TestRealm" } })
    check(ns.SunkenTemple.DungeonName() == "Sunken Temple",
        "legacy db.dungeon selection still restores for a character without its own selection")
    check(ns.SunkenTemple.lastPlan ~= nil, "legacy-selected dungeon restores own preview")
    advance(2)
    check(same(live.previewsByCharacterV2[keyB()], otherBefore),
        "other character's slot byte-for-byte untouched")
    check(same(live.savedState, legacyBefore), "legacy db.savedState byte-for-byte untouched")
    check(live.dungeon == "Sunken Temple", "legacy db.dungeon untouched")
    -- selecting another dungeon writes per-character selection only
    check(ns.SunkenTemple.SetDungeon("Deadmines"), "select new dungeon")
    check(live.dungeonByCharacter and live.dungeonByCharacter[keyA()] == "Deadmines",
        "own selection written under own key")
    check(live.dungeon == "Sunken Temple", "legacy db.dungeon unchanged by selection")
    check(same(live.previewsByCharacterV2[keyB()], otherBefore),
        "other slot untouched by own selection change")
    check(same(live.savedState, legacyBefore), "legacy record untouched by own selection change")
    check(slotOf(live).dungeon == "Deadmines" and slotOf(live).plan == nil,
        "own record now scoped to new dungeon with cleared plan")
    clearRouteState()
end

-- ---------------------------------------------------------------------------
-- 9. P14 YES: legacy db.savedState is never imported or displayed; old data
--    stays byte-for-byte intact; the player rebuilds the preview once by
--    pressing Plan pickups (preview only, manual Go still required).
-- ---------------------------------------------------------------------------
do
    identity = { name = "Tester", realm = "TestRealm" }
    local langPlan = { phase = "before", stops = { { z = 102, x = 30, y = 40,
        actions = { "take Alpha" }, questIDs = { 4101 }, acceptIDs = { 4101 } } },
        seconds = 1, started = 0, actionKey = "legacy" }
    local legacy = { dungeon = "Sunken Temple", plan = langPlan,
        journeyActive = true, journeyGoal = { mode = "pathlab", owner = "DungeonPreflight",
            map = 102, x = .3, y = .4, title = "Giver M", id = 3 } }
    local db = { dungeon = "Sunken Temple", savedState = deep(legacy) }
    local snapLegacy = deep(legacy)
    local P = newPathLab()
    local live = boot(db, { pathlab = P, identity = { name = "Tester", realm = "TestRealm" } })
    check(ns.SunkenTemple.DungeonName() == "Sunken Temple",
        "legacy db.dungeon selection still restores read-only")
    check(ns.SunkenTemple.lastPlan == nil and ns.SunkenTemple.lastActions == nil,
        "legacy saved preview is not imported or displayed (P14 YES)")
    check(same(live.savedState, snapLegacy), "legacy record kept byte-for-byte")
    check(live.previewsByCharacterV2 == nil or slotOf(live) == nil,
        "no own slot is created from legacy data on login")
    advance(10)
    check(P.setCalls == 0 and P.clearCalls == 0 and ns.Nav.Facade().Journey() == nil,
        "legacy marker never auto-starts")
    check(same(live.savedState, snapLegacy), "legacy record untouched by waiting")
    -- The player rebuilds the preview once with Plan pickups (preview only).
    active = {}
    ns.SunkenTemple.Begin("before", false)
    advance(1)
    check(ns.SunkenTemple.lastPlan ~= nil and ns.SunkenTemple.lastPlan.actionKey ~= "legacy",
        "Plan pickups rebuilds a fresh preview once")
    check(same(live.savedState, snapLegacy), "legacy record byte-for-byte after rebuild")
    local rebuilt = slotOf(live)
    check(rebuilt and rebuilt.v == 2 and rebuilt.dungeon == "Sunken Temple" and rebuilt.plan ~= nil,
        "rebuilt preview stored in the character's own slot")
    check(rebuilt and rebuilt.journeyActive == nil and rebuilt.journeyGoal == nil,
        "rebuilt preview has no journey markers")
    advance(10)
    check(P.setCalls == 0 and P.clearCalls == 0 and ns.Nav.Facade().Journey() == nil,
        "rebuilding a preview never starts a journey")
    -- mismatched selection: old record still not imported/deleted
    local dbMismatch = { dungeon = "Deadmines", savedState = deep(legacy) }
    local live2 = boot(dbMismatch, { pathlab = P, keepPathlab = true })
    check(same(live2.savedState, snapLegacy), "mismatched legacy record not deleted/migrated")
    check(ns.SunkenTemple.DungeonName() == "Deadmines" and ns.SunkenTemple.lastPlan == nil,
        "mismatched legacy preview not shown for another dungeon")
    -- identity-bearing legacy record is not imported either
    local dbOwned = { dungeon = "Sunken Temple", savedState = deep(legacy) }
    dbOwned.savedState.journeyCharacter = { name = "Tester", realm = "TestRealm" }
    local snapOwned = deep(dbOwned.savedState)
    local live3 = boot(dbOwned, { pathlab = P, keepPathlab = true })
    advance(10)
    check(live3.savedState ~= nil and same(live3.savedState, snapOwned),
        "identity-matching legacy record stays in place byte-for-byte")
    check(slotOf(live3) == nil and ns.SunkenTemple.lastPlan == nil,
        "legacy record is never migrated or displayed")
    check(P.setCalls == 0 and P.clearCalls == 0, "legacy marker never starts a journey")
    clearRouteState()
end

-- ---------------------------------------------------------------------------
-- 9b. Same-character per-session hydration is idempotent; a stale saved
--     record can never overwrite in-memory state; no write happens before the
--     own slot was read once; unrelated account UI settings survive.
-- ---------------------------------------------------------------------------
do
    local db = capturePreview({})
    db.ui = { round = false, hudPos = { "TOP", "TOP", 5, -9 } }
    db.djTipSeen = true
    db.hudPos = { "TOP", "TOP", 11, -22 }
    local snapshot = deep(db)
    local live = boot(deep(db), { pathlab = newPathLab(), identity = { name = "Tester", realm = "TestRealm" } })
    check(ns.SunkenTemple.lastPlan ~= nil, "own preview hydrated")
    -- mutate the record on disk, then fire another lifecycle event: the live
    -- in-memory preview must win, and the DB must not be rewritten by RestoreSaved.
    local livePlan = ns.SunkenTemple.lastPlan
    live.previewsByCharacterV2[keyA()].plan = { tampered = true, phase = "before", stops = {} }
    local beforeRepeat = deep(live)
    fire("PLAYER_LOGIN"); fire("PLAYER_ENTERING_WORLD")
    check(ns.SunkenTemple.lastPlan == livePlan, "subsequent lifecycle keeps in-memory preview")
    check(same(live, beforeRepeat), "subsequent lifecycle does not rewrite the DB")
    check(live.ui.round == false and live.djTipSeen == true
        and live.hudPos[3] == 11 and live.hudPos[4] == -22,
        "unrelated account UI settings preserved")
    -- no write before read: identity available, fresh DB (own slot absent), user
    -- acts before any lifecycle event: ensureSession reads proof-absent slot
    -- first, then commits only the own key; other slot + legacy stay intact.
    identity = { name = "Tester", realm = "TestRealm" }
    local freshDB = {
        dungeon = "Sunken Temple",
        previewsByCharacterV2 = {
            [keyB()] = { v = 2, dungeon = "Sunken Temple", plan = { other = true } },
        },
        savedState = { dungeon = "Sunken Temple", plan = { legacy = true } },
    }
    local otherBefore = deep(freshDB.previewsByCharacterV2[keyB()])
    local legacyBefore = deep(freshDB.savedState)
    ns.AutoReplan.Stop(); ns.Nav.Reset()
    ns.SunkenTemple.lastPlan = nil; ns.SunkenTemple.lastActions = nil
    ns.SunkenTemple.lastForecast = nil; ns.SunkenTemple.lastHearth = nil
    ns.SunkenTemple.currentDungeon = nil
    _G.DungeonPreflightDB = freshDB
    timers = {}
    PathlabAPI = newPathLab()
    -- no ADDON_LOADED / RestoreSaved yet: direct user selection must hydrate
    -- the (absent) own slot before writing.
    check(ns.SunkenTemple.SetDungeon("Deadmines"), "direct selection before lifecycle succeeds")
    check(same(freshDB.previewsByCharacterV2[keyB()], otherBefore),
        "no-write-before-read leaves other slot byte-for-byte")
    check(same(freshDB.savedState, legacyBefore),
        "no-write-before-read leaves legacy record byte-for-byte")
    check(slotOf(freshDB) and slotOf(freshDB).dungeon == "Deadmines"
        and slotOf(freshDB).v == 2 and slotOf(freshDB).plan == nil,
        "own hydrated slot written only after reading it")
    check(freshDB.ui == nil and freshDB.djTipSeen == nil,
        "no unrelated UI settings invented on a fresh table")
    clearRouteState()
end

-- ---------------------------------------------------------------------------
-- 9c. Secret/malformed own record or container fails closed: no preview and
--     no destructive write; a throwing secret predicate also fails closed and
--     recovers on the next lifecycle once it works again.
-- ---------------------------------------------------------------------------
do
    identity = { name = "Tester", realm = "TestRealm" }
    -- own record value is secret: fail closed, never overwritten
    local db = { dungeon = "Sunken Temple", previewsByCharacterV2 = { [keyA()] = secretSentinel },
        savedState = { dungeon = "Sunken Temple", plan = { legacy = true } } }
    local before = deep(db)
    ns.AutoReplan.Stop(); ns.Nav.Reset()
    ns.SunkenTemple.lastPlan = nil; ns.SunkenTemple.lastActions = nil
    ns.SunkenTemple.currentDungeon = nil
    _G.DungeonPreflightDB = db
    timers = {}; active = {}; done = {}; bag = {}
    local P = newPathLab(); PathlabAPI = P
    fire("ADDON_LOADED", "DungeonPreflight"); fire("PLAYER_LOGIN"); fire("PLAYER_ENTERING_WORLD")
    advance(5)
    check(same(db, before), "secret own record leaves DB byte-for-byte on load/wait")
    check(ns.SunkenTemple.lastPlan == nil and #timers == 0,
        "secret own record: no preview, no timers")
    ns.SunkenTemple.SetDungeon("Deadmines")
    ns.SunkenTemple.Begin("before", false); advance(1)
    ns.SunkenTemple.Cancel()
    check(same(db, before), "secret own record blocks writes from selection/plan/cancel")
    check(P.setCalls == 0 and P.clearCalls == 0, "secret own record never starts a journey")
    -- secret container tables: fail closed, never replaced
    local db2 = { dungeon = "Sunken Temple", previewsByCharacterV2 = secretSentinel,
        dungeonByCharacter = secretSentinel }
    local before2 = deep(db2)
    clearRouteState()
    ns.AutoReplan.Stop(); ns.Nav.Reset()
    ns.SunkenTemple.lastPlan = nil; ns.SunkenTemple.lastActions = nil
    ns.SunkenTemple.currentDungeon = nil
    _G.DungeonPreflightDB = db2
    timers = {}
    PathlabAPI = P
    fire("ADDON_LOADED", "DungeonPreflight"); fire("PLAYER_LOGIN"); fire("PLAYER_ENTERING_WORLD")
    advance(5)
    check(ns.SunkenTemple.lastPlan == nil, "secret container: no preview")
    ns.SunkenTemple.SetDungeon("Deadmines")
    ns.SunkenTemple.Cancel()
    check(same(db2, before2), "secret container never overwritten/deleted by selection or cancel")
    check(P.setCalls == 0 and P.clearCalls == 0, "secret container never starts a journey")
    -- throwing secret predicate: fails closed, then recovers on a lifecycle
    local db3 = capturePreview({})
    local before3 = deep(db3)
    failSecretPredicate = true
    ns.AutoReplan.Stop(); ns.Nav.Reset()
    ns.SunkenTemple.lastPlan = nil; ns.SunkenTemple.lastActions = nil
    ns.SunkenTemple.currentDungeon = nil
    _G.DungeonPreflightDB = db3
    timers = {}
    PathlabAPI = P
    fire("ADDON_LOADED", "DungeonPreflight"); fire("PLAYER_LOGIN"); fire("PLAYER_ENTERING_WORLD")
    advance(2)
    check(same(db3, before3), "throwing secret predicate: no read/write/timer")
    failSecretPredicate = false
    fire("PLAYER_ENTERING_WORLD")
    check(ns.SunkenTemple.lastPlan ~= nil, "secret predicate restored: next lifecycle hydrates preview")
    advance(5)
    check(P.setCalls == 0 and P.clearCalls == 0, "secret predicate recovery never auto-starts")
    clearRouteState()
end

-- ---------------------------------------------------------------------------
-- 10. No gameplay automation: load never sends travel, never auto-accepts
--     quests or moves; no API calls on the routing facade during load.
-- ---------------------------------------------------------------------------
do
    local db = capturePreview({ { questID = 4101, isComplete = false } })
    db.savedState = deep({ dungeon = "Sunken Temple", plan = slotOf(db).plan,
        journeyActive = true, journeyCharacter = { name = "Tester", realm = "TestRealm" } })
    local P = newPathLab()
    local live = boot(db, { pathlab = P, identity = { name = "Tester", realm = "TestRealm" } })
    -- quest log only read, never accepted: load must not change quest state
    active = { { questID = 4101, isComplete = false } }
    local calls = 0
    local realNav = ns.Nav.Facade().NavigateRoute
    local facade = ns.Nav.Facade()
    local facNav = facade.NavigateRoute
    facade.NavigateRoute = function(...) calls = calls + 1; return realNav(...) end
    advance(120)
    facade.NavigateRoute = facNav
    check(calls == 0 and P.setCalls == 0 and P.clearCalls == 0,
        "load + long wait dispatches no travel and no goal writes")
    check(not ns.AutoReplan.IsWatching() and ns.Nav.Facade().Journey() == nil,
        "no watch or journey created without the player pressing Go")
    check(#active == 1 and active[1].questID == 4101 and active[1].isComplete == false,
        "active quest list untouched")
    clearRouteState()
end

print(string.format("ok   preview store / no auto-resume: %d checks, 0 failures", checks))
