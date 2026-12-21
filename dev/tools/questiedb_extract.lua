#!/usr/bin/env lua5.1
-- Build-time extractor for QuestieDB's Forever data (never shipped).
--   lua5.1 dev/tools/questiedb_extract.lua dev/questiedb > qdb.json
-- Input: foreverQuestDB.lua + foreverNpcDB.lua from
-- https://github.com/Questie/QuestieDB (data/Forever/).
-- Output: {"npcs":{"<id>":{"n","z","x","y"}}, "quests":{"<id>":{"n","l","r","g","gn","z","x","y","pre":[]}}}
-- questKeys: 1 name 2 startedBy 3 finishedBy 4 requiredLevel 5 questLevel 13 preQuestSingle 17 zoneOrSort
-- npcKeys:   1 name 7 spawns 9 zoneID

local dir = arg[1] or "."

QuestieLoader = { ImportModule = function() return QDB end }
QDB = {}
assert(loadfile(dir .. "/foreverQuestDB.lua"))()
local quests = assert(loadstring(QDB.questData))()
local qk = QDB.questKeys   -- name -> index

QDB = {}
assert(loadfile(dir .. "/foreverNpcDB.lua"))()
local npcs = assert(loadstring(QDB.npcData))()
local nk = QDB.npcKeys     -- name -> index

local function jstr(s)
    if s == nil then return "null" end
    if type(s) == "number" then return tostring(s) end
    s = tostring(s)
    s = s:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n"):gsub("\r", ""):gsub("\t", " ")
    return '"' .. s .. '"'
end

local function bestSpawn(id)
    local row = npcs[id]
    if not row then return nil end
    local spawns = row[nk.spawns]
    if type(spawns) ~= "table" then return nil end
    local bz, bx, by, bn = nil, nil, nil, -1
    for zone, pts in pairs(spawns) do
        if type(pts) == "table" and type(pts[1]) == "table" and #pts > bn then
            bn, bz, bx, by = #pts, zone, pts[1][1], pts[1][2]
        end
    end
    if not bz then return nil end
    return bz, bx, by
end

local nameById = {}
for id, row in pairs(quests) do
    if type(row[1]) == "string" then nameById[id] = row[1] end
end

local wantedNpc = {}
for _, row in pairs(quests) do
    for _, list in ipairs({ (row[2] and row[2][1]) or nil, (row[3] and row[3][1]) or nil }) do
        if type(list) == "table" then
            for _, id in ipairs(list) do wantedNpc[id] = true end
        end
    end
end

local npcParts, questParts = {}, {}
for id in pairs(wantedNpc) do
    local row = npcs[id]
    if row then
        local z, x, y = bestSpawn(id)
        if z then
            npcParts[#npcParts + 1] = string.format(
                '"%d":{"n":%s,"z":%d,"x":%.2f,"y":%.2f}', id, jstr(row[1]), z, x, y)
        end
    end
end

for id, row in pairs(quests) do
    local name = row[1]
    if type(name) == "string" then
        local giver = row[2] and row[2][1] and row[2][1][1] or nil
        local gz, gx, gy, gn
        if giver and npcs[giver] then
            gz, gx, gy = bestSpawn(giver)
            gn = npcs[giver][1]
        end
        local pre = row[qk.preQuestSingle] or row[qk.preQuestGroup]
        local preNames = {}
        if type(pre) == "table" then
            for _, pid in ipairs(pre) do
                if nameById[pid] then preNames[#preNames + 1] = jstr(nameById[pid]) end
            end
        end
        questParts[#questParts + 1] = string.format(
            '"%d":{"n":%s,"l":%d,"r":%d,"g":%s,"gn":%s,"z":%s,"x":%s,"y":%s,"pre":[%s]}',
            id, jstr(name), tonumber(row[qk.questLevel]) or 0, tonumber(row[qk.requiredLevel]) or 0,
            giver and tostring(giver) or "null", jstr(gn),
            gz and string.format("%d", gz) or "null",
            gx and string.format("%.2f", gx) or "null",
            gy and string.format("%.2f", gy) or "null",
            table.concat(preNames, ","))
    end
end

io.write('{"npcs":{')
io.write(table.concat(npcParts, ","))
io.write('},"quests":{')
io.write(table.concat(questParts, ","))
io.write("}}\n")
