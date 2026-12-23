local addonName, ns = ...

-- Quest Route: plans the order to take and hand in a dungeon's quests.
-- No secure calls, no automation: it prints a plan and asks Shortest Path Forever to guide it.

local PREFIX = "|cff9482c9Quest Route|r "

function ns.Print(fmt, ...)
    local msg = fmt
    if select("#", ...) > 0 then msg = string.format(fmt, ...) end
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
end

ns.SIDE = "A"

function ns.RefreshIdentity()
    local f = UnitFactionGroup("player")
    if f == "Horde" then ns.SIDE = "H" else ns.SIDE = "A" end
end

function ns.PlayerLevel()
    local l = UnitLevel("player")
    if type(l) ~= "number" or l <= 0 then return 60 end
    return l
end

-- Quest log titles: used only to know which pickups are already done.
function ns.LogTitles()
    local t = {}
    local CQL = C_QuestLog
    if not CQL or not CQL.GetNumQuestLogEntries then return t end
    local n = CQL.GetNumQuestLogEntries() or 0
    for i = 1, n do
        local info = CQL.GetInfo(i)
        if info and not info.isHeader and info.title and info.title ~= "" then
            t[info.title] = true
        end
    end
    return t
end

function ns.ZoneName(mapID)
    if not mapID then return "?" end
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
    if info and info.name then return info.name end
    return "map " .. tostring(mapID)
end

function ns.PlayerSpot()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
    local mapID = C_Map.GetBestMapForUnit("player")
    if not mapID then return nil end
    local pos = C_Map.GetPlayerMapPosition(mapID, "player")
    if not pos then return nil end
    local x, y = pos:GetXY()
    if type(issecretvalue) == "function" and (issecretvalue(x) or issecretvalue(y)) then return nil end
    if type(x) ~= "number" or type(y) ~= "number" or x ~= x or y ~= y
        or x < 0 or x > 1 or y < 0 or y > 1 or (x == 0 and y == 0) then return nil end
    return { z = mapID, x = x * 100, y = y * 100 }
end

-- Short names people actually type. Keys in the data are full slugs ("blackfathom-deeps").
local ALIAS = {
    bfd = "blackfathom-deeps", bf = "blackfathom-deeps",
    wc = "wailing-caverns", dm = "deadmines", vc = "deadmines",
    sfk = "shadowfang-keep", stock = "stormwind-stockade", rfc = "ragefire-chasm",
    rfk = "razorfen-kraul", rfd = "razorfen-downs", sm = "scarlet-monastery",
    gnomer = "gnomeregan", ulda = "uldaman", zf = "zulfarrak", mara = "maraudon",
    st = "sunken-temple",
    brd = "blackrock-depths", brs = "blackrock-spire", lbrs = "blackrock-spire", ubrs = "blackrock-spire",
    scholo = "scholomance", strat = "stratholme", mc = "molten-core",
    bwl = "blackwing-lair", zg = "zulgurub", ony = "onyxias-lair",
    aq20 = "ruins-of-ahnqiraj", aq40 = "ahnqiraj-temple", naxx = "naxxramas",
    hot = "the-hall-of-thanes", rol = "ruins-of-lordaeron", dalaran = "city-of-dalaran",
    hyjal = "hyjal-summit", barrow = "the-barrow-deeps", mistmantle = "manor-mistmantle",
}

function ns.FindDungeon(token)
    if type(token) ~= "string" then return nil end
    local function flat(s) return (s:lower():gsub("[%s'%-]", "")) end
    local want = flat(token)
    if ALIAS[want] then want = flat(ALIAS[want]) end
    for _, d in ipairs(ns.PLAN_DATA) do
        local key, name = flat(d.key), flat(d.n)
        if want == key or want == name
            or (want ~= "" and (key:sub(1, #want) == want or name:sub(1, #want) == want)) then
            return d
        end
    end
    return nil
end

function ns.ListDungeons()
    if ns.SunkenTemple then ns.Print("Prototype supports Sunken Temple only."); return end
    ns.Print("Dungeons with quest data (%d):", #ns.PLAN_DATA)
    local line = ""
    for _, d in ipairs(ns.PLAN_DATA) do
        line = line .. string.format("|cffffd100%s|r %s (%d-%d)  ", d.key, d.n, d.lvl[1], d.lvl[2])
    end
    ns.Print(line)
end

function ns.Help()
    if ns.SunkenTemple then
        ns.Print("/qr st     plan Sunken Temple pickups")
        ns.Print("/qr go     start the calculated pickup journey")
        ns.Print("/qr back   replan and start completed hand-ins")
        ns.Print("/qr probe  report client and addon capabilities")
        ns.Print("/qr clear  cancel the Quest Route journey")
        return
    end
    ns.Print("/qr <dungeon>   plan a dungeon (e.g. /qr bfd)")
    ns.Print("/qr go          hand the plan to Shortest Path Forever")
    ns.Print("/qr list        dungeons with data")
    ns.Print("/qr probe       what the planner can see (paste this back if something looks wrong)")
    ns.Print("/qr clear       cancel the Quest Route journey")
    ns.Print("/qr            show the plan in the panel")
end

local function onSlash(input)
    input = (input or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local cmd, rest = input:match("^(%S*)%s*(.*)$")
    cmd = (cmd or ""):lower()
    ns.RefreshIdentity()

    if cmd == "" and ns.SunkenTemple and ns.SunkenTemple.Open then
        ns.SunkenTemple.Open()
    elseif cmd == "" or cmd == "help" then
        ns.Help()
    elseif cmd == "list" then
        ns.ListDungeons()
    elseif cmd == "go" then
        if ns.SunkenTemple then ns.SunkenTemple.Send() else ns.Go() end
    elseif cmd == "back" then
        if ns.SunkenTemple then ns.SunkenTemple.Begin("after", true) else ns.Back() end
    elseif cmd == "probe" then
        if ns.SunkenTemple and ns.SunkenTemple.Probe then ns.SunkenTemple.Probe() else ns.Probe() end
    elseif cmd == "clear" then
        if ns.SunkenTemple then ns.SunkenTemple.Cancel() end
        ns.Clear()
    elseif cmd == "st" or cmd == "sunken-temple" then
        if ns.SunkenTemple then
            -- Legacy shortcut: picks Sunken Temple only when nothing is
            -- selected yet; an explicit journal selection wins.
            if not ns.SunkenTemple.DungeonName() then
                ns.SunkenTemple.SetDungeon("Sunken Temple")
            end
            ns.SunkenTemple.Begin("before", false)
        else
            ns.Print("Sunken Temple prototype is not loaded.")
        end
    else
        if ns.SunkenTemple then
            ns.SunkenTemple.Cancel()
            ns.Print("This prototype supports Sunken Temple only. Use /qr st.")
            return
        end
        local d = ns.FindDungeon(cmd)
        if not d then
            ns.Print("No quest data for '%s'. /qr list shows what is loaded.", cmd)
            return
        end
        ns.Plan(d)
        if ns.UI and ns.UI.Open then ns.UI.Open(d) end
    end
end

SLASH_QUESTROUTE1 = "/qr"
SLASH_QUESTROUTE2 = "/questroute"
SlashCmdList["QUESTROUTE"] = onSlash

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 ~= addonName then return end
    QuestRouteDB = QuestRouteDB or {}
    if ns.SunkenTemple and ns.SunkenTemple.RestoreSaved then ns.SunkenTemple.RestoreSaved() end
    ns.RefreshIdentity()
end)
