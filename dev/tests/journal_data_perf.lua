-- Performance regression fixture for JournalData.Read: a realistic-size synthetic
-- DungeonJournal (many dungeon quests, global NPC maps, prerequisite details and
-- map pins) shaped like DJ 3.0.x. Read is read-only; run from repo root:
--   lua5.1 dev/tests/journal_data_perf.lua
--
-- Prints the time for repeated Reads so before/after can be compared, and checks
-- that the snapshot still resolves representative pickup/turn-in/objective stops.

local checks = 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then error("FAIL: " .. msg .. " (check " .. checks .. ")", 2) end
end

local VERSION_TEXT = "3.0.14"
C_AddOns = {
    GetAddOnMetadata = function(addon, field)
        if field == "Version" and (addon == "ForeverDungeonJournal" or addon == "DungeonJournal") then
            return VERSION_TEXT
        end
    end,
}
GetAddOnMetadata = nil

local DUNGEON = "Performance Temple"
local CANDIDATES = 220
local PREQUESTS = 180
local DETAILS = 1200
local START_MAPS = 700
local TURNIN_SPOTS = 60
local PIN_QUESTS = 400

local function buildFixture()
    local fdj = {
        DB = {
            [DUNGEON] = {
                entrance = { mapID = 1435, x = 0.5, y = 0.5, label = "Performance Temple Entrance" },
                quests = {},
                bosses = {},
            },
        },
        QUEST_PREREQ_CHAINS = {},
        QUEST_PREREQ_DETAILS = {},
        QUEST_START_MAPS = {},
        TURNIN_SPOTS = {},
        MAP_QUEST_PINS = { [DUNGEON] = {} },
    }
    local page = fdj.DB[DUNGEON]

    -- Named NPC maps spread across the journal. Only a few names are actually
    -- queried by quest text; the rest make a naive full-journal scan expensive.
    for i = 1, START_MAPS do
        local mapID = 1400 + (i % 9)
        fdj.QUEST_START_MAPS[10000 + i] = {
            mapID = mapID,
            x = ((i * 37) % 90 + 5) / 100,
            y = ((i * 53) % 90 + 5) / 100,
            label = "Named Giver " .. i .. " — Zone",
            targetName = "Named Giver " .. i,
        }
    end
    for i = 1, TURNIN_SPOTS do
        fdj.TURNIN_SPOTS[i] = {
            mapID = 1400 + (i % 9),
            x = ((i * 17) % 90 + 5) / 100,
            y = ((i * 29) % 90 + 5) / 100,
            label = "Spot Giver " .. i .. " — Zone",
            targetName = "Spot Giver " .. i,
        }
    end

    -- Details entries: many are shared prerequisite NPC maps, only a handful are
    -- referenced by the dungeon; every Read must still tolerate live changes.
    for i = 1, DETAILS do
        local mapID = 1400 + (i % 9)
        local map = {
            mapID = mapID,
            x = ((i * 13) % 90 + 5) / 100,
            y = ((i * 41) % 90 + 5) / 100,
            label = "Detail Giver " .. i .. " — Zone",
            targetName = "Detail Giver " .. i,
        }
        local detail = {
            level = 40 + (i % 15),
            requires = 30 + (i % 10),
            pickup = "Detail Giver " .. i .. ", Zone",
            turnin = "Detail Giver " .. i .. ", Zone",
        }
        if i % 3 == 0 then
            detail.map = map
            detail.turninMap = map
        elseif i % 3 == 1 then
            detail.map = map
        else
            detail.turninMap = map
        end
        fdj.QUEST_PREREQ_DETAILS[20000 + i] = detail
    end

    -- Dungeon candidates, half with a chain prereq from the details pool.
    for i = 1, CANDIDATES do
        local id = 3000 + i
        local pickup, turnin = "Unknown Giver " .. i .. ", Zone", "Unknown Turnin " .. i .. ", Zone"
        if i % 4 == 0 then
            pickup = "Named Giver " .. i .. ", Zone"
            turnin = "Named Giver " .. i .. ", Zone"
        elseif i % 4 == 1 then
            pickup = "Spot Giver " .. ((i % TURNIN_SPOTS) + 1) .. ", Zone"
            turnin = "Spot Giver " .. ((i % TURNIN_SPOTS) + 1) .. ", Zone"
        elseif i % 4 == 2 then
            pickup = "Detail Giver " .. i .. ", Zone"
            turnin = "Detail Giver " .. i .. ", Zone"
        end
        page.quests[#page.quests + 1] = {
            id = id,
            name = "Perf Quest " .. i,
            faction = "Both",
            level = 50,
            requires = 45,
            pickup = pickup,
            turnin = turnin,
            objective = "Defeat the objective " .. i .. ".",
        }
        if i <= PREQUESTS then
            fdj.QUEST_PREREQ_CHAINS[id] = {
                { id = 20000 + ((i * 7) % DETAILS) + 1, name = "Perf Pre " .. i },
            }
        end
    end

    -- Map pins for many quests; the same quest appears on several pins.
    local pinCount = 0
    for i = 1, PIN_QUESTS do
        local questID = 3000 + ((i * 11) % CANDIDATES) + 1
        fdj.MAP_QUEST_PINS[DUNGEON][#fdj.MAP_QUEST_PINS[DUNGEON] + 1] = {
            floor = (i % 3) + 1,
            x = ((i * 23) % 90 + 5) / 100,
            y = ((i * 31) % 90 + 5) / 100,
            spots = {
                {
                    name = "Pin Spot " .. ((i % 25) + 1),
                    quests = {
                        { id = questID, acts = { (i % 2 == 0) and "start" or "end" } },
                        { id = 3000 + ((i * 17) % CANDIDATES) + 1, acts = { "end" } },
                    },
                },
            },
        }
        pinCount = pinCount + 2
    end

    for i = 1, 40 do
        page.bosses[i] = { loot = { { 40000 + i, "Loot " .. i } } }
    end

    return fdj, pinCount
end

local FDJ = buildFixture()
_G.ForeverDungeonJournal_NS = FDJ

local ns = {}
assert(loadfile("DungeonPreflight/JournalData.lua"))("DungeonPreflight", ns)

local WARMUP = 1
local RUNS = 3
for _ = 1, WARMUP do assert(ns.JournalData.Read(DUNGEON)) end
local start = os.clock()
local snap
for _ = 1, RUNS do
    snap = assert(ns.JournalData.Read(DUNGEON))
end
local elapsed = os.clock() - start
local perRead = elapsed / RUNS

check(snap and snap.dungeon == DUNGEON, "the perf fixture must read")
check(#snap.candidates == CANDIDATES, "all dungeon quests are candidates")
check(snap.quests[3004].take.kind == "outside" and snap.quests[3004].take.npc == "Named Giver 4",
    "global NPC map indexing still resolves named pickups")
check(snap.quests[3005].take.kind == "outside" and snap.quests[3005].take.npc == "Spot Giver 6",
    "TURNIN_SPOTS indexing still resolves named pickups")
check(snap.quests[3006].take.kind == "outside" and snap.quests[3006].take.npc == "Detail Giver 6",
    "prerequisite detail map indexing still resolves named pickups")
check(snap.quests[3001].take.kind == "unknown", "unknown NPC names stay unknown")

print(string.format("ok   journal data perf: %d checks, 0 failures", checks))
print(string.format("perf journal Read: %.2f ms/read (%.3f s total over %d reads; %d candidates, %d details, %d start maps, %d turnin spots, %d pin entries)",
    perRead * 1000, elapsed, RUNS, CANDIDATES, DETAILS, START_MAPS, TURNIN_SPOTS, PIN_QUESTS * 2))
