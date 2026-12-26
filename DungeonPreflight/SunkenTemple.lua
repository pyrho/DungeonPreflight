local addonName, ns = ...

-- Curated candidate IDs only: all quest/entity fields are read live from QuestieDB's
-- composed Forever data. Missing, stale, inside and unsupported data remain explicit.
local Sunken = {}
ns.SunkenTemple = Sunken
-- Selected dungeon; the module name is historical (it shipped Sunken-only).
-- JournalData resolves any canonical DungeonJournal dungeon name. Nil until
-- the player picks one from Dungeon Journal (the panel shows an empty state).
Sunken.currentDungeon = nil
Sunken.candidates = { 1445, 1446, 1475, 3373, 3380, 3444, 3445, 3446, 3447, 3528, 4143, 4146, 8257, 8733 }

-- DungeonJournal 4.0.x ships its own quest route (questRouteButton in the
-- Quests panel: arrow + map path, FDJ.IsRouteOn(name)). Reading its state is
-- read-only; we only warn once per dungeon when a manual Go starts while DJ's
-- route is still on, because two guidance arrows would overlap.
local djRouteNoted = {}
local function noteDJRouteConflict(name)
    local fdj = _G.ForeverDungeonJournal_NS
    if type(fdj) ~= "table" or type(fdj.IsRouteOn) ~= "function" then return end
    if type(name) ~= "string" or name == "" then return end
    local ok, on = pcall(fdj.IsRouteOn, name)
    if ok and on and not djRouteNoted[name] then
        djRouteNoted[name] = true
        ns.Print("Note: DungeonJournal's own route is on for %s — its arrow and PathLab's goal will both show. "
            .. "Turn the route button in DungeonJournal's Quests panel off to keep one guide.", name)
    end
end

local function contains(mask, flag)
    if type(mask) ~= "number" or mask == 0 then return true end
    if type(flag) ~= "number" or flag <= 0 then return nil end
    return math.floor(mask / flag) % 2 == 1
end

local function first(t)
    return type(t) == "table" and t[1] or nil
end

function Sunken.LegacyRead(candidates)
    if type(GetLibQuestieDB) ~= "function" then return nil, "QuestieDB contract 6 not available" end
    local db, refusal = GetLibQuestieDB(6, addonName)
    if not db then return nil, refusal or "QuestieDB contract 6 refused" end
    if not (db.Quest and db.Npc and db.Object and db.Support and db.Enum) then
        return nil, "QuestieDB contract 6 API incomplete"
    end
    for _, key in ipairs({ "Exists", "name", "requiredLevel", "requiredRaces", "requiredClasses", "startedBy",
        "finishedBy", "preQuestSingle", "preQuestGroup" }) do
        if type(db.Quest[key]) ~= "function" then return nil, "QuestieDB missing Quest." .. key end
    end
    for _, entity in ipairs({ db.Npc, db.Object }) do
        if type(entity.name) ~= "function" or type(entity.spawns) ~= "function" then
            return nil, "QuestieDB entity location API incomplete"
        end
    end
    if type(db.Support.Get) ~= "function" then return nil, "QuestieDB support API incomplete" end
    local support = db.Support.Get("ZoneDB")
    local encoded = support and support.private and support.private.areaIdToUiMapId
    if type(encoded) ~= "string" or type(loadstring) ~= "function" then return nil, "QuestieDB map data unavailable" end
    local chunk = loadstring(encoded)
    if not chunk then return nil, "QuestieDB map data invalid" end
    local areas = chunk()
    if type(areas) ~= "table" then return nil, "QuestieDB map data invalid" end
    local _, _, raceID = UnitRace("player")
    local _, _, classID = UnitClass("player")
    local raceMask = db.Enum.raceMaskById and db.Enum.raceMaskById[raceID]
    local classMask = type(classID) == "number" and classID > 0 and 2 ^ (classID - 1) or nil
    local level = UnitLevel("player")
    local rows, work = {}, {}
    for _, id in ipairs(candidates or Sunken.candidates) do work[#work + 1] = id end

    local function entityPlace(entity, id, entityType)
        local name = entity.name(id) or ("entity " .. tostring(id))
        local spawns = entity.spawns(id)
        if type(spawns) ~= "table" then return { kind = "unknown", name = name, id = id } end
        if spawns[1477] or spawns[1417] then return { kind = "inside", name = name, id = id } end
        local found
        for area, points in pairs(spawns) do
            local map, pt = areas[area], first(points)
            if map and type(pt) == "table" and type(pt[1]) == "number" and type(pt[2]) == "number"
                and pt[1] >= 0 and pt[1] <= 100 and pt[2] >= 0 and pt[2] <= 100 then
                if found then return { kind = "unknown", name = name, id = id, reason = "multiple locations" } end
                found = { kind = "outside", name = name, id = id, entityType = entityType,
                    z = map, x = pt[1], y = pt[2], npc = name }
            end
        end
        return found or { kind = "unknown", name = name, id = id }
    end

    local function place(source)
        if type(source) ~= "table" then return {kind = "unknown"} end
        local count = 0
        for i = 1, 3 do if type(source[i]) == "table" then count = count + #source[i] end end
        if count > 1 then return { kind = "unknown", reason = "multiple entities" } end
        local npc, object, item = first(source[1]), first(source[2]), first(source[3])
        if npc then return entityPlace(db.Npc, npc, "npc") end
        if object then return entityPlace(db.Object, object, "object") end
        if item then return { kind = "item", id = item } end
        return { kind = "unknown" }
    end

    local cursor = 1
    while cursor <= #work do
        local id = work[cursor]
        cursor = cursor + 1
        if not rows[id] then
            if not db.Quest.Exists(id) then
                rows[id] = { id = id, missing = true, allowed = false }
            else
                local q = db.Quest
                local raceOK = contains(q.requiredRaces(id), raceMask)
                local classOK = contains(q.requiredClasses(id), classMask)
                local required = q.requiredLevel(id)
                local levelOK = type(level) == "number" and level > 0 and type(required) == "number" and required <= level
                local row = { id = id, name = q.name(id) or ("quest " .. id),
                    required = required, take = place(q.startedBy(id)), hand = place(q.finishedBy(id)),
                    preSingle = q.preQuestSingle(id), preGroup = q.preQuestGroup(id),
                    allowed = raceOK == true and classOK == true and levelOK,
                    raceOK = raceOK, classOK = classOK, levelOK = levelOK,
                    nextQuest = type(q.nextQuestInChain) == "function" and q.nextQuestInChain(id) or nil }
                row.gateUnknown = raceOK == nil or classOK == nil or not levelOK
                for _, key in ipairs({ "requiredSkill", "requiredMinRep", "requiredMaxRep", "requiredSourceItems",
                    "requiredSpell", "requiredSpecialization", "requiredMaxLevel", "availableUntilCompleted",
                    "availableStartingWith", "requiredRanks", "disabledByQuest", "exclusiveTo", "parentQuest",
                    "specialFlags" }) do
                    local getter = q[key]
                    local value = type(getter) == "function" and getter(id) or nil
                    if value ~= nil and value ~= 0 and value ~= false then row.gateUnknown = true end
                end
                for _, group in ipairs({ row.preSingle or {}, row.preGroup or {} }) do
                    for _, prereq in ipairs(group) do
                        if type(prereq) ~= "number" or prereq <= 0 or prereq % 1 ~= 0 then
                            row.gateUnknown = true
                        end
                    end
                end
                rows[id] = row
                for _, prereq in ipairs(row.preSingle or {}) do
                    if type(prereq) == "number" and prereq > 0 then work[#work + 1] = prereq end
                end
                for _, prereq in ipairs(row.preGroup or {}) do
                    if type(prereq) == "number" and prereq > 0 then work[#work + 1] = prereq end
                end
            end
        end
    end
    return { quests = rows, candidates = candidates or Sunken.candidates, db = db }
end

function Sunken.LegacyActions(snapshot, phase)
    local qlog = C_QuestLog
    if not (qlog and qlog.IsQuestFlaggedCompleted and qlog.GetNumQuestLogEntries and qlog.GetInfo) then
        return nil, "quest log API unavailable"
    end
    local active = {}
    for i = 1, (qlog.GetNumQuestLogEntries() or 0) do
        local info = qlog.GetInfo(i)
        if info and not info.isHeader and info.questID then active[info.questID] = info end
    end
    local stops, notes, byEntity, visited = {}, {}, {}, {}
    local function add(place, action, id)
        if not place or place.kind ~= "outside" then
            notes[#notes + 1] = action .. " — " .. ((place and place.kind) or "unknown")
                .. (place and place.name and (": " .. place.name) or "")
            return
        end
        local key = tostring(place.entityType) .. ":" .. tostring(place.id) .. ":" .. tostring(place.z)
        local st = byEntity[key]
        if not st then
            st = { z = place.z, x = place.x, y = place.y, npc = place.npc,
                npcID = place.entityType == "npc" and place.id or nil,
                actions = {}, questIDs = {} }
            byEntity[key] = st
            stops[#stops + 1] = st
        end
        st.actions[#st.actions + 1] = action
        st.questIDs[#st.questIDs + 1] = id
    end
    local function isDone(id) return qlog.IsQuestFlaggedCompleted(id) == true end
    local visit
    visit = function(id)
        if visited[id] then return end
        visited[id] = true
        local q = snapshot.quests[id]
        if not q or q.missing then notes[#notes + 1] = "unknown quest " .. id; return end
        if isDone(id) then return end
        local log = active[id]
        if log then
            local ready = log.isComplete == true or log.isComplete == 1
            if not ready and type(qlog.IsComplete) == "function" then
                local ok, value = pcall(qlog.IsComplete, id)
                ready = ok and value == true
            end
            if ready then add(q.hand, "hand in " .. q.name, id)
            else notes[#notes + 1] = q.name .. " — in progress" end
            return
        end
        if phase == "after" or q.raceOK == false or q.classOK == false then return end
        if not q.levelOK then
            notes[#notes + 1] = q.name .. " — level requirement " .. (q.required and tostring(q.required) or "unknown")
            return
        end
        if not q.allowed then notes[#notes + 1] = q.name .. " — character requirements unknown"; return end
        if q.gateUnknown then notes[#notes + 1] = q.name .. " — requirements unverified"; return end
        if q.nextQuest and q.nextQuest ~= 0 and (active[q.nextQuest] or isDone(q.nextQuest)) then
            notes[#notes + 1] = q.name .. " — later chain step already active or complete"
            return
        end
        local blocked = false
        local alternatives = q.preSingle
        if alternatives and #alternatives > 0 then
            local satisfied = false
            for _, pre in ipairs(alternatives) do if isDone(pre) then satisfied = true end end
            if not satisfied then
                blocked = true
                for _, pre in ipairs(alternatives) do visit(pre) end
            end
        elseif q.preGroup then
            for _, pre in ipairs(q.preGroup) do
                if not isDone(pre) then blocked = true; visit(pre) end
            end
        end
        if blocked then notes[#notes + 1] = q.name .. " — prerequisite not turned in"
        else add(q.take, "take " .. q.name, id) end
    end
    for _, id in ipairs(snapshot.candidates) do visit(id) end
    return { stops = stops, notes = notes }
end

function Sunken.Read()
    if not ns.JournalData then return nil, "DungeonJournal adapter unavailable" end
    local name = Sunken.currentDungeon
    if type(name) ~= "string" or name == "" then
        return nil, "No dungeon selected - open Dungeon Journal and press Dungeon Preflight in its header"
    end
    local snapshot, err = ns.JournalData.Read(name)
    if not snapshot then return nil, err end
    -- Optional QuestieDB gap-filler: fills objective/pickup/hand-in locations the
    -- journal only has as free text. Never fails the plan; without QuestieDB the
    -- snapshot is unchanged.
    local supplement = ns.QuestieSupplement
    if type(supplement) == "table" and type(supplement.Apply) == "function" then
        local ok, supplemented = pcall(supplement.Apply, snapshot)
        if ok and type(supplemented) == "table" then snapshot = supplemented end
    end
    return snapshot
end

function Sunken.DungeonName()
    return Sunken.currentDungeon
end

function Sunken.DungeonList()
    if ns.JournalData and ns.JournalData.Dungeons then
        local names = ns.JournalData.Dungeons()
        if type(names) == "table" and #names > 0 then return names end
    end
    if type(Sunken.currentDungeon) == "string" and Sunken.currentDungeon ~= "" then
        return { Sunken.currentDungeon }
    end
    return {}
end

function Sunken.SetDungeon(name)
    if type(name) ~= "string" or name == "" then return false end
    if name == Sunken.currentDungeon then return true end
    Sunken.currentDungeon = name
    -- A live watch or journey belongs to the previous dungeon; stopping it
    -- here also clears the stored plan so the panel cannot show stale stops.
    Sunken.Cancel()
    local db = _G.DungeonPreflightDB
    if type(db) == "table" then db.dungeon = name end
    return true
end

function Sunken.Actions(snapshot, phase)
    if not (ns.CharacterState and ns.ChainPlanner) then return nil, "chain planner unavailable" end
    local state, err = ns.CharacterState.Read(snapshot)
    if not state then return nil, err end
    return ns.ChainPlanner.Actions(snapshot, phase, state)
end

-- True while a Dungeon Preflight journey is running (set by Send, cleared on
-- Cancel or when Nav reports the journey ended). Saved in savedState so a
-- /reload or relog can resume the journey instead of dropping it to a preview.
local journeyActiveFlag = false
local journeyListenerAPI

local function persistState()
    local db = _G.DungeonPreflightDB
    if type(db) ~= "table" then return end
    if Sunken.lastPlan or Sunken.lastActions or Sunken.lastForecast or Sunken.lastHearth then
        db.savedState = { dungeon = Sunken.currentDungeon, plan = Sunken.lastPlan,
            actions = Sunken.lastActions, forecast = Sunken.lastForecast, hearth = Sunken.lastHearth,
            journeyActive = journeyActiveFlag or nil }
    else
        db.savedState = nil
    end
end

local function ensureJourneyListener()
    local api = ns.API and ns.API()
    if not (api and type(api.Subscribe) == "function") then return end
    if journeyListenerAPI == api then return end
    journeyListenerAPI = api
    pcall(api.Subscribe, function(changes)
        if type(changes) == "table" and changes.ended and journeyActiveFlag then
            journeyActiveFlag = false
            persistState()
        end
    end)
end

function Sunken.RestoreSaved()
    local db = _G.DungeonPreflightDB
    if type(db) ~= "table" then return end
    if not Sunken.currentDungeon and type(db.dungeon) == "string" and db.dungeon ~= "" then
        Sunken.currentDungeon = db.dungeon
    end
    local saved = db.savedState
    if type(saved) ~= "table" then return end
    -- Saved plans belong to the dungeon they were planned for: never draw a
    -- stale Sunken Temple plan against another selection or an empty one.
    local selected = Sunken.currentDungeon
    if type(selected) ~= "string" or saved.dungeon ~= selected then
        db.savedState = nil
        return
    end
    if not Sunken.lastPlan and type(saved.plan) == "table" then
        Sunken.lastPlan = saved.plan
    end
    if not Sunken.lastActions and type(saved.actions) == "table" then
        Sunken.lastActions = saved.actions
    end
    if not Sunken.lastForecast and type(saved.forecast) == "table" then
        Sunken.lastForecast = saved.forecast
    end
    if not Sunken.lastHearth and type(saved.hearth) == "table" then
        -- A restored after-run plan must not bring the pre-run bind advice back.
        if type(saved.plan) ~= "table" or saved.plan.phase ~= "after" then
            Sunken.lastHearth = saved.hearth
        end
    end
    if saved.journeyActive == true then journeyActiveFlag = true end
end

local pendingCancel, hearthCancel, generation = nil, nil, 0

function Sunken.Cancel(keepWatching)
    if not keepWatching and ns.AutoReplan then ns.AutoReplan.Stop() end
    generation = generation + 1
    if pendingCancel then pendingCancel(); pendingCancel = nil end
    if hearthCancel then hearthCancel(); hearthCancel = nil end
    Sunken.lastPlan = nil
    Sunken.lastActions = nil
    Sunken.lastForecast = nil
    Sunken.lastHearth = nil
    Sunken.pricing = nil
    journeyActiveFlag = false
    persistState()
    -- Clear the panel too: a cancelled or suspended journey must not leave
    -- the old stop cards on screen as if the route were still planned.
    if ns.SunkenUI and ns.SunkenUI.Refresh then ns.SunkenUI.Refresh() end
end

local function actionKey(plan)
    local parts = {}
    for _, st in ipairs(plan.stops) do
        parts[#parts + 1] = string.format("%s:%.4f:%.4f:%s:%s:%s", tostring(st.z), st.x, st.y,
            tostring(st.npcID), table.concat(st.actions, ";"), table.concat(st.questIDs, ";"))
    end
    table.sort(parts)
    return table.concat(parts, "|")
end

-- ---------------------------------------------------------------------------
-- Panel preview watch: while a plan is on screen and no Dungeon Preflight journey
-- is running, quest progress must still move steps between NEXT, DONE and
-- IN PROGRESS. It never navigates and never takes ownership of PathLab: it
-- only recomputes the preview (re-pricing only when the stop set changed).
-- ---------------------------------------------------------------------------
local previewFrame, previewPending, previewCombatQueued = nil, false, false
local resumePending, resumeTimer, resumeAttempts = false, nil, 0

local function previewInCombat()
    if type(InCombatLockdown) == "function" then
        local ok, value = pcall(InCombatLockdown)
        if ok and type(value) == "boolean" then return value end
    end
    return false
end

local function previewEligible()
    if resumePending then return nil end
    if ns.AutoReplan and ns.AutoReplan.IsWatching() then return nil end
    if Sunken.pricing then return nil end
    -- The HUD shows NEXT n/n whenever a preview plan exists, panel open or
    -- not; quest progress must move the preview either way. (This used to
    -- require SunkenUI.IsOpen(), so a HUD-only plan stayed on step 1 after
    -- the player accepted its quest with the panel closed.)
    if not (Sunken.lastPlan or Sunken.lastActions) then return nil end
    local phase = (Sunken.lastPlan and Sunken.lastPlan.phase)
        or (Sunken.lastActions and Sunken.lastActions.phase)
    if phase ~= "before" and phase ~= "after" and phase ~= "both" then return nil end
    return phase
end

local function previewTick()
    local phase = previewEligible()
    if not phase then return end
    if previewInCombat() then previewCombatQueued = true; return end
    local snapshot = Sunken.Read()
    if not snapshot then return end
    local actions = Sunken.Actions(snapshot, phase)
    if not actions then return end
    local plan = Sunken.lastPlan
    if plan and plan.phase == phase and actionKey(actions) == plan.actionKey then
        -- Only the lists around the route changed (DONE / IN PROGRESS /
        -- locked steps): update them without re-pricing the same stops.
        Sunken.lastActions = actions
        local state = ns.CharacterState and ns.CharacterState.Read(snapshot)
        if state and ns.ChainPlanner and ns.ChainPlanner.Forecast then
            Sunken.lastForecast = ns.ChainPlanner.Forecast(snapshot, phase, state)
        end
        persistState()
        if ns.SunkenUI and ns.SunkenUI.Refresh then ns.SunkenUI.Refresh() end
        return
    end
    Sunken.Begin(phase, false, { silent = true })
end

local function previewChanged()
    if previewPending then return end
    if not previewEligible() then return end
    if not (C_Timer and type(C_Timer.After) == "function") then return end
    previewPending = true
    C_Timer.After(0.5, function()
        previewPending = false
        previewTick()
        -- The client can flip the completion flag / unlock a chain step just
        -- after the event; check once more shortly after.
        C_Timer.After(1.5, function() previewTick() end)
    end)
end

local function ensurePreviewFrame()
    if previewFrame then return previewFrame end
    if type(CreateFrame) ~= "function" then return nil end
    previewFrame = CreateFrame("Frame")
    previewFrame:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_ENABLED" then
            if previewCombatQueued then
                previewCombatQueued = false
                previewChanged()
            end
            return
        end
        previewChanged()
    end)
    for _, event in ipairs({ "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "QUEST_LOG_UPDATE",
        "BAG_UPDATE_DELAYED", "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED" }) do
        previewFrame:RegisterEvent(event)
    end
    return previewFrame
end

-- Arm the preview watch and run one catch-up pass. Called at login after a saved
-- plan is restored and whenever a journey ends with a plan still on screen, so a
-- HUD-only preview follows quest progress even if the panel was never opened.
function Sunken.PreviewWatch()
    ensurePreviewFrame()
    if previewEligible() then previewChanged() end
end

-- Resume a journey that was running when the UI reloaded or the player
-- relogged: the save file says journeyActive, so once the world, position and
-- quest state are available, Re-price from the current spot and send the route
-- again (same path as Go pickups), re-arming AutoReplan. Never resumes a mere
-- preview plan. Deferred while loading or in combat, with bounded retries.
local function resumeTry()
    resumeTimer = nil
    local db = _G.DungeonPreflightDB
    local saved = type(db) == "table" and db.savedState
    if not (resumePending and type(saved) == "table" and saved.journeyActive) then
        resumePending = false
        return
    end
    if ns.AutoReplan and ns.AutoReplan.IsWatching() then resumePending = false; return end
    local function later()
        resumeAttempts = resumeAttempts + 1
        if resumeAttempts <= 15 and C_Timer and type(C_Timer.After) == "function" then
            resumeTimer = C_Timer.After(2, resumeTry)
        else
            resumePending = false
        end
    end
    if Sunken.pricing then return later() end
    local spot = ns.PlayerSpot and ns.PlayerSpot()
    if not (spot and type(spot.z) == "number") then return later() end
    if type(InCombatLockdown) == "function" then
        local okC, combat = pcall(InCombatLockdown)
        if okC and combat then return later() end
    end
    local plan = Sunken.lastPlan
    local phase = (plan and plan.phase) or (Sunken.lastActions and Sunken.lastActions.phase) or "before"
    local snapshot = Sunken.Read()
    local actions = snapshot and Sunken.Actions(snapshot, phase)
    if not actions then return later() end
    resumePending = false
    resumeAttempts = 0
    Sunken.Begin(phase, true, { silent = true })
end

function Sunken.AutoResume()
    local db = _G.DungeonPreflightDB
    local saved = type(db) == "table" and db.savedState
    if not (type(saved) == "table" and saved.journeyActive and saved.plan) then return false end
    if ns.AutoReplan and ns.AutoReplan.IsWatching() then return false end
    if resumePending or resumeTimer then return true end
    resumePending = true
    resumeAttempts = 0
    if C_Timer and type(C_Timer.After) == "function" then
        resumeTimer = C_Timer.After(1.5, function() if resumePending then resumeTry() end end)
    else
        resumeTry()
    end
    return true
end

-- Completed substeps of the current (first) stop: when a refresh drops an
-- action from the stop the panel is standing on, keep it listed greyed so
-- the player sees which parts of that stop are already done.
local function stopIdentity(stop)
    return tostring(stop.z) .. ":" .. tostring(stop.x) .. ":" .. tostring(stop.y)
        .. ":" .. tostring(stop.npcID or stop.npc or "")
end

local function substepKey(sub)
    return tostring(sub.id) .. ":" .. tostring(sub.kind) .. ":" .. tostring(sub.label)
end

local function substepFinished(sub, status)
    if sub.kind == "take" then
        return status == "active" or status == "complete" or status == "done"
    elseif sub.kind == "handin" then
        return status == "done"
    elseif sub.kind == "objective" then
        return status == "active" or status == "complete" or status == "done"
    end
    return false
end

local function carryCompletedSubsteps(previousPlan, stops, snapshot)
    local current = stops and stops[1]
    if not (previousPlan and type(previousPlan.stops) == "table" and current) then return end
    local old
    local key = stopIdentity(current)
    for _, st in ipairs(previousPlan.stops) do
        if stopIdentity(st) == key then old = st; break end
    end
    if not old then return end
    local still = {}
    for _, sub in ipairs(current.substeps or {}) do still[substepKey(sub)] = true end
    local state = ns.CharacterState and type(ns.CharacterState.Read) == "function"
        and ns.CharacterState.Read(snapshot) or nil
    local statuses = state and state.quest or {}
    local candidates, seen = {}, {}
    for _, sub in ipairs(old.substeps or {}) do
        local k = substepKey(sub)
        if not seen[k] then seen[k] = true; candidates[#candidates + 1] = sub end
    end
    for _, sub in ipairs(old.doneSubsteps or {}) do
        local k = substepKey(sub)
        if not seen[k] then seen[k] = true; candidates[#candidates + 1] = sub end
    end
    local done = {}
    for _, sub in ipairs(candidates) do
        if not still[substepKey(sub)] then
            local finished = false
            if old.doneSubsteps then
                for _, was in ipairs(old.doneSubsteps) do
                    if substepKey(was) == substepKey(sub) then finished = true; break end
                end
            end
            if not finished then finished = substepFinished(sub, statuses[sub.id]) end
            if finished then done[#done + 1] = sub end
        end
    end
    if #done > 0 then current.doneSubsteps = done end
end

local function startWatch(phase, initiallyEmpty)
    if not ns.AutoReplan then return nil, "automatic replanning unavailable" end
    local function signature(nextPhase)
        local data = Sunken.Read()
        local current = data and Sunken.Actions(data, nextPhase)
        return current and actionKey(current) or nil
    end
    return ns.AutoReplan.Start(phase, {
        signature = signature,
        initialEmpty = initiallyEmpty == true,
        job = function(nextPhase, done)
            Sunken.Begin(nextPhase, true, {automatic=true, done=done})
            return function() Sunken.Cancel(true) end
        end,
        onSuspended = function() Sunken.Cancel(true) end,
    })
end

function Sunken.Begin(phase, sendOnReady, opts)
    opts = opts or {}
    -- silent refreshes (preview watch) recompute the panel without chat spam
    local function say(fmt, ...)
        if opts.silent then return end
        ns.Print(fmt, ...)
    end
    if not sendOnReady and not opts.automatic and ns.AutoReplan and ns.AutoReplan.IsWatching() then
        say("Dungeon Preflight journey is active; its automatic updates remain on. Cancel it before a new preview.")
        return
    end
    -- Cancel() clears lastPlan; keep the previous priced plan to recognise the
    -- substeps of the current stop that finish in the refreshed plan.
    local previousPlan = Sunken.lastPlan
    Sunken.Cancel(opts.automatic)
    if not opts.automatic then
        ensurePreviewFrame()
    end
    local function finish(ok, reason)
        if opts.done then opts.done(ok, reason) end
    end
    if type(Sunken.currentDungeon) ~= "string" or Sunken.currentDungeon == "" then
        say("No dungeon selected. Open Dungeon Journal and press the Dungeon Preflight button in its header.")
        finish(false, "no_dungeon")
        return
    end
    local token = generation
    local origin = ns.PlayerSpot()
    if not origin then say("Player position unavailable; try outside the instance, off taxi."); finish(false, "position"); return end
    local started = GetTime and GetTime()
    if type(started) ~= "number" then say("Client clock unavailable; cannot price journey."); finish(false, "clock"); return end
    local snapshot, err = Sunken.Read()
    local dungeonName = Sunken.DungeonName()
    if not snapshot then say("%s: %s", dungeonName, err); finish(false, err); return end
    dungeonName = snapshot.dungeon or snapshot.name or dungeonName
    local actions, reason = Sunken.Actions(snapshot, phase)
    if not actions then say("%s: %s", dungeonName, reason); finish(false, reason); return end
    Sunken.lastActions = actions
    persistState()
    if not opts.automatic then
        say("Current actionable steps only; this is not a complete journey. Later steps unlock as quests progress.")
        local state = ns.CharacterState.Read(snapshot)
        local forecast = state and ns.ChainPlanner.Forecast(snapshot, phase, state)
        Sunken.lastForecast = forecast
        persistState()
        for _, step in ipairs(forecast and forecast.steps or {}) do
            if step.future then
                say("Future (locked): take %s — %s %s %.1f,%.1f", step.name,
                    step.location.npc or "quest giver", ns.ZoneName(step.location.z), step.location.x, step.location.y)
            end
        end
    end
    -- Show planner-order steps/forecast immediately, with the pricing loader;
    -- pricing completion re-renders with priced order, estimate and travel legs.
    Sunken.pricing = { phase = phase, stops = #actions.stops, mode = "estimate", done = 0, total = 0 }
    if ns.SunkenUI and ns.SunkenUI.Refresh then ns.SunkenUI.Refresh() end
    for _, warning in ipairs(snapshot.warnings or {}) do say("Warning: %s", warning) end
    for _, note in ipairs(actions.notes) do say("Note: %s", note) end
    if #actions.stops == 0 then
        Sunken.pricing = nil
        -- No routeable stop is left (e.g. the only hand-in was just turned in):
        -- drop the old priced plan so the panel cannot keep rendering its
        -- stale NEXT cards beside the updated DONE list.
        Sunken.lastPlan = nil
        Sunken.lastHearth = nil
        persistState()
        say("No routeable quest steps right now; see notes above.")
        if opts.automatic and ns.AutoReplan then
            local cleared, why = ns.AutoReplan.ClearEmpty()
            if not cleared then
                say("Could not clear the outdated Dungeon Preflight journey: %s", tostring(why))
                finish(false, why)
                return
            end
        elseif sendOnReady and not opts.automatic then
            local watching, why = startWatch(phase, true)
            if watching then say("Watching for quest progress; guidance will resume when a step becomes routeable.")
            else say("Automatic replanning unavailable: %s", tostring(why)) end
        end
        if ns.SunkenUI and ns.SunkenUI.Refresh then ns.SunkenUI.Refresh() end
        finish(false, "no_stops")
        return
    end
    if #actions.stops > 64 then
        Sunken.pricing = nil
        say("More than 64 stops; journeys allow at most 64.")
        finish(false, "too_many_stops")
        return
    end
    say("%s %s: planning %d stops (travel estimate)...", dungeonName, phase, #actions.stops)
    local function onProgress(mode, doneCount, totalCount)
        if token ~= generation then return end
        local pricing = Sunken.pricing
        if not pricing then return end
        local modeChanged = pricing.mode ~= mode
        pricing.mode, pricing.done, pricing.total = mode, doneCount, totalCount
        if modeChanged or doneCount >= totalCount or doneCount % 5 == 0 then
            if ns.SunkenUI and ns.SunkenUI.Refresh then ns.SunkenUI.Refresh() end
        end
    end
    pendingCancel = ns.LiveRoute.Start(actions.stops, nil, function(result, why)
        if token ~= generation then return end
        pendingCancel = nil
        Sunken.pricing = nil
        if not result then
            say("Could not plan: %s", tostring(why))
            if ns.SunkenUI and ns.SunkenUI.Refresh then ns.SunkenUI.Refresh() end
            finish(false, why); return
        end
        local now = ns.PlayerSpot()
        -- The player keeps moving while an automatic replan prices its stops.
        -- The stop list is already settled and the first leg is re-priced by
        -- PathLab from wherever the player stands, so carry the current spot
        -- as the origin instead of failing (and exhausting retries) on any
        -- movement since Begin() read the old one. Manual pricing still asks
        -- the player to stand still so the shown estimate matches the origin.
        if now and (opts.automatic or opts.silent) then
            origin = { z = now.z, x = now.x, y = now.y }
        end
        if not (now and now.z == origin.z and now.x == origin.x and now.y == origin.y) then
            say("Position changed while pricing; stand still and replan.")
            if ns.SunkenUI and ns.SunkenUI.Refresh then ns.SunkenUI.Refresh() end
            finish(false, "position_changed")
            return
        end
        result.phase = phase
        result.origin = origin
        result.started = started
        result.actionKey = actionKey(actions)
        carryCompletedSubsteps(previousPlan, result.stops, snapshot)
        Sunken.lastPlan = result
        -- Hearthstone advice belongs to the pickups plan (the route ends at
        -- the dungeon, the after-run hand-ins are what the bind serves). An
        -- after-run plan must not keep rendering the pre-run bind advice.
        Sunken.lastHearth = nil
        if phase ~= "after" and ns.HearthHint and ns.HearthHint.Start then
            local cancelHint, startError = ns.HearthHint.Start(snapshot, result, function(hint, hintError)
                if token ~= generation or Sunken.lastPlan ~= result then return end
                hearthCancel = nil
                if hintError then
                    say("Hearthstone advice unavailable: %s", tostring(hintError))
                    return
                end
                local okRead, fresh = pcall(Sunken.Read)
                local okActions, current = false, nil
                if okRead and fresh then okActions, current = pcall(Sunken.Actions, fresh, phase) end
                if not okActions or not current or actionKey(current) ~= result.actionKey then
                    say("Hearthstone advice unavailable: quest state changed; replan to refresh it.")
                    return
                end
                Sunken.lastHearth = hint
                persistState()
                if ns.SunkenUI and ns.SunkenUI.Refresh then ns.SunkenUI.Refresh() end
                if hint and ns.HearthHint and ns.HearthHint.Lines then
                    for i, ln in ipairs(ns.HearthHint.Lines(hint)) do
                        if i == 1 then say("Hearthstone: %s", ln.text)
                        else say("  %s", ln.text) end
                    end
                end
            end)
            hearthCancel = cancelHint
            if startError then say("Hearthstone advice unavailable: %s", tostring(startError)) end
        end
        persistState()
        if ns.SunkenUI and ns.SunkenUI.Refresh then ns.SunkenUI.Refresh() end
        say("%s %s — travel estimate %s; results are not a guaranteed shortest route.",
            dungeonName, phase, ns.fmtTime(result.seconds))
        for i, stop in ipairs(result.stops) do
            say("%d. %s — %s %.1f,%.1f%s", i, stop.npc or "stop", ns.ZoneName(stop.z), stop.x, stop.y,
                #stop.actions > 0 and (": " .. table.concat(stop.actions, "; ")) or "")
        end
        if sendOnReady then
            local sent, failure = Sunken.Send(opts.automatic)
            finish(sent, failure)
        else
            if ensurePreviewFrame then ensurePreviewFrame() end
            say("Use the Go button or /dp go to start the journey."); finish(true)
        end
    end, onProgress)
end

local function nearOrigin(now, origin)
    if not (now and origin and now.z == origin.z) then return false end
    local dx, dy = now.x - origin.x, now.y - origin.y
    return math.sqrt(dx * dx + dy * dy) <= 3
end

function Sunken.ReplanAndGo()
    if ns.AutoReplan and ns.AutoReplan.IsWatching() and ns.AutoReplan.Phase() == "before" then
        local api = ns.API()
        local readOK, stop, reason
        if api and type(api.CurrentStop) == "function" then readOK, stop, reason = pcall(api.CurrentStop, "DungeonPreflight") end
        if not readOK or reason == "loading" then
            ns.Print("Routing ownership is unavailable; the current watch is unchanged.")
            return
        end
        if stop then
            ns.Print("Dungeon Preflight journey is already active; automatic updates remain on.")
            return
        end
    end
    -- Reuse an existing priced plan when still roughly at its origin and the
    -- quest state is unchanged: no re-pricing needed.
    local plan = Sunken.lastPlan
    if plan and plan.phase == "before" and #plan.stops > 0 and not Sunken.pricing then
        if nearOrigin(ns.PlayerSpot(), plan.origin) then
            local snapshot = Sunken.Read()
            local current = snapshot and Sunken.Actions(snapshot, plan.phase)
            if current and actionKey(current) == plan.actionKey then
                local sent = Sunken.Send(false, true)
                if sent then
                    ns.Print("Starting journey from the existing plan; no recomputation.")
                    return
                end
            end
        end
    end
    Sunken.Begin("before", true)
end

function Sunken.Send(automatic, reuse)
    if not automatic and ns.AutoReplan and ns.AutoReplan.IsWatching() then
        ns.Print("Dungeon Preflight journey is already active; automatic updates remain on.")
        return false, "already_active"
    end
    if type(Sunken.currentDungeon) ~= "string" or Sunken.currentDungeon == "" then
        ns.Print("No dungeon selected. Open Dungeon Journal and press the Dungeon Preflight button in its header.")
        return false, "no_dungeon"
    end
    local plan = Sunken.lastPlan
    if not plan or #plan.stops == 0 then ns.Print("Plan %s first.", Sunken.DungeonName()); return false end
    local nowTime = GetTime and GetTime()
    local expiryLimit = reuse and 1800 or 30
    if type(nowTime) ~= "number" or nowTime < plan.started or nowTime - plan.started > expiryLimit then
        ns.Print("Travel estimates expired; replan before starting.")
        return false
    end
    local now = ns.PlayerSpot()
    local origin = plan.origin
    local positionOK = reuse and nearOrigin(now, origin)
        or (now and origin and now.z == origin.z and now.x == origin.x and now.y == origin.y)
    if not positionOK then
        ns.Print("Position changed or unavailable; replan before starting the journey.")
        return false
    end
    local snapshot, why = Sunken.Read()
    if not snapshot then ns.Print("Cannot recheck quest state: %s", tostring(why)); return false end
    local current, err = Sunken.Actions(snapshot, plan.phase)
    if not current or actionKey(current) ~= plan.actionKey then
        ns.Print("Quest state changed or is unavailable; replan before starting: %s", tostring(err or "changed"))
        return false, "state_changed"
    end
    if #plan.stops > 64 then ns.Print("Journeys allow at most 64 stops."); return false end
    local api = ns.API()
    if not (api and api.NavigateRoute) then ns.Print("Routing API unavailable."); return false end
    if automatic then
        local allowed, why
        if ns.AutoReplan then allowed, why = ns.AutoReplan.CanSend() end
        if not allowed then
            ns.Print("Automatic update deferred: %s.", tostring(why or "ownership"))
            return false, why or "ownership"
        end
    end
    local stops = {}
    for _, st in ipairs(plan.stops) do
        local target = { map = st.z, x = st.x / 100, y = st.y / 100,
            title = st.npc or "stop", tooltip = table.concat(st.actions, "\n") }
        if st.npcID then target.npc = st.npcID end
        if st.handins and #st.handins > 0 then target.handins = st.handins end
        stops[#stops + 1] = target
    end
    if not automatic then noteDJRouteConflict(Sunken.currentDungeon) end
    local ok, reason = api.NavigateRoute("DungeonPreflight", stops)
    if ok then
        local nav = ns.Nav
        if nav and nav.PathLab and nav.PathLab() then
            ns.Print("Sent %d stops to PathLab.", #stops)
        else
            ns.Print("Sent %d stops: native map pin per stop, advancing nearby.", #stops)
        end
        if not automatic and ns.AutoReplan then
            local watching, why = startWatch(plan.phase, false)
            if watching then ns.AutoReplan.NoteSent()
            else ns.Print("Automatic replanning unavailable: %s", tostring(why)) end
        end
        journeyActiveFlag = true
        ensureJourneyListener()
        persistState()
    else ns.Print("Journey refused: %s", tostring(reason or "refused")) end
    return ok, reason
end

function Sunken.Probe()
    local version, build, buildDate, interface
    if GetBuildInfo then version, build, buildDate, interface = GetBuildInfo() end
    local api = ns.API()
    local nav = ns.Nav
    local pathlab = nav and nav.PathLab()
    local ownVersion
    do
        local cAddOns = _G.C_AddOns
        if type(cAddOns) == "table" and type(cAddOns.GetAddOnMetadata) == "function" then
            local ok, v = pcall(cAddOns.GetAddOnMetadata, addonName, "Version")
            if ok and type(v) == "string" and v ~= "" then ownVersion = v end
        end
        if not ownVersion and type(_G.GetAddOnMetadata) == "function" then
            local ok, v = pcall(_G.GetAddOnMetadata, addonName, "Version")
            if ok and type(v) == "string" and v ~= "" then ownVersion = v end
        end
    end
    ns.Print("QR PROBE addon=%s build=%s/%s date=%s interface=%s routing=%s.%s engine=%s PathLab=%s Estimate=%s Navigate=%s",
        tostring(ownVersion), tostring(version), tostring(build), tostring(buildDate), tostring(interface),
        tostring(api and api.version), tostring(api and api.minor),
        tostring(nav and nav.TravelReady and nav.TravelReady()), tostring(pathlab and pathlab.version),
        tostring(api and type(api.Estimate)), tostring(api and type(api.NavigateRoute)))
    local snapshot, err = Sunken.Read()
    if snapshot then
        local count, missing = 0, 0
        for _, q in pairs(snapshot.quests) do count = count + 1; if q.missing then missing = missing + 1 end end
        ns.Print("QR PROBE DungeonJournal=%s candidates=%d expanded=%d missing=%d warnings=%d",
            tostring(snapshot.capabilities.version), #snapshot.candidates, count, missing, #(snapshot.warnings or {}))
        local sup = snapshot.questieSupplement
        if type(sup) == "table" then
            ns.Print("QR PROBE QuestieDB supplement=%s version=%s take=%s hand=%s obj=%s unresolved=%s reason=%s",
                tostring(sup.available == true), tostring(sup.version),
                tostring(sup.appliedTake or 0), tostring(sup.appliedHand or 0),
                tostring(sup.appliedObjective or 0), tostring(sup.unresolved or 0),
                tostring(sup.reason))
        end
    else ns.Print("QR PROBE DungeonJournal=%s", tostring(err)) end
    local p = ns.PlayerSpot()
    ns.Print("QR PROBE level=%s faction=%s pos=%s", tostring(UnitLevel("player")), tostring(UnitFactionGroup("player")),
        p and string.format("%s %.3f,%.3f", tostring(p.z), p.x, p.y) or "unavailable")
    if not (api and api.version == 2 and (api.minor or 0) >= 13 and api.Estimate) then
        ns.Print("QR PROBE routing contract unsupported; Nav facade 2.x needed")
    end
    if not pathlab then
        ns.Print("QR PROBE PathLab not detected: journeys use native map pins (auto-advance nearby)")
    end
    do
        local fdj = _G.ForeverDungeonJournal_NS
        if type(fdj) == "table" and type(fdj.IsRouteOn) == "function" then
            local okR, on = pcall(fdj.IsRouteOn, Sunken.currentDungeon or "")
            if okR then ns.Print("QR PROBE djRoute=%s", tostring(on == true)) end
        end
    end
    if ns.Travel and type(ns.Travel.Context) == "function" then
        local okCtx, ctx = pcall(ns.Travel.Context)
        if okCtx and type(ctx) == "table" then
            local nTaxi, nSpell = 0, 0
            for _ in pairs(ctx.knownTaxis or {}) do nTaxi = nTaxi + 1 end
            for _ in pairs(ctx.knownSpells or {}) do nSpell = nSpell + 1 end
            ns.Print("QR PROBE travel side=%s class=%s taxis=%d teleports=%d bind=%s stoneReady=%s",
                tostring(ctx.faction), tostring(ctx.class), nTaxi, nSpell,
                tostring(ctx.bind ~= nil), tostring(ctx.hearthstoneReady))
        end
    end
    if ns.AutoReplan then
        local w = ns.AutoReplan.Status()
        ns.Print("QR PROBE watch=%s phase=%s busy=%s dirty=%s probes=%s everOwned=%s suspended=%s",
            tostring(ns.AutoReplan.IsWatching()), tostring(w and w.phase), tostring(w and w.busy),
            tostring(w and w.dirty), tostring(w and w.probes), tostring(w and w.everOwned),
            tostring(ns.AutoReplan.LastSuspension()))
    end
end
