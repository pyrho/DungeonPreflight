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

-- Snapshot read scope. JournalData.Read + QuestieSupplement.Apply is the
-- dominant cost of a quest-event refresh (full journal index, deep copies,
-- supplement apply). It is NOT cached across events: QuestieDB readiness
-- (ZoneDB/API tables materializing, corrections, transient getter errors),
-- closure-backed journal hooks and in-place journal edits cannot be proven
-- unchanged after the stack unwinds. Instead, a snapshot is memoised only for
-- the duration of one synchronous change pass (Sunken.WithReadPass), so a
-- single event/tick that reads more than once (for example a journey replan
-- signature followed by Begin, or ReplanAndGo followed by Send) builds it
-- once. The memo is dropped on every pass exit, so the next event or timer
-- always rebuilds from live sources. Direct Sunken.Read() calls outside a
-- pass always build a fresh snapshot. Character/quest/item state is read live
-- by CharacterState on every Actions/Forecast run.
local readPass = nil
local readPassDepth = 0

local function pack(...)
    return { n = select("#", ...), ... }
end

local function runReadPass(fn, ...)
    readPassDepth = readPassDepth + 1
    if readPassDepth == 1 then readPass = nil end
    local results = pack(pcall(fn, ...))
    readPassDepth = readPassDepth - 1
    if readPassDepth == 0 then readPass = nil end
    if not results[1] then error(results[2], 0) end
    return unpack(results, 2, results.n)
end

local function wrapReadPass(fn)
    return function(...)
        return runReadPass(fn, ...)
    end
end

-- Runs fn inside one synchronous read pass; returns pcall-style ok, err, ...
-- Used by AutoReplan so its signature read and the Begin job it triggers share
-- one build. The memo is always cleared when fn returns or errors.
function Sunken.WithReadPass(fn, ...)
    if type(fn) ~= "function" then return false, "invalid read pass" end
    return pcall(runReadPass, fn, ...)
end

-- Explicit invalidation seam (manual refresh, login/addon-load hooks). There is
-- no cross-event cache to drop; clearing the pass memo only forces any active
-- pass to read again.
function Sunken.InvalidateReadCache()
    readPass = nil
end

-- Read(force): force=true ignores any memo from the current pass.
function Sunken.Read(force)
    if not ns.JournalData then return nil, "DungeonJournal adapter unavailable" end
    local name = Sunken.currentDungeon
    if type(name) ~= "string" or name == "" then
        return nil, "No dungeon selected - open the Dungeon Journal, choose a dungeon, then click the Dungeon Preflight logo button"
    end
    if force then readPass = nil end
    if readPassDepth > 0 and not force and readPass
        and readPass.name == name and type(readPass.snapshot) == "table" then
        return readPass.snapshot
    end
    local snapshot, err = ns.JournalData.Read(name)
    if not snapshot then return nil, err end
    -- Optional QuestieDB gap-filler: fills objective/pickup/hand-in locations the
    -- journal only has as free text. Never fails the plan; without QuestieDB the
    -- snapshot is unchanged. Re-evaluated on every new build so a transient or
    -- partial supplement is retried on the next pass. Treat the returned
    -- snapshot as read-only; it lives for at most one synchronous pass.
    local supplement = ns.QuestieSupplement
    local cacheable = true
    if type(supplement) == "table" and type(supplement.Apply) == "function" then
        local ok, supplemented = pcall(supplement.Apply, snapshot)
        if ok and type(supplemented) == "table" then snapshot = supplemented end
        if not ok then cacheable = false end
    end
    if readPassDepth > 0 and cacheable then
        readPass = { name = name, snapshot = snapshot }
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

local persistDungeonSelection, resetSessionState, ensureSession

function Sunken.SetDungeon(name)
    if type(name) ~= "string" or name == "" then return false end
    -- Resolve/hydrate the live character first: an identity switch resets the
    -- previous character's in-memory state here without writing any record,
    -- and a same-dungeon reselect becomes a true no-op for this character.
    ensureSession()
    if name == Sunken.currentDungeon then return true end
    Sunken.currentDungeon = name
    -- A live watch or journey belongs to the previous dungeon; stopping it
    -- here also clears the stored plan so the panel cannot show stale stops.
    Sunken.Cancel()
    -- Selection is per character: the legacy account-wide db.dungeon is kept
    -- read-only so changing dungeon on one character never changes another's.
    persistDungeonSelection(name)
    return true
end

function Sunken.Actions(snapshot, phase)
    if not (ns.CharacterState and ns.ChainPlanner) then return nil, "chain planner unavailable" end
    local state, err = ns.CharacterState.Read(snapshot)
    if not state then return nil, err end
    return ns.ChainPlanner.Actions(snapshot, phase, state)
end

-- In-memory journey state is per client session only: nothing about a running
-- journey survives a /reload. Persistent state is preview-only (plan/actions/
-- forecast/hearth plus an inert held-pickup hint); old journeyActive /
-- journeyGoal / journeyCharacter markers are ignored and never re-persisted.
-- After /reload the panel shows the preview and the player presses Go pickups.
local journeyListenerOff
-- Identity of the currently incomplete pickup group, persisted in the
-- character's preview record as { dungeon, stable quest IDs }. Restored only
-- as an inert preview hint to force that pending stop first while fresh
-- pricing runs; it is never a reason to start a journey. Cleared as soon as
-- none of its IDs is a pending take action anymore.
local heldPickup = nil

local function clearHeldPickup()
    heldPickup = nil
end

local function cloneIDs(ids)
    local out = {}
    for _, id in ipairs(ids or {}) do out[#out + 1] = id end
    return out
end

local function isSecretValue(value)
    if type(issecretvalue) ~= "function" then return false end
    local ok, secret = pcall(issecretvalue, value)
    if not ok then return true end -- secret predicate failed: fail closed
    return secret == true or (secret ~= false and secret ~= nil)
end

local function validPickupID(id)
    if isSecretValue(id) then return false end
    return type(id) == "number" and id == id and id % 1 == 0 and id > 0
end

local function safeIdentityString(value)
    if isSecretValue(value) then return nil end
    if type(value) ~= "string" or value == "" then return nil end
    return value
end

-- Real character + realm identity for scoping the per-character preview
-- slot. Every API call is validated and pcall-guarded; a missing, secret or
-- malformed answer fails closed (nil means no read and no write).
local function currentCharacterIdentity()
    local name
    if type(UnitName) == "function" then
        local ok, value = pcall(UnitName, "player")
        if ok then name = safeIdentityString(value) end
    end
    if not name then return nil end
    local realm
    if type(GetNormalizedRealmName) == "function" then
        local ok, value = pcall(GetNormalizedRealmName)
        if ok then realm = safeIdentityString(value) end
    end
    if not realm and type(GetRealmName) == "function" then
        local ok, value = pcall(GetRealmName)
        if ok then realm = safeIdentityString(value) end
    end
    if not realm then return nil end
    return { name = name, realm = realm }
end

-- Case/space-insensitive comparison key for a character + realm. Two sessions
-- that see the realm as "Test Realm" (GetRealmName) and "TestRealm"
-- (GetNormalizedRealmName) still address the same per-character slot.
local function characterIdentityKey(ident)
    if type(ident) ~= "table" or isSecretValue(ident) then return nil end
    local name = safeIdentityString(ident.name)
    local realm = safeIdentityString(ident.realm)
    if not name or not realm then return nil end
    local n = name:lower():gsub("%s+", "")
    local r = realm:lower():gsub("%s+", "")
    if n == "" or r == "" then return nil end
    return n .. "|" .. r
end

-- ---------------------------------------------------------------------------
-- Character-scoped preview state (account-wide settings stay account-wide)
-- ---------------------------------------------------------------------------
-- DungeonPreflightDB is a single SavedVariable shared by every character on
-- the account. Route preview state lives under the character's own key:
--   db.dungeonByCharacter[key] = "<dungeon>"
--   db.previewsByCharacterV2[key] = { v = 2, dungeon = ...,
--       actions = ..., forecast = ..., hearth = ..., heldPickup = {...} }
-- (The key is new for this redesign: anything a previous build wrote under
-- any other name, including an earlier in-session shape, is never read or
-- written by this module — P14 "leave old data untouched".)
-- A commit only ever writes the current, hydrated character's own key. Other
-- slots are never written or deleted. Legacy account-wide data (db.savedState
-- and journeyActive/journeyGoal fields) is never imported, displayed, migrated
-- or modified: P14 answered YES — old saved previews stay unused and
-- byte-for-byte untouched; the player rebuilds the preview once by pressing
-- Plan pickups. Legacy db.dungeon is still honoured read-only for dungeon
-- selection. Missing or secret identity means no read and no write; no timer
-- is armed for identity — the next lifecycle event re-hydrates.
local CHAR_STATES_KEY = "previewsByCharacterV2"
local CHAR_DUNGEONS_KEY = "dungeonByCharacter"
local PREVIEW_RECORD_VERSION = 2
local sessionKey = nil
local sessionIdentity = nil
local hydratedKey, hydratedDB = nil, nil
local hydrationBlocked = false

local function characterStateTable(db, create)
    if type(db) ~= "table" then return nil end
    local raw = rawget(db, CHAR_STATES_KEY)
    -- A secret or malformed container is never replaced or written over.
    if raw ~= nil and (isSecretValue(raw) or type(raw) ~= "table") then return nil end
    if raw == nil then
        if not create then return nil end
        raw = {}
        db[CHAR_STATES_KEY] = raw
    end
    return raw
end

-- Resolve the live identity for persistence. Never invents a key: a missing,
-- secret or unreadable identity returns nil and callers must not write.
local function sessionIdentityFor()
    local ident = currentCharacterIdentity()
    if not ident then return nil end
    local key = characterIdentityKey(ident)
    if not key then return nil end
    return key, ident
end

-- Selected dungeon for this character; the legacy account-wide db.dungeon is
-- still honoured read-only when the character has never selected one.
local function selectedDungeonFor(db, key)
    if type(db) ~= "table" or type(key) ~= "string" then return nil end
    local map = db[CHAR_DUNGEONS_KEY]
    if type(map) == "table" and not isSecretValue(map) then
        local sel = map[key]
        if not isSecretValue(sel) and type(sel) == "string" and sel ~= "" then return sel end
    end
    local legacy = db.dungeon
    if not isSecretValue(legacy) and type(legacy) == "string" and legacy ~= "" then return legacy end
    return nil
end

-- Validate held pickup hint IDs from a saved preview record. Only used to
-- force a pending group first during fresh pricing; never starts anything.
local function restoreHeldHint(saved, selected)
    local held = saved.heldPickup
    if type(held) ~= "table" or isSecretValue(held) then return end
    local hd = held.dungeon
    if isSecretValue(hd) or hd ~= selected then return end
    local raw = held.ids
    if type(raw) ~= "table" or isSecretValue(raw) then return end
    local ids, seen = {}, {}
    for _, id in ipairs(raw) do
        if validPickupID(id) and not seen[id] then
            seen[id] = true
            ids[#ids + 1] = id
        end
    end
    if #ids > 0 then
        heldPickup = { dungeon = selected, ids = ids }
    end
end

-- Fill missing preview fields (never overwrite in-memory state, never write
-- the DB) from the character's own hydrated slot. Legacy db.savedState is
-- never imported or displayed (P14 answered YES).
local function loadSavedPreview(db, key)
    if type(db) ~= "table" or type(key) ~= "string" then return end
    if not Sunken.currentDungeon then
        local sel = selectedDungeonFor(db, key)
        if sel then Sunken.currentDungeon = sel end
    end
    local map = characterStateTable(db, false)
    local rawStates = rawget(db, CHAR_STATES_KEY)
    if rawStates ~= nil and (isSecretValue(rawStates) or type(rawStates) ~= "table") then
        hydrationBlocked = true
    end
    local saved, fromOwn = nil, false
    if map ~= nil then
        local rawOwn = rawget(map, key)
        if rawOwn ~= nil then
            if isSecretValue(rawOwn) or type(rawOwn) ~= "table" then
                hydrationBlocked = true
            else
                local v = rawOwn.v
                if isSecretValue(v) then
                    hydrationBlocked = true
                elseif v == PREVIEW_RECORD_VERSION then
                    saved, fromOwn = rawOwn, true
                end
                -- An unversioned or differently-versioned own record is never
                -- imported, never displayed and never overwritten: it is
                -- treated exactly like foreign data (P14).
            end
        end
    end
    if type(saved) == "table" then
        -- Saved previews belong to the dungeon they were planned for: never
        -- adopt one against another selection. The record itself is left
        -- intact (never deleted on mismatch).
        local selected = Sunken.currentDungeon
        local sd = saved.dungeon
        if type(selected) ~= "string" or selected == "" or isSecretValue(sd) or sd ~= selected then
            saved = nil
        end
    end
    if type(saved) == "table" then
        local function safeTable(v) return type(v) == "table" and not isSecretValue(v) end
        if not Sunken.lastPlan and safeTable(saved.plan) then Sunken.lastPlan = saved.plan end
        if not Sunken.lastActions and safeTable(saved.actions) then Sunken.lastActions = saved.actions end
        if not Sunken.lastForecast and safeTable(saved.forecast) then Sunken.lastForecast = saved.forecast end
        if not Sunken.lastHearth and safeTable(saved.hearth) then
            local phase
            if safeTable(saved.plan) then
                phase = saved.plan.phase
                if isSecretValue(phase) then phase = nil end
            end
            -- A restored after-run plan must not bring the pre-run bind advice back.
            if phase ~= "after" then Sunken.lastHearth = saved.hearth end
        end
        if fromOwn and heldPickup == nil then
            restoreHeldHint(saved, Sunken.currentDungeon)
        end
    end
    hydratedKey, hydratedDB = key, db
end

-- Hydrate (or return) the current character's session slot. Identity missing,
-- secret or a blocked/secret own record fails closed with no read or write.
ensureSession = function()
    local db = _G.DungeonPreflightDB
    if type(db) ~= "table" then return nil end
    local key, ident = sessionIdentityFor()
    if not key then return nil end
    if sessionKey and sessionKey ~= key then
        -- Another character in the same client session: drop the previous
        -- character's in-memory state without writing any saved record.
        resetSessionState()
    end
    sessionKey, sessionIdentity = key, ident
    if hydratedKey ~= key or hydratedDB ~= db then
        hydrationBlocked = false
        loadSavedPreview(db, key)
    end
    if hydrationBlocked then return nil end
    return key, ident
end

persistDungeonSelection = function(name)
    local db = _G.DungeonPreflightDB
    if type(db) ~= "table" then return end
    local key = ensureSession()
    if not key then return end -- unavailable identity: keep selection in memory only
    local rawSel = rawget(db, CHAR_DUNGEONS_KEY)
    if rawSel ~= nil and (isSecretValue(rawSel) or type(rawSel) ~= "table") then return end
    local map = rawSel
    if map == nil then
        map = {}
        db[CHAR_DUNGEONS_KEY] = map
    end
    map[key] = name
end

local function validIDList(raw)
    if isSecretValue(raw) or type(raw) ~= "table" then return nil end
    local count = 0
    for key in pairs(raw) do
        if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then return nil end
        count = count + 1
    end
    if count ~= #raw then return nil end
    local ids, seen = {}, {}
    for i = 1, count do
        local id = raw[i]
        if not validPickupID(id) then return nil end
        if not seen[id] then seen[id] = true; ids[#ids + 1] = id end
    end
    return ids
end

-- Validate a stop's pickup gate. Missing/empty acceptIDs fall back to take
-- substeps; malformed or secret values are reported separately. Hand-in and
-- objective substeps are deliberately excluded: acceptance does not describe
-- their progress and gating them would block turn-ins.
local function pickupGateInfo(stop)
    if type(stop) ~= "table" then return nil, false end
    if stop.activeAcceptIDs ~= nil and not validIDList(stop.activeAcceptIDs) then
        return nil, true
    end
    local raw = stop.acceptIDs
    if raw ~= nil then
        if isSecretValue(raw) or type(raw) ~= "table" then return nil, true end
        if #raw > 0 or next(raw) ~= nil then
            local ids = validIDList(raw)
            if not ids or #ids == 0 then return nil, true end
            return ids, false
        end
    end
    local substeps = stop.substeps
    if substeps ~= nil then
        if isSecretValue(substeps) or type(substeps) ~= "table" then return nil, true end
        local count = 0
        for key in pairs(substeps) do
            if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then return nil, true end
            count = count + 1
        end
        if count ~= #substeps then return nil, true end
        local ids, seen = {}, {}
        for i = 1, count do
            local sub = substeps[i]
            if type(sub) ~= "table" or isSecretValue(sub) then return nil, true end
            if isSecretValue(sub.kind) then return nil, true end
            if isSecretValue(sub.repeatable) or isSecretValue(sub.requireActive) then
                return nil, true
            end
            if sub.kind == "take" then
                if not validPickupID(sub.id) then return nil, true end
                if not seen[sub.id] then seen[sub.id] = true; ids[#ids + 1] = sub.id end
            end
        end
        if #ids > 0 then return ids, false end
    end
    return nil, false
end

-- Send keeps malformed gates as a fail-closed marker instead of swallowing
-- them (dropping the field would turn the stop into arrival-advanced legacy).
local function sendPickupGate(stop)
    if type(stop) ~= "table" then return nil end
    local raw = stop.acceptIDs
    if raw ~= nil then
        if isSecretValue(raw) then return raw end
        if type(raw) ~= "table" then return raw end
        if #raw > 0 or next(raw) ~= nil then return raw end
        -- empty acceptIDs table: legacy/restored fallback to substeps below
    end
    local ids, malformed = pickupGateInfo(stop)
    if malformed then return false end
    if ids and #ids > 0 then return ids end
    return nil
end

-- Repeatable pickups require a current active log entry; forward the
-- validated active-log IDs alongside acceptIDs (or a fail-closed marker).
local function sendActiveAcceptIDs(stop, acceptIDs)
    if type(stop) ~= "table" or type(acceptIDs) ~= "table" then return nil end
    local gateSet = {}
    for _, id in ipairs(acceptIDs) do gateSet[id] = true end
    local raw = stop.activeAcceptIDs
    if raw ~= nil then
        local ids = validIDList(raw)
        if not ids then return false end
        for _, id in ipairs(ids) do
            if not gateSet[id] then return false end
        end
        if #ids > 0 then return ids end
        return nil
    end
    local derived, seen = {}, {}
    local substeps = stop.substeps
    if type(substeps) == "table" then
        for _, sub in ipairs(substeps) do
            if type(sub) == "table" and sub.kind == "take"
                and (sub.repeatable == true or sub.requireActive == true)
                and validPickupID(sub.id) and gateSet[sub.id] and not seen[sub.id] then
                seen[sub.id] = true
                derived[#derived + 1] = sub.id
            end
        end
    end
    if #derived > 0 then return derived end
    return nil
end

local function navCurrentStop()
    local api = ns.API and ns.API()
    if not (api and type(api.CurrentStop) == "function") then return nil end
    local ok, current = pcall(api.CurrentStop, "DungeonPreflight")
    if ok and type(current) == "table" and type(current.stop) == "table" then
        return current
    end
    return nil
end

local function pendingTakeSet(actions)
    local set = {}
    if type(actions) == "table" and type(actions.actions) == "table" then
        for _, action in ipairs(actions.actions) do
            if type(action) == "table" and action.kind == "take"
                and validPickupID(action.id) then
                set[action.id] = true
            end
        end
    end
    return set
end

local function heldPendingIDs(held, actions)
    if type(held) ~= "table" or type(held.ids) ~= "table" then return nil end
    local pending = pendingTakeSet(actions)
    local out, seen = {}, {}
    for _, id in ipairs(held.ids) do
        if validPickupID(id) and pending[id] and not seen[id] then
            seen[id] = true
            out[#out + 1] = id
        end
    end
    if #out == 0 then return nil end
    return out
end

local function stopIndexForPickupIDs(stops, ids)
    local wanted = {}
    for _, id in ipairs(ids or {}) do wanted[id] = true end
    for i, stop in ipairs(stops or {}) do
        local gate = pickupGateInfo(stop)
        if gate then
            for _, id in ipairs(gate) do
                if wanted[id] then return i end
            end
        end
    end
    return nil
end

local function persistHeldIDs(ids)
    if type(ids) ~= "table" then clearHeldPickup(); return end
    local out, seen = {}, {}
    for _, id in ipairs(ids) do
        if validPickupID(id) and not seen[id] then
            seen[id] = true
            out[#out + 1] = id
        end
    end
    if #out == 0 or type(Sunken.currentDungeon) ~= "string" or Sunken.currentDungeon == "" then
        clearHeldPickup()
    else
        heldPickup = { dungeon = Sunken.currentDungeon, ids = out }
    end
end

local function persistState()
    local db = _G.DungeonPreflightDB
    if type(db) ~= "table" then return end
    -- Resolve/hydrate the own slot first. Missing/secret identity or a blocked
    -- own record means: never write, never delete anyone's record.
    local key = ensureSession()
    if not key then return end
    local map = characterStateTable(db, true)
    if not map then return end
    local rec = { v = PREVIEW_RECORD_VERSION, dungeon = Sunken.currentDungeon }
    if Sunken.lastPlan or Sunken.lastActions or Sunken.lastForecast or Sunken.lastHearth then
        rec.plan = Sunken.lastPlan
        rec.actions = Sunken.lastActions
        rec.forecast = Sunken.lastForecast
        rec.hearth = Sunken.lastHearth
    end
    if heldPickup and heldPickup.dungeon == Sunken.currentDungeon then
        rec.heldPickup = { dungeon = heldPickup.dungeon, ids = cloneIDs(heldPickup.ids) }
    end
    -- Own key only; other characters' slots are never written or deleted.
    map[key] = rec
end

local function ensureJourneyListener()
    local api = ns.API and ns.API()
    if not (api and type(api.Subscribe) == "function") then return end
    if journeyListenerOff then
        pcall(journeyListenerOff)
        journeyListenerOff = nil
    end
    local okSub, off = pcall(api.Subscribe, function(changes)
        if type(changes) ~= "table" then return end
        if changes.ended then
            clearHeldPickup()
            persistState()
        elseif changes.advanced then
            -- In-session stop advance: remember the new gated pickup stop's
            -- stable group IDs in the preview record so an immediate reload can
            -- still use them as an inert hint. Never starts anything.
            if changes.reason ~= "accepted" then
                local current = navCurrentStop()
                local gate = current and pickupGateInfo(current.stop)
                if gate and #gate > 0 then
                    persistHeldIDs(gate)
                    persistState()
                elseif heldPickup then
                    clearHeldPickup()
                    persistState()
                end
            end
            persistState()
        end
    end)
    if okSub and type(off) == "function" then journeyListenerOff = off end
end

function Sunken.RestoreSaved()
    local db = _G.DungeonPreflightDB
    if type(db) ~= "table" then return end
    -- Identity missing or secret (some clients do not expose UnitName /
    -- GetRealmName during ADDON_LOADED): no reads, no writes, no timers. The
    -- next lifecycle event (PLAYER_LOGIN / PLAYER_ENTERING_WORLD) retries.
    local key = ensureSession()
    if not key then return end
    -- Hydration is idempotent: subsequent lifecycle calls for the same
    -- character may only fill missing preview fields from the saved record;
    -- they never overwrite in-memory state or rewrite the saved record.
    loadSavedPreview(db, key)
end

local pendingCancel, hearthCancel, generation = nil, nil, 0

-- Drop all in-memory route state without touching any saved record. Used when
-- the same client session lands on a different character.
resetSessionState = function()
    generation = generation + 1
    if pendingCancel then pcall(pendingCancel); pendingCancel = nil end
    if hearthCancel then pcall(hearthCancel); hearthCancel = nil end
    if ns.AutoReplan and ns.AutoReplan.Stop then pcall(ns.AutoReplan.Stop) end
    Sunken.lastPlan = nil
    Sunken.lastActions = nil
    Sunken.lastForecast = nil
    Sunken.lastHearth = nil
    Sunken.pricing = nil
    heldPickup = nil
    Sunken.currentDungeon = nil
    sessionKey, sessionIdentity = nil, nil
    hydratedKey, hydratedDB = nil, nil
    hydrationBlocked = false
end

function Sunken.Cancel(keepWatching)
    if not keepWatching and ns.AutoReplan then ns.AutoReplan.Stop() end
    generation = generation + 1
    if pendingCancel then pendingCancel(); pendingCancel = nil end
    if hearthCancel then hearthCancel(); hearthCancel = nil end
    -- Resolve (and, the first time, hydrate) the session BEFORE clearing: a
    -- lazy hydration triggered later by persistState's own ensureSession()
    -- call would otherwise refill the fields this function is about to clear.
    ensureSession()
    Sunken.lastPlan = nil
    Sunken.lastActions = nil
    Sunken.lastForecast = nil
    Sunken.lastHearth = nil
    Sunken.pricing = nil
    if not keepWatching then clearHeldPickup() end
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

local function previewInCombat()
    if type(InCombatLockdown) == "function" then
        local ok, value = pcall(InCombatLockdown)
        if ok and type(value) == "boolean" then return value end
    end
    return false
end

local function previewEligible()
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

local function previewTickInner()
    local phase = previewEligible()
    if not phase then return end
    if previewInCombat() then previewCombatQueued = true; return end
    -- One fresh snapshot per synchronous tick (see Sunken.Read). The same
    -- snapshot is handed to Begin below, so a changed plan is not rebuilt.
    local snapshot = Sunken.Read()
    if not snapshot then return end
    local actions = Sunken.Actions(snapshot, phase)
    if not actions then return end
    local plan = Sunken.lastPlan
    if plan and plan.phase == phase and actionKey(actions) == plan.actionKey then
        -- Only the lists around the route changed (DONE / IN PROGRESS /
        -- locked steps): update them without re-pricing the same stops.
        Sunken.lastActions = actions
        local CS = ns.CharacterState
        local state = CS and type(CS.Read) == "function" and CS.Read(snapshot) or nil
        if state and ns.ChainPlanner and ns.ChainPlanner.Forecast then
            Sunken.lastForecast = ns.ChainPlanner.Forecast(snapshot, phase, state)
        end
        persistState()
        if ns.SunkenUI and ns.SunkenUI.Refresh then ns.SunkenUI.Refresh() end
        return
    end
    -- Hand the snapshot and actions already computed in this callback to Begin
    -- so a stop-list change does not repeat the read or the planning step.
    Sunken.Begin(phase, false, { silent = true, snapshot = snapshot, actions = actions })
end

local previewTick = wrapReadPass(previewTickInner)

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
        onSuspended = function()
            Sunken.Cancel(true)
            clearHeldPickup()
            persistState()
        end,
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
    local preservedHeld = heldPickup
    Sunken.Cancel(opts.automatic)
    -- Keep the inert held-pickup hint across Begin's internal Cancel so a
    -- fresh preview/manual Go still anchors the pending group first; the
    -- pending-take filter below drops it as soon as the group resolves.
    heldPickup = preservedHeld
    if not opts.automatic then
        ensurePreviewFrame()
    end
    local function finish(ok, reason)
        if opts.done then opts.done(ok, reason) end
    end
    if type(Sunken.currentDungeon) ~= "string" or Sunken.currentDungeon == "" then
        say("No dungeon selected. Open the Dungeon Journal, choose a dungeon, then click the Dungeon Preflight logo button.")
        finish(false, "no_dungeon")
        return
    end
    local token = generation
    local origin = ns.PlayerSpot()
    if not origin then say("Player position unavailable; try outside the instance, off taxi."); finish(false, "position"); return end
    local started = GetTime and GetTime()
    if type(started) ~= "number" then say("Client clock unavailable; cannot price journey."); finish(false, "clock"); return end
    -- A preview change hands over the snapshot and actions it already
    -- computed in the same callback; a manual Begin clears the pass memo
    -- first so an explicit Plan pickups press always refreshes from source.
    local dungeonName = Sunken.DungeonName()
    local snapshot = type(opts.snapshot) == "table" and opts.snapshot or nil
    local actions = snapshot and type(opts.actions) == "table" and opts.actions or nil
    if not snapshot then
        if not opts.automatic and not opts.silent then Sunken.InvalidateReadCache() end
        local err
        snapshot, err = Sunken.Read()
        if not snapshot then say("%s: %s", dungeonName, err); finish(false, err); return end
    end
    dungeonName = snapshot.dungeon or snapshot.name or dungeonName
    if not actions then
        local reason
        actions, reason = Sunken.Actions(snapshot, phase)
        if not actions then say("%s: %s", dungeonName, reason); finish(false, reason); return end
    end
    -- Identify the pending pickup group from stable IDs only. Capture a
    -- genuinely partial live Nav stop if no identity was persisted yet, then
    -- release priority as soon as none of the held IDs is still a pending take.
    local pendingNow = pendingTakeSet(actions)
    if opts.automatic then
        local current = navCurrentStop()
        local gate = current and pickupGateInfo(current.stop)
        if gate and #gate > 0 then
            local count = 0
            for _, id in ipairs(gate) do if pendingNow[id] then count = count + 1 end end
            if count > 0 and count < #gate then persistHeldIDs(gate) end
        end
    end
    local pendingHeld = nil
    if heldPickup then
        if heldPickup.dungeon ~= Sunken.currentDungeon then
            clearHeldPickup()
        else
            pendingHeld = heldPendingIDs(heldPickup, actions)
            if not pendingHeld then clearHeldPickup() end
        end
    end
    local forceFirst = nil
    if pendingHeld then
        forceFirst = stopIndexForPickupIDs(actions.stops, pendingHeld)
        if not forceFirst then clearHeldPickup() end
    end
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
    end, onProgress, forceFirst and { forceFirst = forceFirst } or nil)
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
    local report = ns.Print
    if not automatic and ns.AutoReplan and ns.AutoReplan.IsWatching() then
        report("Dungeon Preflight journey is already active; automatic updates remain on.")
        return false, "already_active"
    end
    if type(Sunken.currentDungeon) ~= "string" or Sunken.currentDungeon == "" then
        report("No dungeon selected. Open the Dungeon Journal, choose a dungeon, then click the Dungeon Preflight logo button.")
        return false, "no_dungeon"
    end
    local plan = Sunken.lastPlan
    if not plan or #plan.stops == 0 then report("Plan %s first.", Sunken.DungeonName()); return false end
    local nowTime = GetTime and GetTime()
    local expiryLimit = reuse and 1800 or 30
    if type(nowTime) ~= "number" or nowTime < plan.started or nowTime - plan.started > expiryLimit then
        report("Travel estimates expired; replan before starting.")
        return false
    end
    local now = ns.PlayerSpot()
    local origin = plan.origin
    local positionOK = reuse and nearOrigin(now, origin)
        or (now and origin and now.z == origin.z and now.x == origin.x and now.y == origin.y)
    if not positionOK then
        report("Position changed or unavailable; replan before starting the journey.")
        return false
    end
    local snapshot, why = Sunken.Read()
    if not snapshot then report("Cannot recheck quest state: %s", tostring(why)); return false end
    local current, err = Sunken.Actions(snapshot, plan.phase)
    if not current or actionKey(current) ~= plan.actionKey then
        report("Quest state changed or is unavailable; replan before starting: %s", tostring(err or "changed"))
        return false, "state_changed"
    end
    if #plan.stops > 64 then report("Journeys allow at most 64 stops."); return false end
    local api = ns.API()
    if not (api and api.NavigateRoute) then report("Routing API unavailable."); return false end
    if automatic then
        local allowed, why
        if ns.AutoReplan then allowed, why = ns.AutoReplan.CanSend() end
        if not allowed then
            report("Automatic update deferred: %s.", tostring(why or "ownership"))
            return false, why or "ownership"
        end
    end
    local stops = {}
    for _, st in ipairs(plan.stops) do
        local acceptIDs = sendPickupGate(st)
        -- Legacy/restored stops without IDs get their original take quest IDs
        -- materialized before any display/plan replacement so reload keeps
        -- the full gate instead of only a narrowed pending substep list.
        if type(acceptIDs) == "table"
            and (st.acceptIDs == nil or (type(st.acceptIDs) == "table" and #st.acceptIDs == 0)) then
            local copy = {}
            for i, id in ipairs(acceptIDs) do copy[i] = id end
            st.acceptIDs = copy
        end
        local activeIDs = sendActiveAcceptIDs(st, acceptIDs)
        local target = { map = st.z, x = st.x / 100, y = st.y / 100,
            title = st.npc or "stop", tooltip = table.concat(st.actions, "\n") }
        if st.npcID then target.npc = st.npcID end
        if st.handins and #st.handins > 0 then target.handins = st.handins end
        if acceptIDs ~= nil then target.acceptIDs = acceptIDs end
        if activeIDs ~= nil then target.activeAcceptIDs = activeIDs end
        stops[#stops + 1] = target
    end
    local firstGate = pickupGateInfo(plan.stops[1])
    if not automatic then noteDJRouteConflict(Sunken.currentDungeon) end
    local policy = "manual"
    if automatic then
        -- Active in-session automatic replan: replace only the exact own goal
        -- of this session, or start on a free goal when the watch has no own
        -- stop yet (initially empty frontier). Never foreign/ownerless.
        local hasOwnStop = false
        local okCur, cur = pcall(api.CurrentStop, "DungeonPreflight")
        if okCur and cur ~= nil then hasOwnStop = true end
        policy = hasOwnStop and "replan" or "free"
    end
    local ok, reason = api.NavigateRoute("DungeonPreflight", stops, { policy = policy })
    if ok then
        if firstGate and #firstGate > 0 then
            local firstSet, base = {}, nil
            for _, id in ipairs(firstGate) do firstSet[id] = true end
            if heldPickup and heldPickup.dungeon == Sunken.currentDungeon then
                for _, id in ipairs(heldPickup.ids) do
                    if firstSet[id] then base = heldPickup.ids; break end
                end
            end
            local ids = {}
            for _, id in ipairs(base or {}) do ids[#ids + 1] = id end
            for _, id in ipairs(firstGate) do ids[#ids + 1] = id end
            persistHeldIDs(ids)
        else
            clearHeldPickup()
        end
        local nav = ns.Nav
        if nav and nav.PathLab and nav.PathLab() then
            report("Sent %d stops to PathLab.", #stops)
        else
            report("Sent %d stops: native map pin per stop, advancing nearby.", #stops)
        end
        if not automatic and ns.AutoReplan then
            local watching, why = startWatch(plan.phase, false)
            if watching then ns.AutoReplan.NoteSent()
            else report("Automatic replanning unavailable: %s", tostring(why)) end
        end
        ensureJourneyListener()
        persistState()
    else
        report("Journey refused: %s", tostring(reason or "refused"))
    end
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

-- Each public action runs in one synchronous read pass so nested reads within
-- the same event/timer stack share one freshly built snapshot. The memo is
-- gone the moment the call returns, so nothing is reused across events.
Sunken.Begin = wrapReadPass(Sunken.Begin)
Sunken.Send = wrapReadPass(Sunken.Send)
Sunken.ReplanAndGo = wrapReadPass(Sunken.ReplanAndGo)
