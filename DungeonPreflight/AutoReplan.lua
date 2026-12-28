local addonName, ns = ...

-- Dungeon Preflight: replans a running journey after quest progress.
--
-- Guidance only. This module never clicks, moves, fights or calls NavigateRoute by itself:
-- it watches the quest log and the regen state, then asks the parent's job to price and
-- send a fresh route owned by "DungeonPreflight". The default job is Sunken.Begin(phase, true);
-- a parent with its own async planner passes opts.job(phase, done).
--
-- Nothing runs on OnUpdate. Work happens on quest events and on one-shot C_Timer.After
-- timers; every timer carries the watch generation, so Stop() or a new Start() makes a
-- queued timer inert without needing to cancel it.
--
-- Ownership, read from the routing API 2.x contract (CurrentStop/Active/Ended):
--   CurrentStop(OWNER) ~= nil              our route is under way
--   nil, "none" + Active() == false        our journey ended; Ended(OWNER) says why
--   nil, "none" + Active() == true         someone else's journey: never hijack, stop watching
--   nil, "loading"                         routing API not ready yet: ask again, then suspend
-- A quest event may only send when this watch has seen the journey belong to DungeonPreflight at
-- least once, so an untrusted nil owner with no history never triggers a replan.
--
-- Interface (for the parent):
--   AutoReplan.Start(phase, opts)  true | nil, reason
--     phase   "before"/"after", handed to the job
--     opts    { job = function(phase, done), signature = function(phase),
--               delay, probeDelay, maxProbes, jobTimeout, sendWait,
--               print = function(text), onSuspended = function(reason) }
--     job(phase, done) does the pricing and the NavigateRoute; done(true) after a send,
--     done(false, why) when it sent nothing. Default: Sunken.Begin(phase, true).
--     signature(phase) returns a string for the quest state; the same string is never sent
--     twice. Default: quest IDs and completion in C_QuestLog.
--   AutoReplan.Stop()              stops the watch; a queued timer becomes inert
--   AutoReplan.NoteSent(sig?)      the parent's own NavigateRoute just succeeded
--   AutoReplan.OnEvent(event)      dispatch an event by hand when no frame is available
--   AutoReplan.IsWatching/Phase/Status/LastSuspension
--
-- The parent must call Stop() wherever the player deliberately leaves the journey
-- (/dp clear, a new plan, closing the prototype) so guidance is never restarted behind
-- the player's back. AutoReplan.lua belongs in DungeonPreflight.toc after LiveRoute.lua.

local AutoReplan = {}
ns.AutoReplan = AutoReplan

local OWNER = "DungeonPreflight"
AutoReplan.OWNER = OWNER

local QUEST_EVENTS = {
    QUEST_ACCEPTED = true,
    QUEST_TURNED_IN = true,
    QUEST_REMOVED = true,
    QUEST_LOG_UPDATE = true,
    BAG_UPDATE_DELAYED = true,
    PLAYER_LEVEL_UP = true,
    PLAYER_ENTERING_WORLD = true,
    PLAYER_CONTROL_GAINED = true,
}

-- The only events this module registers. No OnUpdate, no CLEU, nothing to drive a fight.
local WATCH_EVENTS = {
    "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "QUEST_LOG_UPDATE", "BAG_UPDATE_DELAYED", "PLAYER_LEVEL_UP",
    "PLAYER_ENTERING_WORLD", "PLAYER_CONTROL_GAINED",
    "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
}

local DEFAULTS = {
    delay = 0.5,        -- debounce after a burst of quest events
    probeDelay = 0.5,   -- re-check delay while the routing API is loading or ownership is unclear
    maxProbes = 4,      -- consecutive unclear reads before the watch suspends
    jobTimeout = 30,    -- a job that never calls done() suspends the watch
    sendWait = 5,       -- the default job waits this long for the journey to appear
}

local watch
local generation = 0
local frame
local lastSuspension

local schedule, fire, plan, defer

local function api()
    local A = ns.API and ns.API()
    if type(A) ~= "table" then return nil end
    if type(A.CurrentStop) ~= "function" or type(A.Active) ~= "function" or type(A.Ended) ~= "function" then
        return nil
    end
    return A
end

local function inCombat()
    if type(InCombatLockdown) == "function" then
        local ok, value = pcall(InCombatLockdown)
        if ok and type(value) == "boolean" then return value end
    end
    return (watch and watch.combat) or false
end

local function guidanceBlocked(A)
    if type(A.Guidance) ~= "function" then return false end
    local _, reason = A.Guidance()
    if reason == "disabled" then return true end
    if reason ~= "paused" then return false end
    -- The routing API also reports "paused" while a held stop's area is being worked.
    -- Journey.guided is the documented player guidance switch.
    if type(A.Journey) == "function" then
        local journey = A.Journey()
        if type(journey) == "table" and journey.owner == OWNER and journey.guided == true then
            return false
        end
    end
    return true
end

local function say(w, message)
    local printer = (w and w.options and w.options.print) or ns.Print
    if type(printer) ~= "function" then return end
    pcall(printer, message)
end

-- Which quests are in the log and which of them are complete. Cheap, no quest data, and
-- it changes exactly when QUEST_LOG_UPDATE is worth acting on. nil when the client cannot
-- answer, in which case the watch replans on every debounced burst.
local function defaultSignature()
    local CQL = C_QuestLog
    if type(CQL) ~= "table" or type(CQL.GetNumQuestLogEntries) ~= "function"
        or type(CQL.GetInfo) ~= "function" then
        return nil
    end
    local ok, parts = pcall(function()
        local out = {}
        for i = 1, (CQL.GetNumQuestLogEntries() or 0) do
            local info = CQL.GetInfo(i)
            if type(info) == "table" and not info.isHeader and info.questID then
                -- C_QuestLog.IsComplete is the client's own ready-to-turn-in
                -- answer; GetInfo's isComplete can stay false when it flips.
                local ready = false
                if type(CQL.IsComplete) == "function" then
                    local okR, value = pcall(CQL.IsComplete, info.questID)
                    if okR and value == true then ready = true end
                end
                out[#out + 1] = tostring(info.questID) .. ":"
                    .. ((info.isComplete or ready) and "1" or "0")
            end
        end
        table.sort(out)
        return out
    end)
    if not ok then return nil end
    return table.concat(parts, ",")
end

local function ensureFrame()
    if frame then return frame end
    if type(CreateFrame) ~= "function" then return nil end
    frame = CreateFrame("Frame")
    frame:SetScript("OnEvent", function(_, event) AutoReplan.OnEvent(event) end)
    return frame
end

local function suspend(w, reason)
    if watch ~= w then return end
    local notify = w.options.onSuspended
    AutoReplan.Stop()
    lastSuspension = reason
    say(w, "Auto-replan stopped: " .. tostring(reason))
    if type(notify) == "function" then pcall(notify, reason) end
end

schedule = function(w, delay)
    if watch ~= w or not w.armed then return end
    if w.timerArmed then return end   -- one pending timer coalesces the whole burst
    w.timerArmed = true
    local token = w.gen
    C_Timer.After(delay or w.options.delay, function()
        if watch ~= w or w.gen ~= token or not w.armed then return end
        w.timerArmed = false
        fire(w)
        -- Quest flags can settle a moment after the event that announced them
        -- (a turn-in's completion flag / newly unlocked chain step). Look once
        -- more later so the new step is not missed when the first read still
        -- saw the old state.
        C_Timer.After(1.5, function()
            if watch ~= w or w.gen ~= token or not w.armed then return end
            fire(w)
        end)
    end)
end

defer = function(w, reason)
    w.probes = w.probes + 1
    if w.probes > w.options.maxProbes then
        local A = api()
        if A and type(A.Cancel) == "function" then pcall(A.Cancel, OWNER) end
        return suspend(w, "no trustworthy Dungeon Preflight journey (" .. tostring(reason) .. ")")
    end
    w.dirty = true
    schedule(w, w.options.probeDelay)
end

local function finishJob(w, token, key, ok, reason)
    if watch ~= w or w.gen ~= token then return end
    w.busy = false
    if ok == true then
        w.everOwned = true
        w.empty = false
        w.initialEmpty = false
        w.lastSignature = key
        w.probes = 0
    elseif ok == false and reason == "no_stops" and w.empty then
        w.lastSignature = key
        w.probes = 0
    end
    if ok == false and (reason == "position_changed" or reason == "state_changed"
        or reason == "combat" or reason == "loading") then
        if inCombat() then w.combatQueued = true; return end
        return defer(w, reason)
    end
    if ok == false and reason ~= "no_stops" and reason ~= "position" and reason ~= "unavailable" then
        local A = api()
        if A and type(A.Cancel) == "function" then pcall(A.Cancel, OWNER) end
        return suspend(w, "could not update journey: " .. tostring(reason or "unknown"))
    end
    if w.dirty then schedule(w, w.options.delay) end
end

local function startJob(w, key)
    local A = api()
    if not A then return suspend(w, "routing API unavailable") end
    if inCombat() then w.combatQueued = true; return end
    local token = w.gen
    local finished = false
    w.busy = true
    w.dirty = false

    local function done(ok, why)
        if finished then return end
        finished = true
        w.cancelJob = nil
        local success, err = pcall(finishJob, w, token, key, ok, why)
        if not success then suspend(w, "replan error: " .. tostring(err)) end
    end

    C_Timer.After(w.options.jobTimeout, function()
        if finished or watch ~= w or w.gen ~= token then return end
        finished = true
        w.busy = false
        suspend(w, "replan job timed out after " .. tostring(w.options.jobTimeout) .. "s")
    end)

    local success, result = pcall(w.job, w.phase, done)
    if not success then
        done(false, tostring(result))
        if watch == w then suspend(w, "replan job error: " .. tostring(result)) end
    elseif not finished and type(result) == "function" then
        w.cancelJob = result
    end
end

plan = function(w)
    local A = api()
    if not A then return suspend(w, "routing API unavailable") end

    if guidanceBlocked(A) then
        return suspend(w, "guidance is unavailable or paused; start Dungeon Preflight again to resume")
    end

    local stop, reason = A.CurrentStop(OWNER)
    if stop then
        w.everOwned = true
    elseif reason == "loading" then
        return defer(w, "routing API is still loading")
    elseif A.Active() then
        return suspend(w, "ownership lost: another journey is active")
    else
        local ended, endedReason = A.Ended(OWNER)
        local why = ended or endedReason
        if why == "loading" then return defer(w, "routing API is still loading") end
        local initiallyEmpty = w.initialEmpty and ended == w.initialEnded
            and ((ended == nil and endedReason == "none")
                or (ended ~= nil and endedReason == w.initialEndedAt))
        if not initiallyEmpty and ((why ~= "arrived" and not (why == "cancelled" and w.empty)) or not w.everOwned) then
            if why == "replaced" then return suspend(w, "ownership lost: another journey replaced ours") end
            if why == "cleared" then return suspend(w, "the journey was cleared by the player") end
            if why == "cancelled" then return suspend(w, "the journey was cancelled") end
            if why == "lost" then return suspend(w, "lost track of its own goal; start Dungeon Preflight again to resume") end
            return suspend(w, "the journey is no longer active (" .. tostring(why) .. ")")
        end
    end

    -- The signature read and the Begin job it may trigger share one synchronous
    -- snapshot build (Sunken.WithReadPass clears it when this function returns).
    local function readAndStart()
        local signature
        if w.options.signature then
            signature = w.options.signature(w.phase)
        else
            signature = defaultSignature()
        end
        if signature ~= nil then signature = tostring(signature) end
        local key = signature and (w.phase .. "\0" .. signature) or nil
        if key and key == w.lastSignature then
            w.probes = 0
            w.dirty = false
            return   -- the quest state is already the one this route was built for
        end

        w.dirty = false
        startJob(w, key)
    end
    local S = ns.SunkenTemple
    if S and type(S.WithReadPass) == "function" then
        local okPass, errPass = S.WithReadPass(readAndStart)
        if not okPass then error(errPass, 0) end
    else
        readAndStart()
    end
end

fire = function(w)
    if watch ~= w or not w.armed then return end
    if inCombat() then w.combatQueued = true; return end
    if w.busy then w.dirty = true; return end
    local success, err = pcall(plan, w)
    if not success then suspend(w, "replan error: " .. tostring(err)) end
end

-- Begin's completion callback reports the new send, not the old current stop.
local function defaultJob(phase, done)
    local S = ns.SunkenTemple
    if not (S and type(S.Begin) == "function") then
        done(false, "Sunken Temple planner unavailable")
        return
    end
    if inCombat() then done(false, "combat"); return end
    local started = pcall(S.Begin, phase, true, { automatic = true, done = done })
    if not started then done(false, "planner error"); return end
    return function() if S.Cancel then S.Cancel(true) end end
end

local function onSpfChange(w, changes)
    if watch ~= w or not w.armed then return end
    local success, err = pcall(function()
        local A = api()
        if not A then return suspend(w, "routing API unavailable") end
        local stop, reason = A.CurrentStop(OWNER)
        if stop then w.everOwned = true; return end
        if reason == "loading" then return end
        if A.Active() then return suspend(w, "ownership lost: another journey is active") end
        if w.empty and type(changes) == "table" and changes.started then
            return suspend(w, "another journey started while Dungeon Preflight was waiting")
        end
        local endedAs = A.Ended(OWNER)
        if endedAs == "replaced" then
            return suspend(w, "ownership lost: another journey replaced ours")
        end
        if endedAs == "lost" then
            return suspend(w, "lost track of its own goal; start Dungeon Preflight again to resume")
        end
    end)
    if not success then suspend(w, "replan error: " .. tostring(err)) end
end

function AutoReplan.Start(phase, options)
    if type(phase) ~= "string" or phase == "" then return nil, "invalid phase" end
    local opts = type(options) == "table" and options or {}
    if opts.job ~= nil and type(opts.job) ~= "function" then return nil, "invalid job" end
    if opts.signature ~= nil and type(opts.signature) ~= "function" then return nil, "invalid signature" end
    if opts.print ~= nil and type(opts.print) ~= "function" then return nil, "invalid print" end
    if opts.onSuspended ~= nil and type(opts.onSuspended) ~= "function" then
        return nil, "invalid onSuspended"
    end
    for _, key in ipairs({ "delay", "probeDelay", "maxProbes", "jobTimeout", "sendWait" }) do
        if opts[key] ~= nil and type(opts[key]) ~= "number" then
            return nil, "invalid option " .. key
        end
    end
    if not (C_Timer and type(C_Timer.After) == "function") then return nil, "timer unavailable" end
    local A = api()
    if not A then return nil, "routing API unavailable" end

    local w = {
        phase = phase,
        job = opts.job or defaultJob,
        options = {
            delay = opts.delay or DEFAULTS.delay,
            probeDelay = opts.probeDelay or DEFAULTS.probeDelay,
            maxProbes = opts.maxProbes or DEFAULTS.maxProbes,
            jobTimeout = opts.jobTimeout or DEFAULTS.jobTimeout,
            sendWait = opts.sendWait or DEFAULTS.sendWait,
            signature = opts.signature,
            print = opts.print,
            onSuspended = opts.onSuspended,
        },
        armed = true,
        dirty = false,
        busy = false,
        combat = inCombat(),
        combatQueued = false,
        probes = 0,
        timerArmed = false,
        everOwned = false,
        lastSignature = nil,
    }

    local readOK, stop, reason = pcall(A.CurrentStop, OWNER)
    if not readOK then return nil, "routing ownership unavailable" end
    if opts.initialEmpty == true and (stop or reason == "loading") then
        return nil, stop and "a Dungeon Preflight journey is already active" or "routing API is still loading"
    end
    if stop then
        w.everOwned = true
    elseif reason == "loading" then
        w.everOwned = false          -- the first quest event probes again
    else
        local activeOK, active = pcall(A.Active)
        if not activeOK then return nil, "routing ownership unavailable" end
        if active then return nil, "another journey is active" end
        local endedOK, ended, endedAt = pcall(A.Ended, OWNER)
        if not endedOK then return nil, "routing ownership unavailable" end
        if not ended and endedAt == "loading" then return nil, "routing API is still loading" end
        if ended == "arrived" then w.everOwned = true end
        if opts.initialEmpty == true then
            w.initialEmpty = true
            w.empty = true
            w.initialEnded, w.initialEndedAt = ended, endedAt
        elseif not w.everOwned then
            return nil, "no Dungeon Preflight journey to replan"
        end
    end

    AutoReplan.Stop()
    lastSuspension = nil
    generation = generation + 1
    w.gen = generation
    watch = w
    local f = ensureFrame()
    if f then
        for _, event in ipairs(WATCH_EVENTS) do f:RegisterEvent(event) end
    end
    if type(A.Subscribe) == "function" then
        local success, handle = pcall(A.Subscribe, function(changes) onSpfChange(w, changes) end)
        if success and type(handle) == "function" then
            w.unsubscribe = handle
        end
    end
    return true
end

function AutoReplan.Stop()
    local w = watch
    if not w then return false end
    watch = nil
    generation = generation + 1
    w.armed = false
    if w.cancelJob then
        local cancel = w.cancelJob
        w.cancelJob = nil
        pcall(cancel)
    end
    if w.unsubscribe then
        local unsubscribe = w.unsubscribe
        w.unsubscribe = nil
        pcall(unsubscribe)
    end
    if frame then
        for _, event in ipairs(WATCH_EVENTS) do frame:UnregisterEvent(event) end
    end
    return true
end

function AutoReplan.OnEvent(event)
    local w = watch
    if not w or not w.armed then return false end
    if QUEST_EVENTS[event] then
        if w.busy then w.dirty = true; return true end
        if inCombat() then w.combatQueued = true; return true end
        w.dirty = true
        schedule(w, w.options.delay)
        return true
    end
    if event == "PLAYER_REGEN_DISABLED" then
        w.combat = true
        return true
    end
    if event == "PLAYER_REGEN_ENABLED" then
        w.combat = false
        if w.combatQueued then
            w.combatQueued = false
            w.dirty = true
            schedule(w, w.options.delay)
        end
        return true
    end
    return false
end

-- The parent calls this right after its own NavigateRoute succeeded, so a watch started
-- before the routing API reported the new stop still counts as owning it.
function AutoReplan.NoteSent(signature)
    local w = watch
    if not w then return false end
    w.everOwned = true
    w.initialEmpty = false
    if signature == nil then
        local ok, value = pcall(function()
            if w.options.signature then
                return w.options.signature(w.phase)
            end
            return defaultSignature()
        end)
        if ok then signature = value end
    end
    if signature ~= nil then signature = tostring(signature) end
    w.lastSignature = signature and (w.phase .. "\0" .. signature) or nil
    return true
end

-- Recheck just before an asynchronously priced route is dispatched.
function AutoReplan.CanSend()
    local w = watch
    if not w or not w.armed then return false, "ownership" end
    if inCombat() then return false, "combat" end
    local ok, allowed, reason = pcall(function()
        local A = api()
        if not A then return false, "unavailable" end
        if guidanceBlocked(A) then return false, "paused" end
        local stop, why = A.CurrentStop(OWNER)
        if stop then return true end
        if why == "loading" then return false, "loading" end
        if why ~= "none" or A.Active() then return false, "ownership" end
        local ended, endedAt = A.Ended(OWNER)
        if w.initialEmpty and ended == w.initialEnded
            and (ended == nil and endedAt == "none" or ended ~= nil and endedAt == w.initialEndedAt) then
            return true
        end
        if w.everOwned and (ended == "arrived" or (ended == "cancelled" and w.empty)) then return true end
        return false, "ownership"
    end)
    if not ok then return false, "unavailable" end
    return allowed == true, reason
end

function AutoReplan.ClearEmpty()
    local w = watch
    if not w then return false, "ownership" end
    local allowed, why = AutoReplan.CanSend()
    if not allowed then return false, why end
    local A = api()
    local stop, reason = A.CurrentStop(OWNER)
    if stop then
        w.empty = true
        if not A.Cancel or not A.Cancel(OWNER) then w.empty = false; return false, "unavailable" end
    else
        if reason ~= "none" or A.Active() then return false, reason or "ownership" end
        w.empty = true
    end
    return true
end

function AutoReplan.IsWatching()
    return watch ~= nil and watch.armed == true
end

function AutoReplan.Phase()
    return watch and watch.phase or nil
end

function AutoReplan.LastSuspension()
    return lastSuspension
end

function AutoReplan.Status()
    local w = watch
    if not w then return nil end
    return {
        phase = w.phase,
        armed = w.armed,
        busy = w.busy,
        dirty = w.dirty,
        probes = w.probes,
        everOwned = w.everOwned,
        inCombat = w.combat,
        combatQueued = w.combatQueued,
        lastSignature = w.lastSignature,
    }
end