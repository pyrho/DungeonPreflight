-- Auto-replan: quest-event replanning of an active DungeonPreflight SPF journey.
-- Run from the project root: lua5.1 dev/tests/auto_replan.lua
--
-- Every fixture is synthetic: one fake client, one fake SPF contract and a virtual clock.
-- No game data, no QuestieDB rows, no journal text.

local ns = {}
local messages = {}
ns.Print = function(fmt, ...)
    local text = fmt
    if select("#", ...) > 0 then text = string.format(fmt, ...) end
    messages[#messages + 1] = tostring(text)
end

-- ---------- virtual clock ----------
local clock, timers = 0, {}
C_Timer = {
    After = function(delay, fn)
        timers[#timers + 1] = { at = clock + (delay or 0), delay = delay or 0, fn = fn }
    end,
}
local function advance(seconds)
    local target = clock + (seconds or 0)
    local guard = 0
    while true do
        local best, index
        for i, timer in ipairs(timers) do
            if timer.at <= target and (not best or timer.at < best.at) then
                best, index = timer, i
            end
        end
        if not best then break end
        table.remove(timers, index)
        clock = math.max(clock, best.at)
        best.fn()
        guard = guard + 1
        assert(guard < 5000, "timer queue did not drain")
    end
    clock = target
end
local function dueWithin(seconds)
    local n = 0
    for _, timer in ipairs(timers) do
        if timer.at <= clock + (seconds or 0) then n = n + 1 end
    end
    return n
end

-- ---------- fake client ----------
local frames = {}
CreateFrame = function(kind)
    local f = { kind = kind, events = {}, scripts = {} }
    function f:RegisterEvent(name) self.events[name] = true end
    function f:UnregisterEvent(name) self.events[name] = nil end
    function f:SetScript(name, fn) self.scripts[name] = fn end
    frames[#frames + 1] = f
    return f
end
local function dispatch(event)
    for _, f in ipairs(frames) do
        if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event) end
    end
end
local function registered()
    local names = {}
    for name in pairs(frames[#frames] and frames[#frames].events or {}) do names[#names + 1] = name end
    table.sort(names)
    return names
end
local function joined(list) return table.concat(list, ",") end

local combat = false
InCombatLockdown = function() return combat end

local logEntries = {}
C_QuestLog = {
    GetNumQuestLogEntries = function() return #logEntries end,
    GetInfo = function(i) return logEntries[i] end,
}

-- ---------- fake SPF contract (only the members AutoReplan reads) ----------
local spf
local function resetSpf()
    spf = { stop = nil, stopReason = "none", active = false, ended = nil, endedReason = "none",
        subscribers = {}, unsubscribed = 0 }
end
resetSpf()
local api = {
    version = 2, minor = 18,
    CurrentStop = function(owner)
        assert(owner == "DungeonPreflight", "CurrentStop owner")
        return spf.stop, spf.stopReason
    end,
    Active = function() return spf.active end,
    Ended = function(owner)
        assert(owner == "DungeonPreflight", "Ended owner")
        return spf.ended, spf.endedReason
    end,
    Subscribe = function(callback)
        spf.subscribers[#spf.subscribers + 1] = callback
        return function()
            spf.unsubscribed = spf.unsubscribed + 1
            for i, cb in ipairs(spf.subscribers) do
                if cb == callback then table.remove(spf.subscribers, i); break end
            end
        end
    end,
    NavigateRoute = function() error("AutoReplan must never send a route itself") end,
}
ns.API = function() return api end
local function notifySpf()
    local copy = {}
    for i, cb in ipairs(spf.subscribers) do copy[i] = cb end
    for _, cb in ipairs(copy) do cb({ stop = true }) end
end

-- ---------- the parent job stand-in ----------
local jobs = {}
local function job(phase, done)
    jobs[#jobs + 1] = { phase = phase, done = done }
end

-- ---------- reset between scenarios ----------
local function reset()
    ns.AutoReplan.Stop()
    timers, jobs, messages = {}, {}, {}
    clock = 0
    combat = false
    resetSpf()
    logEntries = {}
end

assert(loadfile("DungeonPreflight/AutoReplan.lua"))("DungeonPreflight", ns)
local AutoReplan = ns.AutoReplan

-- ---------- assertions ----------
local checks, fails = 0, 0
local function ok(cond, what)
    checks = checks + 1
    if not cond then
        fails = fails + 1
        print("FAIL: " .. what)
    else
        print("ok   " .. what)
    end
end

-- 1. Start contract -----------------------------------------------------------
reset()
local savedApi = ns.API
ns.API = function() return nil end
ok(select("#", AutoReplan.Start("before", { job = job })) == 2
    and select(2, AutoReplan.Start("before", { job = job })) == "routing API unavailable",
    "start refuses when the SPF API is absent")
ns.API = savedApi

reset()
local savedCurrent=api.CurrentStop
api.CurrentStop=function() error('temporarily unavailable') end
local okStart, started, reason = pcall(AutoReplan.Start, 'before', {job=job})
ok(okStart and not started and reason, 'a throwing SPF ownership read returns a reason instead of a Lua error')
api.CurrentStop=savedCurrent

ok(select(2, AutoReplan.Start("", { job = job })) == "invalid phase", "an empty phase is refused")
ok(select(2, AutoReplan.Start("before", { job = 1 })) == "invalid job", "a non-function job is refused")
ok(select(2, AutoReplan.Start("before", { signature = 1 })) == "invalid signature",
    "a non-function signature is refused")

local savedTimer = C_Timer
C_Timer = nil
ok(select(2, AutoReplan.Start("before", { job = job })) == "timer unavailable",
    "start refuses without C_Timer")
C_Timer = savedTimer

spf.active = true
ok(select(2, AutoReplan.Start("before", { job = job })) == "another journey is active",
    "start refuses another addon's active journey")
ok(not AutoReplan.IsWatching() and #registered() == 0, "and registers nothing for it")

reset()
ok(select(2, AutoReplan.Start("before", { job = job })) == "no Dungeon Preflight journey to replan",
    "start refuses an untrusted nil owner with no journey history")
ok(not AutoReplan.IsWatching(), "and does not watch it")

for _, ended in ipairs({"cleared", "cancelled", "replaced", "skipped"}) do
    reset()
    spf.ended=ended
    local started=AutoReplan.Start("before", {job=job})
    ok(not started, "do not arm from an ended " .. ended .. " journey")
end

reset()
spf.stop,spf.stopReason=nil,"loading"
AutoReplan.Start("before", {job=job})
spf.stopReason="none"
dispatch("QUEST_LOG_UPDATE");advance(5)
ok(#jobs==0 and not AutoReplan.IsWatching(), "loading followed by no ownership cannot start a route")

reset()
spf.stop = 3
ok(AutoReplan.Start("before", { job = job }) == true, "start watches our running route")
ok(AutoReplan.Phase() == "before", "and remembers the phase")
ok(joined(registered()) == "BAG_UPDATE_DELAYED,PLAYER_CONTROL_GAINED,PLAYER_ENTERING_WORLD,PLAYER_LEVEL_UP,PLAYER_REGEN_DISABLED,PLAYER_REGEN_ENABLED,QUEST_ACCEPTED,"
    .. "QUEST_LOG_UPDATE,QUEST_REMOVED,QUEST_TURNED_IN",
    "it registers exactly the quest and regen events")
ok(frames[#frames].scripts.OnUpdate == nil, "it never installs an OnUpdate")
ok(#spf.subscribers == 1, "it subscribes to SPF changes while watching")

api.CurrentStop=function() error('temporarily unavailable') end
local replaced, why = AutoReplan.Start("after", {job=job})
ok(not replaced and why and AutoReplan.IsWatching() and AutoReplan.Phase()=="before",
    'a failed replacement preserves the existing watch')
api.CurrentStop=savedCurrent

spf.stop,spf.stopReason,spf.active=nil,"loading",true
notifySpf()
ok(AutoReplan.IsWatching(), "a loading CurrentStop is not mistaken for another owner")

reset()
spf.ended, spf.endedReason = "arrived", 100
ok(AutoReplan.Start("before", { job = job }) == true,
    "start watches a journey that already ended, so the next quest event can replan")

-- 2. Coalescing ---------------------------------------------------------------
reset()
spf.stop = 3
AutoReplan.Start("before", { job = job })
dispatch("QUEST_ACCEPTED")
dispatch("QUEST_LOG_UPDATE")
dispatch("QUEST_TURNED_IN")
dispatch("QUEST_REMOVED")
ok(#timers == 1 and timers[1].delay == 0.5, "a burst of quest events schedules one 0.5s timer")
ok(#jobs == 0, "nothing is planned inside the event")
advance(0.4)
ok(#jobs == 0, "nothing is planned before the debounce elapses")
advance(0.1)
ok(#jobs == 1 and jobs[1].phase == "before", "the burst produces exactly one replan")
ok(dueWithin(1) == 0, "and leaves no short timer behind")

-- 3. Combat -------------------------------------------------------------------
reset()
spf.stop = 3
AutoReplan.Start("before", { job = job })
combat = true
dispatch("PLAYER_REGEN_DISABLED")
dispatch("QUEST_ACCEPTED")
dispatch("QUEST_TURNED_IN")
ok(#jobs == 0 and dueWithin(5) == 0, "a quest event in combat schedules nothing")
ok(AutoReplan.Status().combatQueued == true, "it is queued for the end of combat")
combat = false
dispatch("PLAYER_REGEN_ENABLED")
ok(#jobs == 0, "regen does not plan inside the event")
ok(dueWithin(1) == 1, "regen schedules exactly one coalesced timer")
advance(0.5)
ok(#jobs == 1, "the queued replan runs once after combat")

reset()
spf.stop = 3
AutoReplan.Start("before", { job = job })
dispatch("QUEST_ACCEPTED")
combat = true   -- combat started between the event and the timer
advance(0.5)
ok(#jobs == 0, "a fire-time combat check defers instead of planning")
ok(AutoReplan.Status().combatQueued == true, "and keeps the request queued")
combat = false
dispatch("PLAYER_REGEN_ENABLED")
advance(0.5)
ok(#jobs == 1, "the deferred replan runs after regen")

reset()
spf.stop = 3
AutoReplan.Start("before", { job = job })
combat = true
dispatch("PLAYER_REGEN_DISABLED")
dispatch("QUEST_ACCEPTED")
AutoReplan.Stop()
combat = false
dispatch("PLAYER_REGEN_ENABLED")
advance(5)
ok(#jobs == 0, "Stop invalidates a combat-queued replan")

-- 4. Cancellation and generations --------------------------------------------
reset()
spf.stop = 3
AutoReplan.Start("before", { job = job })
dispatch("QUEST_ACCEPTED")
AutoReplan.Stop()
advance(5)
ok(#jobs == 0, "Stop invalidates the queued debounce timer")
ok(#registered() == 0, "Stop unregisters every event")
ok(spf.unsubscribed == 1, "Stop unsubscribes from SPF")
ok(AutoReplan.Stop() == false, "Stop is safe to call twice")

reset()
spf.stop = 3
AutoReplan.Start("before", { job = job })
dispatch("QUEST_ACCEPTED")
ok(AutoReplan.Start("after", { job = job }) == true, "a new Start replaces the watch")
dispatch("QUEST_LOG_UPDATE")
advance(5)
ok(#jobs == 1 and jobs[1].phase == "after",
    "only the newest watch plans: the older watch's queued timer is inert")
ok(#frames == 1, "repeated starts reuse one addon frame")

-- 5. Ownership ----------------------------------------------------------------
reset()
spf.stop = 3
local suspended
AutoReplan.Start("before", { job = job, onSuspended = function(reason) suspended = reason end })
spf.stop, spf.stopReason, spf.active = nil, "none", true
dispatch("QUEST_ACCEPTED")
advance(5)
ok(#jobs == 0, "another owner's active journey is never replaced")
ok(not AutoReplan.IsWatching(), "ownership loss disables the watch")
ok(suspended and suspended:find("another journey"), "and reports why")
ok(AutoReplan.LastSuspension() ~= nil, "the suspension is kept for diagnostics")
dispatch("QUEST_ACCEPTED")
advance(5)
ok(#jobs == 0, "a suspended watch ignores later quest events")

reset()
spf.stop = 3
suspended = nil
AutoReplan.Start("before", { job = job, onSuspended = function(reason) suspended = reason end })
spf.stop, spf.active = nil, false
spf.ended, spf.endedReason = "replaced", 5
dispatch("QUEST_TURNED_IN")
advance(5)
ok(#jobs == 0 and not AutoReplan.IsWatching(), "a journey replaced by another addon disables the watch")
ok(suspended and suspended:find("replaced"), "and says it was replaced")

reset()
spf.stop = 3
suspended = nil
AutoReplan.Start("before", { job = job, onSuspended = function(reason) suspended = reason end })
spf.stop, spf.active = nil, false
spf.ended, spf.endedReason = "cleared", 5
dispatch("QUEST_TURNED_IN")
advance(5)
ok(#jobs == 0 and not AutoReplan.IsWatching(), "a journey the player cleared is not started again")
ok(suspended and suspended:find("cleared"), "and says it was cleared")

reset()
spf.stop = 3
AutoReplan.Start("before", { job = job })
spf.stop, spf.active = nil, true
notifySpf()
ok(not AutoReplan.IsWatching(), "an SPF change that hands the journey over disables the watch at once")
ok(spf.unsubscribed == 1, "and unsubscribes")

-- 6. Loading and probes -------------------------------------------------------
reset()
spf.stop = 3
AutoReplan.Start("before", { job = job, maxProbes = 2 })
spf.stop, spf.stopReason = nil, "loading"
dispatch("QUEST_ACCEPTED")
advance(5)
ok(#jobs == 0, "SPF still loading never plans")
ok(not AutoReplan.IsWatching(), "and suspends after the probe limit")

reset()
spf.stop = 3
AutoReplan.Start("before", { job = job, maxProbes = 4 })
spf.stop, spf.stopReason = nil, "loading"
dispatch("QUEST_ACCEPTED")
advance(0.5)
ok(#jobs == 0 and dueWithin(1) == 1, "a loading read retries after the probe delay")
spf.stop, spf.stopReason = 1, nil
advance(0.5)
ok(#jobs == 1, "the replan runs once SPF reports the route")

-- 7. Signature: the same quest state is not sent twice -----------------------
reset()
spf.stop = 3
local sig = "S1"
AutoReplan.Start("before", { job = job, signature = function() return sig end })
dispatch("QUEST_ACCEPTED")
advance(5)
ok(#jobs == 1, "a changed quest state replans")
spf.stop = 2
jobs[1].done(true)
dispatch("QUEST_LOG_UPDATE")
advance(5)
ok(#jobs == 1, "an unchanged quest state does not resend the same route")
sig = "S2"
dispatch("QUEST_LOG_UPDATE")
advance(5)
ok(#jobs == 2, "a later change replans again")

reset()
spf.stop = 3
sig = "S1"
AutoReplan.Start("before", { job = job, signature = function() return sig end })
AutoReplan.NoteSent("S1")
dispatch("QUEST_ACCEPTED")
advance(5)
ok(#jobs == 0, "NoteSent marks the state the parent just routed")
sig = "S2"
dispatch("QUEST_ACCEPTED")
advance(5)
ok(#jobs == 1, "and the next real change replans")

reset()
spf.stop = 3
logEntries = { { questID = 900001, isComplete = false }, { questID = 900002, isComplete = true } }
AutoReplan.Start("before", { job = job })
dispatch("QUEST_ACCEPTED")
advance(5)
ok(#jobs == 1, "the default signature replans on the first quest event")
spf.stop = 2
jobs[1].done(true)
dispatch("QUEST_LOG_UPDATE")
advance(5)
ok(#jobs == 1, "an unrelated QUEST_LOG_UPDATE is skipped")
logEntries = { { questID = 900002, isComplete = true } }
dispatch("QUEST_LOG_UPDATE")
advance(5)
ok(#jobs == 2, "a quest leaving the log replans")

reset()
spf.stop = 3
suspended = nil
AutoReplan.Start("before", { job = job, signature = function() error("sig boom") end,
    onSuspended = function(reason) suspended = reason end })
dispatch("QUEST_ACCEPTED")
advance(5)
ok(#jobs == 0 and suspended and suspended:find("sig boom"),
    "a throwing signature suspends the watch instead of escaping")
ok(not AutoReplan.IsWatching(), "and stops watching")

reset()
spf.stop = 3
AutoReplan.Start("before", { job = job, signature = function() error("sig boom") end })
ok(pcall(AutoReplan.NoteSent) == true, "NoteSent survives a throwing signature")

-- 8. Reentrancy ---------------------------------------------------------------
reset()
spf.stop = 3
AutoReplan.Start("before", { job = job, signature = function() return nil end })
dispatch("QUEST_ACCEPTED")
advance(5)
ok(#jobs == 1, "the first replan runs")
dispatch("QUEST_ACCEPTED")
dispatch("QUEST_LOG_UPDATE")
ok(#jobs == 1 and dueWithin(5) == 0, "quest events during a job start no second plan")
ok(AutoReplan.Status().dirty == true, "they are remembered as dirty")
spf.stop = 2
jobs[1].done(true)
ok(#jobs == 1 and dueWithin(1) == 1, "the dirty state schedules one follow-up after the job")
advance(5)
ok(#jobs == 2, "the follow-up replans once")

-- 9. Job failure --------------------------------------------------------------
reset()
spf.stop=3
local cancelled=0
AutoReplan.Start("before", { job=function() return function() cancelled=cancelled+1 end end })
dispatch("QUEST_ACCEPTED");advance(.5);AutoReplan.Stop();AutoReplan.Stop()
ok(cancelled==1, "stopping an in-flight job calls its cancellation handle exactly once")

reset()
spf.stop=3
cancelled=0
AutoReplan.Start("before", { jobTimeout=.1, job=function() return function() cancelled=cancelled+1 end end })
dispatch("QUEST_ACCEPTED");advance(1)
ok(cancelled==1 and not AutoReplan.IsWatching(), "timing out cancels the running job")

reset()
spf.stop = 3
suspended = nil
local attempts = 0
AutoReplan.Start("before", { job = function() attempts = attempts + 1; error("boom") end,
    onSuspended = function(reason) suspended = reason end })
dispatch("QUEST_ACCEPTED")
advance(5)
ok(attempts == 1 and suspended and suspended:find("boom"), "a throwing job suspends the watch")
ok(not AutoReplan.IsWatching(), "and stops watching")
dispatch("QUEST_ACCEPTED")
advance(5)
ok(attempts == 1, "no further plans run after the error")

reset()
spf.stop = 3
suspended = nil
AutoReplan.Start("before", { job = job, jobTimeout = 0.1,
    onSuspended = function(reason) suspended = reason end })
dispatch("QUEST_ACCEPTED")
advance(5)
ok(#jobs == 1 and suspended and suspended:find("timed out"),
    "a job that never finishes suspends the watch")

reset()
spf.stop = 3
AutoReplan.Start("before", { job = job, jobTimeout = 0.1 })
dispatch("QUEST_ACCEPTED")
advance(0.5)
ok(#jobs == 1, "the job starts")
spf.stop = 2
jobs[1].done(true)
advance(5)
ok(AutoReplan.IsWatching(), "a completed job leaves the watch armed")
ok(dueWithin(1) == 0, "and its timeout is inert")

-- 10. Default job and parent integration --------------------------------------
reset()
spf.stop=3
local callbackFromPlanner
ns.SunkenTemple={Begin=function(_,_,opts) callbackFromPlanner=opts and opts.done end,Cancel=function() end}
AutoReplan.Start("before")
dispatch("QUEST_ACCEPTED");advance(1)
ok(AutoReplan.Status() and AutoReplan.Status().busy,
    "old current stop does not make the default asynchronous job appear complete")
ok(type(callbackFromPlanner)=="function", "the default job supplies a completion callback")
if callbackFromPlanner then callbackFromPlanner(true); advance(0) end
ns.SunkenTemple=nil

reset()
spf.ended, spf.endedReason = "arrived", 10  -- journey finished, next quest event may replan
local begins = {}
ns.SunkenTemple = {
    Begin = function(phase, sendOnReady, opts)
        begins[#begins + 1] = { phase = phase, sendOnReady = sendOnReady }
        begins[#begins].done = opts.done
    end,
}
ok(AutoReplan.Start("before") == true, "the default job needs no explicit job")
dispatch("QUEST_ACCEPTED")
advance(0.5)
ok(#begins == 1 and begins[1].phase == "before" and begins[1].sendOnReady == true,
    "the default job calls Sunken.Begin(phase, true)")
ok(AutoReplan.Status().busy == true, "the watch waits for the journey to appear")
spf.stop, spf.stopReason = 1, nil
begins[1].done(true)
advance(1)
ok(AutoReplan.Status().busy == false, "and settles once the planner reports the new route")
ok(AutoReplan.IsWatching(), "leaving the watch armed")
ns.SunkenTemple = nil

reset()
spf.ended, spf.endedReason = "arrived", 10
AutoReplan.Start("before")
dispatch("QUEST_ACCEPTED")
advance(5)
ok(#jobs == 0, "without a planner the default job never invents a route")
ok(not AutoReplan.IsWatching() and AutoReplan.LastSuspension(),
    "and the watch reports the unavailable planner")

-- 11. Nothing automated -------------------------------------------------------
reset()
spf.stop = 3
AutoReplan.Start("before", { job = job })
ok(AutoReplan.OnEvent("SOMETHING_ELSE") == false, "unknown events are ignored")
ok(dueWithin(5) == 0, "and schedule nothing")
dispatch("QUEST_ACCEPTED")
advance(5)
ok(#jobs == 1, "the replan path never calls NavigateRoute itself (the fake errors if it does)")

print(string.format("\n%d checks, %d failures", checks, fails))
os.exit(fails == 0 and 0 or 1)