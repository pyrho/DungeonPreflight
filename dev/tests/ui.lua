-- Offline harness for the Dungeon Preflight panel: a fake frame API and a fake client.
-- Run: lua5.1 dev/tests/ui.lua

local SRC = arg[1] or "DungeonPreflight"
local out = {}

local out = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) out[#out + 1] = m end }
local frames = {}
local function mk()
    local f = { children = {}, textures = {}, scripts = {}, buttons = {} }
    f.SetSize = function(self, w, h) self.w, self.h = w, h end
    f.SetPoint = function(self) end
    f.SetBackdrop = function(self, b) self.backdrop = b end
    f.SetBackdropColor = function(self, ...) self.bc = { ... } end
    f.SetBackdropBorderColor = function(self, ...) self.bbc = { ... } end
    f.SetScript = function(self, name, fn) self.scripts[name] = fn end
    f.RegisterEvent = function(self, e) self.events = self.events or {}; self.events[e] = true end
    f.SetFrameStrata = function(self, s) self.strata = s end
    f.SetClampedToScreen = function(self) end
    f.GetPoint = function(self) return "BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0 end
    f.StartMoving = function(self) self.moving = true end
    f.StopMovingOrSizing = function(self) self.moving = false end
    f.GetCenter = function(self) return 0, 0 end
    f.SetEventHandler = function(self, e, fn) self.handlers = self.handlers or {}; self.handlers[e] = fn end
    f.GetScript = function(self, name) return self.scripts[name] end
    f.Show = function(self) self.shown = true end
    f.Hide = function(self) self.shown = false end
    f.SetMovable = function(self) self.movable = true end
    f.EnableMouse = function(self) self.mouse = true end
    f.RegisterForDrag = function(self, m) self.drag = m end
    f.SetHeight = function(self, h) self.h = h end
    f.SetWidth = function(self, w) self.w = w end
    f.SetScrollChild = function(self, c) self.child = c end
    f.SetVerticalScroll = function(self, v) self.scroll = v end
    f.GetNumChildren = function(self) return #self.children end
    f.GetChild = function(self, i) return self.children[i] end
    f.CreateFontString = function(self, _, _, template)
        local fs = { kind = "text", template = template, text = "", children = {} }
        fs.SetText = function(_, t) fs.text = t end
        fs.SetPoint = function() end
        fs.SetTextColor = function(_, a, b, c) fs.r, fs.g, fs.b = a, b, c end
        fs.SetJustifyH = function() end
        fs.SetNonSpaceWrap = function() end
        fs.GetFontString = function() return fs end
        fs.GetNumChildren = function() return 0 end
        return fs
    end
    f.CreateTexture = function(self, _, _, tpl)
        local t = { kind = "tex", template = tpl }
        t.SetAllPoints = function() end
        t.SetColorTexture = function(_, r, g, b, a) t.color = { r, g, b, a } end
        t.SetAlpha = function(_, a) t.alpha = a end
        f.textures[#f.textures + 1] = t
        return t
    end
    return f
end

CreateFrame = function()
    local f = mk()
    frames[#frames + 1] = f
    return f
end

local ZONES = { [1436] = "Westfall", [1453] = "Stormwind City", [1455] = "Ironforge",
                [1457] = "Darnassus", [1440] = "Ashenvale", [1439] = "Darkshore",
                [1429] = "Elwynn Forest", [1413] = "The Barrens" }
C_Map = {
    GetMapInfo = function(id) return { name = ZONES[id] or ("map" .. id), mapID = id } end,
    GetBestMapForUnit = function() return 1453 end,
    GetPlayerMapPosition = function() return { GetXY = function() return 0.62, 0.34 end } end,
}
C_QuestLog = {
    GetNumQuestLogEntries = function() return 2 end,
    GetInfo = function(i)
        if i == 1 then return { title = "The Defias Brotherhood", isHeader = false } end
        return { title = "", isHeader = true }
    end,
}
LEVEL, FACTION, PC_CLASS = 24, "Alliance", "HUNTER"
UnitLevel = function() return LEVEL end
UnitFactionGroup = function() return FACTION end
UnitClass = function() return "Hunter", "HUNTER" end
UnitName = function() return "Testrunner" end
ShortestPathForever = {
    API = {
        version = 2, minor = 18,
        Estimate = function(a, b, c, d, e, f)
            if a == "player" then return 90 end
            if not a or not d then return nil end
            if a == d then return math.floor(math.sqrt(((b - e) / 100) ^ 2 + ((c - f) / 100) ^ 2) * 400) end
            return 420
        end,
        NavigateRoute = function() return true end,
        Cancel = function() return true end,
    },
}
SlashCmdList = {}

local ns = {}
local function loadf(name)
    local chunk = assert(loadfile(SRC .. "/" .. name))
    chunk("DungeonPreflight", ns)
end
loadf("Core.lua"); loadf("Nav.lua"); loadf("Planner.lua"); loadf("Data.lua"); loadf("UI.lua")
ns.API = function() return ShortestPathForever and ShortestPathForever.API or nil end

local fails, checks = 0, 0
local function ok(cond, what)
    checks = checks + 1
    if cond then print("ok   " .. what)
    else fails = fails + 1; print("FAIL: " .. what) end
end

ok(ns.UI ~= nil and ns.UI.Open ~= nil, "the panel is exposed")

ns.UI.Open(ns.FindDungeon("deadmines"))
ok(#frames > 0, "opening the panel creates a frame")
ok(ns.UI.rowCount > 0, "the plan produces rows (" .. ns.UI.rowCount .. ")")
ok(ns.UI.rowCount >= 3, "the rows are real stops, not a placeholder")
ok(ns.UI.Render ~= nil, "render is exposed for the buttons")

ns.UI.Open(ns.FindDungeon("deadmines"))
ok(ns.UI.rowCount > 0, "reopening the panel still renders")

local before = ns.UI.rowCount
ns.UI.Open(ns.FindDungeon("sunken-temple"))
ok(ns.UI.rowCount ~= before, "a new dungeon produces a different row count")

out = {}
local empty = { key = "empty", n = "Empty Dungeon", lvl = { 5, 6 }, ent = nil,
                q = { { n = "Already Mine", l = 5, s = "A", r = 1,
                        t = { z = 1436, x = 50, y = 50, n = "Someone" }, h = "same", p = nil } } }
ns.Plan(empty)
ns.UI.Open(empty)
ok(ns.UI.rowCount > 0, "a plan with no available quests still draws something")

print(string.format("\n%d checks, %d failures", checks, fails))
os.exit(fails == 0 and 0 or 1)
