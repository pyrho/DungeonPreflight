-- HUD contract: current step + PathLab ETA text, the EUI-icon Map toggle
-- (expands the HUD with a zoomed world map showing player + goal), the Panel
-- button (opens the main panel), EllesmereUI Unlock Mode registration and the
-- Blizzard Edit Mode drag fallback, against a fake frame/EUI/PathLab/C_Map.
local ns = { SunkenTemple = {} }
ns.SunkenTemple.lastPlan = nil
ns.SunkenTemple.pricing = nil
ns.ZoneName = function(z)
    return ({ [1444] = "Stormwind City" })[z] or ("Zone " .. tostring(z))
end

local panelOpens = 0
ns.SunkenTemple.Open = function() panelOpens = panelOpens + 1 end
ns.SunkenUI = {
    Skin = function() return nil end,
}

local goal
local subs, unsubbed = {}, false
local api = {
    CurrentStop = function() return nil, "none" end,
    Subscribe = function(fn)
        subs[#subs + 1] = fn
        return function() unsubbed = true end
    end,
}
ns.API = function() return api end
local fakePathlab = { GetGoal = function() return goal end }
ns.Nav = { PathLab = function() return fakePathlab end }

-- EllesmereUI Unlock Mode stub: records the registered element and listener.
local euiUnlock = false
local registered, unlockListener = {}, nil
EllesmereUI = {
    MakeUnlockElement = function(opts) return opts end,
    RegisterUnlockElements = function(_, elements)
        for _, elem in ipairs(elements) do registered[elem.key] = elem end
    end,
    RegisterUnlockModeListener = function(_, owner, fn) unlockListener = fn end,
    IsUnlockModeActive = function() return euiUnlock end,
    GetAccentColor = function() return 0.22, 0.85, 0.97 end,
    GetFontPath = function() return "Fonts\\TestFont.ttf" end,
    GetFontOutlineFlag = function() return "" end,
}
-- Blizzard Edit Mode fallback stub.
local editCallbacks = {}
EventRegistry = {
    RegisterCallback = function(_, name, fn) editCallbacks[name] = fn end,
}

-- Fake client objects.
DungeonPreflightDB = {}
UIParent = {
    _cx = 500, _cy = 400,
    GetCenter = function(self) return self._cx, self._cy end,
    GetWidth = function() return 1000 end,
    GetHeight = function() return 800 end,
}
local frames, fontStrings, tickers = {}, {}, {}
local function newObject(kind, template)
    local f = { kind = kind, template = template, scripts = {}, children = {}, shown = false }
    f.SetSize = function(_, w, h) f._w, f._h = w, h end
    f.GetSize = function() return f._w or 0, f._h or 0 end
    f.SetWidth = function(_, w) f._w = w end
    f.SetHeight = function(_, h) f._h = h end
    f.SetPoint = function(_, ...) f._point = { ... } end
    f.ClearAllPoints = function() f._point = nil end
    f.GetParent = function() return f.parent end
    f.GetCenter = function()
        if f._cx then return f._cx, f._cy end
        return nil, nil
    end
    f.GetFrameLevel = function() return 1 end
    f.SetFrameLevel = function() end
    f.SetFrameStrata = function() end
    f.SetClampedToScreen = function() end
    f.EnableMouse = function() end
    f.SetMovable = function() end
    f.RegisterForDrag = function() end
    f.StartMoving = function() f.moving = true end
    f.StopMovingOrSizing = function() f.moving = false end
    f.SetScript = function(_, name, fn)
        if f.kind == "Frame" and (name == "OnDoubleClick" or name == "OnEscapePressed") then
            error("script type not supported by this object")
        end
        f.scripts[name] = fn
    end
    f.Show = function() f.shown = true end
    f.Hide = function() f.shown = false if f.scripts and f.scripts.OnHide then f.scripts.OnHide(f) end end
    f.IsShown = function() return f.shown == true end
    f.SetJustifyH = function() end
    f.SetNonSpaceWrap = function() end
    f.SetText = function(_, text)
        f.text = text
        if kind == "FontString" then
            local seen = false
            for _, fs in ipairs(fontStrings) do if fs == f then seen = true break end end
            if not seen then fontStrings[#fontStrings + 1] = f end
        end
    end
    f.GetText = function() return f.text end
    f.SetTextColor = function(_, r, g, b, a) f._color = { r, g, b, a } end
    f.SetFont = function(_, path, size, flags) f._font = { path, size, flags } end
    f.SetColorTexture = function(_, r, g, b, a)
        assert(type(r) == "number" and type(g) == "number" and type(b) == "number")
        f._rgba = { r, g, b, a or 1 }
    end
    f.SetAllPoints = function() end
    f.SetTexture = function(_, p)
        assert(type(p) == "number" or type(p) == "string")
        f._texturePath = p
        return true
    end
    f.SetTexCoord = function(_, ...) f._texcoord = { ... } end
    f.SetVertexColor = function(_, r, g, b, a) f._vcolor = { r, g, b, a } end
    f.RegisterForClicks = function(_, ...) f._clicks = { ... } end
    f.SetAttribute = function(_, k, v)
        f._attrs = f._attrs or {}
        f._attrs[k] = v
    end
    f.GetAttribute = function(_, k) return f._attrs and f._attrs[k] or nil end
    f.SetMask = function(_, p) f._mask = p end
    f.CreateMaskTexture = function(self)
        local m = newObject("MaskTexture")
        self.children[#self.children + 1] = m
        return m
    end
    f.AddMaskTexture = function() end
    if type(template) == "string" and template:find("BackdropTemplate", 1, true) then
        f.SetBackdrop = function() end
        f.SetBackdropColor = function(_, r, g, b, a) f._bdColor = { r, g, b, a } end
        f.SetBackdropBorderColor = function(_, r, g, b, a) f._bdBorder = { r, g, b, a } end
    end
    f.CreateFontString = function(self)
        local fs = newObject("FontString")
        self.children[#self.children + 1] = fs
        return fs
    end
    f.CreateTexture = function(self, name, layer, template, sublevel)
        local tex = newObject("Texture")
        tex._layer, tex._sublevel = layer, sublevel or 0
        self.children[#self.children + 1] = tex
        return tex
    end
    return f
end
CreateFrame = function(kind, name, parent, template)
    local f = newObject(kind, template)
    f.name = name
    f.parent = parent
    if type(parent) == "table" and parent.children then
        parent.children[#parent.children + 1] = f
    end
    frames[#frames + 1] = f
    return f
end
C_Timer = {
    NewTicker = function(_, fn)
        local t = { fn = fn, canceled = false }
        tickers[#tickers + 1] = t
        return { Cancel = function() t.canceled = true end }
    end,
}

local function hudFrame()
    for _, f in ipairs(frames) do
        if f.name == "DungeonPreflightHudFrame" then return f end
    end
end
local function hudText()
    local parts = {}
    local hud = hudFrame()
    if not hud then return "" end
    for _, child in ipairs(hud.children) do
        if child.kind == "FontString" and type(child.text) == "string" and child.text ~= "" then
            parts[#parts + 1] = child.text
        end
    end
    return table.concat(parts, "\n")
end

-- Target marker stubs: localized slash, unit names / nameplates, marker state.
SLASH_TARGET_MARKER1 = "/tm"
local unitNames, plates, targetMarkers = {}, {}, {}
UnitExists = function(unit) return unitNames[unit] ~= nil end
UnitName = function(unit) return unitNames[unit] end
C_NamePlate = { GetNamePlates = function() return plates end }
GetRaidTargetIndex = function(unit) return targetMarkers[unit] end
-- Mirrors the client helper: picks the symbol cell only, does NOT set the
-- texture (the addon must assign UI-RaidTargetingIcons itself or it renders blank).
SetRaidTargetIconTexture = function(tex, idx) tex._raidIdx = idx end

assert(loadfile("DungeonPreflight/Round.lua"))("DungeonPreflight", ns)
assert(loadfile("DungeonPreflight/Hud.lua"))("DungeonPreflight", ns)
assert(ns.Hud and type(ns.Hud.Refresh) == "function", "Hud module exposed")
assert(registered.DungeonPreflightHud, "HUD registers with EUI Unlock Mode at load")
assert(registered.DungeonPreflightHud.group == "DungeonPreflight" and registered.DungeonPreflightHud.label == "Dungeon Preflight HUD")
assert(registered.DungeonPreflightHud.ownsPosition == true and registered.DungeonPreflightHud.noResize == true
    and registered.DungeonPreflightHud.noSpecLayout == true, "unlock element owns its position")
assert(type(editCallbacks["EditMode.Enter"]) == "function"
    and type(editCallbacks["EditMode.Exit"]) == "function", "Edit Mode fallback callbacks registered")

-- 1. Idle: nothing to show and no placement mode -> no HUD frame created.
ns.Hud.Refresh()
assert(hudFrame() == nil, "idle HUD stays hidden and uncreated")

-- 2. Preview plan: NEXT 1/n from the priced plan's first stop, no PathLab goal.
ns.SunkenTemple.lastPlan = { stops = {
    { npc = "Giver", z = 1444, x = 45.2, y = 71.1, actions = { "take The Test", "turn in Other" } },
    { npc = "Second", z = 1444, x = 10, y = 20, actions = { "take Second" } },
    { npc = "Third", z = 1444, x = 30, y = 40, actions = {} },
} }
goal = nil
ns.Hud.Refresh()
local hud = hudFrame()
assert(hud and hud.shown, "HUD shows for a preview plan")
local text = hudText()
assert(text:find("NEXT 1/3", 1, true), "preview header NEXT i/n: " .. text)
assert(text:find("Giver - Stormwind City 45.2,71.1", 1, true), "step title with zone and coords")
assert(text:find("- Take The Test", 1, true) and text:find("- Turn in Other", 1, true),
    "step actions listed as objective lines: " .. text)
assert(text:find("ETA -", 1, true), "no PathLab goal -> dash ETA")

-- Nightglass styling: rounded 9px glass card, 3px accent rail, 1px accent
-- header line, 2px progress track/fill, ETA chip, golden title, objective lines.
assert(hud.template == nil and hud._bdColor == nil, "no themed backdrop on the HUD")
local headChild, titleChild, lineTex
for _, c in ipairs(hud.children) do
    if c.kind == "FontString" and c.text == "NEXT 1/3" then headChild = c end
    if c.kind == "FontString" and type(c.text) == "string" and c.text:find("Giver - Stormwind", 1, true) then
        titleChild = c
    end
    if c.kind == "Texture" and c._layer == "BORDER" and c._h == 1 then lineTex = c end
end
assert(headChild and headChild._color and math.abs(headChild._color[1] - 0.22) < 0.001
    and math.abs(headChild._color[2] - 0.85) < 0.001, "header text uses the live EUI accent")
assert(headChild and headChild._font and headChild._font[2] == 12
    and type(headChild._font[1]) == "string" and headChild._font[1]:find("Inter-SemiBold", 1, true),
    "step header is 12px Inter SemiBold accent")
assert(titleChild and titleChild._color and math.abs(titleChild._color[1] - 1.0) < 0.001
    and math.abs(titleChild._color[2] - 0.910) < 0.001 and math.abs(titleChild._color[3] - 0.471) < 0.001,
    "step title uses the EUI tracker title gold (#FFE878)")
assert(lineTex and lineTex._rgba and math.abs(lineTex._rgba[1] - 0.22) < 0.001
    and lineTex._rgba[4] == 1, "1px accent header line under the header row")

local function findSurface(role)
    for _, c in ipairs(hud.children) do
        if c.qrSurface == role then return c end
    end
end
local function surfaceCount(role)
    local shown, total = 0, 0
    for _, c in ipairs(hud.children) do
        if c.kind == "Texture" and c.qrSurface == role then
            total = total + 1
            if c.shown then shown = shown + 1 end
        end
    end
    return shown, total
end
local bgSlices = {}
for _, c in ipairs(hud.children) do
    if c.qrSurface == "hudBg" then bgSlices[#bgSlices + 1] = c end
end
assert(#bgSlices == 9, "rounded 9-slice glass card background (9 pooled slices)")
for _, c in ipairs(bgSlices) do
    assert(c._vcolor and math.abs(c._vcolor[1] - 0.055) < 0.001
        and math.abs(c._vcolor[2] - 0.06) < 0.001
        and math.abs(c._vcolor[3] - 0.078) < 0.001
        and math.abs(c._vcolor[4] - 0.90) < 0.001,
        "rounded card slices use the Nightglass glass tint")
end
local rail = findSurface("accentRail")
local track, fill = findSurface("progressTrack"), findSurface("progressFill")
assert(rail and rail._w == 3 and rail._rgba and rail._rgba[4] == 0.95,
    "3px accent left rail spans the card")
assert(track and track._h == 2 and fill and fill._h == 2 and fill._w > 0 and fill.shown,
    "2px progress track and accent fill under the header")
assert(math.abs(fill._w - 290 / 3) < 0.01,
    "preview progress fill width = HUD_W * 1/3 (got " .. tostring(fill._w) .. ")")
local chip
for _, c in ipairs(hud.children) do
    if c.kind == "Frame" and c.shown and c._h == 18 then chip = c end
end
local chipSlices = 0
if chip then
    for _, c in ipairs(chip.children) do
        if c.qrSurface == "etaChip" and c.shown then chipSlices = chipSlices + 1 end
    end
end
assert(chip and chipSlices == 9 and chip._w > 12, "ETA sits in a rounded pill sized around its text")
print("ok   preview plan: NEXT step, title, actions, dash ETA, Nightglass glass card")

-- Round/Rect availability: 9 rounded slices when Round is available, one flat
-- plate when ns.Round.enabled = false or the TGA is missing.
assert(ns.Round and ns.Round.enabled == true, "Round module loaded and enabled")
local shown, total = surfaceCount("hudBg")
assert(shown == 9 and total == 9, "rounded bg slices drawn when Round is available")
ns.Round.enabled = false
ns.Round.Reset()
ns.Hud.Refresh()
shown, total = surfaceCount("hudBg")
assert(shown == 1 and total == 9, "single flat plate when ns.Round.enabled = false")
ns.Round.enabled = true
ns.Round.Reset()
ns.Round.available = false -- Round.lua's state when the TGA fails to load
ns.Hud.Refresh()
assert(surfaceCount("hudBg") == 1, "missing TGA falls back to one flat plate")
ns.Round.Reset()
ns.Hud.Refresh()
assert(surfaceCount("hudBg") == 9, "rounded bg slices return when the TGA loads")
print("ok   rounded 9-slice card with flat fallback")

-- 3. Active journey: STEP i/n from the facade, ETA from PathLab's goal.
api.CurrentStop = function()
    return { index = 2, total = 3, map = 1444, title = "Second", x = 0.10, y = 0.20 }
end
goal = { owner = "DungeonPreflight", state = "route", seconds = 95.4 }
ns.Hud.Refresh()
text = hudText()
assert(text:find("STEP 2/3", 1, true), "active header STEP i/n: " .. text)
assert(text:find("Second - Stormwind City 10.0,20.0", 1, true), "active stop matches the plan stop")
assert(text:find("- Take Second", 1, true), "active stop actions")
assert(text:find("ETA 1m 36s", 1, true), "PathLab ETA rounded up: " .. text)
assert(math.abs(fill._w - 290 * 2 / 3) < 0.01 and fill.shown,
    "active STEP 2/3 progress fill width = HUD_W * 2/3 (got " .. tostring(fill._w) .. ")")
assert(#tickers >= 1 and not tickers[#tickers].canceled, "1s ticker armed while the journey is live")

goal = { owner = "DungeonPreflight", state = "route", seconds = 45 }
ns.Hud.Refresh()
assert(hudText():find("ETA 45s", 1, true), "sub-minute ETA")
goal = { owner = "DungeonPreflight", state = "route", seconds = 3705 }
ns.Hud.Refresh()
assert(hudText():find("ETA 1h 1m", 1, true), "hour ETA")
goal = { owner = "DungeonPreflight", state = "planning" }
ns.Hud.Refresh()
assert(hudText():find("ETA ...", 1, true), "planning state")
goal = { owner = "DungeonPreflight", state = "arrived", seconds = 0 }
ns.Hud.Refresh()
assert(hudText():find("arrived", 1, true), "arrived state")
goal = { owner = "DungeonPreflight", state = "noway" }
ns.Hud.Refresh()
assert(hudText():find("no route", 1, true), "noway state")
goal = { owner = "AnotherAddon", state = "route", seconds = 30 }
ns.Hud.Refresh()
assert(hudText():find("ETA -", 1, true) and not hudText():find("ETA 30s", 1, true),
    "a foreign PathLab goal is not this step's ETA")
print("ok   active journey: STEP i/n and PathLab ETA states")

-- The ticker's callback refreshes a visible HUD (ETA ticks down each second).
goal = { owner = "DungeonPreflight", state = "route", seconds = 60 }
ns.Hud.Refresh()
local liveTicker = tickers[#tickers]
goal.seconds = 58.2
liveTicker.fn()
assert(hudText():find("ETA 59s", 1, true), "ticker refresh updates the ETA")
print("ok   ticker keeps the ETA current")

-- 4. PathLab absent: step still shown, ETA dashed.
local realPathlab = ns.Nav.PathLab
ns.Nav.PathLab = function() return nil end
ns.Hud.Refresh()
assert(hudText():find("STEP 2/3", 1, true) and hudText():find("ETA -", 1, true), "no PathLab -> dash ETA")
ns.Nav.PathLab = realPathlab

-- 5. Pricing / empty states.
ns.SunkenTemple.lastPlan = nil
ns.SunkenTemple.pricing = { mode = "estimate", done = 0, total = 3 }
api.CurrentStop = function() return nil, "none" end
ns.Hud.Refresh()
text = hudText()
assert(hud.shown and text:find("Planning route...", 1, true) and text:find("DUNGEONPREFLIGHT", 1, true),
    "pricing placeholder shown")
assert(fill._w == 0 and not fill.shown, "progress fill zeroed while planning")
ns.SunkenTemple.pricing = nil
ns.Hud.Refresh()
assert(not hud.shown, "empty state hides the HUD")
assert(tickers[#tickers].canceled, "ticker cancelled when the HUD hides")
local canceledBefore = 0
for _, t in ipairs(tickers) do if t.canceled then canceledBefore = canceledBefore + 1 end end
assert(canceledBefore >= 1, "no ticker left running")
print("ok   pricing placeholder, empty hide, ticker cancel")

-- 6. Header icon buttons: EUI micromenu icons; Map expands the HUD with the
-- zoomed world map (player + goal in view) instead of opening the panel;
-- Panel opens the main DungeonPreflight panel.
Enum = { UIMapType = { World = 0, Continent = 1, Zone = 2 } }
C_Map = {
    GetMapInfo = function(id)
        if id == 1444 then return { mapID = 1444, name = "Stormwind City", mapType = 2, parentMapID = 1450 } end
        if id == 1450 then return { mapID = 1450, name = "Eastern Kingdoms", mapType = 1, parentMapID = 1451 } end
        if id == 1451 then return { mapID = 1451, name = "Azeroth", mapType = 0, parentMapID = 0 } end
    end,
    GetMapRectOnMap = function(id, top)
        if id == 1444 and top == 1451 then return 0.30, 0.34, 0.40, 0.48 end
        return nil
    end,
    GetMapArtLayers = function()
        return { { layerWidth = 1000, layerHeight = 500, tileWidth = 250, tileHeight = 250 } }
    end,
    GetMapArtLayerTextures = function() return { 11, 12, 13, 14, 15, 16, 17, 18 } end,
}
ns.PlayerSpot = function() return { z = 1444, x = 30, y = 60 } end

ns.SunkenTemple.lastPlan = { stops = { { npc = "Giver", z = 1444, x = 45.2, y = 71.1 } } }
ns.Hud.Refresh()
local mapBtn, panelBtn
for _, f in ipairs(frames) do
    if f.kind == "Button" and f.qrText == "Map" then mapBtn = f end
    if f.kind == "Button" and f.qrText == "Panel" then panelBtn = f end
end
assert(mapBtn and panelBtn, "Map and Panel icon buttons exist on the HUD")
assert(mapBtn.icon and mapBtn.icon._texturePath:find("micromenu\\menu%-map%.png"),
    "Map button uses EUI's map icon")
assert(panelBtn.icon and panelBtn.icon._texturePath:find("micromenu\\menu%-quests%.png"),
    "Panel button uses EUI's quests icon")
assert(mapBtn.qrPlate and mapBtn.qrPlate.qrPlate == true and #mapBtn._qrPlateSlices == 9,
    "idle icon tile uses a rounded 9-slice plate with the EUI qrPlate keep key")
assert(mapBtn.qrPlate._vcolor and math.abs(mapBtn.qrPlate._vcolor[1] - 1) < 0.001
    and math.abs(mapBtn.qrPlate._vcolor[4] - 0.055) < 0.001,
    "idle icon button plate is white 0.055 glass")
-- Top edge pinned: expand/shrink changes only the height (grows downwards).
DungeonPreflightDB.hudPos = { "TOP", "TOP", 12, -150 }
ns.Hud.Refresh()
local anchorBefore = { hud._point[1], hud._point[3], hud._point[4], hud._point[5] }
local hCollapsed = hud._h
mapBtn.scripts.OnClick(mapBtn)
assert(hud._h > hCollapsed + 150, "Map button expands the HUD with the map")
assert(hud._point[1] == "TOP" and hud._point[3] == "TOP" and hud._point[4] == anchorBefore[3]
    and hud._point[5] == anchorBefore[4],
    "expanded map keeps the TOP anchor so the HUD grows downwards")
local area
for _, c in ipairs(hud.children) do
    if c.kind == "Frame" and c._w == 274 and c._h == 170 then area = c end
end
local inset, insetSlices, borderSlices = nil, 0, 0
for _, c in ipairs(hud.children) do
    if c.kind == "Frame" and c.shown and c._w == 280 and c._h == 176 then
        inset = c
        for _, t in ipairs(c.children) do
            if t.qrSurface == "mapInset" then insetSlices = insetSlices + 1 end
            if t.qrSurface == "mapBorder" then borderSlices = borderSlices + 1 end
        end
    end
end
assert(inset and insetSlices == 9 and borderSlices == 9,
    "rounded map inset and accent border plate drawn behind the map")
assert(math.abs(rail._h - hud._h) < 0.01, "accent rail follows the expanded HUD height")
assert(area and area.shown, "inline map area shown inside the HUD")
local tiles, accentDot, whiteDot, goalHalo, playerGlow = 0, nil, nil, nil, nil
for _, c in ipairs(area.children) do
    if c.kind == "Texture" and c._layer == "ARTWORK" and type(c._texturePath) == "number" and c.shown then
        tiles = tiles + 1
    end
    if c.kind == "Texture" and c._rgba and c.shown then
        if math.abs(c._rgba[1] - 0.22) < 0.001 and math.abs(c._rgba[2] - 0.85) < 0.001 and c._rgba[4] == 1 then
            accentDot = c
        end
        if c._rgba[1] == 1 and c._rgba[2] == 1 and c._rgba[3] == 1 and c._rgba[4] == 1 then whiteDot = c end
        if math.abs(c._rgba[1] - 0.22) < 0.001 and c._rgba[4] < 0.7 then goalHalo = c end
        if c._rgba[1] == 1 and c._rgba[4] < 0.3 then playerGlow = c end
    end
end
assert(tiles >= 1, "map art tiles drawn on the expanded HUD")
assert(accentDot and whiteDot, "goal (accent) and player (white) dots drawn")
assert(goalHalo and playerGlow, "goal halo and player glow discs drawn")
local haloBefore = goalHalo._rgba[4]
liveTicker.fn()
assert(goalHalo._rgba[4] ~= haloBefore, "1s ticker pulses the goal halo alpha")
for _, d in ipairs({ accentDot, whiteDot }) do
    local px, py = d._point[4], -d._point[5]
    assert(type(px) == "number" and type(py) == "number" and px >= 0 and px <= 274 and py >= 0 and py <= 170,
        "both markers are inside the map view")
end
assert(mapBtn.qrPlate._vcolor and mapBtn.qrPlate._vcolor[1] > 0.055 + 0.22 * 0.20
    and mapBtn.qrPlate._vcolor[4] == 0.80,
    "expanded map button plate is accent-lit")
mapBtn.scripts.OnClick(mapBtn)
assert(hud._h == hCollapsed, "Map button collapses the HUD back")
assert(hud._point[1] == "TOP" and hud._point[5] == anchorBefore[4],
    "collapsed map keeps the TOP anchor (shrinks upwards from the bottom)")
assert(not area.shown, "inline map hidden when collapsed")
panelBtn.scripts.OnClick(panelBtn)
assert(panelOpens == 1, "Panel button opens the main DungeonPreflight panel")
print("ok   Map icon expands the zoomed inline map; Panel icon opens the panel")

-- 6b. Target marker button: a secure /tm macro that tags the current step's
-- quest NPC with the Star target marker (current target / nameplate match),
-- right-click clears it.
local function findQr(qr)
    for _, f in ipairs(frames) do
        if f.kind == "Button" and f.qrText == qr then return f end
    end
    return nil
end
local mark = findQr("Mark")
assert(mark, "Mark icon button exists on the HUD")
assert(type(mark.template) == "string" and mark.template:find("SecureActionButtonTemplate", 1, true),
    "Mark button is a SecureActionButtonTemplate (secure /tm macro click)")
assert(mark._attrs and mark._attrs.type == "macro" and mark._attrs.useOnKeyDown == true,
    "Mark button is a macro button firing once on key down")
assert(mark.icon and mark.icon._raidIdx == 1, "Mark button picks the Star raid-target symbol cell")
assert(mark.icon and mark.icon._texturePath == "Interface\\TargetingFrame\\UI-RaidTargetingIcons",
    "Mark button assigns the raid-target sheet texture before the symbol cell (not blank)")
assert(#(mark._clicks or {}) >= 1, "Mark button registers secure clicks")
local savedPlanMark = ns.SunkenTemple.lastPlan
api.CurrentStop = function() return nil, "none" end
ns.SunkenTemple.lastPlan = { stops = {
    { npc = "Giver", z = 1444, x = 45.2, y = 71.1, actions = { "take X" } },
} }
unitNames, plates, targetMarkers = { target = "Somebody" }, {}, {}
ns.Hud.Refresh()
assert(mark.shown, "Mark button shows for a step with an NPC")
assert(mark._attrs.macrotext1 == "/tm [@target,exists] !1",
    "no matching unit -> marks the current target (got " .. tostring(mark._attrs.macrotext1) .. ")")
assert(mark._attrs.macrotext2 == "/tm [@target,exists] 0", "right-click clears the target marker")
plates = { { namePlateUnitToken = "nameplate2" }, { namePlateUnitToken = "nameplate5" } }
unitNames.nameplate2 = "Guard"
unitNames.nameplate5 = "Giver"
ns.Hud.Refresh()
assert(mark._attrs.macrotext1 == "/tm [@nameplate5,exists] !1 [@target,exists] !1",
    "nameplate matching the step NPC is marked by unit, target as fallback (got "
    .. tostring(mark._attrs.macrotext1) .. ")")
assert(mark._attrs.macrotext2 == "/tm [@nameplate5,exists] 0 [@target,exists] 0",
    "right-click clears the same unit, target as fallback")
assert(type(mark.tipText) == "string" and mark.tipText:find("Giver", 1, true),
    "tooltip names the quest NPC being tagged")
unitNames.target = "Giver"
ns.Hud.Refresh()
assert(mark._attrs.macrotext1 == "/tm [@target,exists] !1",
    "a current target that is the quest NPC is marked as target")
unitNames.target = "Somebody"
targetMarkers = { nameplate5 = 1 }
ns.Hud.Refresh()
assert(mark.qrPlate._vcolor and mark.qrPlate._vcolor[1] > 0.055 + 0.22 * 0.20,
    "Mark button plate is accent-lit when the NPC already wears the Star marker")
targetMarkers = {}
unitNames, plates = {}, {}
ns.SunkenTemple.lastPlan = savedPlanMark
ns.Hud.Refresh()
print("ok   Mark icon tags the quest NPC with a Star target marker (/tm secure macro)")

-- 7. EUI Unlock Mode: savePos/loadPos/clearPos round-trip through DungeonPreflightDB.
local elem = registered.DungeonPreflightHud
assert(elem.getFrame() == hud, "getFrame returns the HUD frame")
local w, h = elem.getSize()
assert(type(w) == "number" and w == 290 and type(h) == "number" and h > 40, "getSize reports the HUD size")
local hNow = hud._h
local UPARENT_HALF_H = 400 -- fake UIParent height 800
-- EUI hands CENTER/CENTER; the HUD stores a TOP anchor relative to UIParent's
-- TOP: y = (center - UIParent center) + h/2 - UIParentHeight/2, because the
-- SETPOINT offset is measured from UIParent's TOP edge, not its centre.
elem.savePos("DungeonPreflightHud", "CENTER", "CENTER", 120, -40)
local topY = -40 + hNow / 2 - UPARENT_HALF_H
assert(topY < 0, "a mid-screen HUD saves a negative TOP offset (not clamped to the top edge)")
assert(DungeonPreflightDB.hudPos[1] == "TOP" and DungeonPreflightDB.hudPos[2] == "TOP"
    and DungeonPreflightDB.hudPos[3] == 120 and DungeonPreflightDB.hudPos[4] == topY,
    "savePos converts the center to a TOP anchor in DungeonPreflightDB")
assert(hud._point and hud._point[1] == "TOP" and hud._point[2] == UIParent
    and hud._point[3] == "TOP" and hud._point[4] == 120 and hud._point[5] == topY,
    "savePos applied the TOP anchor to the HUD frame")
local pos = elem.loadPos("DungeonPreflightHud")
assert(pos.point == "TOP" and pos.relPoint == "TOP" and pos.x == 120 and pos.y == topY,
    "loadPos round-trips the TOP anchor")
-- savePos prefers the live frame geometry when present: frame centre (620, 260)
-- on an 800-tall screen must give the same TOP offset formula.
hud._cx, hud._cy = 620, 260
elem.savePos("DungeonPreflightHud", "CENTER", "CENTER", 0, 0)
local liveY = (260 - 400) + hud._h / 2 - UPARENT_HALF_H
assert(DungeonPreflightDB.hudPos[3] == 120 and DungeonPreflightDB.hudPos[4] == liveY,
    "savePos derives the TOP offset from the live frame centre minus UIParent half-height")
hud._cx, hud._cy = nil, nil
DungeonPreflightDB.hudPos = { "TOP", "TOP", 120, topY }
elem.clearPos("DungeonPreflightHud")
assert(DungeonPreflightDB.hudPos == nil, "clearPos removes the saved anchor")
assert(hud._point[1] == "TOP" and hud._point[2] == UIParent and hud._point[3] == "TOP",
    "clearPos returns the HUD to the default anchor")
print("ok   EUI unlock element position persistence")

-- Unlock Mode session: HUD is shown placeable with a placeholder when empty,
-- and a discarded session restores the pre-session anchor.
ns.SunkenTemple.lastPlan = nil
ns.SunkenTemple.pricing = nil
DungeonPreflightDB.hudPos = { "CENTER", "CENTER", 11, -22 }
euiUnlock = true
unlockListener(true)
assert(hud.shown, "HUD visible during Unlock Mode even with no plan")
text = hudText()
assert(text:find("Dungeon Preflight HUD", 1, true), "placeholder text in placement mode")
elem.savePos("DungeonPreflightHud", "CENTER", "CENTER", 77, 88)
assert(DungeonPreflightDB.hudPos[3] == 77, "drag during unlock saved")
unlockListener(false, "discard")
assert(DungeonPreflightDB.hudPos[3] == 11 and DungeonPreflightDB.hudPos[4] == -22, "discard restored the anchor")
euiUnlock = false
unlockListener(false, "save")
ns.Hud.Refresh()
assert(not hud.shown, "HUD hides again after unlock with no plan")
print("ok   EUI Unlock Mode session show/restore")

-- 8. Default Edit Mode fallback: drag placement without EUI unlock.
DungeonPreflightDB.hudPos = nil
editCallbacks["EditMode.Enter"]()
assert(hud.shown and hudText():find("Dungeon Preflight HUD", 1, true), "Edit Mode shows the placeable HUD")
hud.scripts.OnDragStart(hud)
assert(hud.moving, "drag starts in Edit Mode")
hud._cx, hud._cy = 620, 440
hud.scripts.OnDragStop(hud)
assert(not hud.moving, "drag stops")
assert(DungeonPreflightDB.hudPos and DungeonPreflightDB.hudPos[1] == "TOP" and DungeonPreflightDB.hudPos[2] == "TOP",
    "Edit Mode drag saved a TOP anchor")
assert(DungeonPreflightDB.hudPos[3] == 120
    and DungeonPreflightDB.hudPos[4] == 40 + hud._h / 2 - UPARENT_HALF_H,
    "Edit Mode drag saved the top-edge offset (center + height/2 - UIParent height/2)")
editCallbacks["EditMode.Exit"]()
assert(not hud.shown, "Edit Mode exit hides the empty HUD")
print("ok   Edit Mode fallback drag placement")

-- 8b. Legacy saved CENTER/CENTER anchor migrates to a TOP anchor (persisted).
DungeonPreflightDB.hudPos = { "CENTER", "CENTER", 30, 60 }
elem.applyPos()  -- EUI calls applyPosition at login
assert(DungeonPreflightDB.hudPos[1] == "TOP" and DungeonPreflightDB.hudPos[2] == "TOP",
    "legacy CENTER anchor migrated to TOP in the DB")
assert(DungeonPreflightDB.hudPos[3] == 30
    and DungeonPreflightDB.hudPos[4] == 60 + hud._h / 2 - UPARENT_HALF_H,
    "migrated anchor keeps the top edge where the center was")
print("ok   legacy CENTER anchor migrates to TOP (grows downwards)")

-- 8c. Reload regression: a saved TOP anchor must be re-applied verbatim by
-- place()/applyPos and stay off the top edge (not clamped there). This is the
-- 0.8.58-0.8.81 reload bug: the saved y was half a screen too high (+UH/2),
-- so SetClampedToScreen pinned the HUD to the top edge after every /reload.
DungeonPreflightDB.hudPos = nil
hud._cx, hud._cy = 640, 200                    -- where the cached TOP offset came from
elem.savePos("DungeonPreflightHud", "CENTER", "CENTER", 140, -200)
local savedY = DungeonPreflightDB.hudPos[4]
assert(savedY == (200 - 400) + hud._h / 2 - UPARENT_HALF_H,
    "saved TOP offset matches the frame's live top against UIParent's TOP")
assert(savedY < 0, "saved TOP offset is negative for a mid/lower-screen HUD")
-- /reload: fresh apply via EUI applyPosition -> place() re-reads the saved anchor.
elem.applyPos()
assert(hud._point[1] == "TOP" and hud._point[2] == UIParent and hud._point[3] == "TOP"
    and hud._point[4] == 140 and hud._point[5] == savedY,
    "after reload the HUD is re-anchored at the saved TOP offset, not the top edge")
hud._cx, hud._cy = nil, nil
print("ok   saved TOP anchor survives reload off the top edge")

-- 8d. A TOP/TOP anchor already corrupted by 0.8.58-0.8.81 (y > 0) is repaired
-- on load: subtract UIParent half-height and persist, so the HUD returns to
-- where it was placed instead of snapping to the top edge.
DungeonPreflightDB.hudPos = { "TOP", "TOP", 50, 240 }
elem.applyPos()
assert(DungeonPreflightDB.hudPos[1] == "TOP" and DungeonPreflightDB.hudPos[4] == 240 - UPARENT_HALF_H,
    "corrupt positive TOP offset repaired by subtracting UIParent half-height")
assert(hud._point[5] == 240 - UPARENT_HALF_H, "repaired anchor applied to the HUD frame")
DungeonPreflightDB.hudPos = { "TOP", "TOP", 0, 0 }
elem.applyPos()
assert(DungeonPreflightDB.hudPos[4] == 0, "a zero TOP offset (HUD at the top edge) is left alone")
print("ok   corrupt positive TOP offset repaired on load")

-- 9. Nav events refresh the HUD (Subscribe callback wired).
goal = { owner = "DungeonPreflight", state = "route", seconds = 30 }
api.CurrentStop = function()
    return { index = 1, total = 1, map = 1444, title = "Giver", x = 0.45, y = 0.71 }
end
ns.SunkenTemple.lastPlan = { stops = { { npc = "Giver", z = 1444, x = 45.2, y = 71.1 } } }
ns.Hud.Refresh()
assert(#subs == 1, "subscribed once to the routing facade")
subs[1]({ advanced = true })
assert(hudText():find("STEP 1/1", 1, true), "facade event refreshes the HUD")
assert(not unsubbed, "subscription stays live")
print("ok   routing facade events refresh the HUD")

-- 10. First objective reads louder: white first line, dim rest.
goal = { owner = "DungeonPreflight", state = "route", seconds = 30 }
api.CurrentStop = function()
    return { index = 1, total = 1, map = 1444, title = "Giver", x = 0.45, y = 0.71 }
end
ns.SunkenTemple.lastPlan = { stops = {
    { npc = "Giver", z = 1444, x = 45.2, y = 71.1, actions = { "take The Test", "turn in Other" } },
} }
ns.Hud.Refresh()
local function fsByText(wanted)
    for _, fs in ipairs(fontStrings) do
        if fs.text == wanted then return fs end
    end
end
local firstFs = fsByText("- Take The Test")
local restFs = fsByText("- Turn in Other")
assert(firstFs and firstFs._color and math.abs(firstFs._color[1] - 1.0) < 0.01
    and math.abs(firstFs._color[2] - 1.0) < 0.01 and math.abs(firstFs._color[3] - 1.0) < 0.01,
    "first objective painted white")
assert(restFs and restFs._color and math.abs(restFs._color[1] - 0.8) < 0.01
    and math.abs(restFs._color[2] - 0.8) < 0.01 and math.abs(restFs._color[3] - 0.8) < 0.01,
    "later objectives stay dim")
print("ok   first objective emphasised, later objectives dim")

print("hud: all assertions passed")
