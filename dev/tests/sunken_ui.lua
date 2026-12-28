-- Panel contract: backdrop window, buttons, DungeonJournal header button,
-- route/completed rendering and the single continent map, against a fake
-- frame API plus EllesmereUI Skinning and C_Map stubs.
-- ColorMixin stub: U.gradient prefers ColorMixin objects (retail SetGradient).
function CreateColor(r, g, b, a)
    return { r = r or 1, g = g or 1, b = b or 1, a = a or 1 }
end

-- Nightglass accent token: the panel is self-styled (no EUI colour lookup).
local AR, AG, AB = 111 / 255, 220 / 255, 240 / 255
-- Tracking is emulated with hair spaces (U+200A); compare plain text.
local function plain(t)
    if type(t) ~= "string" then return t end
    return (t:gsub("\226\128\138", ""))
end

local ns = { SunkenTemple = {} }
local calls = {}
for _, name in ipairs({ "Begin", "Send", "Cancel", "ReplanAndGo" }) do
    ns.SunkenTemple[name] = function(...) calls[#calls + 1] = { name, ... } end
end
ns.SunkenTemple.currentDungeon = "Sunken Temple"
ns.SunkenTemple.DungeonName = function() return ns.SunkenTemple.currentDungeon end
ns.SunkenTemple.DungeonList = function() return { "Blackrock Depths", "Deadmines", "Sunken Temple" } end
ns.SunkenTemple.SetDungeon = function(name)
    calls[#calls + 1] = { "SetDungeon", name }
    ns.SunkenTemple.currentDungeon = name
    ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions, ns.SunkenTemple.lastForecast = nil, nil, nil
    return true
end
ns.Clear = function() calls[#calls + 1] = { "Clear" } end
ns.ZoneName = function(z)
    return ({ [1444] = "Stormwind City", [1425] = "The Hinterlands" })[z] or ("Zone " .. tostring(z))
end
ns.fmtTime = function(s)
    local m = math.floor(s / 60)
    return string.format("%dm%02ds", m, math.floor(s - m * 60 + 0.5))
end
ns.ZoneName = function(z)
    return ({ [1444] = "Stormwind City", [1425] = "The Hinterlands", [1446] = "Tanaris" })[z]
        or ("Zone " .. tostring(z))
end
ns.printed = {}
ns.Print = function(fmt, ...)
    local msg = fmt
    if select("#", ...) > 0 then msg = string.format(fmt, ...) end
    ns.printed[#ns.printed + 1] = tostring(msg)
end

-- EllesmereUI Skinning API stub: records every primitive call so the test
-- proves the panel registers and paints through S, in the live accent.
local skinCalls, fontCalls, skinnedButtons = {}, {}, {}
local looksChangedCb
local S = {
    apiVersion = 4,
    Shell = function() skinCalls[#skinCalls + 1] = "Shell" end,
    Panel = function() skinCalls[#skinCalls + 1] = "Panel" end,
    Button = function(b, keepKeys)
        skinCalls[#skinCalls + 1] = "Button"
        if b then skinnedButtons[#skinnedButtons + 1] = { button = b, keep = keepKeys } end
    end,
    CloseButton = function() skinCalls[#skinCalls + 1] = "CloseButton" end,
    Font = function(fs, r, g, b)
        skinCalls[#skinCalls + 1] = "Font"
        fontCalls[#fontCalls + 1] = { fs = fs, r = r, g = g, b = b }
    end,
    GetAccentColor = function() return 0.22, 0.85, 0.97 end,
    GetPanelColor = function() return 0.09, 0.09, 0.11, 0.92 end,
    GetFont = function() return "Interface\\AddOns\\EllesmereUI\\Media\\font.ttf", "" end,
    OnLooksChanged = function(fn)
        skinCalls[#skinCalls + 1] = "OnLooksChanged"
        looksChangedCb = fn
    end,
    IsEnabled = function() return true end,
}
EllesmereUI = {
    RegisterSkin = function(name, fn)
        skinCalls[#skinCalls + 1] = "RegisterSkin:" .. name
        fn(S)
    end,
    GetAccentColor = S.GetAccentColor,
}

-- Mirrors EllesmereUI's restrip: every direct texture on a skinned button it
-- was not told to keep gets alpha 0 (this is what erased our accent plates).
local function euiRestrip()
    for _, entry in ipairs(skinnedButtons) do
        local b = entry.button
        local keep = {}
        for _, k in ipairs(entry.keep or {}) do
            local r = b[k]
            if r then keep[r] = true end
        end
        for _, c in ipairs(b.children or {}) do
            if c.kind == "Texture" and not keep[c] then c._alpha = 0 end
        end
    end
end

-- C_Map stub: two continents under one world, zone rects on the continent,
-- and one art layer of 8 tiles for the continent map.
Enum = { UIMapType = { World = 0, Continent = 1, Zone = 2, Dungeon = 3 } }
local mapInfos = {
    [1444] = { mapID = 1444, name = "Stormwind City", mapType = 2, parentMapID = 1450 },
    [1425] = { mapID = 1425, name = "The Hinterlands", mapType = 2, parentMapID = 1450 },
    [1446] = { mapID = 1446, name = "Tanaris", mapType = 2, parentMapID = 1452 },
    [1450] = { mapID = 1450, name = "Eastern Kingdoms", mapType = 1, parentMapID = 1451 },
    [1452] = { mapID = 1452, name = "Kalimdor", mapType = 1, parentMapID = 1451 },
    [1451] = { mapID = 1451, name = "Azeroth", mapType = 0, parentMapID = 0 },
}
local mapRects = { -- rects on the zone's own continent
    [1444] = { 0.08, 0.24, 0.28, 0.50 },
    [1425] = { 0.52, 0.70, 0.04, 0.24 },
    [1446] = { 0.45, 0.60, 0.30, 0.45 },
}
local worldRects = { -- direct rects on the world map; 1446 deliberately absent
    [1444] = { 0.30, 0.34, 0.40, 0.48 }, -- on Azeroth
    [1425] = { 0.42, 0.47, 0.30, 0.38 },
    [1450] = { 0.28, 0.50, 0.25, 0.55 }, -- Eastern Kingdoms on Azeroth
    [1452] = { 0.08, 0.20, 0.50, 0.72 }, -- Kalimdor on Azeroth
}
C_Map = {
    GetMapInfo = function(id) return mapInfos[id] end,
    GetMapRectOnMap = function(id, top)
        local r
        if top == 1451 then r = worldRects[id]
        elseif top == 1450 or top == 1452 then r = mapRects[id]
        else r = mapRects[id] or worldRects[id] end
        if r then return r[1], r[2], r[3], r[4] end
        return nil
    end,
    GetMapArtLayers = function()
        return { { layerWidth = 1000, layerHeight = 500, tileWidth = 250, tileHeight = 250 } }
    end,
    GetMapArtLayerTextures = function() return { 11, 12, 13, 14, 15, 16, 17, 18 } end,
}
DungeonPreflightDB = {}
UIParent = {}
UISpecialFrames = {}

local frames, fontStrings, textureCount, setTextureCount, maskCount = {}, {}, 0, 0, 0
local atlasSets, stringSetCount, hearthSets, markerSets = 0, 0, 0, 0
local maskEnabled, failTileTextureID = true, nil
-- Pooled textures are reset to rotation 0; in Lua 0 is truthy, so rotation
-- checks must compare the number rather than test obj._rot.
local function hasRot(obj)
    return type(obj._rot) == "number" and math.abs(obj._rot) > 1e-12
end
local tickers = {}
local cursorX, cursorY = 100, 100
local fakeTime = 100
local facingStub = nil
local ctrlDown = false
mouseDown = false
IsControlKeyDown = function() return ctrlDown end
-- Accurate client probe: true while the button is held, false after release.
IsMouseButtonDown = function(button)
    if button == nil or button == "LeftButton" then return mouseDown end
    return false
end
GetPlayerFacing = function() return facingStub end
issecretvalue = function(v) return v == 999 end
GetCursorPosition = function() return cursorX, cursorY end
GetTime = function() return fakeTime end
-- C_Timer stub: NewTicker captures every ticker so the test can run one tick
-- by hand and check cancellation; After is a no-op to keep DJ retry quiet.
C_Timer = {
    NewTicker = function(interval, fn)
        local t = { fn = fn, interval = interval, cancelled = false, cancelCount = 0 }
        t.Cancel = function(self)
            self.cancelled = true
            self.cancelCount = self.cancelCount + 1
        end
        tickers[#tickers + 1] = t
        return t
    end,
    After = function() end,
}
-- GameTooltip stub: records ownership, title and lines so the map hover
-- contract can assert both content and owner arbitration.
GameTooltip = {
    owner = nil, anchor = nil, title = nil, lines = {}, lineColors = {}, shown = false,
    showCount = 0, ownerLog = {}, showLog = {},
    ClearLines = function(self)
        self.title = nil
        self.lines = {}
        self.titleColor = nil
        self.lineColors = {}
    end,
    SetOwner = function(self, owner, anchor)
        self.owner = owner
        self.anchor = anchor
        self.ownerLog[#self.ownerLog + 1] = owner
    end,
    GetOwner = function(self) return self.owner end,
    SetText = function(self, text, r, g, b)
        self.title = text
        self.titleColor = { r, g, b }
    end,
    AddLine = function(self, text, r, g, b, wrap)
        self.lines[#self.lines + 1] = text
        self.lineColors[#self.lines] = { r, g, b, wrap }
    end,
    Show = function(self)
        self.shown = true
        self.showCount = self.showCount + 1
        self.showLog[#self.showLog + 1] = self.title
    end,
    Hide = function(self)
        self.shown = false
        -- Real GameTooltip:Hide() hides the frame but retains the last owner;
        -- hover arbitration must check visibility before treating it as foreign.
    end,
    IsShown = function(self) return self.shown end,
}
C_Texture = { GetAtlasInfo = function(name)
    if type(name) == "string" then return { width = 16, height = 16 } end
end }
ForeverCore = { Art = { Marker = function(n)
    if type(n) == "number" and n >= 1 and n <= 25 then
        return "Interface\\AddOns\\ForeverCore\\Marker"
    end
end } }
local function newObject(kind, template)
    local f = { kind = kind, template = template, scripts = {}, children = {}, shown = false }
    f.SetSize = function(_, w, h) f._w, f._h = w, h end
    f.SetWidth = function(_, w) f._w = w end
    f.SetHeight = function(_, h) f._h = h end
    f.SetPoint = function(_, ...)
        f._point = { ... }
        f._pointCount = (f._pointCount or 0) + 1
    end
    f.GetPoint = function() return "CENTER", nil, nil, 3, 44 end
    f.GetParent = function() return f.parent end
    f.GetFrameLevel = function() return f._level or 1 end
    f.SetFrameLevel = function(_, l) f._level = l end
    f.SetParent = function(_, p) f.parent = p end
    f.ClearAllPoints = function() f._point = nil; f._pointCount = 0 end
    f.SetFrameStrata = function() end
    f.EnableMouse = function() end
    f.SetMovable = function() end
    f.RegisterForDrag = function() end
    f.SetScript = function(_, name, fn)
        if f.kind == "Frame" and (name == "OnDoubleClick" or name == "OnEscapePressed") then
            error("script type not supported by this object")
        end
        f.scripts[name] = fn
    end
    f.GetScript = function(_, name) return f.scripts[name] end
    f.HookScript = function(_, name, fn)
        local orig = f.scripts[name]
        f.scripts[name] = function(...)
            local a, b, c, d
            if orig then a, b, c, d = orig(...) end
            fn(...)
            return a, b, c, d
        end
    end
    f.RegisterEvent = function() end
    f.StartMoving = function() end
    f.StopMovingOrSizing = function() end
    f.SetJustifyH = function(_, value) f._justify = value end
    f.SetSpacing = function(_, value) f._spacing = value end
    f.SetFont = function(_, path, size) f._font = path; f._fontSize = size end
    f.SetWordWrap = function(_, enabled) f._wordWrap = enabled end
    f.SetMaxLines = function(_, n) f._maxLines = n end
    f.SetNonSpaceWrap = function() end
    f.SetTextColor = function(_, r, g, b, a) f._color = { r, g, b, a } end
    f.SetVertexColor = function(_, r, g, b, a) f._vcolor = { r, g, b, a } end
    f.SetGradient = function(_, dir, c1r, c1g, c1b, c1a, c2r, c2g, c2b, c2a)
        if type(c1r) == "table" then
            local a, b = c1r, c1g
            f._gradient = { dir, a.r or 1, a.g or 1, a.b or 1, a.a or 1,
                b.r or 1, b.g or 1, b.b or 1, b.a or 1 }
        else
            f._gradient = { dir, c1r or 1, c1g or 1, c1b or 1, c1a or 1,
                c2r or 1, c2g or 1, c2b or 1, c2a or 1 }
        end
    end
    f.SetAlpha = function(_, a) f._alpha = a end
    f.SetRotation = function(_, rad) f._rot = rad end
    f.SetDrawLayer = function(_, layer, sublevel)
        f._drawLayer, f._drawSublevel = layer, sublevel or 0
    end
    f.SetClipChildren = function(_, enabled) f._clipChildren = enabled end
    f.SetAllPoints = function() end
    f.SetColorTexture = function(_, r, g, b, a)
        textureCount = textureCount + 1
        assert(type(r) == "number" and type(g) == "number" and type(b) == "number")
        f._rgba = { r, g, b, a or 1 }
        f._atlas, f._texturePath = nil, nil
    end
    f.SetTexCoord = function(_, l, r, t, b) f._texCoord = { l, r, t, b } end
    f.SetTexture = function(_, fileID)
        assert(type(fileID) == "number" or type(fileID) == "string")
        if failTileTextureID ~= nil and fileID == failTileTextureID then
            return false
        end
        f._texturePath = fileID
        f._atlas, f._rgba = nil, nil
        if type(fileID) == "string" then
            stringSetCount = stringSetCount + 1
            if fileID:find("INV_Misc_Rune", 1, true) then hearthSets = hearthSets + 1 end
            if fileID:find("Marker", 1, true) then markerSets = markerSets + 1 end
        else
            setTextureCount = setTextureCount + 1
        end
        return true
    end
    f.SetAtlas = function(_, name)
        assert(type(name) == "string")
        atlasSets = atlasSets + 1
        f._atlas = name
        f._texturePath, f._rgba = nil, nil
    end
    f.SetMask = function(_, path)
        assert(type(path) == "string")
        if not maskEnabled then error("mask unsupported in this fake") end
        maskCount = maskCount + 1
        f._mask = path
        return true
    end
    f.CreateMaskTexture = function(self)
        if not maskEnabled then return nil end
        local m = newObject("MaskTexture")
        if self.children then self.children[#self.children + 1] = m end
        return m
    end
    f.AddMaskTexture = function(_, mask)
        if not maskEnabled then return false end
        if mask then f._maskObject = mask end
        maskCount = maskCount + 1
        return true
    end
    f.SetScrollChild = function() end
    f.SetVerticalScroll = function(self, v) self._qrV = v end
    f.GetVerticalScroll = function(self) return self._qrV or 0 end
    f.GetVerticalScrollRange = function(self) return self._qrRange or 0 end
    f.GetTop = function(self) return self._qrTop or 100 end
    f.GetBottom = function(self) return self._qrBottom or -340 end
    f.GetNumChildren = function() return #f.children end
    f.GetChild = function(_, i) return f.children[i] end
    f.Show = function() f.shown = true end
    f.Hide = function() f.shown = false end
    f.IsShown = function() return f.shown end
    f.SetText = function(_, text)
        f.text = text
        if kind == "FontString" then
            local seen = false
            for _, fs in ipairs(fontStrings) do if fs == f then seen = true break end end
            if not seen then fontStrings[#fontStrings + 1] = f end
        end
    end
    f.GetText = function() return f.text end
    if template == "BackdropTemplate" then
        f.SetBackdrop = function(_, t) f._bdEdge = t and t.edgeSize or nil end
        f.SetBackdropColor = function(_, r, g, b, a)
            assert(type(r) == "number" and type(g) == "number" and type(b) == "number")
            f._bdColor = { r, g, b, a }
        end
        f.SetBackdropBorderColor = function(_, r, g, b, a)
            assert(type(r) == "number" and type(g) == "number" and type(b) == "number")
            f._bdBorder = { r, g, b, a }
        end
    end
    f.CreateFontString = function(self)
        local fs = newObject("FontString")
        fs.parent = self
        self.children[#self.children + 1] = fs
        fontStrings[#fontStrings + 1] = fs
        return fs
    end
    f.CreateTexture = function(self, name, layer, template, sublevel)
        local tex = newObject("Texture")
        tex._owner = self
        tex._layer, tex._sublevel = layer, sublevel or 0
        tex._drawLayer, tex._drawSublevel = layer, sublevel or 0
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

local function panelFrame()
    for _, f in ipairs(frames) do
        if f.name == "DungeonPreflightSunkenFrame" then return f end
    end
end

local function buttonLabel(f)
    return f.qrText or f.text
end
local function buttonsByText()
    local out = {}
    for _, f in ipairs(frames) do
        local label = f.kind == "Button" and buttonLabel(f) or nil
        if label then out[label] = f end
    end
    return out
end
local function findButton(substr, excludeText)
    for _, f in ipairs(frames) do
        local label = f.kind == "Button" and buttonLabel(f) or nil
        if label and label:find(substr, 1, true) and label ~= excludeText then
            return f
        end
    end
end
local function allFontText()
    local parts = {}
    for _, fs in ipairs(fontStrings) do
        if type(fs.text) == "string" and fs.text ~= "" then parts[#parts + 1] = plain(fs.text) end
    end
    return table.concat(parts, "\n")
end
local function hasExactFontText(wanted)
    for _, fs in ipairs(fontStrings) do
        if plain(fs.text) == wanted then return true end
    end
    return false
end

Minimap = newObject("Frame")
Minimap.GetWidth = function() return 160 end
Minimap.GetCenter = function() return 400, 400 end
Minimap.GetFrameLevel = function() return 5 end
assert(loadfile("DungeonPreflight/HearthHint.lua"))("DungeonPreflight", ns)
assert(loadfile("DungeonPreflight/Round.lua"))("DungeonPreflight", ns)
assert(loadfile("DungeonPreflight/SunkenUI.lua"))("DungeonPreflight", ns)
ns.SunkenTemple.Open()
assert(panelFrame() and panelFrame().shown and panelFrame().template == "BackdropTemplate", "window must open with backdrop mixin")
assert(UISpecialFrames[1] == "DungeonPreflightSunkenFrame", "escape close registration")

local buttons = buttonsByText()
assert(buttons["Plan pickups"] and buttons["Go pickups"] and buttons["Go hand-ins"]
    and buttons["Cancel journey"], "action buttons exist")
assert(buttons["close"] and not buttons["Close"], "window close is the header icon button, not a bottom-bar chip")
assert(buttons["minimize"] == nil, "full panel has no minimize button (no dead placeholder)")
assert(buttons["maximize"], "internal maximize widget remains for map-only compatibility")
assert(buttons["Plan pickups"]._qrStyle == "outline", "Plan pickups is the outlined secondary action")
assert(buttons["Go pickups"]._qrStyle == "primary", "Go pickups is the accent-filled primary action")
assert(buttons["Go hand-ins"]._qrStyle == "quiet", "Go hand-ins is the quiet action")
assert(buttons["Cancel journey"]._qrStyle == "danger", "Cancel journey carries the danger style")
do
    local closeBars, maxBars = 0, 0
    for _, c in ipairs(buttons["close"].children) do
        if hasRot(c) then closeBars = closeBars + 1 end
    end
    local minFrames = 0
    for _, f in ipairs(frames) do
        if f.kind == "Button" and buttonLabel(f) == "minimize" then minFrames = minFrames + 1 end
    end
    assert(minFrames == 0, "no minimize button frame exists anywhere in the UI")
    for _, c in ipairs(buttons["maximize"].children) do
        if c.kind == "Texture" and c._w == 10 and c._h == 1 then maxBars = maxBars + 1 end
    end
    assert(closeBars == 2, "close icon is two drawn bars (no font glyph)")
    assert(maxBars == 2, "maximize icon is a drawn expand box")
end
assert(buttons["Plan pickups"]._point[1] == "BOTTOMLEFT" and buttons["Plan pickups"]._point[4] == 16,
    "action cluster starts at the footer edge (x=16)")
assert(buttons["Go pickups"]._point[4] == buttons["Plan pickups"]._point[4] + buttons["Plan pickups"]._w + 8
    and buttons["Go hand-ins"]._point[4] == buttons["Go pickups"]._point[4] + buttons["Go pickups"]._w + 8,
    "action buttons flow with 8px gaps")
assert(buttons["Cancel journey"]._point[1] == "BOTTOMRIGHT" and buttons["Cancel journey"]._point[4] == -16,
    "Cancel journey is anchored to the footer right edge")
do
    local b = buttons["Go pickups"]
    local plates = b._qrPlates
    -- primary fill = mockup .btn.primary linear-gradient(180deg, accent .30,
    -- accent .16): fill slices are plates 10..18; slice 4 (middle-left) is
    -- white-tinted with the vertical gradient, top row flat .30, bottom .16.
    local mid = plates[13]
    local g = mid and mid._gradient
    assert(g and g[1] == "VERTICAL", "primary fill slice carries a vertical gradient")
    -- U.gradient swaps VERTICAL stops so the engine's minimum (bottom) is first
    assert(math.abs(g[2] - AR) < 0.01 and math.abs(g[3] - AG) < 0.01
        and math.abs(g[4] - AB) < 0.01 and math.abs(g[5] - 0.16) < 0.01,
        "primary gradient bottom stop is accent at 16%")
    assert(math.abs(g[6] - AR) < 0.01 and math.abs(g[7] - AG) < 0.01
        and math.abs(g[8] - AB) < 0.01 and math.abs(g[9] - 0.30) < 0.01,
        "primary gradient top stop is accent at 30%")
    local mv = mid and mid._vcolor
    assert(mv and math.abs(mv[1] - 1) < 1e-6 and math.abs(mv[4] - 1) < 1e-6,
        "gradient slice vertex colour is white so the gradient is the colour")
    local topSlice = plates[10]
    local botSlice = plates[16]
    assert(topSlice and topSlice._vcolor and math.abs(topSlice._vcolor[4] - 0.30) < 0.01,
        "primary top edge slice is accent 30%")
    assert(botSlice and botSlice._vcolor and math.abs(botSlice._vcolor[4] - 0.16) < 0.01,
        "primary bottom edge slice is accent 16%")
    assert(plates[1]._texturePath == "Interface\\AddOns\\DungeonPreflight\\Media\\df-ring",
        "button ring is the df-ring 9-slice outline")
    assert(topSlice._texturePath == "Interface\\AddOns\\DungeonPreflight\\Media\\df-round",
        "button fill is the df-round 9-slice glass texture")
    local glow = b._qrGlow
    assert(glow and glow._texturePath and tostring(glow._texturePath):find("df%-glow"),
        "primary button carries the accent glow behind it")
    assert(glow._vcolor and math.abs(glow._vcolor[1] - AR) < 0.01
        and math.abs(glow._vcolor[4] - 0.22) < 0.01,
        "primary glow is the accent at 22%")
    local pLabel = b._qrLabel and b._qrLabel._color
    assert(pLabel and pLabel[1] > 0.9 and pLabel[2] > 0.9 and pLabel[3] > 0.9,
        "primary action label is white (no dark text on the button)")
    -- outline fill: flat translucent accent .07 with accent .45 ring
    local ol = buttons["Plan pickups"]._qrPlates
    assert(ol[10]._vcolor and math.abs(ol[10]._vcolor[1] - AR) < 0.01
        and math.abs(ol[10]._vcolor[4] - 0.07) < 0.01, "outline fill is accent 7%")
    assert(ol[1]._vcolor and math.abs(ol[1]._vcolor[4] - 0.45) < 0.01,
        "outline ring is accent 45%")
    -- danger fill: flat red .10, ring red .42
    local dg = buttons["Cancel journey"]._qrPlates
    assert(dg[10]._vcolor and math.abs(dg[10]._vcolor[1] - 232 / 255) < 0.01
        and math.abs(dg[10]._vcolor[4] - 0.10) < 0.01, "danger fill is red 10%")
    -- quiet fill: flat white .06, ring white .09
    local qt = buttons["Go hand-ins"]._qrPlates
    assert(qt[10]._vcolor and math.abs(qt[10]._vcolor[1] - 1) < 0.01
        and math.abs(qt[10]._vcolor[4] - 0.06) < 0.01, "quiet fill is white 6%")
    euiRestrip()
    for _, name in ipairs({ "Plan pickups", "Go pickups", "Go hand-ins", "Cancel journey" }) do
        local bb = buttons[name]
        assert(bb.qrPlate and bb.qrPlate == bb._qrPlate and bb.qrPlate._alpha ~= 0,
            name .. " plate is untouched by EUI (panel is not skinned)")
    end
end
assert(not buttons["Dungeon: Sunken Temple"], "panel has no dungeon picker button")
buttons["Plan pickups"].scripts.OnClick()
assert(calls[#calls][1] == "Begin" and calls[#calls][2] == "before", "Plan pickups action")
buttons["Go pickups"].scripts.OnClick()
assert(calls[#calls][1] == "ReplanAndGo", "Go pickups action")
buttons["Go hand-ins"].scripts.OnClick()
assert(calls[#calls][1] == "Begin" and calls[#calls][2] == "after" and calls[#calls][3] == true, "Go hand-ins action")
buttons["Cancel journey"].scripts.OnClick()
assert(calls[#calls][1] == "Clear", "Cancel journey clears the journey")
print("ok   panel window and buttons (no picker)")

local function skinCallCount(name)
    local n = 0
    for _, c in ipairs(skinCalls) do if c == name then n = n + 1 end end
    return n
end
assert(skinCallCount("RegisterSkin:DungeonPreflight") == 0,
    "panel is self-styled (Nightglass) and does not register with EUI skinning")
assert(skinCallCount("Button") == 0, "panel buttons are our own frames, not EUI-skinned")
assert(skinCallCount("Font") == 0, "panel text uses the Inter face directly, not EUI S.Font")
assert(skinCallCount("Shell") == 0 and skinCallCount("CloseButton") == 0,
    "no EUI chrome primitives on the panel")
assert(skinCallCount("OnLooksChanged") == 0, "panel does not hook EUI live-accent callbacks")
print("ok   panel is self-styled (no EllesmereUI skin registration)")

-- Solid 90% background, thin 1px border, padded header.
local pf = panelFrame()
assert(pf._w == 960, "panel widened to maximise the map")
assert(pf._bdColor and pf._bdColor[4] == 0, "rounded shell clears the square backdrop fill")
assert(pf._bdEdge == 1, "panel border is 1px")
assert(pf.scripts.OnHide ~= nil, "open state syncs via OnHide (OnEscapePressed unsupported on Frames)")
assert(pf.scripts.OnEscapePressed == nil, "no unsupported OnEscapePressed handler on the panel Frame")
local hairlineFound, hair2Found = false, false
for _, child in ipairs(pf.children) do
    if child._w == 556 and child._h == 1 and child._point and child._point[5] == -89 then
        hairlineFound = true
    end
    if child.kind == "Texture" and child._w == 372 and child._h == 1 and child._point
        and child._point[5] == -89 then
        hair2Found = true
    end
end
assert(hairlineFound and hair2Found, "accent hairline at y=89 in two gradient stops")
assert(pf._bdBorder and pf._bdBorder[4] == 0,
    "rounded shell clears the square backdrop border")
do
    local shellTex = false
    for _, child in ipairs(pf.children) do
        if child.kind == "Texture" and child._texturePath
            and tostring(child._texturePath):find("df%-shell") and child._w == 960 and child._h == 560 then
            shellTex = true
        end
    end
    assert(shellTex, "baked df-shell texture drawn at 960x560")
end
for _, fs in ipairs(fontStrings) do
    assert(fs.text ~= "x", "close button carries no competing x label")
end
local brandPadded, titlePadded = false, false
for _, fs in ipairs(fontStrings) do
    if type(fs.text) == "string" and plain(fs.text) == "DUNGEON PREFLIGHT"
        and fs._point and fs._point[5] == -12 then
        brandPadded = true
    end
    if type(fs.text) == "string" and fs.text == "Sunken Temple"
        and fs._point and fs._point[5] == -25 then
        titlePadded = true
    end
end
assert(brandPadded, "small DUNGEON PREFLIGHT overline sits above the title")
assert(titlePadded, "title shows the dungeon name (no DungeonPreflight - prefix) below the overline")
do
    local titleWhite = false
    for _, fs in ipairs(fontStrings) do
        if fs.text == "Sunken Temple" and fs._color and fs._color[1] > 0.95 and fs._color[3] > 0.95 then
            titleWhite = true
        end
    end
    assert(titleWhite, "dungeon title is white (the accent is reserved for the overline/rules)")
end
do
    local headerLogo = false
    for _, child in ipairs(pf.children) do
        if child.kind == "Texture"
            and child._texturePath == "Interface\\AddOns\\DungeonPreflight\\Media\\Logo"
            and child._w == 28 and child._h == 28 then
            headerLogo = true
        end
    end
    assert(headerLogo, "panel header shows the addon logo (28px) inside the accent tile")
end
print("ok   solid 90% background, 1px border and header padding")

-- Drag position persists to the saved ui slot.
assert(panelFrame().scripts.OnDragStop, "drag stop handler exists")
panelFrame().scripts.OnDragStop(panelFrame())
assert(DungeonPreflightDB.ui and DungeonPreflightDB.ui.x == 3 and DungeonPreflightDB.ui.y == 44, "drag position saved")
print("ok   drag position is saved")

-- DungeonJournal entry point: a Nightglass 29x29 logo tile replaces DJ 4.0's
-- own route button in the Quests panel (questRouteButton) and shows a one-time
-- tutorial bubble; before the Quests panel exists it falls back to a header
-- tile beside ROUTE. Click selects the journal's current dungeon and opens
-- the panel.
local djHeader = CreateFrame("Frame", nil, panelFrame())
djHeader:Show()
local djRouteBtn = CreateFrame("Button", nil, djHeader, "UIPanelButtonTemplate")
djRouteBtn.qrText = "ROUTE"
local djTitle = djHeader:CreateFontString(nil, "OVERLAY", "GameFontNormal")
djTitle:SetText("|cffffd000Deadmines|r")
local djFrameForTest = {
    headerPanel = djHeader,
    dungeonRouteButton = djRouteBtn,
    dungeonTitle = djTitle,
    _shown = true,
}
djFrameForTest.IsShown = function() return djFrameForTest._shown end
ForeverDungeonJournalFrame = djFrameForTest
local journalToggleCalls = 0
local djUpdateCalls = 0
local fdjNs = {
    GetSelectedDungeon = function() return "Deadmines" end,
    OwnFonts = function() end,
    ToggleJournal = function()
        journalToggleCalls = journalToggleCalls + 1
        djFrameForTest._shown = true
    end,
    UpdateRouteButton = function() djUpdateCalls = djUpdateCalls + 1 end,
    UpdateQuestTrackButton = function() djUpdateCalls = djUpdateCalls + 1 end,
}
ForeverDungeonJournal_NS = fdjNs
local djEvents
for _, f in ipairs(frames) do
    if f.scripts and f.scripts.OnEvent then djEvents = f break end
end
assert(djEvents, "DungeonPreflight registers a DungeonJournal injection event frame")
djEvents.scripts.OnEvent(djEvents, "PLAYER_LOGIN")
local function buttonByLabel(label, onlyShown)
    for _, f in ipairs(frames) do
        if f.kind == "Button" and buttonLabel(f) == label and (not onlyShown or f.shown) then
            return f
        end
    end
end
local function textFrame(needle)
    for _, f in ipairs(frames) do
        if f.kind == "Frame" and f.children then
            for _, c in ipairs(f.children) do
                if c.kind == "FontString" and type(c.text) == "string"
                    and plain(c.text):find(needle, 1, true) then
                    return f
                end
            end
        end
    end
end
local function tileHasLogo(b)
    for _, c in ipairs(b.children or {}) do
        if c.kind == "Texture"
            and c._texturePath == "Interface\\AddOns\\DungeonPreflight\\Media\\Logo" then
            return true
        end
    end
    return false
end
local djBtn = buttonByLabel("Dungeon Preflight", true)
assert(djBtn, "DungeonPreflight fallback tile injected into DungeonJournal header")
assert(djBtn.parent == djHeader, "fallback tile parented to the journal header panel")
assert(djBtn._w == 29 and djBtn._h == 29, "entry tile is a compact 29x29 logo button")
assert(tileHasLogo(djBtn), "entry tile carries the DungeonPreflight logo")
assert(djBtn.shown, "entry tile is shown before the Quests panel exists")
djBtn.scripts.OnClick()
assert(calls[#calls][1] == "SetDungeon" and calls[#calls][2] == "Deadmines",
    "tile selects the journal's current dungeon")
assert(ns.SunkenTemple.currentDungeon == "Deadmines", "panel dungeon follows the journal")
assert(panelFrame().shown, "tile opens the DungeonPreflight panel")
djEvents.scripts.OnEvent(djEvents, "PLAYER_LOGIN")
local djShownCount = 0
for _, f in ipairs(frames) do
    if f.kind == "Button" and buttonLabel(f) == "Dungeon Preflight" and f.shown then
        djShownCount = djShownCount + 1
    end
end
assert(djShownCount == 1, "header injection is idempotent (one visible tile)")
assert(DungeonPreflightDB.djTipSeen == true, "fallback tile click marks the tutorial seen")
DungeonPreflightDB.djTipSeen = nil -- fresh user again for the DJ-quests-panel path

-- DJ 4.0's own route button arrives with the Quests panel: our tile takes its
-- slot, DJ's button goes inert/transparent, TRACK still anchors to it.
local djQuestLeft = CreateFrame("Frame", nil, djHeader)
djQuestLeft:Show()
local djTrackBtn = CreateFrame("Button", nil, djQuestLeft, "UIPanelButtonTemplate")
djTrackBtn.qrText = "Track"
djTrackBtn:SetPoint("TOPLEFT", djQuestLeft, "TOPLEFT", 10, -30)
local djDJRoute = CreateFrame("Button", nil, djQuestLeft, "BackdropTemplate")
djDJRoute.qrText = "DJ Route"
djDJRoute:Show()
djDJRoute.icon = djDJRoute:CreateTexture(nil, "ARTWORK")
djDJRoute.icon:Show()
djDJRoute.shine = djDJRoute:CreateTexture(nil, "OVERLAY")
djDJRoute.shine:Show()
djDJRoute.sparkles = { djDJRoute:CreateTexture(nil, "OVERLAY") }
djDJRoute:SetBackdrop({ bgFile = "x", edgeFile = "y", edgeSize = 10 })
djDJRoute:SetBackdropColor(0, 0, 0, 0.88)
djDJRoute:SetBackdropBorderColor(1, 0.82, 0.1, 1)
djDJRoute:SetScript("OnClick", function() end)
djDJRoute:SetScript("OnUpdate", function() end)
djDJRoute:SetPoint("TOPLEFT", djQuestLeft, "TOPLEFT", 10, -27)
local djOrigShowCalls = 0
djDJRoute:SetScript("OnShow", function() djOrigShowCalls = djOrigShowCalls + 1 end)
djFrameForTest.questTrackButton = djTrackBtn
djFrameForTest.questRouteButton = djDJRoute
djEvents.scripts.OnEvent(djEvents, "PLAYER_LOGIN")
assert(djDJRoute.scripts.OnClick == nil and djDJRoute.scripts.OnUpdate == nil
    and djDJRoute.scripts.OnEnter == nil and djDJRoute.scripts.OnShow ~= nil,
    "DJ route button scripts stripped, own OnShow hook installed")
assert(djDJRoute._bdColor and djDJRoute._bdColor[4] == 0
    and djDJRoute._bdBorder and djDJRoute._bdBorder[4] == 0,
    "DJ route button chrome made transparent")
assert(djDJRoute.icon.shown == false and djDJRoute.shine.shown == false
    and djDJRoute.sparkles[1].shown == false,
    "DJ route arrow, shine and sparkles hidden")
local slot = djDJRoute._qrDPButton
assert(slot and slot.kind == "Button" and slot.parent == djDJRoute,
    "DungeonPreflight tile overlays the DJ route slot")
assert(slot._point and slot._point[1] == "TOPLEFT" and slot._point[2] == djDJRoute
    and slot._point[3] == "TOPLEFT" and slot._point[4] == 0 and slot._point[5] == 0,
    "tile fills the DJ route button rect")
assert(slot.shown, "slot tile follows the shown DJ route button")
assert(tileHasLogo(slot), "slot tile carries the DungeonPreflight logo")
assert(buttonByLabel("Dungeon Preflight", true) == slot,
    "only the slot tile is visible after replacing DJ's route button")
assert(djBtn.shown == false, "header fallback tile hidden after adoption")
-- DJ updates still run and our post-hook re-neutralises the button.
local beforeCalls = djUpdateCalls
fdjNs.UpdateQuestTrackButton("Deadmines")
assert(djUpdateCalls == beforeCalls + 1, "DJ update still runs through the post-hook")
assert(djDJRoute._bdColor[4] == 0 and djDJRoute._bdBorder[4] == 0,
    "post-hook strips DJ's route colours again after an update")
assert(slot.shown, "slot tile stays visible after a DJ update")

-- One-time tutorial bubble under the tile.
local tipFrame = textFrame("Plan this dungeon's quests, travel order and Hearthstone savings")
assert(tipFrame, "new-user tutorial bubble built with helper copy")
assert(tipFrame.shown, "tutorial bubble shown for a new user")
assert(tipFrame._w == 288 and tipFrame._h == 100, "tutorial bubble keeps its 288x100 geometry")
do
local tipTitle, tipBody, tipArrow, tipArrowFill
for _, c in ipairs(tipFrame.children) do
    if c.kind == "FontString" and plain(c.text) == "Dungeon Preflight" then tipTitle = c end
    if c.kind == "FontString" and type(c.text) == "string"
        and plain(c.text):find("Plan this dungeon's quests", 1, true) then tipBody = c end
    if c.kind == "Texture" and hasRot(c) and math.abs(c._rot - math.pi / 4) < 1e-6 then
        if c._w == 14 and c._h == 14 then tipArrow = c end
        if c._w == 11.5 and c._h == 11.5 then tipArrowFill = c end
    end
end
assert(tipTitle, "tutorial title present")
assert(tipBody and tipBody._color and tipBody._color[3] > 0.85, "tutorial body in body text tone")
assert(tipArrow and tipArrowFill,
    "tutorial pointer draws an accent outline plate and a dark inner plate (no fill-only arrow)")
assert(tipArrow._point and tipArrow._point[1] == "TOPLEFT" and tipArrow._point[2] == tipFrame
    and tipArrow._point[4] == 21.5 and tipArrow._point[5] == 7,
    "pointer outline anchor keeps the diamond centered at (28.5, 0)")
assert(tipArrowFill._point and tipArrowFill._point[1] == "TOPLEFT"
    and tipArrowFill._point[2] == tipFrame and tipArrowFill._point[4] == 22.75
    and tipArrowFill._point[5] == 5.75,
    "pointer inner plate anchor keeps the same diamond center")
assert(tipArrow._point[4] + tipArrow._w / 2 == 28.5
    and tipArrowFill._point[4] + tipArrowFill._w / 2 == 28.5,
    "pointer stays centered on the 29px entry tile axis (bubble x=28.5)")
assert(tipArrow._point[5] - tipArrow._h / 2 == 0
    and tipArrowFill._point[5] - tipArrowFill._h / 2 == 0,
    "pointer center sits on the bubble top border for a continuous outline")
assert((tipArrow._w - tipArrowFill._w) / 2 == 1.25,
    "pointer accent border matches the 1.25px bubble ring stroke")
assert(tipArrow._layer == "BACKGROUND" and tipArrow._sublevel == 1
    and tipArrowFill._layer == "ARTWORK" and tipArrowFill._sublevel == 4,
    "outline plate sits below the bubble fill; inner plate sits above the ring")
assert(type(tipArrow._texturePath) == "string" and tipArrow._texturePath:find("df%-round")
    and type(tipArrowFill._texturePath) == "string"
    and tipArrowFill._texturePath:find("df%-round"),
    "both pointer plates use the baked anti-aliased df-round texture (no stairs)")
assert(tipArrow._vcolor and math.abs(tipArrow._vcolor[1] - AR) < 0.01
    and math.abs(tipArrow._vcolor[4] - 0.55) < 0.01,
    "pointer outline uses the bubble ring accent at the same alpha")
assert(tipArrowFill._vcolor and math.abs(tipArrowFill._vcolor[4] - 0.99) < 0.01,
    "pointer inner plate uses the bubble fill tone without extra brightening")
local rotatedTip = 0
local tipFillSlices, tipRingSlices = 0, 0
for _, c in ipairs(tipFrame.children) do
    if c.kind == "Texture" and hasRot(c) then rotatedTip = rotatedTip + 1 end
    if c.kind == "Texture" and c._sublevel == 2 and c._vcolor
        and math.abs(c._vcolor[4] - 0.97) < 0.01 then tipFillSlices = tipFillSlices + 1 end
    if c.kind == "Texture" and c._sublevel == 3 and c._vcolor
        and math.abs(c._vcolor[4] - 0.55) < 0.01 then tipRingSlices = tipRingSlices + 1 end
end
assert(rotatedTip == 2, "only the two pointer plates are rotated (old fill-only arrow removed)")
assert(tipFillSlices >= 1 and tipRingSlices >= 1,
    "bubble keeps its single 0.97 fill + accent ring layers under the pointer")
end
assert(tipFrame._point and tipFrame._point[1] == "TOPLEFT" and tipFrame._point[2] == slot
    and tipFrame._point[3] == "BOTTOMLEFT" and tipFrame._point[4] == -14 and tipFrame._point[5] == -9,
    "tutorial bubble anchored under the entry tile")
local tipClose = buttonByLabel("Dismiss tutorial", true)
assert(tipClose, "tutorial has a dismiss button")
assert(tipClose.parent == tipFrame, "dismiss button lives on the bubble")

-- Tutorial style fallback: ui.round=false, missing df-round and missing
-- df-ring all keep a drawable two-plate pointer and a visible flat border,
-- without forcing the rounded style back on or leaving stale ring slices.
do
    local db = DungeonPreflightDB
    db.ui = db.ui or {}
    assert(tipFrame.shown and tipFrame._qrPaintStyle, "tutorial visible before style fallback checks")
    local function pointerTextures()
        local outer, inner
        for _, c in ipairs(tipFrame.children) do
            if c.kind == "Texture" and hasRot(c)
                and math.abs(c._rot - math.pi / 4) < 1e-6 then
                if c._w == 14 and c._h == 14 then outer = c end
                if c._w == 11.5 and c._h == 11.5 then inner = c end
            end
        end
        return outer, inner
    end
    local function isColor(t, r, g, b, a)
        return t and t._rgba and math.abs(t._rgba[1] - r) < 0.01
            and math.abs(t._rgba[2] - g) < 0.01 and math.abs(t._rgba[3] - b) < 0.01
            and math.abs(t._rgba[4] - a) < 0.01
    end
    local function isWhite(t)
        return t and t._vcolor and math.abs(t._vcolor[1] - 1) < 1e-6
            and math.abs(t._vcolor[2] - 1) < 1e-6 and math.abs(t._vcolor[3] - 1) < 1e-6
            and math.abs(t._vcolor[4] - 1) < 1e-6
    end
    local function checkFallback(label)
        local outer, inner = pointerTextures()
        assert(outer and inner, label .. ": both pointer plates still exist")
        assert(isColor(outer, AR, AG, AB, 0.55), label .. ": outer pointer is a flat accent diamond")
        assert(isColor(inner, 0.070, 0.086, 0.118, 0.99), label .. ": inner pointer is a flat dark diamond")
        assert(isWhite(outer) and isWhite(inner),
            label .. ": flat pointer plates reset vertex tint to white")
        assert(outer._texturePath == nil and inner._texturePath == nil,
            label .. ": flat pointer does not depend on df-round")
        assert(hasRot(outer) and hasRot(inner), label .. ": flat pointer stays rotated 45 degrees")
        local edges, stale, flatFill, roundFill = 0, 0, 0, 0
        for _, c in ipairs(tipFrame.children) do
            if c.kind == "Texture" and c._sublevel == 3 and c.shown then
                if isColor(c, AR, AG, AB, 0.55) and (c._w == 288 or c._h == 100) then
                    edges = edges + 1
                else
                    stale = stale + 1
                end
            end
            if c.kind == "Texture" and c._sublevel == 2 and c.shown then
                if isColor(c, 0.070, 0.086, 0.118, 0.97) and not c._texturePath
                    and isWhite(c) then
                    flatFill = flatFill + 1
                elseif c._texturePath then
                    roundFill = roundFill + 1
                end
            end
        end
        assert(edges == 4, label .. ": flat fallback draws the four border edges (got " .. edges .. ")")
        assert(stale == 0, label .. ": no stale rounded ring slices remain visible")
        assert(flatFill == 1 and roundFill == 0,
            label .. ": bubble fill falls back to one flat plate (got " .. flatFill
            .. "/" .. roundFill .. ")")
    end
    -- 1) Saved square style: flat pointer/border, Round.enabled stays off.
    db.ui.round = false
    ns.Round.enabled = false
    fdjNs.UpdateRouteButton("Deadmines")
    assert(ns.Round.enabled == false, "flat pointer fallback does not force round back on")
    checkFallback("ui.round=false")
    -- 2) Missing df-round: fill and pointer fall back flat; availability stays false.
    db.ui.round = nil
    ns.Round.enabled = true
    ns.Round.Reset()
    failTileTextureID = "Interface\\AddOns\\DungeonPreflight\\Media\\df-round"
    fdjNs.UpdateRouteButton("Deadmines")
    assert(ns.Round.available == false, "missing df-round is recorded, not forced available")
    checkFallback("missing df-round")
    failTileTextureID = nil
    ns.Round.Reset()
    -- 3) Missing df-ring: round fill still draws, but ring failure hides every
    --    round slice and paints the flat border instead of a partial artifact.
    failTileTextureID = "Interface\\AddOns\\DungeonPreflight\\Media\\df-ring"
    fdjNs.UpdateRouteButton("Deadmines")
    local outer, inner = pointerTextures()
    assert(outer and inner and type(outer._texturePath) == "string"
        and outer._texturePath:find("df%-round"),
        "round pointer stays on df-round when only df-ring is missing")
    assert(outer._vcolor and math.abs(outer._vcolor[1] - AR) < 0.01,
        "round pointer keeps its accent vertex tint")
    local ringRound, ringEdges = 0, 0
    for _, c in ipairs(tipFrame.children) do
        if c.kind == "Texture" and c._sublevel == 3 and c.shown then
            if type(c._texturePath) == "string" and c._texturePath:find("df%-ring") then
                ringRound = ringRound + 1
            elseif isColor(c, AR, AG, AB, 0.55) then
                ringEdges = ringEdges + 1
            end
        end
    end
    assert(ringRound == 0, "failed ring hides all df-ring slices (got " .. ringRound .. ")")
    assert(ringEdges == 4, "failed ring falls back to four flat border edges (got " .. ringEdges .. ")")
    failTileTextureID = nil
    ns.Round.Reset()
    -- 4) Restore the default rounded style for the later tutorial paths.
    ns.Round.enabled = true
    fdjNs.UpdateRouteButton("Deadmines")
    outer, inner = pointerTextures()
    assert(outer and inner and type(outer._texturePath) == "string"
        and outer._texturePath:find("df%-round")
        and type(inner._texturePath) == "string" and inner._texturePath:find("df%-round"),
        "rounded style comes back with df-round pointer plates")
    assert(outer._vcolor and math.abs(outer._vcolor[4] - 0.55) < 0.01
        and inner._vcolor and math.abs(inner._vcolor[4] - 0.99) < 0.01,
        "restored rounded pointer plates carry their vertex tints")
end

-- Failure paths before a successful click: the panel is closed, the tutorial
-- stays visible, djTipSeen is not persisted, and exactly one actionable line
-- is printed for each failure.
do
    if ns.SunkenUI.IsOpen() then ns.SunkenUI.Toggle() end
    assert(not ns.SunkenUI.IsOpen() and not panelFrame().shown, "panel starts closed for the tutorial failure-path checks")
    local printed = ns.printed
    local savedGetSelected = fdjNs.GetSelectedDungeon
    local savedDjTitle = djTitle.text
    -- 1. No journal selection: getter is nil and the title fallback is empty
    -- (colour codes and whitespace only).
    fdjNs.GetSelectedDungeon = function() return nil end
    djTitle:SetText("|cffffd000   |r")
    local callsBefore, msgBefore = #calls, #printed
    slot.scripts.OnClick()
    assert(#calls == callsBefore, "missing selection does not call SetDungeon")
    assert(not ns.SunkenUI.IsOpen() and not panelFrame().shown, "missing selection leaves the panel closed")
    assert(tipFrame.shown == true, "tutorial stays visible when no journal dungeon is selected")
    assert(DungeonPreflightDB.djTipSeen == nil, "missing selection does not persist tutorial dismissal")
    assert(#printed == msgBefore + 1, "missing selection prints exactly one message")
    assert(printed[#printed]:find("no dungeon selected", 1, true)
        and printed[#printed]:find("Dungeon Preflight logo button", 1, true),
        "missing-selection message is actionable and location-neutral")
    -- 2. Rejected selection: SetDungeon refuses the name.
    fdjNs.GetSelectedDungeon = function() return "Deadmines" end
    local realSetDungeon = ns.SunkenTemple.SetDungeon
    ns.SunkenTemple.SetDungeon = function(name)
        calls[#calls + 1] = { "SetDungeon", name }
        return false
    end
    callsBefore, msgBefore = #calls, #printed
    slot.scripts.OnClick()
    assert(#calls == callsBefore + 1 and calls[#calls][1] == "SetDungeon" and calls[#calls][2] == "Deadmines",
        "rejected selection attempts SetDungeon with the journal dungeon")
    assert(not ns.SunkenUI.IsOpen() and not panelFrame().shown, "rejected selection leaves the panel closed")
    assert(tipFrame.shown == true, "tutorial stays visible when SetDungeon rejects the selection")
    assert(DungeonPreflightDB.djTipSeen == nil, "rejected selection does not persist tutorial dismissal")
    assert(#printed == msgBefore + 1, "rejected selection prints exactly one message")
    assert(printed[#printed]:find("could not select dungeon Deadmines", 1, true)
        and printed[#printed]:find("Dungeon Preflight logo button", 1, true),
        "rejected-selection message names the dungeon and the next step")
    ns.SunkenTemple.SetDungeon = realSetDungeon
    -- 3. Panel open throws: the error is surfaced, not masked, and the tutorial stays.
    local realOpen = ns.SunkenTemple.Open
    ns.SunkenTemple.Open = function() error("panel build failed") end
    callsBefore, msgBefore = #calls, #printed
    slot.scripts.OnClick()
    assert(calls[#calls][1] == "SetDungeon" and calls[#calls][2] == "Deadmines",
        "selection still runs before the failed panel open")
    assert(not ns.SunkenUI.IsOpen() and not panelFrame().shown, "thrown open leaves the panel closed")
    assert(tipFrame.shown == true, "tutorial stays visible when opening the panel throws")
    assert(DungeonPreflightDB.djTipSeen == nil, "failed open does not persist tutorial dismissal")
    assert(#printed == msgBefore + 1, "failed open prints exactly one message")
    assert(printed[#printed]:find("could not open the panel", 1, true)
        and printed[#printed]:find("panel build failed", 1, true),
        "panel-open error is surfaced without masking the underlying failure")
    -- 4. Panel open returns without opening: generic /dp fallback feedback.
    ns.SunkenTemple.Open = function() end
    callsBefore, msgBefore = #calls, #printed
    slot.scripts.OnClick()
    assert(not ns.SunkenUI.IsOpen() and not panelFrame().shown, "no-op open leaves the panel closed")
    assert(tipFrame.shown == true and DungeonPreflightDB.djTipSeen == nil,
        "no-op open keeps the tutorial visible and unseen")
    assert(#printed == msgBefore + 1 and printed[#printed]:find("could not open the panel", 1, true)
        and printed[#printed]:find("/dp", 1, true),
        "no-op open reports the /dp fallback")
    -- 5. Secret journal strings: pcall(GetSelectedDungeon) succeeds, but
    -- issecretvalue marks the value, so it must never reach gsub/SetDungeon.
    do
        local SECRET_NAME = "Hidden Journal Dungeon"
        local realIsSecret = issecretvalue
        issecretvalue = function(v) return v == 999 or v == SECRET_NAME end
        fdjNs.GetSelectedDungeon = function() return SECRET_NAME end
        djTitle:SetText(SECRET_NAME)
        callsBefore, msgBefore = #calls, #printed
        slot.scripts.OnClick()
        assert(#calls == callsBefore, "secret journal name never reaches SetDungeon")
        assert(not ns.SunkenUI.IsOpen() and not panelFrame().shown,
            "secret journal name leaves the panel closed")
        assert(tipFrame.shown == true and DungeonPreflightDB.djTipSeen == nil,
            "secret journal name keeps the tutorial visible and unseen")
        assert(#printed == msgBefore + 1
            and printed[#printed]:find("no dungeon selected", 1, true),
            "secret journal name reports no selection without string operations")
        -- Secret getter with a clean title still falls back to the title.
        fdjNs.GetSelectedDungeon = function() return SECRET_NAME end
        djTitle:SetText("|cffffd000Deadmines|r")
        local realSetDungeon = ns.SunkenTemple.SetDungeon
        ns.SunkenTemple.SetDungeon = function(name)
            calls[#calls + 1] = { "SetDungeon", name }
            return false
        end
        callsBefore, msgBefore = #calls, #printed
        slot.scripts.OnClick()
        assert(#calls == callsBefore + 1 and calls[#calls][1] == "SetDungeon"
            and calls[#calls][2] == "Deadmines",
            "secret getter is skipped and the clean title fallback is used")
        assert(not ns.SunkenUI.IsOpen() and tipFrame.shown == true
            and DungeonPreflightDB.djTipSeen == nil,
            "secret getter fallback failure keeps panel closed and tutorial visible")
        ns.SunkenTemple.SetDungeon = realSetDungeon
        -- Secret title with the getter absent: still no selection.
        fdjNs.GetSelectedDungeon = nil
        djTitle:SetText(SECRET_NAME)
        callsBefore, msgBefore = #calls, #printed
        slot.scripts.OnClick()
        assert(#calls == callsBefore and #printed == msgBefore + 1,
            "secret title is rejected before string operations")
        issecretvalue = realIsSecret
    end
    ns.SunkenTemple.Open = realOpen
    fdjNs.GetSelectedDungeon = savedGetSelected
    djTitle:SetText(savedDjTitle)
end

-- clicking the tile opens the panel and marks the tutorial as seen
slot.scripts.OnClick()
assert(calls[#calls][1] == "SetDungeon" and calls[#calls][2] == "Deadmines",
    "slot tile selects the journal's current dungeon")
assert(calls[#calls][1] == "SetDungeon" and ns.SunkenTemple.currentDungeon == "Deadmines",
    "slot tile drives the panel dungeon")
assert(ns.SunkenUI.IsOpen() and panelFrame().shown, "successful tile click opens the panel")
assert(tipFrame.shown == false, "tutorial hidden once the tile is clicked")
assert(DungeonPreflightDB.djTipSeen == true, "tutorial dismissal persisted")
fdjNs.UpdateRouteButton("Deadmines")
assert(tipFrame.shown == false, "tutorial stays hidden after an update once seen")
-- DJ hiding its route button hides our slot tile too. Re-showing it can be a
-- bare questRouteButton:Show() with no DJ update/post-hook after it.
do
    local slotShows, slotHides = 0, 0
    local realShow, realHide = slot.Show, slot.Hide
    slot.Show = function(self) slotShows = slotShows + 1; return realShow(self) end
    slot.Hide = function(self) slotHides = slotHides + 1; return realHide(self) end
    djDJRoute:Hide()
    if djDJRoute.scripts.OnHide then djDJRoute.scripts.OnHide(djDJRoute) end
    assert(slot.shown == false, "slot tile hides with DJ's route button")
    assert(slotHides >= 1, "route OnHide hides the slot tile")
    fdjNs.UpdateRouteButton("Deadmines")
    assert(slot.shown == false, "post-hook keeps the slot hidden while the route is hidden")
    local origBefore = djOrigShowCalls
    local showsBefore = slotShows
    djDJRoute:Show()
    assert(djDJRoute.scripts.OnShow, "adoption leaves an OnShow hook on the route button")
    djDJRoute.scripts.OnShow(djDJRoute)
    assert(djOrigShowCalls == origBefore + 1,
        "existing DJ OnShow handler still runs and was not overwritten")
    assert(slotShows == showsBefore + 1, "route OnShow shows the hidden slot exactly once")
    assert(slot.shown, "bare route Show re-shows the slot without a DJ update")
    djDJRoute.scripts.OnShow(djDJRoute)
    assert(slotShows == showsBefore + 1,
        "repeated route OnShow is idempotent (no recursive show/hide loop)")
    assert(djOrigShowCalls == origBefore + 2,
        "existing DJ OnShow handler keeps running on later shows")
    fdjNs.UpdateRouteButton("Deadmines")
    assert(slot.shown, "post-hook keeps the re-shown slot visible")
    slot.Show, slot.Hide = realShow, realHide
end

-- Quests panel hidden: the slot keeps its own shown flag (so a parent re-show
-- restores it), while the tutorial follows effective visibility.
do
    DungeonPreflightDB.djTipSeen = nil
    fdjNs.UpdateRouteButton("Deadmines")
    assert(tipFrame.shown == true, "tutorial visible before the parent-hide check")
    assert(djQuestLeft.scripts.OnShow and djQuestLeft.scripts.OnHide,
        "route parent panel gets visibility hooks")
    djQuestLeft:Hide()
    djQuestLeft.scripts.OnHide(djQuestLeft)
    assert(slot.shown == true,
        "slot keeps its own shown flag when only its parent hides")
    assert(tipFrame.shown == false,
        "tutorial hides when the route parent panel is hidden")
    djQuestLeft:Show()
    djQuestLeft.scripts.OnShow(djQuestLeft)
    assert(slot.shown == true and tipFrame.shown == true,
        "slot and tutorial return when the route parent panel is shown")
end
-- title text fallback selects the dungeon when the getter is absent, and a
-- fresh unseen tutorial is dismissed by that successful open too
DungeonPreflightDB.djTipSeen = nil
fdjNs.UpdateRouteButton("Deadmines")
assert(tipFrame.shown == true, "tutorial returns when the seen flag is cleared")
fdjNs.GetSelectedDungeon = nil
djTitle:SetText("  |cffffd000Deadmines|r  ")
ns.SunkenTemple.currentDungeon = "Sunken Temple"
slot.scripts.OnClick()
assert(calls[#calls][1] == "SetDungeon" and calls[#calls][2] == "Deadmines",
    "title text fallback selects the dungeon when the getter is absent")
assert(ns.SunkenUI.IsOpen() and panelFrame().shown, "title fallback opens the panel")
assert(tipFrame.shown == false and DungeonPreflightDB.djTipSeen == true,
    "successful title-fallback open dismisses and persists the tutorial")

-- Manual dismissal (x close button and clicking the bubble) persists
-- independently of the tile click and survives a resync / reload-like login.
DungeonPreflightDB.djTipSeen = nil
fdjNs.UpdateRouteButton("Deadmines")
assert(tipFrame.shown == true, "tutorial visible before the close-button check")
tipClose.scripts.OnClick()
assert(tipFrame.shown == false and DungeonPreflightDB.djTipSeen == true,
    "close button dismisses and persists the tutorial")
fdjNs.UpdateRouteButton("Deadmines")
djEvents.scripts.OnEvent(djEvents, "PLAYER_LOGIN")
assert(tipFrame.shown == false and DungeonPreflightDB.djTipSeen == true,
    "close-button dismissal stays hidden on resync and reload-like login")
DungeonPreflightDB.djTipSeen = nil
fdjNs.UpdateRouteButton("Deadmines")
assert(tipFrame.shown == true, "tutorial visible before the bubble-click check")
tipFrame.scripts.OnMouseDown()
assert(tipFrame.shown == false and DungeonPreflightDB.djTipSeen == true,
    "clicking the bubble dismisses and persists the tutorial")
fdjNs.UpdateRouteButton("Deadmines")
djEvents.scripts.OnEvent(djEvents, "PLAYER_LOGIN")
assert(tipFrame.shown == false and DungeonPreflightDB.djTipSeen == true,
    "bubble dismissal stays hidden on resync and reload-like login")

-- Initially-seen flag: a returning user never sees the tutorial again.
DungeonPreflightDB.djTipSeen = true
fdjNs.UpdateRouteButton("Deadmines")
djEvents.scripts.OnEvent(djEvents, "PLAYER_LOGIN")
assert(tipFrame.shown == false, "initially-seen flag keeps the tutorial hidden")

-- Missing saved-variable table: sync, manual dismissal and a tile click stay
-- error-free (the frame still hides; there is simply nowhere to persist).
do
    local savedDb = DungeonPreflightDB
    DungeonPreflightDB = nil
    local okSync = pcall(function() fdjNs.UpdateRouteButton("Deadmines") end)
    assert(okSync, "tutorial sync tolerates a missing saved-variable table")
    djTitle:SetText("|cffffd000Deadmines|r")
    local okClick = pcall(function() slot.scripts.OnClick() end)
    assert(okClick and ns.SunkenUI.IsOpen() and panelFrame().shown,
        "tile click opens the panel without a saved-variable table")
    local okDismiss = pcall(function() tipClose.scripts.OnClick() end)
    assert(okDismiss and tipFrame.shown == false,
        "manual dismissal works without a saved-variable table")
    DungeonPreflightDB = savedDb
end
-- a second user run shows no tutorial when the flag is already set
local secondTipShown = false
for _, f in ipairs(frames) do
    if f.kind == "Frame" and f.children then
        for _, c in ipairs(f.children) do
            if c.kind == "FontString" and type(c.text) == "string"
                and plain(c.text):find("Plan this dungeon's quests", 1, true) and f.shown then
                secondTipShown = true
            end
        end
    end
end
assert(secondTipShown == false, "tutorial not shown after dismissal")
djFrameForTest._shown = false -- journal closed for the later hero CTA test
print("ok   DungeonJournal entry tile replaces DJ's route button + tutorial bubble")

-- No dungeon selected yet: panel says so, hides the journey buttons and
-- offers a button that opens Dungeon Journal (then hides our panel).
local savedDungeon = ns.SunkenTemple.currentDungeon
ns.SunkenTemple.currentDungeon = nil
ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions, ns.SunkenTemple.lastForecast = nil, nil, nil
fontStrings = {}
ns.SunkenUI.Refresh()
local emptyText = allFontText()
assert(emptyText:find("Dungeon Preflight - no dungeon selected", 1, true), "minimized strip says no dungeon selected")
assert(hasExactFontText("No dungeon selected"), "title says no dungeon selected")
do
    local hits, heroTitleFs = 0, nil
    for _, fs in ipairs(fontStrings) do
        if fs.text == "No dungeon selected" then hits = hits + 1 end
        if fs.text == "Pick a dungeon" then heroTitleFs = fs end
    end
    assert(hits == 1, "no duplicated status line under the title (hits " .. hits .. ")")
    assert(heroTitleFs, "centred hero title rendered")
    assert(heroTitleFs._point and heroTitleFs._point[1] == "TOPLEFT" and heroTitleFs._point[5] == -312,
        "hero title sits centred in the panel body")
    assert(heroTitleFs._color and heroTitleFs._color[1] > 0.95 and heroTitleFs._color[2] > 0.95
        and heroTitleFs._color[3] > 0.95, "hero title is white over the crest")
    assert(ns.SunkenUI.Stats() and ns.SunkenUI.Stats().heroCrest == true,
        "hero crest tile drawn in the empty state")
    local heroBodyCopy = "Open the Dungeon Journal, choose a dungeon, then click the Dungeon Preflight logo button. In Preflight, press Plan pickups to build a route."
    assert(emptyText:find(heroBodyCopy, 1, true),
        "hero body explains the journal step accurately")
    do
        local bodyFs, bodyCount = nil, 0
        for _, fs in ipairs(fontStrings) do
            if plain(fs.text) == heroBodyCopy then bodyFs = fs; bodyCount = bodyCount + 1 end
        end
        assert(bodyCount == 1, "hero body renders exactly once")
        assert(bodyFs and bodyFs._w == 574 and bodyFs._justify == "CENTER",
            "hero body uses the 574px centred wrap width")
        assert(bodyFs and bodyFs._spacing and math.abs(bodyFs._spacing - 12.5 * 0.44) < 0.01,
            "hero body keeps the 1.62 line spacing")
    end
    assert(not emptyText:find("gold", 1, true), "hero body does not rely on the tile colour")
    assert(not emptyText:find("in its header", 1, true), "hero body does not promise a header-only button")
    assert(not emptyText:find("plan and preview", 1, true), "hero body does not promise automatic planning")
    assert(not emptyText:find("WORLD MAP \194\183 ROUTE OVERVIEW", 1, true),
        "world map panel not drawn in the no-dungeon empty state")
    assert(not emptyText:find("Route map appears", 1, true),
        "no map placeholder in the empty state")
    assert(not emptyText:find("0 stops", 1, true), "status line hidden in the hero state")
end
local emptyButtons = buttonsByText()
local heroCta = emptyButtons["hero:Open Dungeon Journal"]
assert(heroCta and heroCta.shown == true,
    "single centred hero CTA shown when no dungeon is selected")
do
    local heroShown = 0
    for label, b in pairs(emptyButtons) do
        if type(label) == "string" and label:find("^hero:") and b.shown then heroShown = heroShown + 1 end
    end
    assert(heroShown == 1, "exactly one hero CTA is visible in the no-dungeon state")
end
assert(heroCta._qrStyle == "primary" and heroCta._point[1] == "TOPLEFT"
    and math.abs(heroCta._point[4] - (480 - heroCta._w / 2)) < 0.01 and heroCta._point[5] == -413,
    "hero CTA is one centred primary button")
assert(heroCta._qrLabel and heroCta._qrLabel._color and heroCta._qrLabel._color[1] > 0.9,
    "hero CTA label is white, not black text")
assert(emptyButtons["Plan pickups"].shown == false and emptyButtons["Go pickups"].shown == false
    and emptyButtons["Go hand-ins"].shown == false and emptyButtons["Cancel journey"].shown == false,
    "bottom action bar hidden in the hero state")
journalToggleCalls = 0
heroCta.scripts.OnClick()
assert(journalToggleCalls == 1, "hero CTA opens Dungeon Journal")
assert(panelFrame().shown == false, "panel hides so the journal is visible")
ns.SunkenTemple.currentDungeon = savedDungeon
fontStrings = {}
ns.SunkenUI.Refresh()
ns.SunkenTemple.Open()
assert(buttonsByText()["hero:Open Dungeon Journal"].shown == false,
    "journal hero CTA disappears once a dungeon is selected")
assert(buttonsByText()["hero:Plan pickups"].shown == true,
    "hero CTA becomes Plan pickups while the selected dungeon has no plan")
assert(buttonsByText()["Plan pickups"].shown == false,
    "bottom action bar stays hidden until a plan exists")
print("ok   no-dungeon state points at Dungeon Journal and opens it")
local mmb = ns.SunkenUI.MinimapButton()
assert(mmb, "minimap button created")
do
    local mmTex
    for _, c in ipairs(mmb.children or {}) do
        if c.kind == "Texture"
            and c._texturePath == "Interface\\AddOns\\DungeonPreflight\\Media\\LogoMinimap" then
            mmTex = c
        end
    end
    assert(mmTex, "minimap button uses the addon logo texture (Media/LogoMinimap)")
end
mmb.scripts.OnClick(mmb)
assert(not panelFrame().shown, "minimap click closes the open panel")
mmb.scripts.OnClick(mmb)
assert(panelFrame().shown, "minimap click reopens the panel")
cursorX, cursorY = 500, 400
mmb.scripts.OnDragStart(mmb)
mmb.scripts.OnUpdate(mmb)
mmb.scripts.OnDragStop(mmb)
assert(math.abs((_G.DungeonPreflightDB or {}).minimapAngle or 99) < 0.001, "minimap drag persists the angle")
print("ok   minimap button toggles the panel and drags with persisted angle")

-- Cold-start isolated fixture: the very first off-view map render (no marker
-- was ever warmed by an earlier on-map render) must prewarm the YOU pill and
-- ring slices during render so the first live tick allocates no UI objects.
do
    local ui = ns.SunkenUI
    assert(ui.Stats().playerMarker == nil, "cold fixture starts before any map marker exists")
    local function countTree(obj)
        local n = 1
        for _, c in ipairs(obj.children or {}) do n = n + countTree(c) end
        return n
    end
    mapInfos[1495] = { mapID = 1495, name = "Far Off", mapType = 2, parentMapID = 1451 }
    worldRects[1495] = { 1.20, 1.30, 1.20, 1.30 }
    local coldStop = { z = 1444, x = 48.4, y = 50.2, npc = "Cold Start",
        actions = { "cold" }, questIDs = { 9901 } }
    ns.SunkenTemple.lastPlan = { seconds = 600,
        origin = { z = 1444, x = 45.144, y = 25.366 }, stops = { coldStop }, travel = {} }
    ns.SunkenTemple.lastActions = { dungeonName = "Sunken Temple", stops = { coldStop },
        completed = {}, inProgress = {}, inside = {}, itemSteps = {}, snapshotWarnings = {},
        counts = { completed = 0, unavailable = 0, blocked = 0, inProgress = 0, stops = 1, quests = 1 },
        notes = {} }
    ns.SunkenTemple.lastForecast = { steps = {} }
    ns.SunkenTemple.lastHearth = nil
    ns.PlayerSpot = function() return { z = 1495, x = 50, y = 50 } end
    ui.Refresh()
    local st = ui.Stats()
    local marker = st.playerMarker
    assert(marker and marker.shown == false, "cold off-view render creates a hidden marker")
    assert(st.player == nil and st.markerPill == nil and ui.MapCue() == nil,
        "cold off-view render leaves no player cue")
    assert(type(marker._qrYouPill) == "table" and #marker._qrYouPill == 9
        and type(marker._qrYouRing) == "table" and #marker._qrYouRing == 9,
        "cold off-view render prewarms all 18 YOU pill/ring slices")
    local shownCold = 0
    for i = 1, 9 do
        if marker._qrYouPill[i] and marker._qrYouPill[i].shown then shownCold = shownCold + 1 end
        if marker._qrYouRing[i] and marker._qrYouRing[i].shown then shownCold = shownCold + 1 end
    end
    assert(shownCold == 0, "prewarmed slices stay hidden while the marker is off-view (got "
        .. shownCold .. " shown)")
    local objectsAfterColdRender = countTree(panelFrame())
    assert(tickers[1] and tickers[1].fn, "live ticker exists for the cold fixture")
    ns.PlayerSpot = function() return { z = 1444, x = 48.4, y = 50.2 } end
    tickers[1].fn()
    local cue = ui.MapCue()
    assert(marker.shown == true and cue and cue.covered == true,
        "first tick reveals the cold marker and computes coverage")
    assert(countTree(panelFrame()) == objectsAfterColdRender,
        "first tick after cold off-view render allocates no UI objects")
    local shownAfterTick = 0
    for i = 1, 9 do
        if marker._qrYouPill[i] and marker._qrYouPill[i].shown then shownAfterTick = shownAfterTick + 1 end
    end
    assert(shownAfterTick > 0, "prewarmed pill slices are shown when the marker enters the map")
    ns.PlayerSpot = nil
    ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions, ns.SunkenTemple.lastForecast =
        nil, nil, nil
end
print("ok   cold off-view render prewarms YOU pill slices (first tick allocation-free)")

-- Render a priced plan: priced order wins over planner order, and every
-- section (future, in-progress, inside, item steps, completed, warnings)
-- plus the per-zone map is populated.
local eggStop = { z = 1425, x = 57.6, y = 86.8, npc = "Ancient Egg",
    actions = { "objective: The Ancient Egg" }, questIDs = { 3447 },
    doneSubsteps = { { id = 9002, kind = "take", label = "objective: An Earlier Step" } } }
local graysonStop = { z = 1444, x = 48.4, y = 50.2, npc = "Lord Grayson Shadowbreaker",
    actions = { "take Chillwind Point" }, questIDs = { 9001 } }
ns.SunkenTemple.lastActions = {
    dungeonName = "Sunken Temple",
    stops = { graysonStop, eggStop },
    completed = { { id = 1, name = "Muigin and Larion" }, { id = 2, name = "A Finished Task" } },
    inProgress = {
        { id = 3, name = "Jammal'an the Prophet", code = "objective_unknown", routable = false },
        { id = 3447, name = "The Ancient Egg", code = "objective_outside", routable = true },
    },
    inside = { { id = 4, name = "The Essence of Eraniku", kind = "take" } },
    itemSteps = { { id = 9101, name = "Token Step", item = { id = 555, name = "Quest token" },
        forQuest = 9102, inside = true } },
    snapshotWarnings = { "quest 3447: turn-in text differs from inside pin" },
    counts = { completed = 2, unavailable = 16, blocked = 12, inProgress = 4, stops = 2, quests = 25 },
    notes = {},
}
ns.SunkenTemple.lastForecast = { steps = {
    { id = 5, name = "To The Hinterlands", kind = "take", future = true,
        location = { kind = "outside", z = 1444, x = 69.5, y = 40.4, npc = "Brohann Caskbelly" } },
    { id = 3447, name = "The Ancient Egg", kind = "objective", future = false,
        location = { kind = "outside", z = 1425, x = 57.6, y = 86.8, npc = "Ancient Egg" } },
    { id = 6, name = "The Stone Circle", kind = "take", future = true,
        location = { kind = "outside", z = 1446, x = 52.6, y = 45.8, npc = "Marvon Rivetseeker" } },
} }
ns.SunkenTemple.lastPlan = { seconds = 1622, origin = { z = 1444, x = 45.144, y = 25.366 },
    stops = { eggStop, graysonStop },
    travel = {
        [1] = { { mode = "flight", text = "Fly to Stormwind City", seconds = 125,
                  from = { z = 1425, x = 50, y = 50 }, to = { z = 1444, x = 20, y = 40 } } },
        [2] = { { mode = "walk", text = "Walk to the Ancient Egg", seconds = 65 },
                { mode = "boat", text = "Boat to Menethil Harbor", seconds = 180,
                  from = { z = 1425, x = 55, y = 55 }, to = { z = 1444, x = 15, y = 45 } },
                { mode = "teleport", text = "Use Hearthstone", seconds = 5,
                  from = { z = 1425, x = 50, y = 50 }, to = { z = 1444, x = 20, y = 40 } } },
    } }
facingStub = math.pi / 2   -- facing west: arrow rotates counter-clockwise from north
-- Hearthstone hint shown above the step list (no BindInfo/API here: the
-- module falls back to the stored hint and prints no cooldown).
ns.SunkenTemple.lastHearth = { action = "bind", zone = 1444, zoneName = "Stormwind City",
    stopIndex = 2, npc = "Brohann Caskbelly", when = "stop", dungeon = "Sunken Temple",
    inn = { name = "Innkeeper Shyria", z = 1444, x = 31.0, y = 43.5 },
    sameZoneHands = 1, saving = 600, priced = true, stopCount = 2 }
fontStrings = {}
local texBefore, tilesBefore, masksBefore = textureCount, setTextureCount, maskCount
local atlasBefore, stringBefore, hearthBefore = atlasSets, stringSetCount, hearthSets
local markerBefore, framesBefore = markerSets, #frames
-- Capture the objects used to draw a priced plan so their layout can be
-- checked again after another identical render.
ns.SunkenUI.Refresh()
local text = allFontText()
assert(hasExactFontText("NEXT"), "next heading rendered")
assert(hasExactFontText("2 stops"), "NEXT header carries its counted pill")
assert(hasExactFontText("\226\128\186") and hasExactFontText("DONE") and hasExactFontText("\226\156\147") and hasExactFontText("2"),
    "DONE header carries its count and collapsed marker")
assert(not text:find("Muigin and Larion", 1, true),
    "DONE section is collapsed by default (no completed rows rendered)")
assert(hasExactFontText("LOCKED") and hasExactFontText("2"), "LOCKED header carries its count")
assert(hasExactFontText("IN PROGRESS") and hasExactFontText("1"),
    "in-progress header carries its count")
assert(hasExactFontText("INSIDE SUNKEN TEMPLE"), "inside header keeps the dungeon name")
assert(hasExactFontText("ITEM STEPS"), "item-steps header rendered")
assert(hasExactFontText("WARNINGS"), "warnings header rendered")
assert(not text:find("(TRAVEL ORDER)", 1, true) and not text:find("FUTURE (LOCKED)", 1, true)
    and not text:find("NO STOP", 1, true), "long parenthetical headings removed")
assert(text:find("HEARTHSTONE", 1, true), "hearthstone heading rendered")
assert(text:find("Bind your hearthstone at stop 2 (Brohann Caskbelly) at Innkeeper Shyria (31.0, 43.5) in Stormwind City", 1, true),
    "hearthstone hint says where (innkeeper + coords) and when")
assert(text:find("about 10m00s saved", 1, true), "hearthstone hint quotes the saving")
assert(text:find("HEARTHSTONE", 1, true) and hasExactFontText("NEXT")
    and text:find("HEARTHSTONE", 1, true) < text:find("DONE", 1, true), "hint sits above the step list")
local eggPos = text:find("Ancient Egg", 1, true)
local graysonPos = text:find("Lord Grayson Shadowbreaker", 1, true)
assert(eggPos and graysonPos and eggPos < graysonPos, "route list follows priced order, not planner order")
assert(hasExactFontText("1") and hasExactFontText("2"), "next steps carry numbered circle labels")
assert(not hasExactFontText("3"), "future numbering lives in marker art, not font labels")
assert(not hasExactFontText("OK"), "done steps are muted bullet lines without disc labels")
assert(not text:find("1 \194\183 ", 1, true) and not text:find("2 \194\183 ", 1, true),
    "stop titles no longer carry the 'N · ' text prefix")
-- Text colours are written on the FontString, no inline |cff codes (which a
-- tinting skin multiplies down to grey).
local function exactFont(textWanted)
    for _, fs in ipairs(fontStrings) do
        if plain(fs.text) == textWanted then return fs end
    end
end
local function colorIs(fs, r, g, b)
    return fs and fs._color and math.abs(fs._color[1] - r) < 0.01
        and math.abs(fs._color[2] - g) < 0.01 and math.abs(fs._color[3] - b) < 0.01
        and fs._color[4] == 1
end
assert(colorIs(exactFont("NEXT"), AR, AG, AB),
    "section headings use the Nightglass accent token (#6FDCF0)")
do
    local dimPill = false
    for _, fs in ipairs(fontStrings) do
        if plain(fs.text) == "2 stops" and colorIs(fs, 156/255, 150/255, 171/255) then
            dimPill = true
        end
    end
    assert(dimPill, "section count pills are painted in the dim tone")
end
assert(hasExactFontText("Stormwind City \194\183 48.4,50.2")
    and hasExactFontText("The Hinterlands \194\183 57.6,86.8"),
    "each stop carries its zone and coords on its own meta line")
assert(ns.SunkenUI.Stats().cards >= 4 and ns.SunkenUI.Stats().cardBars == 1,
    "cards drawn, with one accent rail on the live card only")
-- Route number chips stand in for the "N · " title prefix: one 18px accent
-- disc per NEXT card with the white route number centred in it.
local chipFonts, chipNumbers = {}, {}
for _, fs in ipairs(fontStrings) do
    if fs._qrChip then
        chipFonts[#chipFonts + 1] = fs
        chipNumbers[#chipNumbers + 1] = fs.text
    end
end
assert(#chipFonts == 2, "one route number chip per NEXT card (got " .. #chipFonts .. ")")
assert(chipNumbers[1] == "1" and chipNumbers[2] == "2", "chips carry the map route order")
assert(colorIs(chipFonts[1], 6 / 255, 34 / 255, 42 / 255),
    "stop 1 chip numeral uses the accent ink on the accent disc")
assert(colorIs(chipFonts[2], 233/255, 231/255, 242/255), "later chip numerals use the mockup medallion ink (#e9e7f2)")
for _, fs in ipairs(chipFonts) do
    assert(fs._point and fs._point[1] == "CENTER", "chip number is centred in its disc")
end
do
    local darkOne, whiteTwo = false, false
    for _, fs in ipairs(fontStrings) do
        if fs.text == "1" and colorIs(fs, 6 / 255, 34 / 255, 42 / 255) then darkOne = true end
        if fs.text == "2" and colorIs(fs, 240/255, 238/255, 247/255) then whiteTwo = true end
    end
    assert(darkOne and whiteTwo, "live map badge numeral is accent ink, other badges white")
end
local nextTitleFs, nextLegFs, nextActionFs
for _, fs in ipairs(fontStrings) do
    if type(fs.text) == "string" then
        if fs.text:find("Lord Grayson Shadowbreaker", 1, true) then nextTitleFs = fs end
        if fs.text:find("Fly to Stormwind City", 1, true) then nextLegFs = fs end
        if fs.text == "Take Chillwind Point" then nextActionFs = fs end
    end
end
assert(nextTitleFs and not nextTitleFs.text:find("|cff", 1, true) and colorIs(nextTitleFs, 1, 1, 1),
    "NEXT card title is white")
assert(nextLegFs and not nextLegFs.text:find("|cff", 1, true)
    and colorIs(nextLegFs, 156/255, 150/255, 171/255),
    "NEXT card travel legs read muted so objectives stay loudest")
assert(nextActionFs and not nextActionFs.text:find("|cff", 1, true) and colorIs(nextActionFs, 1, 1, 1),
    "NEXT card action lines are white")
local doneSubFs = exactFont("Objective: An Earlier Step")
assert(doneSubFs and colorIs(doneSubFs, 156/255, 150/255, 171/255),
    "completed substep of the current step is rendered greyed")
assert(text:find("Take Chillwind Point", 1, true), "stop actions rendered")
assert(hasExactFontText("LOCKED") and text:find("To The Hinterlands", 1, true), "locked future steps rendered")
assert(text:find("Jammal'an the Prophet - objective location unknown", 1, true), "unroutable in-progress quest explained")
assert(not text:find("The Ancient Egg - objective location unknown", 1, true), "routed in-progress quest not duplicated")
assert(text:find("INSIDE SUNKEN TEMPLE", 1, true) and text:find("The Essence of Eraniku", 1, true), "inside quests rendered")
assert(text:find("Acquire Quest token for quest 9102 (inside)", 1, true), "item steps rendered")
assert(text:find("DONE", 1, true) and not text:find("Muigin and Larion", 1, true)
    and not text:find("A Finished Task", 1, true), "completed quests stay hidden while DONE is collapsed")
assert(text:find("quest 3447: turn-in text differs from inside pin", 1, true), "warnings rendered")
assert(hasExactFontText("estimate 27m02s") and hasExactFontText("2 stops")
    and hasExactFontText("2 locked") and hasExactFontText("2 done")
    and hasExactFontText("16 unavailable"),
    "status chips carry every stat")
assert(ns.SunkenUI.Stats().chips == 5 and ns.SunkenUI.Stats().chipKinds[1] == "accent"
    and ns.SunkenUI.Stats().chipKinds[2] == "neutral" and ns.SunkenUI.Stats().chipKinds[4] == "good"
    and ns.SunkenUI.Stats().chipKinds[5] == "faint",
    "chips are typed: accent estimate, neutral counts, green done, faint unavailable")
assert(text:find("AZEROTH \194\183 ROUTE OVERVIEW", 1, true), "single world map titled (uppercase tracked pill)")
assert(not text:find("Off this map: Tanaris", 1, true), "Tanaris plots on the world map via its continent rect")
assert(not text:find("Numbers = route stops", 1, true), "map legend removed")
assert(hasExactFontText("walk") and hasExactFontText("flight") and hasExactFontText("boat / tram")
    and hasExactFontText("portal") and hasExactFontText("locked"),
    "map legend is swatch chips with labels")
assert(hasExactFontText("Wheel to zoom \194\183 drag to pan \194\183 double-click to reset"),
    "map wheel/drag hint sits under the legend")
assert(ns.SunkenUI.Stats().legend == 5, "five legend chips rendered")
assert(hasExactFontText("100%"), "zoom readout shows the current zoom percentage")
-- Scroll thumb: the ScrollFrame range comes from GetVerticalScrollRange; an
-- overflowing list shows the 3px accent thumb at the right edge and dragging
-- it to the bottom scrolls the full range.
local savedTexCounts = { setTextureCount, textureCount, maskCount, atlasSets,
    stringSetCount, hearthSets, markerSets }
local listScrollFrame
for _, f in ipairs(frames) do
    if f.kind == "ScrollFrame" and f._w == 374 then listScrollFrame = f end
end
assert(listScrollFrame, "list scroll frame (374 wide) exists")
assert(listScrollFrame._h == 424, "list viewport is 424 tall under the 90px header")
ns.SunkenUI.Refresh()
local deadThumb = ns.SunkenUI.ScrollThumb()
assert(deadThumb and deadThumb.shown == false, "no thumb while the list fits")
listScrollFrame._qrRange = 440
listScrollFrame._qrTop = 100
listScrollFrame._qrBottom = -324
ns.SunkenUI.Refresh()
local listThumb = ns.SunkenUI.ScrollThumb()
assert(listThumb and listThumb.shown, "overflowing list shows the scroll thumb")
assert(listThumb._w == 3, "thumb is the mockup's 3px accent pill")
assert(listThumb._point and listThumb._point[4] == 374 - 5,
    "thumb sits at the list's right edge (x = width - 5)")
local th = listThumb._h
assert(th == 120, "thumb height caps at the mockup's 120px .list-thumb (got " .. tostring(th) .. ")")
assert(listScrollFrame._h - 6 - 120 == 298, "thumb travel is the inset-adjusted 424px viewport height")
listThumb.GetEffectiveScale = function(self) return self._qrScale or 1 end
local function thumbTopOff() return -(listThumb._point[5]) end
local function pressAt(px)
    -- pointer px below the scroll top in UI units; the cursor reports
    -- physical pixels, so multiply by the effective scale
    cursorX, cursorY = 0, (listScrollFrame._qrTop - px) * (listThumb._qrScale or 1)
end
local function dragTo(px)
    pressAt(px)
    listThumb.scripts.OnUpdate(listThumb)
end
-- centre click at scale 1 does not jump (grab offset preserved)
pressAt(thumbTopOff() + 60)
listThumb.scripts.OnMouseDown(listThumb, "LeftButton")
listThumb.scripts.OnUpdate(listThumb)
assert(math.abs(listScrollFrame._qrV) < 1e-6,
    "centre grab at scale 1 does not jump (got " .. tostring(listScrollFrame._qrV) .. ")")
-- same click at effective scale 0.8 (cursor in physical pixels) does not jump
listScrollFrame._qrV = 0
ns.SunkenUI.Refresh()
listThumb._qrScale = 0.8
pressAt(thumbTopOff() + 60)
listThumb.scripts.OnMouseDown(listThumb, "LeftButton")
listThumb.scripts.OnUpdate(listThumb)
assert(math.abs(listScrollFrame._qrV) < 1e-6,
    "centre grab at scale 0.8 does not jump (got " .. tostring(listScrollFrame._qrV) .. ")")
-- off-centre grab near the bottom (grabDy 110), then move 50 UI px down:
-- scroll moves by the pointer delta only, not by click position
listThumb._qrScale = 1
listScrollFrame._qrV = 0
ns.SunkenUI.Refresh()
pressAt(thumbTopOff() + 110)
listThumb.scripts.OnMouseDown(listThumb, "LeftButton")
pressAt(thumbTopOff() + 110 + 50)
listThumb.scripts.OnUpdate(listThumb)
assert(math.abs(listScrollFrame._qrV - 50 / (listScrollFrame._h - 6 - 120) * 440) < 0.5,
    "off-centre grab moves by the pointer delta only (got " .. tostring(listScrollFrame._qrV) .. ")")
-- bottom endpoint: travel = 424 - 6 - 120 = 298, thumb bottom on list bottom
pressAt(thumbTopOff() + 60)
listThumb.scripts.OnMouseDown(listThumb, "LeftButton")
dragTo(2000)
assert(math.abs(listScrollFrame._qrV - 440) < 0.5,
    "drag past the bottom clamps to the full range (got " .. tostring(listScrollFrame._qrV) .. ")")
assert(thumbTopOff() == 6 + (listScrollFrame._h - 6 - 120),
    "thumb top stops at 6 + travel (got " .. tostring(thumbTopOff()) .. ")")
assert(thumbTopOff() + th == listScrollFrame._h, "thumb bottom lands exactly on the list bottom")
dragTo(-2000)
assert(math.abs(listScrollFrame._qrV) < 0.5,
    "drag past the top clamps to zero (got " .. tostring(listScrollFrame._qrV) .. ")")
assert(thumbTopOff() == 6, "thumb returns to its 6px top inset")
listThumb.scripts.OnMouseUp(listThumb, "LeftButton")
-- Stationary re-grab at a non-zero fractional thumb position must not move
-- the content (the drawn thumb offset is floored; deriving scroll from it
-- snapped 120 -> 97.56 on a long list).
listThumb._qrScale = 1
listScrollFrame._qrRange = 10000
listScrollFrame._qrV = 120
listScrollFrame.scripts.OnVerticalScroll(listScrollFrame)
assert(listThumb._h == 24, "long list uses the 24px minimum thumb")
assert(thumbTopOff() == 6 + math.floor(120 / 10000 * (listScrollFrame._h - 6 - 24)),
    "fractional scroll position is floored for drawing")
pressAt(thumbTopOff() + 12)
listThumb.scripts.OnMouseDown(listThumb, "LeftButton")
listThumb.scripts.OnUpdate(listThumb)
assert(listScrollFrame._qrV == 120,
    "stationary re-grab keeps the exact scroll offset (got " .. tostring(listScrollFrame._qrV) .. ")")
-- pointer movement applies as a delta from the grab point
pressAt(thumbTopOff() + 12 + 41)
listThumb.scripts.OnUpdate(listThumb)
assert(math.abs(listScrollFrame._qrV - (120 + 41 / (listScrollFrame._h - 6 - 24) * 10000)) < 0.5,
    "delta drag from a fractional position (got " .. tostring(listScrollFrame._qrV) .. ")")
-- A refresh during the hold resets the list scroll to 0 (render() does
-- listScroll:SetVerticalScroll(0)); the next 1px pointer move must apply the
-- delta to the live offset, not to the value cached at mouse-down.
listThumb.scripts.OnMouseUp(listThumb, "LeftButton")
listScrollFrame._qrRange = 10000
listScrollFrame._qrV = 5000.7
listScrollFrame.scripts.OnVerticalScroll(listScrollFrame)
local grabPx = thumbTopOff() + 12
pressAt(grabPx)
listThumb.scripts.OnMouseDown(listThumb, "LeftButton")
listScrollFrame._qrV = 0
listScrollFrame.scripts.OnVerticalScroll(listScrollFrame)
pressAt(grabPx + 1)
listThumb.scripts.OnUpdate(listThumb)
assert(math.abs(listScrollFrame._qrV - (1 / (listScrollFrame._h - 6 - 24) * 10000)) < 0.5,
    "refresh during drag: 1px move applies delta to the live scroll (got "
    .. tostring(listScrollFrame._qrV) .. ")")
listThumb.scripts.OnMouseUp(listThumb, "LeftButton")
listScrollFrame._qrRange = 0
listScrollFrame._qrV = 0
ns.SunkenUI.Refresh()
assert(listThumb.shown == false, "thumb hides again when the list fits")

-- Scrollbar boundedness regression: wheel and thumb stay inside the scroll
-- range/viewport, including stale offsets, range shrink, range 0, NaN/secret
-- values and missing APIs; the showBar=false map scroll keeps no wheel handler.
-- Wrapped in a function so Lua 5.1's 200-local main-chunk limit is untouched.
_qrTestScroll = function()
local mapScrollFrame
for _, f in ipairs(frames) do
    if f.kind == "ScrollFrame" and f._w == 536 then mapScrollFrame = f end
end
assert(mapScrollFrame, "map scroll frame (536 wide) exists")
assert(type(mapScrollFrame.scripts.OnMouseWheel) == "function",
    "map overflow scroll has its own wheel handler (canvas still owns zoom when hit)")

local function thumbInsideViewport(label)
    local top = thumbTopOff()
    local bottom = top + listThumb._h
    assert(type(top) == "number" and top == top,
        label .. ": thumb top is finite (got " .. tostring(top) .. ")")
    assert(top >= 6 - 1e-6,
        label .. ": thumb top stays inside the viewport (got " .. tostring(top) .. ")")
    assert(bottom <= listScrollFrame._h + 1e-6,
        label .. ": thumb bottom stays inside the viewport (got " .. tostring(bottom) .. ")")
end

-- Wheel at both ends of a range clamps; the thumb is redrawn inside.
listScrollFrame._qrRange = 440
listScrollFrame._qrV = 0
listScrollFrame.scripts.OnVerticalScroll(listScrollFrame)
listScrollFrame.scripts.OnMouseWheel(listScrollFrame, 1)
assert(listScrollFrame._qrV == 0,
    "wheel up at the top stays at 0 (got " .. tostring(listScrollFrame._qrV) .. ")")
for _ = 1, 30 do listScrollFrame.scripts.OnMouseWheel(listScrollFrame, -1) end
assert(math.abs(listScrollFrame._qrV - 440) < 1e-6,
    "wheel down past the bottom clamps to the range (got " .. tostring(listScrollFrame._qrV) .. ")")
thumbInsideViewport("wheel down to bottom")
listScrollFrame.scripts.OnMouseWheel(listScrollFrame, -1)
assert(math.abs(listScrollFrame._qrV - 440) < 1e-6,
    "wheel down at the bottom stays at the range (got " .. tostring(listScrollFrame._qrV) .. ")")
listScrollFrame.scripts.OnMouseWheel(listScrollFrame, 1)
assert(math.abs(listScrollFrame._qrV - 410) < 1e-6,
    "wheel up from the bottom steps inside the range (got " .. tostring(listScrollFrame._qrV) .. ")")
thumbInsideViewport("wheel up from bottom")

-- Valid zero range: wheel never moves content and a stale offset is cleared.
listScrollFrame._qrRange = 0
listScrollFrame._qrV = 0
listScrollFrame.scripts.OnVerticalScroll(listScrollFrame)
listScrollFrame.scripts.OnMouseWheel(listScrollFrame, -1)
assert(listScrollFrame._qrV == 0,
    "range 0 wheel leaves offset at 0 (got " .. tostring(listScrollFrame._qrV) .. ")")
assert(listThumb.shown == false, "range 0 keeps the thumb hidden")
listScrollFrame._qrV = 250
listScrollFrame.scripts.OnMouseWheel(listScrollFrame, -1)
assert(listScrollFrame._qrV == 0,
    "range 0 wheel clears a stale offset (got " .. tostring(listScrollFrame._qrV) .. ")")

-- Huge / negative external offsets keep the drawn thumb inside the viewport.
listScrollFrame._qrRange = 440
listScrollFrame._qrV = 2000
listScrollFrame.scripts.OnVerticalScroll(listScrollFrame)
assert(listThumb.shown, "overflowing list shows the thumb for stale offset test")
thumbInsideViewport("stale high offset")
listScrollFrame._qrV = 1e12
listScrollFrame.scripts.OnVerticalScroll(listScrollFrame)
thumbInsideViewport("huge stale offset")
listScrollFrame._qrV = -50
listScrollFrame.scripts.OnVerticalScroll(listScrollFrame)
thumbInsideViewport("stale negative offset")

-- A future range shrink re-derives the thumb height/position and clamps wheel.
listScrollFrame._qrRange = 10000
listScrollFrame._qrV = 5000
listScrollFrame.scripts.OnVerticalScroll(listScrollFrame)
assert(listThumb._h == 24, "long list uses the 24px minimum thumb before shrink")
listScrollFrame._qrRange = 440
listScrollFrame.scripts.OnScrollRangeChanged(listScrollFrame)
assert(listThumb._h == 120, "range shrink restores the 120px thumb height")
thumbInsideViewport("after range shrink")
-- Drag after the shrink uses the current travel (not the old 24px thumb).
listThumb.GetEffectiveScale = function(self) return self._qrScale or 1 end
listThumb._qrScale = 0.8
listScrollFrame._qrTop = 100
listScrollFrame._qrBottom = -324
pressAt(thumbTopOff() + 60)
listThumb.scripts.OnMouseDown(listThumb, "LeftButton")
dragTo(2000)
assert(math.abs(listScrollFrame._qrV - 440) < 0.5,
    "drag after range shrink clamps to the new range at scale 0.8 (got "
    .. tostring(listScrollFrame._qrV) .. ")")
thumbInsideViewport("drag after range shrink")
listThumb.scripts.OnMouseUp(listThumb, "LeftButton")
listThumb._qrScale = 1
-- Range shrinks between drag events without an explicit event: travel must
-- still use the new range's thumb height.
listScrollFrame._qrRange = 10000
listScrollFrame._qrV = 1000
listScrollFrame.scripts.OnVerticalScroll(listScrollFrame)
local grabAt = thumbTopOff() + 12
pressAt(grabAt)
listThumb.scripts.OnMouseDown(listThumb, "LeftButton")
listScrollFrame._qrRange = 440
listScrollFrame.scripts.OnVerticalScroll(listScrollFrame) -- stale scroll 1000
pressAt(grabAt + 40)
listThumb.scripts.OnUpdate(listThumb)
assert(listScrollFrame._qrV >= 0 and listScrollFrame._qrV <= 440,
    "drag during range shrink stays inside the new range (got "
    .. tostring(listScrollFrame._qrV) .. ")")
thumbInsideViewport("drag during range shrink")
listThumb.scripts.OnMouseUp(listThumb, "LeftButton")
listScrollFrame.scripts.OnMouseWheel(listScrollFrame, 1)
assert(listScrollFrame._qrV >= 0 and listScrollFrame._qrV <= 440,
    "wheel after range shrink stays inside the new range (got "
    .. tostring(listScrollFrame._qrV) .. ")")

-- NaN offsets/deltas/ranges stay finite and safe.
listScrollFrame._qrRange = 440
listScrollFrame._qrV = 0 / 0
local okNaN, errNaN = pcall(listScrollFrame.scripts.OnVerticalScroll, listScrollFrame)
assert(okNaN and type(thumbTopOff()) == "number" and thumbTopOff() == thumbTopOff(),
    "NaN offset does not poison thumb geometry (got " .. tostring(thumbTopOff())
    .. " err=" .. tostring(errNaN) .. ")")
assert(type(listThumb._h) == "number" and listThumb._h == listThumb._h,
    "NaN offset keeps thumb height finite")
thumbInsideViewport("NaN offset")
listScrollFrame._qrV = 200
local okWheelNaN, errWheelNaN = pcall(listScrollFrame.scripts.OnMouseWheel, listScrollFrame, 0 / 0)
assert(okWheelNaN and listScrollFrame._qrV == 200,
    "NaN wheel delta is ignored (got " .. tostring(listScrollFrame._qrV)
    .. " err=" .. tostring(errWheelNaN) .. ")")
listScrollFrame._qrRange = 0 / 0
listScrollFrame._qrV = 0
local okRangeNaN, errRangeNaN = pcall(listScrollFrame.scripts.OnVerticalScroll, listScrollFrame)
assert(okRangeNaN and listThumb.shown == false,
    "NaN range treated as zero (err=" .. tostring(errRangeNaN) .. ")")

-- Secret values (fake issecretvalue marks 999) are ignored before compare/math.
listScrollFrame._qrRange = 440
listScrollFrame._qrV = 200
listScrollFrame.scripts.OnMouseWheel(listScrollFrame, 999)
assert(listScrollFrame._qrV == 200,
    "secret wheel delta is ignored (got " .. tostring(listScrollFrame._qrV) .. ")")
listScrollFrame._qrV = 999
listScrollFrame.scripts.OnVerticalScroll(listScrollFrame)
thumbInsideViewport("secret offset")
listScrollFrame._qrRange = 999
listScrollFrame._qrV = 0
listScrollFrame.scripts.OnVerticalScroll(listScrollFrame)
assert(listThumb.shown == false, "secret range treated as zero")

-- Secret sentinel: even type/compare/arithmetic must not touch it.
do
    local secret = setmetatable({}, {
        __lt = function() error("secret compared") end,
        __le = function() error("secret compared") end,
        __eq = function() error("secret compared") end,
        __add = function() error("secret arithmetic") end,
        __sub = function() error("secret arithmetic") end,
        __mul = function() error("secret arithmetic") end,
        __div = function() error("secret arithmetic") end,
        __unm = function() error("secret arithmetic") end,
    })
    local realType, realIsSecret = type, issecretvalue
    local function secretType(v)
        if rawequal(v, secret) then return "number" end
        return realType(v)
    end
    local function secretIsSecret(v)
        if rawequal(v, secret) then return true end
        return realIsSecret(v)
    end
    local function guarded(label, fn)
        type, issecretvalue = secretType, secretIsSecret
        local ok, err = pcall(fn)
        type, issecretvalue = realType, realIsSecret
        assert(ok, label .. ": " .. tostring(err))
    end
    listScrollFrame._qrRange = 440
    listScrollFrame._qrV = secret
    guarded("secret sentinel offset", function()
        listScrollFrame.scripts.OnVerticalScroll(listScrollFrame)
    end)
    thumbInsideViewport("secret sentinel offset")
    listScrollFrame._qrV = 200
    guarded("secret sentinel wheel delta", function()
        listScrollFrame.scripts.OnMouseWheel(listScrollFrame, secret)
    end)
    assert(listScrollFrame._qrV == 200,
        "secret sentinel wheel delta leaves offset unchanged (got "
        .. tostring(listScrollFrame._qrV) .. ")")
    listScrollFrame._qrV = 0
    listScrollFrame._qrRange = secret
    guarded("secret sentinel range", function()
        listScrollFrame.scripts.OnVerticalScroll(listScrollFrame)
    end)
    assert(listThumb.shown == false, "secret sentinel range treated as zero")
end

-- Valid zero range from GetVerticalScrollRange wins over a legacy fallback;
-- a missing primary API falls back to GetScrollRange.
do
    local savedLegacy = listScrollFrame.GetScrollRange
    listScrollFrame._qrRange = 0
    listScrollFrame._qrV = 0
    listScrollFrame.GetScrollRange = function() return 440 end
    listScrollFrame.scripts.OnVerticalScroll(listScrollFrame)
    assert(listThumb.shown == false,
        "valid zero GetVerticalScrollRange is not overridden by legacy GetScrollRange")
    local savedPrimary = listScrollFrame.GetVerticalScrollRange
    listScrollFrame.GetVerticalScrollRange = nil
    listScrollFrame.scripts.OnScrollRangeChanged(listScrollFrame)
    assert(listThumb.shown == true,
        "missing GetVerticalScrollRange falls back to GetScrollRange")
    listScrollFrame.GetVerticalScrollRange = savedPrimary
    listScrollFrame.GetScrollRange = savedLegacy
end

-- Missing APIs never error, and no API-less wheel can call a nil setter.
do
    local savedRange = listScrollFrame.GetVerticalScrollRange
    local savedLegacyRange = listScrollFrame.GetScrollRange
    local savedGet = listScrollFrame.GetVerticalScroll
    local savedSet = listScrollFrame.SetVerticalScroll
    listScrollFrame.GetVerticalScrollRange = nil
    listScrollFrame.GetScrollRange = nil
    listScrollFrame.GetVerticalScroll = nil
    listScrollFrame.SetVerticalScroll = nil
    local okRange, errRange = pcall(listScrollFrame.scripts.OnVerticalScroll, listScrollFrame)
    assert(okRange, "missing scroll range/getter API does not error: " .. tostring(errRange))
    assert(listThumb.shown == false, "missing scroll range API hides the thumb")
    local okWheel, errWheel = pcall(listScrollFrame.scripts.OnMouseWheel, listScrollFrame, -1)
    assert(okWheel, "missing scroll APIs wheel does not error: " .. tostring(errWheel))
    listScrollFrame.GetVerticalScrollRange = savedRange
    listScrollFrame.GetScrollRange = savedLegacyRange
    listScrollFrame.GetVerticalScroll = savedGet
    listScrollFrame.SetVerticalScroll = savedSet
end

-- Engine-style OnVerticalScroll fires synchronously from SetVerticalScroll:
-- wheel sets once, the handler runs without recursion and updates the thumb.
do
    local realSet = listScrollFrame.SetVerticalScroll
    local fires, depth = 0, 0
    listScrollFrame.SetVerticalScroll = function(self, v)
        realSet(self, v)
        fires = fires + 1
        depth = depth + 1
        assert(depth <= 2, "OnVerticalScroll recursion detected")
        local handler = self.scripts and self.scripts.OnVerticalScroll
        if handler then handler(self) end
        depth = depth - 1
    end
    listScrollFrame._qrRange = 440
    listScrollFrame._qrV = 0
    listScrollFrame.scripts.OnVerticalScroll(listScrollFrame)
    listScrollFrame.scripts.OnMouseWheel(listScrollFrame, -1)
    assert(fires == 1, "wheel issues one SetVerticalScroll (got " .. tostring(fires) .. ")")
    assert(math.abs(listScrollFrame._qrV - 30) < 1e-6,
        "wheel step with live OnVerticalScroll lands at 30 (got "
        .. tostring(listScrollFrame._qrV) .. ")")
    thumbInsideViewport("live OnVerticalScroll")
    local before = thumbTopOff()
    listScrollFrame.SetVerticalScroll(listScrollFrame, 220)
    assert(thumbTopOff() > before,
        "engine-style SetVerticalScroll updates the thumb through OnVerticalScroll")
    listScrollFrame.SetVerticalScroll = realSet
    listScrollFrame._qrRange = 0
    listScrollFrame._qrV = 0
    listScrollFrame.scripts.OnVerticalScroll(listScrollFrame)
    assert(listThumb.shown == false, "thumb hidden after bounded scroll tests")
end
end
_qrTestScroll()
_qrTestScroll = nil

setTextureCount, textureCount, maskCount, atlasSets, stringSetCount, hearthSets, markerSets =
    savedTexCounts[1], savedTexCounts[2], savedTexCounts[3], savedTexCounts[4],
    savedTexCounts[5], savedTexCounts[6], savedTexCounts[7]
assert(not text:find("ROUTE ORDER", 1, true), "route order chips removed")
assert(setTextureCount - tilesBefore == 8, "world art drawn as 8 layer tiles")
local canvasSized, canvasBorderCleared = false, false
for _, f in ipairs(frames) do
    if f._w == 536 and f._h == 338 then
        canvasSized = true
        if not f._bdBorder then canvasBorderCleared = true end
    end
end
assert(canvasSized, "map canvas is the mockup's 536x338 map card")
assert(canvasBorderCleared, "map canvas border removed")
assert(textureCount - texBefore >= 15, "timeline discs, connectors and map pins drawn")
-- 3 list glyphs (2 action discs + 1 greyed done-substep disc; DONE rows are
-- collapsed so their green dots are not drawn)
-- + 2 stop badges x 2 discs + 2 locked future markers x 2 discs
-- + 2 route number chip discs (masked circles, same helper as the leg dots)
assert(maskCount - masksBefore == 0, "round discs come from the anti-aliased df-disc texture, no portrait masks in the normal render (delta " .. tostring(maskCount - masksBefore) .. ")")
assert(markerSets - markerBefore == 0, "numbered marker badges replaced by card number tabs")
local flyPos = text:find("Fly to Stormwind City", 1, true)
assert(flyPos and eggPos < flyPos and flyPos < graysonPos, "travel legs render inside their destination card, under its title")
local walkPos = text:find("Walk to the Ancient Egg", 1, true)
assert(walkPos and graysonPos < walkPos, "second hop legs render inside the second card")
assert(text:find("Use Hearthstone", 1, true), "teleport travel legs render")
assert(hasExactFontText("2m05s") and hasExactFontText("1m05s") and hasExactFontText("3m00s")
    and hasExactFontText("0m05s"), "travel durations render as separate duration pills")
assert(atlasSets - atlasBefore == 7, "flight, walk and ferry glyph icons in cards and on the map")
assert(hearthSets - hearthBefore == 2, "hearthstone glyph in the card and icon on the map")
-- Hovering a step highlights its journey part on the map.
local function shownSegs(obj)
    local n = 0
    if obj.qrHighlight and obj.shown then n = n + 1 end
    for _, c in ipairs(obj.children or {}) do n = n + shownSegs(c) end
    return n
end
local zone
for i = framesBefore + 1, #frames do
    if frames[i].scripts.OnEnter and not zone then zone = frames[i] end
end
assert(zone, "step hover zones exist")
assert(shownSegs(panelFrame()) == 0, "no journey highlight before hover")
zone.scripts.OnEnter(zone)
assert(shownSegs(panelFrame()) >= 1, "hover shows the journey highlight on the map")
zone.scripts.OnLeave(zone)
assert(shownSegs(panelFrame()) == 0, "leaving the step hides the journey highlight")
-- While pricing runs, no steps are shown at all - only the loader.
ns.SunkenTemple.lastHearth = nil
ns.SunkenTemple.pricing = { mode = "estimate", done = 12, total = 25 }
fontStrings = {}
ns.SunkenUI.Refresh()
local pricingText = allFontText()
assert(pricingText:find("Pricing routes... 12/25", 1, true), "pricing loader shows phase and progress while computing")
assert(pricingText:find("Planning routes...", 1, true), "pricing placeholder shown instead of steps")
assert(not pricingText:find("Shortest Path Forever", 1, true), "no stale Shortest Path Forever label")
assert(not pricingText:find("Brohann Caskbelly", 1, true), "no interim steps shown while pricing")
local barFound = false
local function findBar(root)
    for _, c in ipairs(root.children or {}) do
        if c.kind == "Texture" and c._h == 2 and c._w == math.floor(928 * 12 / 25) then barFound = true end
        findBar(c)
    end
end
findBar(panelFrame())
assert(barFound, "pricing draws its progress fraction under the hairline")
assert(buttonsByText()["Plan pickups"]._qrDisabled == true, "route actions locked while pricing")
local callsBeforeLock = #calls
buttonsByText()["Plan pickups"].scripts.OnClick()
assert(#calls == callsBeforeLock, "disabled action button ignores clicks")
assert(buttonsByText()["Cancel journey"]._qrDisabled ~= true, "Cancel stays live while pricing")
ns.SunkenTemple.pricing = nil
assert(#fontCalls == 0, "panel never routes text colour through EUI S.Font")
-- Solid map lines: the bowed bezier drawn as short rotated segments (not a
-- dotted grid, not one straight chord); the player is the classic minimap
-- arrow; stop badges and locked markers are round.
local rotatedLines, arrowMarker, arrowRot, roundBadges = 0, false, nil, 0
local hiRots, longSeg = {}, 0
local function walkRegions(obj)
    for _, c in ipairs(obj.children or {}) do
        if hasRot(c) and c._h and c._h <= 4 then
            rotatedLines = rotatedLines + 1
            if c._w and c._w > 18 then longSeg = longSeg + 1 end
            if c.qrHighlight then hiRots[#hiRots + 1] = c._rot end
        end
        if c._texturePath == "Interface\\Minimap\\MinimapArrow" then
            arrowMarker = true
            arrowRot = c._rot
        end
        if c.kind == "Texture" and c._w == 26 and c._h == 26 then roundBadges = roundBadges + 1 end
        walkRegions(c)
    end
end
walkRegions(panelFrame())
assert(rotatedLines >= 8, "map route lines are solid rotated curve segments, not dots")
assert(longSeg == 0, "curve segments are short pieces, not one straight chord")
local minRot, maxRot = math.huge, -math.huge
for _, rot in ipairs(hiRots) do
    if rot < minRot then minRot = rot end
    if rot > maxRot then maxRot = rot end
end
assert(#hiRots >= 2 and maxRot - minRot > 0.02, "hover highlight follows the bowed bezier (rotations vary)")
assert(not arrowMarker, "player marker is the nightglass YOU dot, not the minimap arrow")
assert(hasExactFontText("YOU"), "player dot carries the YOU pill")
assert(roundBadges == 2, "each route stop is a round badge")
-- Card ground sits on the scroll holder (BACKGROUND), never on the card
-- Button: Button is a child frame, so its textures paint over the holder's
-- OVERLAY fontstrings and grey out every card line whatever the text colour.
local cardGrounds, cardBars = 0, 0
for _, f in ipairs(frames) do
    if f._qrBg then
        assert(f._qrBg._owner ~= f, "card ground is on the holder, not over the text")
        assert(f._qrW == 358 and f._qrH and f._qrH > 1, "card ground sized to the finished card")
        cardGrounds = cardGrounds + 1
        if f._qrBar then
            assert(f._qrBar._owner ~= f, "card accent bar is on the holder too")
            cardBars = cardBars + 1
        end
    end
end
assert(cardGrounds >= 4, "card grounds drawn for stops and locked cards")
assert(cardBars == 1, "only the live stop card carries the accent rail on the holder (got " .. cardBars .. ")")
do
    local tinted, neutral = 0, 0
    for _, f in ipairs(frames) do
        if f._qrBg and f._qrW == 358 and f._qrWash then
            local c = f._qrWash
            -- cur: rgba(58,82,92,.66) -> rgba(18,24,32,.93)
            if math.abs(c[1] - 58 / 255) < 0.01 and math.abs(c[2] - 82 / 255) < 0.01
                and math.abs(c[3] - 92 / 255) < 0.01 and math.abs(c[4] - 0.66) < 0.01
                and math.abs(c[5] - 18 / 255) < 0.01 and math.abs(c[6] - 24 / 255) < 0.01
                and math.abs(c[7] - 32 / 255) < 0.01 and math.abs(c[8] - 0.93) < 0.01 then
                tinted = tinted + 1
            -- normal: rgba(36,41,56,.86) -> rgba(20,23,32,.90)
            elseif math.abs(c[1] - 36 / 255) < 0.01 and math.abs(c[2] - 41 / 255) < 0.01
                and math.abs(c[3] - 56 / 255) < 0.01 and math.abs(c[4] - 0.86) < 0.01
                and math.abs(c[5] - 20 / 255) < 0.01 and math.abs(c[6] - 23 / 255) < 0.01
                and math.abs(c[7] - 32 / 255) < 0.01 and math.abs(c[8] - 0.90) < 0.01 then
                neutral = neutral + 1
            end
        end
    end
    assert(tinted == 1, "stop 1 card ground is accent-tinted (got " .. tinted .. ")")
    assert(neutral == 1, "later stop card ground stays neutral (got " .. neutral .. ")")
end
-- Cards keep their ground and the left accent rail, with no outline around
-- the card itself (the only accent line on a step is the rail).
for _, f in ipairs(frames) do
    if f._qrBg then
        assert(f._qrBorder == nil, "no accent border around the step card")
        if f._qrBar then
            assert(f._qrBar._owner ~= f, "accent bar is on the holder, not the Button")
            assert(f._qrBar._layer == "ARTWORK", "accent bar sits above the card ground")
            assert(f._qrBar._w == 3 and f._qrBar._h == f._qrH - 14, "accent rail spans the card height")
            assert(math.abs(f._qrBar._rgba[1] - AR) < 0.01 and math.abs(f._qrBar._rgba[2] - AG) < 0.01
                and math.abs(f._qrBar._rgba[3] - AB) < 0.01, "accent bar uses the Nightglass accent")
        else
            assert(f._qrBg, "locked cards still have a ground")
        end
    end
end
-- The only accent bar on a live card is the 2px left line (no thin 1px
-- accent outlines left over on the artwork layer).
local thinAccentBars = 0
for _, f in ipairs(frames) do
    if f._qrBg and f._qrBar and (f._qrBar._w == 1 or f._qrBar._h == 1) then
        thinAccentBars = thinAccentBars + 1
    end
end
assert(thinAccentBars == 0, "no 1px accent outlines on cards")
-- Route number chips: an 18px accent disc with the white route number
-- centred, in route order, standing in for the "N · " title prefix.
local function collectTextures(root, out)
    out = out or {}
    for _, c in ipairs(root.children or {}) do
        if c.kind == "Texture" then out[#out + 1] = c end
        collectTextures(c, out)
    end
    return out
end
local panelTexs = collectTextures(panelFrame())
local accentChips, darkChips, minimapBadges = {}, {}, 0
for _, t in ipairs(panelTexs) do
    if t._w == 24 and t._h == 24 and t._gradient and t.kind == "Texture"
        and t._texturePath == "Interface\\AddOns\\DungeonPreflight\\Media\\df-disc"
        and t._gradient[1] == "VERTICAL" then
        local g = t._gradient
        -- .med.cur gradient #9cebf7 -> #5ccbde (min stop = bottom first)
        if math.abs(g[2] - 92 / 255) < 0.01 and math.abs(g[3] - 203 / 255) < 0.01
            and math.abs(g[4] - 222 / 255) < 0.01
            and math.abs(g[6] - 156 / 255) < 0.01 and math.abs(g[7] - 235 / 255) < 0.01
            and math.abs(g[8] - 247 / 255) < 0.01 then
            accentChips[#accentChips + 1] = t
        end
    end
    if t._w == 21 and t._h == 21 and t._vcolor and t.kind == "Texture"
        and math.abs(t._vcolor[1] - 0.043) < 0.01 and math.abs(t._vcolor[2] - 0.055) < 0.01
        and math.abs(t._vcolor[3] - 0.078) < 0.01 then
        darkChips[#darkChips + 1] = t
    end
    if t._texturePath == "Interface\\Minimap\\UI-Minimap-Background"
        or t._texturePath == "Interface\\Minimap\\MiniMap-TrackingBorder" then
        minimapBadges = minimapBadges + 1
    end
end
assert(#chipFonts == 2, "one route number chip per NEXT card (got " .. #chipFonts .. ")")
assert(#accentChips >= 1 and #darkChips >= 1,
    "stop 1 chip is a solid accent disc and later chips are near-black discs (accent "
    .. #accentChips .. ", dark " .. #darkChips .. ")")
assert(minimapBadges == 0, "chips no longer draw the dark minimap backdrop or its stray tracking ring")
for _, t in ipairs(accentChips) do
    assert(t._point and t._point[1] == "CENTER" and t._point[3] == "TOPLEFT"
        and math.abs(t._point[4] - 23) < 0.01,
        "chip gradient disc is centred on x=23 in the card's left gutter")
end
for _, fs in ipairs(chipFonts) do
    assert(fs._point and fs._point[1] == "CENTER" and fs._point[3] == "TOPLEFT"
        and math.abs(fs._point[4] - 23) < 0.01,
        "chip number is centred on the disc centre (x=23 in the gutter)")
end
-- DONE rows: green check-dot in C.done (7fb069) instead of a grey bullet.
local greenDots = 0
for _, t in ipairs(panelTexs) do
    local tc = t._vcolor or t._rgba
    if tc and t._w == 8 and t._h == 8
        and math.abs(tc[1] - 0.549) < 0.01 and math.abs(tc[2] - 0.769) < 0.01
        and math.abs(tc[3] - 0.478) < 0.01 then
        greenDots = greenDots + 1
    end
end
assert(greenDots == 0, "collapsed DONE draws no check-dot rows (got " .. greenDots .. ")")
-- Secondary groups are tinted inset panels: dark wash on BACKGROUND plus a
-- 3px left tick on ARTWORK, amber for warning lines, slate for the rest.
local amberPanels, slatePanels, amberTicks, slateTicks = 0, 0, 0, 0
local amberRoles, slateRoles = {}, {}
local function rgbaIs(t, r, g, b)
    return t._rgba and math.abs(t._rgba[1] - r) < 0.01 and math.abs(t._rgba[2] - g) < 0.01
        and math.abs(t._rgba[3] - b) < 0.01
end
for _, t in ipairs(panelTexs) do
    if t.qrSurface and t.qrSurface:find("^insetA") then
        amberPanels = amberPanels + 1
        amberRoles[t.qrSurface] = true
    elseif t.qrSurface and t.qrSurface:find("^insetS") then
        slatePanels = slatePanels + 1
        slateRoles[t.qrSurface] = true
    end
    if t._layer == "ARTWORK" and t._w == 3 and t._h and t._h > 20 then
        if rgbaIs(t, 232/255, 174/255, 92/255) then amberTicks = amberTicks + 1
        elseif rgbaIs(t, 156/255, 150/255, 171/255) then slateTicks = slateTicks + 1 end
    end
end
assert(amberPanels > 0 and slatePanels > 0, "inset panels are drawn as rounded plates")
local amberPlateCount, slatePlateCount = 0, 0
for _ in pairs(amberRoles) do amberPlateCount = amberPlateCount + 1 end
for _ in pairs(slateRoles) do slatePlateCount = slatePlateCount + 1 end
assert(amberPlateCount == 3,
    "in-progress, item-steps and warnings panels are amber-washed (got " .. amberPlateCount .. ")")
assert(slatePlateCount == 1, "inside panel is slate-washed (got " .. slatePlateCount .. ")")
assert(amberTicks == 0 and slateTicks == 0,
    "mockup insets carry no left tick (got " .. amberTicks .. "/" .. slateTicks .. ")")
-- Route timeline rail: 2px accent-gradient segments in the inter-card gaps,
-- BACKGROUND/0 above the card ground (-1) and clear of all text.
local railFound = 0
for _, t in ipairs(panelTexs) do
    if t.qrRail and t.shown and t._layer == "BACKGROUND" and t._sublevel == 0 and t._w == 2 then
        railFound = railFound + 1
    end
end
assert(railFound == 0, "pricing placeholder draws no rail segments (got " .. railFound .. ")")
-- Secret or missing facing never rotates (no arithmetic on a secret value).
local function arrowRotsAfterRefresh()
    local rots = 0
    local function walk(o)
        for _, c in ipairs(o.children or {}) do
            if c._texturePath == "Interface\\Minimap\\MinimapArrow" and hasRot(c) then rots = rots + 1 end
            walk(c)
        end
    end
    walk(panelFrame())
    return rots
end
facingStub = 999   -- issecretvalue(999) is true in this fake
local rotsBefore = arrowRotsAfterRefresh()
ns.SunkenUI.Refresh()
assert(arrowRotsAfterRefresh() == rotsBefore, "secret GetPlayerFacing rotates nothing")
facingStub = nil
ns.SunkenUI.Refresh()
assert(arrowRotsAfterRefresh() == rotsBefore, "missing GetPlayerFacing rotates nothing")
print("ok   route order, sections, completed quests and single continent map render from a priced plan")

-- DONE toggle: expanding shows the completed rows and flips the marker; a
-- second click collapses them again. Header button is a transparent hit area.
local doneToggle = buttonsByText()["DONE"]
assert(doneToggle and doneToggle.scripts and doneToggle.scripts.OnClick,
    "DONE header is a clickable button")
fontStrings = {}
doneToggle.scripts.OnClick()
local expandedText = allFontText()
assert(hasExactFontText("\226\140\132") and hasExactFontText("DONE") and hasExactFontText("\226\156\147") and hasExactFontText("2"),
    "expanded DONE header flips its marker")
assert(DungeonPreflightDB.ui and DungeonPreflightDB.ui.doneCollapsed == false,
    "expanding DONE persists the state in DungeonPreflightDB.ui")
assert(expandedText:find("Muigin and Larion", 1, true)
    and expandedText:find("A Finished Task", 1, true),
    "expanded DONE lists the completed quests")
local greenExpanded = 0
local function countGreen(root)
    for _, c in ipairs(root.children or {}) do
        local cc = c._vcolor or c._rgba
        if c.kind == "Texture" and cc and c._w == 6 and c._h == 6
            and math.abs(cc[1] - 0.549) < 0.01 and math.abs(cc[2] - 0.769) < 0.01
            and math.abs(cc[3] - 0.478) < 0.01 then
            greenExpanded = greenExpanded + 1
        end
        countGreen(c)
    end
end
countGreen(panelFrame())
assert(greenExpanded == 3, "expanded DONE rows carry the green check-dot + the good chip dot (got " .. greenExpanded .. ")")
-- Reopening re-reads the persisted state: the expanded section stays open.
ns.SunkenUI.Open()
fontStrings = {}
ns.SunkenUI.Refresh()
assert(hasExactFontText("\226\140\132") and allFontText():find("Muigin and Larion", 1, true),
    "expanded DONE survives reopening (state persisted in DungeonPreflightDB.ui)")
fontStrings = {}
buttonsByText()["DONE"].scripts.OnClick()
local recollapsedText = allFontText()
assert(hasExactFontText("\226\128\186")
    and not recollapsedText:find("Muigin and Larion", 1, true),
    "second click collapses DONE again")
assert(DungeonPreflightDB.ui and DungeonPreflightDB.ui.doneCollapsed == true,
    "collapsing DONE persists the state too")
print("ok   DONE section toggles collapsed/expanded and persists in the saved ui slot")

-- Map view: wheel zooms, left-drag pans (art follows cursor), double-click resets.
local mapCanvasFrame
for _, f in ipairs(frames) do
    if f.scripts and f.scripts.OnMouseWheel then mapCanvasFrame = f end
end
assert(mapCanvasFrame and mapCanvasFrame.scripts.OnMouseWheel, "map canvas handles wheel zoom")
assert(mapCanvasFrame.scripts.OnMouseDown and mapCanvasFrame.scripts.OnMouseUp, "map canvas handles drag pan")
assert(mapCanvasFrame.scripts.OnEnter and mapCanvasFrame.scripts.OnLeave,
    "map canvas carries a hover tooltip hint (wheel/drag/resize)")
mapCanvasFrame.scripts.OnEnter(mapCanvasFrame)
mapCanvasFrame.scripts.OnLeave(mapCanvasFrame)
do
    local pillSlices = 0
    for _, t in ipairs(collectTextures(panelFrame())) do
        if t.qrSurface == "mappill" then pillSlices = pillSlices + 1 end
    end
    assert(pillSlices >= 1, "map title sits on a rounded pill (got " .. pillSlices .. " textures)")
end
local mv0 = ns.SunkenTemple.MapView()
mapCanvasFrame.scripts.OnMouseWheel(mapCanvasFrame, 1)
local mv1 = ns.SunkenTemple.MapView()
assert(mv1 > mv0, "scroll wheel zooms the map in")
mapCanvasFrame.scripts.OnMouseWheel(mapCanvasFrame, 1)
local _z, panX0 = ns.SunkenTemple.MapView()
cursorX, cursorY = 100, 100
mapCanvasFrame.scripts.OnMouseDown(mapCanvasFrame, "LeftButton")
cursorX = 150
mapCanvasFrame.scripts.OnUpdate(mapCanvasFrame)
mapCanvasFrame.scripts.OnMouseUp(mapCanvasFrame, "LeftButton")
local _z2, panX1 = ns.SunkenTemple.MapView()
assert(panX1 < panX0, "dragging right pans the map right")
assert(mapCanvasFrame.scripts.OnDoubleClick == nil, "no OnDoubleClick handler on a plain Frame")
-- Manual double-click: two rapid left presses reset the view.
fakeTime = fakeTime + 1
mapCanvasFrame.scripts.OnMouseDown(mapCanvasFrame, "LeftButton")
mapCanvasFrame.scripts.OnMouseUp(mapCanvasFrame, "LeftButton")
fakeTime = fakeTime + 0.2
mapCanvasFrame.scripts.OnMouseDown(mapCanvasFrame, "LeftButton")
local mvR = ns.SunkenTemple.MapView()
assert(mvR == 1, "double-click (rapid pair) resets map zoom")
mapCanvasFrame.scripts.OnMouseUp(mapCanvasFrame, "LeftButton")
-- Cursor-anchored zoom: the map point under the cursor stays put. Canvas at
-- screen (0..538, 1000..691); cursor at canvas (200, 150); art 1000x500 in
-- the 518x259 plot at zoom 1 gives art 518x259 -> zoom 1.25 art 647.5x323.75.
mapCanvasFrame.GetLeft = function() return 0 end
mapCanvasFrame.GetTop = function() return 1000 end
mapCanvasFrame.GetEffectiveScale = function() return 1 end
cursorX, cursorY = 200, 850
mapCanvasFrame.scripts.OnMouseWheel(mapCanvasFrame, 1)
local zc, panXc, panYc = ns.SunkenTemple.MapView()
assert(math.abs(zc - 1.25) < 1e-9, "cursor zoom still zooms in")
assert(math.abs(panXc - 0.479882) < 1e-3 and math.abs(panYc - 0.488757) < 1e-3,
    "wheel zoom keeps the point under the cursor fixed (pan " .. tostring(panXc) .. ", " .. tostring(panYc) .. ")")
mapCanvasFrame.scripts.OnMouseWheel(mapCanvasFrame, -1)
local zo = ns.SunkenTemple.MapView()
assert(math.abs(zo - 1) < 1e-9, "wheel out returns to zoom 1")
print("ok   map wheel zoom, drag pan and double-click reset (zoom anchored at cursor)")

-- Internal map-only compatibility (button removed from full panel): Maximize
-- restores and Ctrl+wheel resizes when the internal state is entered.
assert(buttonsByText()["minimize"] == nil, "minimize button is absent from the full panel")
ns.SunkenUI.ToggleMinimized()
assert(ns.SunkenUI.Minimized(), "internal map-only state set")
assert(panelFrame()._w == 552, "minimized frame wraps the map column (536 + 16)")
assert(buttonsByText()["close"].shown == false, "close button hidden while minimized")
assert(buttonsByText()["Plan pickups"].shown == false, "action buttons hidden while minimized")
assert(buttonsByText()["maximize"].shown == true, "maximize button shown while minimized")
do
    -- The drag strip must not cover the Maximize button; the button sits on a
    -- higher frame level than the strip anyway.
    local mb, bar
    for _, f in ipairs(frames) do
        if f.kind == "Button" and buttonLabel(f) == "maximize" then mb = f end
    end
    for _, f in ipairs(panelFrame().children or {}) do
        if f.kind == "Frame" and f._w and f._h == 24 and f.scripts and f.scripts.OnDragStart then bar = f end
    end
    assert(mb and bar, "maximize button and drag strip exist")
    assert((mb._level or 0) > (bar._level or 0), "maximize button is above the drag strip")
    assert(bar._w <= 536 - 92 + 1, "drag strip stops before the Maximize button (width " .. tostring(bar._w) .. ")")
end
local mvMini = ns.SunkenTemple.MapView()
ctrlDown = true
local widthBefore = panelFrame()._w
mapCanvasFrame.scripts.OnMouseWheel(mapCanvasFrame, 1)
assert(panelFrame()._w == widthBefore + 40, "Ctrl+wheel grows the minimized window by 40px")
assert(ns.SunkenTemple.MapView() == mvMini, "Ctrl+wheel resizes instead of zooming the map")
mapCanvasFrame.scripts.OnMouseWheel(mapCanvasFrame, -1)
assert(panelFrame()._w == widthBefore, "Ctrl+wheel shrinks back")
ctrlDown = false
buttonsByText()["maximize"].scripts.OnClick()
assert(not ns.SunkenUI.Minimized(), "maximize leaves minimized mode")
assert(panelFrame()._w == 960 and panelFrame()._h == 560, "full panel size restored")
assert(buttonsByText()["close"].shown == true and buttonsByText()["maximize"].shown == false,
    "full-mode chrome restored, maximize hidden")
assert(buttonsByText()["Plan pickups"].shown == true, "action buttons restored")
print("ok   minimized mode: map only, Maximize restores, Ctrl+wheel resizes")

-- HUD Map button seam: ToggleMapOnly opens/switches to/closes the map-only
-- world-map view (the panel's map with the numbered steps).
assert(ns.SunkenUI.MapOnlyOpen() == false, "full panel is not map-only")
ns.SunkenUI.ToggleMapOnly()
assert(panelFrame().shown and ns.SunkenUI.Minimized() and ns.SunkenUI.MapOnlyOpen(),
    "ToggleMapOnly switches the open panel to the map-only world map")
ns.SunkenUI.ToggleMapOnly()
assert(not panelFrame().shown and not ns.SunkenUI.MapOnlyOpen(),
    "ToggleMapOnly closes an open map-only view")
ns.SunkenUI.ToggleMapOnly()
assert(panelFrame().shown and ns.SunkenUI.Minimized(), "ToggleMapOnly reopens the map-only view")
ns.SunkenUI.ToggleMinimized()
assert(panelFrame().shown and not ns.SunkenUI.Minimized(), "Maximize returns to the full panel")
print("ok   ToggleMapOnly: open map-only, close, reopen, maximize restores full panel")

-- Minimize control retirement: full panel exposes no minimize button or dead
-- placeholder; close/title stay; normal opens (Toggle/Open) start full even
-- after an internal map-only or hidden state.
do
    local ui = ns.SunkenUI
    assert(buttonsByText()["minimize"] == nil, "full panel has no minimize button")
    assert(buttonsByText()["close"] and buttonsByText()["close"].shown == true,
        "full panel keeps its close control")
    -- No shown Button occupies the retired minimize slot (x=891..917).
    local oldL, oldR = panelFrame()._w - 43 - 26, panelFrame()._w - 43
    for _, f in ipairs(frames) do
        if f.kind == "Button" and f.shown and f.parent == panelFrame()
            and f._point and f._w and f._point[1] == "TOPRIGHT" then
            local l = panelFrame()._w + f._point[4] - f._w
            local r = panelFrame()._w + f._point[4]
            assert(not (l < oldR and r > oldL),
                "no shown button covers the retired minimize slot")
        end
    end
    ui.ToggleMinimized()
    assert(ui.Minimized() and panelFrame()._w == 552, "internal map-only state can still be entered")
    ui.Toggle() -- close from map-only
    assert(not panelFrame().shown and not ui.IsOpen(), "Toggle closes the open map-only panel")
    ui.Toggle() -- normal open must come back full
    assert(panelFrame().shown and not ui.Minimized() and ui.IsOpen() == true,
        "Toggle reopens full, not map-only")
    assert(panelFrame()._w == 960 and panelFrame()._h == 560, "Toggle reopen restores full size")
    assert(buttonsByText()["close"].shown == true and buttonsByText()["minimize"] == nil,
        "reopened full panel keeps close and has no minimize button")
    -- Open() directly while open in internal map-only returns to full.
    ui.ToggleMinimized()
    assert(ui.Minimized(), "entered map-only before direct Open")
    ui.Open()
    assert(not ui.Minimized() and panelFrame()._w == 960 and panelFrame()._h == 560,
        "Open always starts the full panel")
    assert(buttonsByText()["close"].shown == true, "direct Open restores full close control")
    -- Close still works and normal reopen is full.
    buttonsByText()["close"].scripts.OnClick()
    assert(not panelFrame().shown and ui.IsOpen() == false, "close button hides the full panel")
    ns.SunkenTemple.Open()
    assert(panelFrame().shown and not ui.Minimized() and panelFrame()._w == 960,
        "normal reopen after close starts full")
end

-- Every journey mode draws on the world map, and transit through an
-- interior map (Deeprun Tram, map 369) collapses onto its surface passages
-- instead of vanishing.
mapInfos[369] = { mapID = 369, name = "Deeprun Tram", mapType = 3, parentMapID = 0 }
local swStop = { z = 1444, x = 48.4, y = 50.2, npc = "Brohann Caskbelly",
    actions = { "Hand in Rhapsody's Tale" }, questIDs = { 9001 } }
ns.SunkenTemple.lastActions = { dungeonName = "Sunken Temple", stops = { swStop },
    completed = {}, inProgress = {}, inside = {}, itemSteps = {}, snapshotWarnings = {},
    counts = { completed = 0, unavailable = 0, blocked = 0, inProgress = 0, stops = 1, quests = 1 },
    notes = {} }
ns.SunkenTemple.lastForecast = { steps = {} }
ns.SunkenTemple.lastPlan = { seconds = 900, origin = { z = 1425, x = 20, y = 20 },
    stops = { swStop },
    travel = { [1] = {
        { mode = "flight", text = "Fly to Ironforge", seconds = 120,
          from = { z = 1425, x = 20, y = 20 }, to = { z = 1425, x = 80, y = 80 } },
        { mode = "boat", text = "Take the ship to Stormwind", seconds = 180,
          from = { z = 1425, x = 80, y = 80 }, to = { z = 1444, x = 20, y = 20 } },
        { mode = "zeppelin", text = "Take the zeppelin to Stormwind", seconds = 150,
          from = { z = 1444, x = 20, y = 20 }, to = { z = 1444, x = 80, y = 80 } },
        { mode = "lift", text = "Take the lift", seconds = 20,
          from = { z = 1444, x = 80, y = 80 }, to = { z = 1446, x = 20, y = 20 } },
        { mode = "teleport", text = "Portal to Darnassus", seconds = 5,
          from = { z = 1446, x = 20, y = 20 }, to = { z = 1446, x = 80, y = 80 } },
        { mode = "walk", text = "Walk to Passage to Deeprun Tram (Ironforge)", seconds = 46,
          from = { z = 1446, x = 80, y = 80 }, to = { z = 1425, x = 55, y = 55 } },
        { mode = "teleport", text = "Passage to Deeprun Tram (Ironforge)", seconds = 5,
          from = { z = 1425, x = 55, y = 55 }, to = { z = 369, interior = true } },
        { mode = "walk", text = "Walk to Deeprun Tram", seconds = 13,
          from = { z = 369, interior = true }, to = { z = 369, interior = true } },
        { mode = "tram", text = "Take the Deeprun Tram", seconds = 130,
          from = { z = 369, interior = true }, to = { z = 369, interior = true } },
        { mode = "walk", text = "Walk to Passage to Stormwind", seconds = 14,
          from = { z = 369, interior = true }, to = { z = 369, interior = true } },
        { mode = "teleport", text = "Passage to Stormwind", seconds = 5,
          from = { z = 369, interior = true }, to = { z = 1444, x = 40, y = 45 } },
        { mode = "teleport", text = "Use Hearthstone", seconds = 5,
          from = { z = 1444, x = 40, y = 45 }, to = { z = 1444, x = 60, y = 60 } },
        { mode = "walk", text = "Walk to Stormwind City", seconds = 16,
          from = { z = 1444, x = 60, y = 60 }, to = { z = 1444, x = 48.4, y = 50.2 } },
    } },
}
fontStrings = {}
ns.SunkenUI.Refresh()
local modeText = allFontText()
assert(hasExactFontText("estimate 15m00s") and hasExactFontText("1 stop"),
    "status chips drop zero counts and singularise one stop")
assert(buttonsByText()["Plan pickups"]._qrDisabled ~= true, "route actions unlock once pricing ends")
assert(modeText:find("Passage to Deeprun Tram (Ironforge)", 1, true) and hasExactFontText("0m05s"),
    "tram passage leg text stays in the card with its duration pill")
assert(modeText:find("Take the Deeprun Tram", 1, true) and hasExactFontText("2m10s"),
    "tram ride leg text stays in the card with its duration pill")
local freshTex = {}
for _, t in ipairs(collectTextures(panelFrame())) do
    if t.shown then freshTex[#freshTex + 1] = t end
end
local function colorNear(t, r, g, b)
    local c = t._vcolor or t._rgba
    return c and math.abs(c[1] - r) < 0.01 and math.abs(c[2] - g) < 0.01
        and math.abs(c[3] - b) < 0.01
end
local tramPieces, boatPieces, zeppPieces, liftPieces, portalPieces = 0, 0, 0, 0, 0
local zeppDots = 0
local tramMinX, tramMaxX, tramMinY, tramMaxY = math.huge, -math.huge, math.huge, -math.huge
local mapAtlas, mapFiles = {}, {}
for _, t in ipairs(freshTex) do
    if t._owner == mapCanvasFrame then
        if hasRot(t) and t._rgba then
            if colorNear(t, 1.00, 0.78, 0.30) then
                tramPieces = tramPieces + 1
                local px, py = t._point[4], -t._point[5]
                if px < tramMinX then tramMinX = px end
                if px > tramMaxX then tramMaxX = px end
                if py < tramMinY then tramMinY = py end
                if py > tramMaxY then tramMaxY = py end
            elseif colorNear(t, 0.35, 0.70, 1.00) then boatPieces = boatPieces + 1
            elseif colorNear(t, 0.72, 0.72, 0.80) then zeppPieces = zeppPieces + 1
            elseif colorNear(t, 0.55, 0.90, 0.55) then liftPieces = liftPieces + 1
            elseif colorNear(t, 0.78, 0.62, 1.00) then portalPieces = portalPieces + 1 end
        end
        if not hasRot(t) and t._w == 10 and t._h == 10 and colorNear(t, 0.72, 0.72, 0.80) then
            zeppDots = zeppDots + 1
        end
        if t._atlas then mapAtlas[t._atlas] = (mapAtlas[t._atlas] or 0) + 1 end
        if t._texturePath == "Interface\\Icons\\INV_Misc_Rune_01" then
            mapFiles.rune = (mapFiles.rune or 0) + 1
        end
    end
end
assert(tramPieces >= 4, "tram leg draws as a dashed amber line (pieces " .. tramPieces .. ")")
assert(tramMaxX - tramMinX > 20 or tramMaxY - tramMinY > 10,
    "tram span crosses the world map between its two surface passages")
assert(boatPieces >= 2, "ship leg draws as a dashed blue line (pieces " .. boatPieces .. ")")
assert(zeppPieces >= 1, "zeppelin leg draws as a dashed grey line (pieces " .. zeppPieces .. ")")
assert(liftPieces >= 2, "lift leg draws as a dashed green line (pieces " .. liftPieces .. ")")
assert(portalPieces >= 2, "portal leg draws as a dotted violet line (pieces " .. portalPieces .. ")")
assert(zeppDots == 2, "zeppelin endpoints carry the mode dot (got " .. zeppDots .. ")")
assert((mapAtlas["taxinode_alliance"] or 0) == 2, "flight draws a flight-master icon at both ends")
assert((mapAtlas["flightmasterferry"] or 0) == 2, "ship draws a ferry icon at both ends")
assert((mapAtlas["poi-door-arrow-up"] or 0) == 2, "lift draws a lift icon at both ends")
assert((mapAtlas["poi-door-arrow-down"] or 0) == 2,
    "tram draws a tram icon at both collapsed passage ends (got "
    .. tostring(mapAtlas["poi-door-arrow-down"] or 0) .. ")")
assert((mapAtlas["TaxiNode_Continent_Neutral"] or 0) == 2,
    "portal draws its icon at both ends, and the collapsed tram passages add none (got "
    .. tostring(mapAtlas["TaxiNode_Continent_Neutral"] or 0) .. ")")
assert(mapFiles.rune == 1, "hearthstone draws its icon at the destination only")
print("ok   all journey modes drawn on the world map; tram passage collapsed onto its surface ends")

-- Repainting an identical plan should reuse its UI objects. Count masks too:
-- they are child regions retained by the fake frame just like other regions.
local function descendants(obj)
    local count = 1
    for _, child in ipairs(obj.children or {}) do count = count + descendants(child) end
    return count
end
local objectsBefore = descendants(panelFrame())
for i = 1, 5 do ns.SunkenUI.Refresh() end
local objectsAfter = descendants(panelFrame())
-- A title once used as a centered chip must not retain that justification
-- when reused as the left-aligned step title on the next render.
local function checkVisibleTextGeometry(obj)
    if obj.kind == "FontString" and obj.shown and obj._qrChip and plain(obj.text) == "1" then
        assert(obj._justify == "CENTER", "reused route chip must stay centered")
    elseif obj.kind == "FontString" and obj.shown and plain(obj.text) == "Ancient Egg" then
        assert(obj._justify == "LEFT", "reused step title must be left aligned")
    end
    if obj.kind == "FontString" and obj.shown and obj._qrChip then
        assert(plain(obj.text) == "1" or plain(obj.text) == "2", "reused non-chip text must not retain chip identity")
    end
    for _, child in ipairs(obj.children or {}) do checkVisibleTextGeometry(child) end
end
checkVisibleTextGeometry(panelFrame())
assert(objectsAfter == objectsBefore,
    "identical refresh must reuse UI objects, added " .. (objectsAfter - objectsBefore))
print("ok   repeated route redraws reuse UI regions and frames")
-- Pan and zoom at a fixed geometry can raise the high-water mark, but once
-- warmed they must not allocate a new set every time the view is redrawn.
for i = 1, 5 do
    mapCanvasFrame.scripts.OnMouseWheel(mapCanvasFrame, 1)
    mapCanvasFrame.scripts.OnMouseWheel(mapCanvasFrame, -1)
end
local zoomWarm = descendants(panelFrame())
for i = 1, 5 do
    mapCanvasFrame.scripts.OnMouseWheel(mapCanvasFrame, 1)
    mapCanvasFrame.scripts.OnMouseWheel(mapCanvasFrame, -1)
end
assert(descendants(panelFrame()) == zoomWarm, "repeated zoom redraws should plateau")
print("ok   repeated zoom redraws plateau")

-- Pooling regressions: reused regions must not inherit state from whatever
-- role/ordinal they served on the previous render.
local function currentFont(wanted)
    for _, fs in ipairs(fontStrings) do
        if plain(fs.text) == wanted then return fs end
    end
end
do
    -- Async hearth hint appears and shifts every later list FontString one
    -- pool slot; NEXT used to inherit the 18px width of a prior route chip.
    ns.SunkenTemple.lastHearth = nil
    fontStrings = {}
    ns.SunkenUI.Refresh()
    local chip
    for _, fs in ipairs(fontStrings) do
        if fs._qrChip then chip = fs break end
    end
    assert(chip and chip._w == 24, "fake SetWidth records the route chip's 24px width")
    local nextBefore = currentFont("NEXT")
    assert(nextBefore and nextBefore._point, "NEXT heading rendered before hint")
    local nextTopBefore = nextBefore._point[5]
    -- keep + small_saving yields exactly two hint lines: HEADING + 2 lines
    -- shifts NEXT onto the previous render's chip FontString ordinal.
    ns.SunkenTemple.lastHearth = { action = "keep", reason = "small_saving",
        saving = 600, zoneName = "Stormwind City", dungeon = "Sunken Temple" }
    fontStrings = {}
    ns.SunkenUI.Refresh()
    assert(hasExactFontText("HEARTHSTONE"), "async hearth hint heading rendered")
    local nextAfter = currentFont("NEXT")
    assert(nextAfter, "NEXT heading still rendered after hint")
    assert(nextAfter._point and nextAfter._point[5] < nextTopBefore,
        "the hearth hint shifts the NEXT heading down")
    assert(nextAfter._w == 0, "reused NEXT heading resets its FontString width to zero (got "
        .. tostring(nextAfter._w) .. ")")
    -- A further render (e.g. a plan refresh) must keep resetting pooled widths.
    fontStrings = {}
    ns.SunkenUI.Refresh()
    local refreshedNext = currentFont("NEXT")
    assert(refreshedNext and refreshedNext._w == 0,
        "a later refresh preserves the reset NEXT width")
    print("ok   reused FontStrings reset width across an async hint layout shift")
end
do
    -- A zoom-in render allocates extra rotated curve segments; zooming back
    -- out reuses those ordinals for the unrotated ring bars around stops.
    -- Reused map textures must clear any prior rotation.
    ns.SunkenTemple.lastHearth = nil
    ns.SunkenUI.Refresh()
    mapCanvasFrame.scripts.OnMouseWheel(mapCanvasFrame, 1)
    ns.SunkenUI.Refresh()
    mapCanvasFrame.scripts.OnMouseWheel(mapCanvasFrame, -1)
    ns.SunkenUI.Refresh()
    local ringBars, rotatedRings = 0, 0
    for _, t in ipairs(collectTextures(mapCanvasFrame)) do
        if t.qrHighlight and t._rgba and colorNear(t, AR, AG, AB)
            and ((t._w == 26 and t._h == 2) or (t._w == 2 and t._h == 26)) then
            ringBars = ringBars + 1
            if hasRot(t) then rotatedRings = rotatedRings + 1 end
        end
    end
    assert(ringBars >= 4, "stop hover rings drew axis-aligned bars (got " .. ringBars .. ")")
    assert(rotatedRings == 0, "reused ring bars reset rotation to zero (rotated "
        .. rotatedRings .. "/" .. ringBars .. ")")
    print("ok   reused map textures reset rotation (ring bars stay axis-aligned)")
end
do
    -- Without mask support discs fall back to ARTWORK strips raised to
    -- OVERLAY/3; a later layout reuses them for card bars/ticks with the
    -- default ARTWORK role, so acquire must restore their draw layer.
    ns.SunkenTemple.lastHearth = nil
    local savedPlan, savedActions, savedForecast =
        ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions, ns.SunkenTemple.lastForecast
    local secondStop = { z = 1425, x = 80, y = 80, npc = "Second Stop",
        actions = { "Do second" }, questIDs = { 9002 } }
    ns.SunkenTemple.lastActions = { dungeonName = "Sunken Temple",
        stops = { swStop, secondStop }, completed = {}, inProgress = {},
        inside = {}, itemSteps = {}, snapshotWarnings = {},
        counts = { completed = 0, unavailable = 0, blocked = 0, inProgress = 0,
            stops = 2, quests = 2 }, notes = {} }
    ns.SunkenTemple.lastForecast = { steps = {} }
    ns.SunkenTemple.lastPlan = { seconds = 900, origin = { z = 1425, x = 20, y = 20 },
        stops = { swStop, secondStop }, travel = {} }
    -- Simulate a client without the df-disc texture and without mask support:
    -- no pooled disc carries a cached mask success from an earlier render.
    for _, t in ipairs(collectTextures(panelFrame())) do t._qrCircleMasked = nil end
    failTileTextureID = "Interface\\AddOns\\DungeonPreflight\\Media\\df-disc"
    maskEnabled = false
    ns.SunkenUI.Refresh()
    local strips = 0
    for _, t in ipairs(collectTextures(panelFrame())) do
        if t._layer == "ARTWORK" and t._drawLayer == "OVERLAY" and t._drawSublevel == 3 then
            strips = strips + 1
        end
    end
    assert(strips > 0, "fallback disc strips raised themselves to OVERLAY/3 (got " .. strips .. ")")
    maskEnabled = true
    ns.SunkenUI.Refresh()
    local bars = 0
    for _, f in ipairs(frames) do
        if f._qrBar then
            bars = bars + 1
            assert(f._qrBar._drawLayer == "ARTWORK" and f._qrBar._drawSublevel == 0,
                "reused card accent bar restores ARTWORK/0 draw layer (got "
                .. tostring(f._qrBar._drawLayer) .. "/" .. tostring(f._qrBar._drawSublevel) .. ")")
        end
    end
    assert(bars >= 1, "card accent rail exists after the fallback render (got " .. bars .. ")")
    assert(mapCanvasFrame._clipChildren == true, "map canvas clips art to the plot bounds")
    local masked = 0
    for _, t in ipairs(collectTextures(panelFrame())) do
        if t._maskObject and t._maskObject._texturePath
            and t._maskObject._texturePath:find("TempPortraitAlphaMask", 1, true) then
            masked = masked + 1
        end
    end
    assert(masked > 0, "masked discs keep the portrait alpha mask when masking is available")
    failTileTextureID = nil
    ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions, ns.SunkenTemple.lastForecast =
        savedPlan, savedActions, savedForecast
    ns.SunkenUI.Refresh()
    print("ok   reused textures reset draw layers after disc fallback; map clips and masks")
end
do
    -- Icon texcoords reset on reuse; map art tiles keep their cropped coords.
    local icons = {}
    for _, t in ipairs(collectTextures(mapCanvasFrame)) do
        if t._drawLayer == "OVERLAY" and t._drawSublevel == 4
            and (t._atlas or t._texturePath == "Interface\\Icons\\INV_Misc_Rune_01") then
            icons[#icons + 1] = t
        end
    end
    assert(#icons > 0, "map mode icons rendered")
    for _, t in ipairs(icons) do t._texCoord = { 0.1, 0.2, 0.3, 0.4 } end
    ns.SunkenUI.Refresh()
    local resetIcons = 0
    for _, t in ipairs(collectTextures(mapCanvasFrame)) do
        if t._drawLayer == "OVERLAY" and t._drawSublevel == 4
            and (t._atlas or t._texturePath == "Interface\\Icons\\INV_Misc_Rune_01") then
            assert(t._texCoord and math.abs(t._texCoord[1]) < 1e-9
                and math.abs(t._texCoord[2] - 1) < 1e-9
                and math.abs(t._texCoord[3]) < 1e-9
                and math.abs(t._texCoord[4] - 1) < 1e-9,
                "reused icon texture resets texcoords to 0,1,0,1")
            resetIcons = resetIcons + 1
        end
    end
    assert(resetIcons > 0, "icon texcoords checked after reuse")
    local tiles = 0
    for _, t in ipairs(collectTextures(mapCanvasFrame)) do
        if type(t._texturePath) == "number" and t._drawLayer == "ARTWORK" then
            local tc = t._texCoord
            assert(tc and tc[1] >= 0 and tc[2] <= 1 and tc[3] >= 0 and tc[4] <= 1
                and tc[1] < tc[2] and tc[3] < tc[4],
                "map art tile carries clamped cropped texcoords")
            tiles = tiles + 1
        end
    end
    assert(tiles >= 8, "map art tiles checked for cropped texcoords (got " .. tiles .. ")")
    print("ok   icon texcoords reset on reuse; map art tiles keep cropped coords")
end
do
    -- A failed tile must hide both earlier tiles and the current tile (which
    -- may be a reused texture shown by acquire), leaving no orphan artwork.
    failTileTextureID = 13
    fontStrings = {}
    ns.SunkenUI.Refresh()
    local visibleTiles = 0
    for _, t in ipairs(collectTextures(mapCanvasFrame)) do
        if type(t._texturePath) == "number" and t.shown then
            visibleTiles = visibleTiles + 1
        end
    end
    assert(visibleTiles == 0, "failed map art hides the current tile too (visible "
        .. visibleTiles .. ")")
    assert(hasExactFontText("Map artwork unavailable - schematic positions"),
        "art failure falls back to the schematic caption")
    failTileTextureID = nil
    ns.SunkenUI.Refresh()
    local restoredTiles = 0
    for _, t in ipairs(collectTextures(mapCanvasFrame)) do
        if type(t._texturePath) == "number" and t.shown then restoredTiles = restoredTiles + 1 end
    end
    assert(restoredTiles == 8, "next successful render restores all 8 map art tiles")
    print("ok   map art failure hides the current tile and recovers cleanly")
end

-- No-plan empty state: same centred hero + single CTA, map panel hidden.
ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions, ns.SunkenTemple.lastForecast = nil, nil, nil
fontStrings = {}
ns.SunkenUI.Refresh()
local noPlanText = allFontText()
local heroObjects = descendants(panelFrame())
for i = 1, 4 do ns.SunkenUI.Refresh() end
assert(descendants(panelFrame()) == heroObjects, "empty state must reuse its UI objects")
assert(hasExactFontText("No plan yet"), "no-plan hero title rendered")
do
    local noPlanBodyCopy = "Press Plan pickups to route this dungeon's quests and price the travel order; full notes still print in chat."
    assert(noPlanText:find(noPlanBodyCopy, 1, true),
        "no-plan hero body rendered")
    local bodyFs, bodyCount = nil, 0
    for _, fs in ipairs(fontStrings) do
        if plain(fs.text) == noPlanBodyCopy then bodyFs = fs; bodyCount = bodyCount + 1 end
    end
    assert(bodyCount == 1, "no-plan hero body renders exactly once")
    assert(bodyFs and bodyFs._w == 574 and bodyFs._justify == "CENTER",
        "no-plan hero body uses the 574px centred wrap width")
    assert(not noPlanText:find("gold", 1, true) and not noPlanText:find("in its header", 1, true),
        "no-plan hero body carries no stale colour/header guidance")
end
assert(not noPlanText:find("WORLD MAP \194\183 ROUTE OVERVIEW", 1, true),
    "world map panel not drawn in the no-plan empty state")
local heroPlan = buttonsByText()["hero:Plan pickups"]
assert(heroPlan and heroPlan.shown == true and heroPlan._qrStyle == "primary",
    "single Plan pickups hero CTA shown in the no-plan state")
do
    local heroShown = 0
    for label, b in pairs(buttonsByText()) do
        if type(label) == "string" and label:find("^hero:") and b.shown then heroShown = heroShown + 1 end
    end
    assert(heroShown == 1, "exactly one hero CTA is visible in the no-plan state")
end
assert(buttonsByText()["Plan pickups"].shown == false, "bottom action bar hidden in the no-plan state")
do
    local heroPlan = buttonsByText()["hero:Plan pickups"]
    local callsBefore = #calls
    heroPlan.scripts.OnClick()
    assert(#calls > callsBefore and calls[#calls][1] == "Begin"
        and calls[#calls][2] == "before" and calls[#calls][3] == false,
        "hero Plan pickups CTA starts the before-run plan")
    assert(buttonsByText()["minimize"] == nil, "hero has no minimize button")
    ns.SunkenUI.ToggleMinimized()
    assert(ns.SunkenUI.Minimized(), "internal map-only mode works from the hero state")
    buttonsByText()["maximize"].scripts.OnClick()
    assert(not ns.SunkenUI.Minimized(), "maximize restores the hero state")
    local heroAgain = buttonsByText()["hero:Plan pickups"]
    assert(heroAgain and heroAgain.shown == true, "hero CTA returns after map-only/maximize")
    callsBefore = #calls
    heroAgain.scripts.OnClick()
    assert(#calls > callsBefore and calls[#calls][1] == "Begin"
        and calls[#calls][2] == "before" and calls[#calls][3] == false,
        "hero CTA stays clickable after being pooled across map-only/maximize")
    print("ok   hero CTA click and internal map-only toggle (no minimize button)")
end

buttonsByText()["close"].scripts.OnClick()
assert(not panelFrame().shown, "close button hides the panel")
ns.SunkenTemple.Open()
assert(panelFrame().shown, "reopen shows the panel")
-- ESC closes via UISpecialFrames (client hides the frame, OnHide syncs state);
-- plain Frames have no OnEscapePressed handler on this client.
panelFrame():Hide()
panelFrame().scripts.OnHide(panelFrame())
assert(not panelFrame().shown, "escape hides the panel")
print("ok   empty state, close and escape")

-- UI improvements: current-step status + owned-goal ETA, map legend and
-- locked-step reasons. ns.API / ns.Nav are injected only for this block.
ns.API = function()
    return { CurrentStop = function() return { index = 2, total = 2, title = "Lord Grayson Shadowbreaker" } end }
end
ns.Nav = { PathLab = function()
    return { GetGoal = function() return { owner = "DungeonPreflight", state = "route", seconds = 95 } end }
end }
ns.SunkenTemple.lastPlan = { seconds = 1622, origin = { z = 1444, x = 45.144, y = 25.366 },
    stops = { eggStop, graysonStop } }
ns.SunkenTemple.lastActions = { stops = { eggStop, graysonStop }, counts = { completed = 0 } }
ns.SunkenTemple.lastForecast = { steps = {
    { id = 5, name = "Deep Chain Quest", kind = "take", future = true, depth = 2,
        location = { kind = "outside", z = 1444, x = 69.5, y = 40.4, npc = "Brohann Caskbelly" } },
    { id = 6, name = "Root Quest", kind = "take", future = true, depth = 1,
        location = { kind = "outside", z = 1446, x = 52.6, y = 45.8, npc = "Marvon Rivetseeker" } },
} }
fontStrings = {}
ns.SunkenUI.Open()
ns.SunkenUI.Refresh()
local uiText = allFontText()
assert(uiText:find("Current: Stop 2", 1, true), "status line names the current journey stop")
assert(uiText:find("ETA 1m35s", 1, true) or uiText:find("ETA 1m 35s", 1, true),
    "panel status shows owned-goal ETA (fmtTime shape): " .. uiText:sub(1, 200))
assert(hasExactFontText("flight") and hasExactFontText("portal") and hasExactFontText("locked"),
    "map legend swatches drawn under the canvas")
assert(uiText:find("Unlocks after prerequisite quests", 1, true),
    "deep locked step explains its prerequisite gate")
assert(uiText:find("Not taken yet", 1, true), "root locked take step says it is not taken yet")
assert(not uiText:find("Unlocks after Stop", 1, true),
    "chain depth is never printed as a stop number")
ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions, ns.SunkenTemple.lastForecast = nil, nil, nil
ns.API, ns.Nav = nil, nil
print("ok   current step, panel ETA, map legend and locked reasons")
-- Nightglass: style switch, zoom toolbar, journey NOW pill and live halo.
do
    -- Rounded glass is the default; DungeonPreflightDB.ui.round = false flips
    -- every surface and the shell back to the legacy flat look.
    ns.SunkenTemple.lastPlan = { seconds = 1622, origin = { z = 1444, x = 45.144, y = 25.366 },
        stops = { eggStop, graysonStop } }
    ns.SunkenTemple.lastActions = { stops = { eggStop, graysonStop },
        counts = { completed = 0 } }
    ns.SunkenTemple.lastForecast = { steps = {} }
    DungeonPreflightDB.ui = DungeonPreflightDB.ui or {}
    DungeonPreflightDB.ui.round = nil
    ns.SunkenUI.Refresh()
    assert(ns.SunkenUI.Stats().surfaceKind == "round", "rounded glass is the default style")
    DungeonPreflightDB.ui.round = false
    ns.SunkenUI.Refresh()
    local pf2 = panelFrame()
    assert(pf2._bdColor and pf2._bdColor[4] == 0.90,
        "ui.round=false restores the solid 90% backdrop (square style)")
    assert(pf2._bdBorder and pf2._bdBorder[4] == 1,
        "ui.round=false restores the 1px black border")
    local shellPlates = 0
    for _, c in ipairs(pf2.children or {}) do
        if c.shown and (c.qrSurface == "shelledge" or c.qrSurface == "shellfill") then
            shellPlates = shellPlates + 1
        end
    end
    assert(shellPlates == 0, "square style draws no rounded shell plates")
    assert(ns.SunkenUI.Stats().surfaceKind == "flat", "square style paints flat plates")
    DungeonPreflightDB.ui.round = true
    ns.SunkenUI.Refresh()
    assert(pf2._bdColor[4] == 0, "ui.round=true clears the square backdrop again")
    assert(ns.SunkenUI.Stats().surfaceKind == "round", "rounded style comes back")
    DungeonPreflightDB.ui.round = nil
    ns.SunkenUI.Refresh()
    print("ok   style switch: rounded glass default, square fallback via ui.round=false")
end
do
    -- Zoom toolbar buttons drive the same zoom/reset as the wheel.
    local zoomIn = buttonsByText()["zoom:in"]
    local zoomOut = buttonsByText()["zoom:out"]
    local zoomReset = buttonsByText()["zoom:reset"]
    assert(zoomIn and zoomOut and zoomReset, "zoom toolbar buttons exist")
    local z0 = ns.SunkenTemple.MapView()
    zoomIn.scripts.OnClick()
    local z1 = ns.SunkenTemple.MapView()
    assert(z1 > z0, "zoom + button zooms the map in")
    assert(hasExactFontText(math.floor(z1 * 100 + 0.5) .. "%"),
        "zoom readout follows the zoom level")
    zoomOut.scripts.OnClick()
    assert(math.abs(ns.SunkenTemple.MapView() - z0) < 1e-6, "zoom - button zooms back out")
    zoomIn.scripts.OnClick()
    zoomReset.scripts.OnClick()
    assert(ns.SunkenTemple.MapView() == 1, "reset button returns to 100%")
    print("ok   on-map zoom toolbar: in, out, reset and the percent readout")
end
do
    -- Journey: current stop card carries a NOW pill and the map halos it.
    ns.API = function()
        return { CurrentStop = function()
            return { index = 2, total = 2, title = "Lord Grayson Shadowbreaker" }
        end }
    end
    ns.Nav = nil
    fontStrings = {}
    ns.SunkenUI.Refresh()
    local jText = allFontText()
    assert(hasExactFontText("NOW"), "journey renders a NOW pill on the current card")
    assert(ns.SunkenUI.Stats().nowPills == 1, "exactly one NOW pill")
    assert(ns.SunkenUI.Stats().halos == 1, "live map badge carries a pulse halo")
    assert(jText:find("Current: Stop 2", 1, true), "current stop chip rendered during a journey")
    ns.API = nil
    ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions, ns.SunkenTemple.lastForecast = nil, nil, nil
    ns.SunkenUI.Refresh()
    assert(ns.SunkenUI.Stats().nowPills == 0, "preview has no NOW pill")
    print("ok   journey: NOW pill + live badge halo, preview clears both")
end

-- Strict layout regressions for the spacious header, the section-aware route
-- rail and the list scrollbar gutter. Every bound below is measured from the
-- live fake frame tree (anchors, sizes, recorded font sizes) after a render,
-- never from the SunkenUI source constants.
function checkLayoutRegressions()
    local ui = ns.SunkenUI
    local panel = panelFrame()

    local function refresh()
        ns.SunkenUI.Refresh()
        -- The fake starts newly created regions hidden; a second identical
        -- pass exercises the pooled objects exactly as in game.
        ns.SunkenUI.Refresh()
    end

    local function listScrollNow()
        for _, f in ipairs(frames) do
            if f.kind == "ScrollFrame" and f.parent == panel and f._w == 374 then return f end
        end
    end

    local function mapParts()
        local canvas
        for _, f in ipairs(frames) do
            if f.kind == "Frame" and f.scripts and f.scripts.OnMouseWheel then canvas = f end
        end
        local holder = canvas and canvas.parent
        local scroll = holder and holder.parent
        return canvas, holder, scroll
    end

    local function innerOf(scroll)
        for _, c in ipairs(scroll.children or {}) do
            if c.kind == "Frame" then return c end
        end
    end

    local function collectFonts(root, out)
        out = out or {}
        for _, c in ipairs(root.children or {}) do
            if c.kind == "FontString" then out[#out + 1] = c end
            collectFonts(c, out)
        end
        return out
    end

    -- Text rectangle from the FontString's anchor box (LEFT/RIGHT/CENTER/TOPLEFT
    -- edges), its set width (or a conservative Inter width estimate for
    -- unwrapped headings), and the font size recorded by the fake SetFont.
    local function fontRect(fs)
        local p = fs._point
        if not p or type(fs.text) ~= "string" then return nil end
        local text = plain(fs.text)
        if text == "" then return nil end
        local size = type(fs._fontSize) == "number" and fs._fontSize or 12
        local w = fs._w
        if not w or w <= 0 then w = math.ceil(#text * size * 0.62) end
        local estW = #text * size * 0.62
        local lines = 1
        if fs._w and fs._w > 0 and estW > fs._w and fs._wordWrap ~= false then
            lines = math.ceil(estW / fs._w)
        end
        if fs._maxLines and lines > fs._maxLines then lines = fs._maxLines end
        local h = lines * size * 1.2
        local anchor, x, y = p[1], p[4], p[5]
        if type(x) ~= "number" or type(y) ~= "number" then return nil end
        local l, r, t, b
        if anchor == "TOPLEFT" then
            l, r, t, b = x, x + w, -y, -y + h
        elseif anchor == "TOPRIGHT" then
            l, r, t, b = x - w, x, -y, -y + h
        elseif anchor == "LEFT" then
            l, r, t, b = x, x + w, -y - h / 2, -y + h / 2
        elseif anchor == "RIGHT" then
            l, r, t, b = x - w, x, -y - h / 2, -y + h / 2
        elseif anchor == "CENTER" then
            l, r, t, b = x - w / 2, x + w / 2, -y - h / 2, -y + h / 2
        else
            return nil
        end
        return { l = l, r = r, t = t, b = b, text = text, fs = fs }
    end

    local function overlaps(a, b)
        return a.l < b.r - 1e-6 and b.l < a.r - 1e-6
            and a.t < b.b - 1e-6 and b.t < a.b - 1e-6
    end

    local function unionOfTextures(root, match)
        local u
        for _, t in ipairs(collectTextures(root)) do
            if match(t) and t._point and type(t._w) == "number" and type(t._h) == "number" then
                local l = t._point[4]
                local top = -t._point[5]
                local r, b = l + t._w, top + t._h
                if not u then
                    u = { l = l, r = r, t = top, b = b }
                else
                    u.l = math.min(u.l, l); u.r = math.max(u.r, r)
                    u.t = math.min(u.t, top); u.b = math.max(u.b, b)
                end
            end
        end
        return u
    end

    local function stopCards()
        local out = {}
        for _, f in ipairs(frames) do
            if f.shown and f._qrBg and not f._qrMuted and f._qrDest and f._point and f._qrH then
                local top = -f._point[5]
                out[#out + 1] = { top = top, bottom = top + f._qrH, h = f._qrH,
                    l = f._point[4], r = f._point[4] + f._qrW, w = f._qrW, dest = f._qrDest,
                    bg = f._qrBg, bgLayer = f._qrBg._layer, bgSub = f._qrBg._sublevel }
            end
        end
        table.sort(out, function(a, b) return a.top < b.top end)
        return out
    end

    local function chipCenters(holder)
        local out = {}
        for _, fs in ipairs(collectFonts(holder)) do
            if fs.shown and fs._qrChip and fs._point and fs._point[1] == "CENTER" then
                local n = tonumber(plain(fs.text))
                if n and not out[n] then
                    out[n] = { x = fs._point[4], cy = -fs._point[5] }
                end
            end
        end
        return out
    end

    local function railRects(holder)
        local out = {}
        for _, t in ipairs(collectTextures(holder)) do
            if t.qrRail and t.shown and t._layer == "BACKGROUND" and t._sublevel == 0
                and t._w == 2 and t._alpha ~= 0 and t._point then
                local l = t._point[4]
                local top = -t._point[5]
                out[#out + 1] = { l = l, r = l + t._w, t = top, b = top + t._h, tex = t }
            end
        end
        table.sort(out, function(a, b) return a.t < b.t end)
        return out
    end

    local function visibleTextRects(holder)
        local out = {}
        for _, fs in ipairs(collectFonts(holder)) do
            if fs.shown then
                local r = fontRect(fs)
                if r then out[#out + 1] = r end
            end
        end
        return out
    end

    local function layerRank(layer)
        if layer == "BACKGROUND" then return 1 end
        if layer == "BORDER" then return 2 end
        if layer == "ARTWORK" then return 3 end
        if layer == "OVERLAY" then return 4 end
        return 0
    end

    local function assertRailGeometry(label, expectSegments)
        local listScroll = listScrollNow()
        local holder = innerOf(listScroll)
        local rails = railRects(holder)
        assert(#rails == expectSegments, label .. ": expected " .. expectSegments
            .. " rail segments, got " .. #rails)
        local cards = stopCards()
        if expectSegments == 0 then
            assert(#cards <= 1, label .. ": zero rail segments means at most one NEXT card")
            return
        end
        assert(#cards == expectSegments + 1, label .. ": expected " .. (expectSegments + 1)
            .. " stop cards, got " .. #cards)
        local chips = chipCenters(holder)
        local texts = visibleTextRects(holder)
        for _, tr in ipairs(texts) do
            assert(tr.r <= 358.01, label .. ": list text overflows the 358px content column: '"
                .. tr.text .. "' right=" .. tostring(tr.r))
        end
        local tip = unionOfTextures(holder, function(t)
            return t.shown and type(t.qrSurface) == "string"
                and t.qrSurface:find("^hearthtip") ~= nil
        end)
        local chipFonts = {}
        for _, fs in ipairs(collectFonts(holder)) do
            if fs.shown and fs._qrChip then chipFonts[#chipFonts + 1] = fs end
        end
        -- Rail texture draws above the card ground but below every chip/text.
        for _, c in ipairs(cards) do
            assert(c.bgLayer == "BACKGROUND" and c.bgSub < 0,
                label .. ": card ground sits below the rail (got " .. tostring(c.bgLayer)
                .. "/" .. tostring(c.bgSub) .. ")")
        end
        for i, seg in ipairs(rails) do
            assert(math.abs(seg.l - 22) < 1e-6 and math.abs(seg.r - 24) < 1e-6,
                label .. ": rail " .. i .. " sits in the medallion gutter (x "
                .. tostring(seg.l) .. ".." .. tostring(seg.r) .. ")")
            assert(seg.t < seg.b, label .. ": rail " .. i .. " has positive height")
            assert(seg.t >= cards[1].top - 0.01 and seg.b <= cards[#cards].bottom + 0.01,
                label .. ": rail " .. i .. " stays inside the NEXT card span (no heading/tip)")
            local c1, c2 = chips[i], chips[i + 1]
            assert(c1 and c2, label .. ": medallion labels " .. i .. "/" .. (i + 1) .. " exist")
            assert(math.abs(c1.x - 23) < 0.01 and math.abs(c2.x - 23) < 0.01,
                label .. ": medallions sit on rail axis x=23")
            -- The hop runs from behind medallion i's rim to behind medallion
            -- i+1's rim: visibly through the card body and the gap, tucking
            -- under the ARTWORK disc so the join is seamless while stopping
            -- outside the chip numeral's text box.
            assert(math.abs(seg.t - (c1.cy + 9)) < 0.01,
                label .. ": rail " .. i .. " starts behind medallion " .. i .. " (got "
                .. tostring(seg.t) .. " vs " .. tostring(c1.cy + 9) .. ")")
            assert(math.abs(seg.b - (c2.cy - 9)) < 0.01,
                label .. ": rail " .. i .. " ends behind medallion " .. (i + 1)
                .. " (got " .. tostring(seg.b) .. " vs " .. tostring(c2.cy - 9) .. ")")
            local ci, cn = cards[i], cards[i + 1]
            assert(seg.t < ci.bottom and seg.b > ci.top,
                label .. ": rail " .. i .. " visibly enters card " .. i)
            assert(seg.t < cn.bottom and seg.b > cn.top,
                label .. ": rail " .. i .. " visibly enters card " .. (i + 1))
            local gap = cn.top - ci.bottom
            assert(gap > 0, label .. ": cards " .. i .. "/" .. (i + 1) .. " have a positive gap")
            assert(math.min(seg.b, cn.top) - math.max(seg.t, ci.bottom) > gap - 0.01,
                label .. ": rail " .. i .. " crosses the full inter-card gap")
            -- Every real visible FontString in the list (card text, chip
            -- numerals, headings, hearth tip copy) must be disjoint, and the
            -- rail stays on a layer beneath all text.
            for _, tr in ipairs(texts) do
                assert(not overlaps(seg, tr), label .. ": rail " .. i
                    .. " crosses text '" .. tr.text .. "' (" .. string.format("%.1f..%.1f",
                        tr.t, tr.b) .. " vs " .. string.format("%.1f..%.1f", seg.t, seg.b) .. ")")
                assert(layerRank(seg.tex._layer) < layerRank(tr.fs._drawLayer or "OVERLAY"),
                    label .. ": rail " .. i .. " stays below text '" .. tr.text .. "'")
            end
            assert(holder._h and seg.b <= holder._h + 0.01,
                label .. ": rail " .. i .. " is clipped inside the list content (bottom "
                .. tostring(seg.b) .. " vs holder " .. tostring(holder._h) .. ")")
            if tip then
                assert(not overlaps(seg, tip), label .. ": rail " .. i
                    .. " underlays the hearthstone tip")
            end
            for _, fs in ipairs(chipFonts) do
                assert(layerRank(seg.tex._layer) < layerRank(fs._drawLayer or "OVERLAY"),
                    label .. ": rail " .. i .. " stays below chip text")
            end
            assert(seg.tex._layer == "BACKGROUND" and seg.tex._sublevel == 0,
                label .. ": rail " .. i .. " sits on BACKGROUND/0 above the card ground")
            assert(seg.tex._owner == holder,
                label .. ": rail " .. i .. " is parented to the scroll child (clipped with the list)")
            assert(seg.tex._sublevel > cards[i].bgSub,
                label .. ": rail " .. i .. " is above the card ground")
            local g = seg.tex._gradient
            assert(g and g[1] == "VERTICAL", label .. ": rail " .. i .. " uses a vertical gradient")
            assert(g[5] >= 0.55 - 1e-6 and g[9] <= 0.86 and g[9] > g[5],
                label .. ": rail " .. i .. " fades visibly (" .. tostring(g[9]) .. " -> "
                .. tostring(g[5]) .. ")")
            assert(math.abs(g[2] - AR) < 0.01 and math.abs(g[6] - AR) < 0.01
                and math.abs(g[3] - AG) < 0.01 and math.abs(g[7] - AG) < 0.01,
                label .. ": rail " .. i .. " is Nightglass accent")
            if rails[i + 1] then
                local nm = chips[i + 1]
                assert(math.abs(rails[i + 1].t - (nm.cy + 9)) < 0.01,
                    label .. ": rail " .. (i + 1) .. " resumes below medallion " .. (i + 1))
                local g2 = rails[i + 1].tex._gradient
                assert(math.abs(g[5] - g2[9]) < 0.02,
                    label .. ": adjacent rail hops keep gradient continuity across the medallion")
            end
        end
    end

    local function assertGutter(label, expectSaves)
        local listScroll = listScrollNow()
        local holder = innerOf(listScroll)
        assert(listScroll._w == 374 and listScroll._h == 424,
            label .. ": list scroll frame is the 374x424 column")
        local thumb = ui.ScrollThumb()
        assert(thumb and thumb._point and thumb._w == 3, label .. ": 3px thumb exists")
        local tx = thumb._point[4]
        assert(tx == 369, label .. ": thumb left is x=369 (width - 5), got " .. tostring(tx))
        local cards = stopCards()
        for _, c in ipairs(cards) do
            assert(c.l == 0 and c.r == 358, label .. ": card is 358 wide inside the gutter")
            assert(tx - c.r >= 8, label .. ": card edge clears thumb by >=8px (got "
                .. tostring(tx - c.r) .. ")")
        end
        local trail
        for _, fs in ipairs(collectFonts(holder)) do
            if fs.shown then
                local r = fontRect(fs)
                if r then
                    assert(r.r <= 358.01, label .. ": text overflows content column: '" .. r.text
                        .. "' right=" .. tostring(r.r))
                    if r.text:find("SAVES", 1, true) then trail = r end
                end
                if fs._point and fs._point[1] == "RIGHT"
                    and plain(fs.text or ""):find("SAVES", 1, true) then
                    assert(fs._point[4] == 358,
                        label .. ": SAVES trail right-aligns to content edge 358")
                end
            end
        end
        if expectSaves then
            assert(trail, label .. ": SAVES trail is measured in the list")
        end
        if trail then
            assert(tx - trail.r >= 8, label .. ": SAVES clearance from thumb >= 8px (got "
                .. tostring(tx - trail.r) .. ")")
        end
        local fade
        for _, c in ipairs(panel.children or {}) do
            if c.kind == "Frame" and c._w == 358 and c._h == 60 and c._point
                and c._point[4] == 16 and c._point[5] == -454 then fade = c end
        end
        assert(fade, label .. ": 60px list fade frame exists at the list bottom")
        local fadeTex
        for _, c in ipairs(fade.children or {}) do
            if c.kind == "Texture" and c._w == 358 and c._h == 60 then fadeTex = c end
        end
        assert(fadeTex, label .. ": fade texture spans content width only")
        assert(fade.GetFrameLevel and listScroll.GetFrameLevel
            and fade:GetFrameLevel() > listScroll:GetFrameLevel(),
            label .. ": fade stays above the scroll frame content")
        local fadeRight = fade._point[4] + fade._w
        local thumbLeftInPanel = listScroll._point[4] + tx
        assert(thumbLeftInPanel - fadeRight >= 8, label .. ": fade stops "
            .. tostring(thumbLeftInPanel - fadeRight) .. "px left of the thumb")
        assert(tx - fade._w >= 8 + (fade._point[4] - listScroll._point[4]),
            label .. ": fade width keeps the scrollbar gutter clear")
    end

    local function assertHeaderFooter(label)
        assert(panel._w == 960 and panel._h == 560, label .. ": panel stays 960x560")
        local hair
        for _, c in ipairs(panel.children or {}) do
            if c.kind == "Texture" and c._w == 556 and c._h == 1 and c._point
                and c._point[5] == -89 then hair = c end
        end
        assert(hair, label .. ": header hairline at y=89")
        local dock
        for _, c in ipairs(panel.children or {}) do
            if c.kind == "Texture" and c._w == 960 and c._h == 40 and c._point
                and c._point[5] == -520 then dock = c end
        end
        assert(dock, label .. ": footer dock at y=520 is 40px tall")
        local planBtn = buttonsByText()["Plan pickups"]
        local cancel = buttonsByText()["Cancel journey"]
        assert(planBtn and cancel, label .. ": footer action buttons exist")
        assert(planBtn._point[1] == "BOTTOMLEFT" and planBtn._point[4] == 16
            and planBtn._point[5] == 5 and planBtn._h == 30, label .. ": Plan pickups anchor")
        assert(cancel._point[1] == "BOTTOMRIGHT" and cancel._point[4] == -16
            and cancel._point[5] == 5 and cancel._h == 30, label .. ": Cancel journey anchor")
        assert(planBtn._point[5] + planBtn._h <= 40, label .. ": footer buttons fit inside 40px")
        assert(560 - 520 == 40, label .. ": footer band sits inside panel height")
        -- Header text breath: brand overline at y=12, title at y=25, chips at
        -- y=59..81 and hairline at y=89.
        local brand, title
        for _, fs in ipairs(collectFonts(panel)) do
            if fs._point and fs._point[2] == panel then
                local txt = plain(fs.text or "")
                if txt == "DUNGEON PREFLIGHT" and fs._point[5] == -12 then brand = fs end
                if txt == "Sunken Temple" and fs._point[5] == -25 then title = fs end
            end
        end
        assert(brand and title, label .. ": brand overline and title rendered at new anchors")
        local br, tr = fontRect(brand), fontRect(title)
        assert(br and br.t == 12, label .. ": 12px header top padding")
        assert(tr and tr.t == 25, label .. ": title sits at y=25")
        assert(tr.t >= br.b - 0.01, label .. ": brand does not collide with title")
        assert(title._w == 800, label .. ": title has an 800px single-line slot (got "
            .. tostring(title._w) .. ")")
        assert(title._wordWrap == false and title._maxLines == 1,
            label .. ": title is pinned to one non-wrapping line")
        local minBtn = buttonsByText()["minimize"]
        local clsBtn = buttonsByText()["close"]
        assert(minBtn == nil, label .. ": minimize button is absent from full panel")
        assert(clsBtn, label .. ": close control exists")
        local closeLeft = panel._w + clsBtn._point[4] - clsBtn._w
        assert(closeLeft == 922, label .. ": close control sits at x=922")
        assert(tr.r <= closeLeft - 8,
            label .. ": title slot ends " .. tostring(closeLeft - tr.r)
            .. "px clear of Close")
        local chips = unionOfTextures(panel, function(t)
            return t.shown and (t.qrSurface == "chip1" or t.qrSurface == "chipring1")
        end)
        assert(chips, label .. ": first status chip drawn")
        assert(chips.t == 59 and chips.b == 81, label .. ": chip row occupies y=59..81")
        assert(chips.t - tr.b >= 8 - 0.01, label .. ": title-to-chip gap >= 8px (got "
            .. string.format("%.2f", chips.t - tr.b) .. ")")
        assert(89 - chips.b >= 8 - 0.01, label .. ": chip-to-hairline gap >= 8px (got "
            .. string.format("%.2f", 89 - chips.b) .. ")")
        local listScroll = listScrollNow()
        assert(listScroll._point[4] == 16 and listScroll._point[5] == -90
            and listScroll._h == 424, label .. ": list column starts under the 90px header")
        assert(90 + 424 == 514 and 514 < 520, label .. ": list bottom clears footer")
    end

    local function assertMapFrame(label)
        local canvas, holder, scroll = mapParts()
        assert(canvas and holder and scroll, label .. ": map frames exist")
        assert(canvas._w == 536 and canvas._h == 338, label .. ": map canvas stays 536x338")
        assert(scroll._point[1] == "TOPLEFT" and scroll._point[4] == 412
            and scroll._point[5] == -92, label .. ": map scroll anchored at (412,92)")
        assert(scroll._w == 536 and scroll._h == 422, label .. ": map viewport is 536x422")
        assert((-scroll._point[5]) + scroll._h == 514, label .. ": map viewport bottom is y=514")
        local sawLegend, sawHint = false, false
        for _, fs in ipairs(collectFonts(holder)) do
            if fs.parent == holder and fs.shown then
                local r = fontRect(fs)
                if r then
                    if r.text == "walk" then sawLegend = true end
                    if r.text:find("Wheel to zoom", 1, true) then sawHint = true end
                    assert(r.l >= -0.01 and r.r <= 536.01,
                        label .. ": map/legend text fits width: '" .. r.text .. "'")
                    assert(r.t >= -0.01 and r.b <= 422.01,
                        label .. ": map/legend/hint text fits viewport: '" .. r.text
                        .. "' bottom=" .. tostring(r.b))
                end
            end
        end
        assert(sawLegend and sawHint, label .. ": legend and wheel hint measured in the viewport")
    end

    local function makeStop(i, npc, actions, z, x, y)
        return { z = z or 1444, x = x or (20 + i * 5), y = y or (30 + i * 3), npc = npc,
            actions = actions, questIDs = { 9000 + i } }
    end

    local hearth = { action = "bind", zone = 1444, zoneName = "Stormwind City",
        stopIndex = 2, npc = "Brohann Caskbelly", when = "stop", dungeon = "Sunken Temple",
        inn = { name = "Innkeeper Shyria", z = 1444, x = 31.0, y = 43.5 },
        sameZoneHands = 1, saving = 600, priced = true, stopCount = 2 }

    local function setPlan(opts)
        opts = opts or {}
        ns.SunkenTemple.currentDungeon = opts.noDungeon and nil or "Sunken Temple"
        ns.SunkenTemple.pricing = nil
        ns.API, ns.Nav = nil, nil
        if opts.hero then
            ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions = nil, nil
            ns.SunkenTemple.lastForecast, ns.SunkenTemple.lastHearth = nil, nil
            refresh()
            return
        end
        local stops = opts.stops or {}
        local completed = opts.completed or {}
        ns.SunkenTemple.lastActions = opts.actions or {
            dungeonName = "Sunken Temple", stops = stops, completed = completed,
            inProgress = {}, inside = {}, itemSteps = {}, snapshotWarnings = {},
            counts = { completed = #completed, stops = #stops, quests = #stops }, notes = {},
        }
        ns.SunkenTemple.lastPlan = opts.plan or {
            seconds = 600, origin = { z = 1444, x = 45, y = 25 }, stops = stops,
            travel = opts.travel or {},
        }
        ns.SunkenTemple.lastForecast = opts.forecast or { steps = {} }
        ns.SunkenTemple.lastHearth = opts.hearth
        refresh()
    end

    local function thumbRect()
        local listScroll = listScrollNow()
        local thumb = ui.ScrollThumb()
        local top = -thumb._point[5]
        return { top = top, bottom = top + thumb._h, l = thumb._point[4],
            r = thumb._point[4] + thumb._w, h = thumb._h, thumb = thumb, scroll = listScroll }
    end

    local function cursorAt(px, scale)
        cursorY = (listScrollNow()._qrTop - px) * (scale or 1)
    end

    -- Start from a clean normal state.
    if ui.Minimized() then ui.ToggleMinimized() end
    DungeonPreflightDB.ui = DungeonPreflightDB.ui or {}
    DungeonPreflightDB.ui.round = nil
    if hasExactFontText("\226\140\132") then
        local b = buttonsByText()["DONE"]
        if b and b.scripts and b.scripts.OnClick then
            b.scripts.OnClick()
            refresh()
        end
    end

    local s1 = makeStop(1, "Ancient Egg", { "Objective: The Ancient Egg" }, 1425, 57.6, 86.8)
    local s2 = makeStop(2, "Lord Grayson Shadowbreaker", { "Take Chillwind Point" }, 1444, 48.4, 50.2)
    local shortTravel = {
        [1] = { { mode = "flight", text = "Fly to Stormwind City", seconds = 125 } },
        [2] = { { mode = "walk", text = "Walk to the Ancient Egg", seconds = 65 } },
    }

    -- 1) Baseline priced plan: header/footer bounds, map/legend viewport,
    -- scrollbar gutter and one rail segment between the two cards.
    setPlan({ stops = { s1, s2 }, hearth = hearth, travel = shortTravel })
    assertHeaderFooter("baseline")
    assertMapFrame("baseline")
    -- Long dungeon titles: ellipsis-fitted in the 800px slot, clear of the
    -- Minimize/Close controls and on one line above the chips.
    do
        local longDungeon = string.rep(
            "The Extremely Long Sunken Temple of the Atal'ai ", 4)
        ns.SunkenTemple.currentDungeon = longDungeon
        refresh()
        local titleFs
        for _, fs in ipairs(collectFonts(panel)) do
            if fs._point and fs._point[2] == panel and fs._point[5] == -25 then titleFs = fs end
        end
        assert(titleFs and titleFs._w == 800, "long title keeps the 800px single-line slot")
        assert(titleFs._justify == "LEFT", "header title remains aligned beneath the brand")
        local shownTitle = plain(titleFs.text or "")
        assert(#shownTitle < #longDungeon, "long dungeon title is truncated, not overflowed")
        assert(shownTitle:sub(-#"\226\128\166") == "\226\128\166",
            "truncated title ends with an ellipsis")
        local rt = fontRect(titleFs)
        local closeLeft = panel._w + buttonsByText()["close"]._point[4]
            - buttonsByText()["close"]._w
        assert(rt.r == 862 and rt.r <= closeLeft - 8,
            "long title bounds stop 60px clear of Close (minimize control removed)")
        local chips = unionOfTextures(panel, function(t)
            return t.shown and (t.qrSurface == "chip1" or t.qrSurface == "chipring1")
        end)
        assert(chips and chips.t == 59 and chips.t >= rt.b + 8 - 0.01,
            "chips remain on one row below the long title (gap "
            .. string.format("%.2f", (chips and chips.t - rt.b) or -1) .. ")")
        ns.SunkenTemple.currentDungeon = "Sunken Temple"
        refresh()
    end
    local listScroll = listScrollNow()
    local thumb = ui.ScrollThumb()
    assert(listScroll and thumb, "list scroll and thumb exist")
    listScroll._qrRange = 0
    listScroll._qrV = 0
    refresh()
    assert(thumb.shown == false, "range zero hides the scroll thumb")
    assertGutter("range zero", true)
    listScroll._qrRange = 440
    listScroll._qrV = 0
    refresh()
    assert(thumb.shown == true, "overflowing list shows the thumb")
    assertGutter("overflow baseline", true)
    assertRailGeometry("baseline", 1)
    do
        local holder = innerOf(listScrollNow())
        local tip = unionOfTextures(holder, function(t)
            return t.shown and type(t.qrSurface) == "string"
                and t.qrSurface:find("^hearthtip") ~= nil
        end)
        assert(tip and tip.t > 0 and tip.b > tip.t, "baseline: hearthstone tip rect measured")
        assert(tip.r == 358, "baseline: hearth tip shares the 358px content width")
    end

    -- 2) Thumb range/cap, top/middle/bottom, drag clamping, scale 0.8 and
    -- refresh-during-drag, all inside the gutter.
    listScroll._qrRange = 50
    listScroll._qrV = 0
    refresh()
    assert(thumb.shown and thumb._h == 120, "small overflow keeps the 120px cap")
    local tg = thumbRect()
    assert(tg.top == 6 and tg.bottom == 126 and tg.l == 369 and tg.r == 372,
        "top thumb sits at y=6..126 inside the gutter")
    listScroll._qrRange = 3000
    listScroll._qrV = 1500
    listScroll.scripts.OnVerticalScroll(listScroll)
    tg = thumbRect()
    assert(tg.h > 24 and tg.h < 120, "middle-length list uses a proportional thumb (got "
        .. tostring(tg.h) .. ")")
    assert(tg.top == 6 + math.floor(1500 / 3000 * (424 - 6 - tg.h)),
        "middle scroll position maps to the inset-adjusted travel")
    assert(tg.top > 6 and tg.bottom < 424, "middle thumb stays strictly inside the viewport")
    listScroll._qrRange = 1000
    listScroll._qrV = 1000
    listScroll.scripts.OnVerticalScroll(listScroll)
    tg = thumbRect()
    assert(tg.top == 6 + (424 - 6 - tg.h) and tg.bottom == 424,
        "bottom thumb lands exactly on the list bottom")
    assert(tg.l == 369 and tg.r == 372, "bottom thumb stays in the gutter")
    listScroll._qrRange = 10000
    listScroll._qrV = 1234
    listScroll.scripts.OnVerticalScroll(listScroll)
    assert(thumb._h == 24, "very long list clamps the thumb to 24px")
    tg = thumbRect()
    assert(tg.top >= 6 and tg.bottom <= 424 and tg.l == 369,
        "long-list thumb stays inside the viewport and gutter")

    -- Drag at effective scale 0.8: no jump, pointer delta applied.
    thumb._qrScale = 0.8
    listScroll._qrRange = 1000
    listScroll._qrV = 0
    refresh()
    listScroll._qrTop = 100
    listScroll._qrBottom = -324
    local dg = thumbRect()
    cursorAt(dg.top + dg.h / 2, 0.8)
    thumb.scripts.OnMouseDown(thumb, "LeftButton")
    thumb.scripts.OnUpdate(thumb)
    assert(math.abs(listScroll._qrV) < 1e-6,
        "scale 0.8 centre grab does not jump (got " .. tostring(listScroll._qrV) .. ")")
    cursorAt(dg.top + dg.h / 2 + 40, 0.8)
    thumb.scripts.OnUpdate(thumb)
    assert(math.abs(listScroll._qrV - 40 / (424 - 6 - dg.h) * 1000) < 0.5,
        "scale 0.8 drag applies the pointer delta (got " .. tostring(listScroll._qrV) .. ")")
    thumb.scripts.OnMouseUp(thumb, "LeftButton")

    -- Existing suite covers drag-past-ends clamping, fractional re-grab and
    -- refresh-during-drag at scale 1; the 0.8 path above adds scale-corrected
    -- pointer delta while the gutter bounds stay fixed.

    -- 3) Long route with varying card heights, no hearth hint first: every
    -- consecutive pair gets a segment, wrapping text is never underlaid, and
    -- content never crosses into the gutter.
    local longStops = {}
    for i = 1, 6 do
        local npc
        if i == 2 then
            npc = "Brohann Caskbelly and the Stonemaul Ogre Chain of Very Long Wrapped Names"
        else
            npc = "Route Step " .. i
        end
        local actions
        if i == 3 then
            actions = {
                "Objective: Complete a very long objective line that wraps onto multiple lines to change the card height",
                "Take the follow-up quest",
            }
        else
            actions = { "Objective: Step " .. i }
        end
        longStops[i] = makeStop(i, npc, actions, (i % 2 == 1) and 1444 or 1425, 20 + i * 8, 30 + i * 5)
    end
    local longTravel = {}
    for i = 1, 6 do
        longTravel[i] = { { mode = "walk", text = "Walk to " .. longStops[i].npc, seconds = 60 + i } }
    end
    setPlan({ stops = longStops, travel = longTravel })
    local cardsLong = stopCards()
    assert(#cardsLong == 6, "long route renders six stop cards")
    local hMin, hMax = math.huge, -math.huge
    for _, c in ipairs(cardsLong) do
        if c.h < hMin then hMin = c.h end
        if c.h > hMax then hMax = c.h end
    end
    assert(hMax > hMin, "wrapped titles/actions produce varied card heights")
    assertRailGeometry("long route no hearth", 5)
    assertGutter("long route", false)
    local longNoHearthTop = railRects(innerOf(listScrollNow()))[1].t
    -- Adding the hearthstone tip shifts every card down; segments follow.
    setPlan({ stops = longStops, hearth = hearth, travel = longTravel })
    assertRailGeometry("long route with hearth", 5)
    local longWithHearthTop = railRects(innerOf(listScrollNow()))[1].t
    assert(longWithHearthTop > longNoHearthTop + 20,
        "rail follows card layout when the hearth tip is added ("
        .. tostring(longNoHearthTop) .. " -> " .. tostring(longWithHearthTop) .. ")")
    assertGutter("long route with hearth", true)
    assertMapFrame("long route with hearth")

    -- 4) Single stop and no route draw no rail (and no stale visible segment).
    setPlan({ stops = { s1 }, hearth = hearth, travel = {} })
    assert(#stopCards() == 1, "single stop renders one card")
    assert(#railRects(innerOf(listScrollNow())) == 0, "single stop draws no rail segment")
    assert(ui.Stats().railSegments == 0, "single stop counts zero rail segments")
    assertGutter("single stop", true)
    local future = { steps = {
        { id = 1, name = "Future locked step", kind = "take", future = true,
          location = { kind = "outside", z = 1444, x = 50, y = 50, npc = "Someone" } },
    } }
    setPlan({ stops = {}, forecast = future })
    assert(#stopCards() == 0, "no-route state renders no stop cards")
    assert(#railRects(innerOf(listScrollNow())) == 0, "locked-only state draws no rail segment")
    assert(ui.Stats().railSegments == 0, "locked-only state counts zero rail segments")
    assertGutter("no route", false)

    -- 5) DONE collapsed vs expanded: rail recomputed after the list reflows.
    local completed = { { id = 1, name = "Muigin and Larion" }, { id = 2, name = "A Finished Task" } }
    setPlan({ stops = { s1, s2 }, hearth = hearth, travel = shortTravel, completed = completed })
    assertRailGeometry("done collapsed", 1)
    local collapsedTop = stopCards()[1].top
    local doneBtn = buttonsByText()["DONE"]
    assert(doneBtn and doneBtn.scripts and doneBtn.scripts.OnClick, "DONE toggle exists")
    doneBtn.scripts.OnClick()
    refresh()
    assert(hasExactFontText("Muigin and Larion"), "expanded DONE shows completed rows")
    local expandedTop = stopCards()[1].top
    assert(expandedTop > collapsedTop + 10, "expanded DONE pushes the NEXT cards down")
    assertRailGeometry("done expanded", 1)
    buttonsByText()["DONE"].scripts.OnClick()
    refresh()
    assert(stopCards()[1].top == collapsedTop, "collapsing DONE restores card positions")
    assertRailGeometry("done collapsed again", 1)

    -- 6) Normal <-> minimized <-> hero transitions: no rail underlay in the
    -- hidden states, rail geometry restored and still disjoint when returning.
    local before = railRects(innerOf(listScrollNow()))[1]
    local beforeTop, beforeBottom = before.t, before.b
    ui.ToggleMinimized()
    refresh()
    assert(ui.Minimized(), "internal map-only enters map-only mode")
    assert(listScrollNow().shown == false, "minimized hides the list column and its rail")
    assert(panel._w == 552, "minimized width keeps the map column (536 + 16)")
    local mc, mh, ms = mapParts()
    assert(mc._w == 536 and mc._h == 338, "minimized keeps the 536x338 map canvas")
    assert(ms._point[4] == 8 and ms._point[5] == -30 and ms._w == 536,
        "minimized map scroll anchored at (8,30)")
    for _, fs in ipairs(collectFonts(mh)) do
        if fs.parent == mh and fs.shown then
            local r = fontRect(fs)
            if r then
                assert(r.r <= 536.01 and r.b <= ms._h + 0.01,
                    "minimized legend/hint fits the map viewport: '" .. r.text .. "'")
            end
        end
    end
    buttonsByText()["maximize"].scripts.OnClick()
    refresh()
    assert(not ui.Minimized() and listScrollNow().shown == true, "maximize restores the list")
    local after = railRects(innerOf(listScrollNow()))
    assert(#after == 1 and after[1].t == beforeTop and after[1].b == beforeBottom,
        "rail geometry restored exactly after minimize/maximize")
    assertRailGeometry("after minimize/maximize", 1)

    -- Normal plan -> hero empty state.
    setPlan({ hero = true })
    assert(ui.Stats().heroCrest == true, "no-plan state shows the hero")
    assert(listScrollNow().shown == false, "hero hides the list scroll frame")
    assert(ui.Stats().railSegments == 0, "hero draws no rail segments")
    local heroTitleFs, heroCta
    for _, fs in ipairs(collectFonts(panel)) do
        if plain(fs.text or "") == "No plan yet" then heroTitleFs = fs end
    end
    for _, f in ipairs(frames) do
        if f.kind == "Button" and buttonLabel(f) == "hero:Plan pickups" then heroCta = f end
    end
    assert(heroTitleFs and heroTitleFs._point and heroTitleFs._point[5] == -312,
        "hero title shifts with the taller header (-312)")
    assert(heroCta and heroCta.shown and heroCta._point and heroCta._point[5] == -413,
        "hero CTA shifts with the taller header (-413)")
    assert(heroCta._point[5] + heroCta._h <= 560, "hero CTA stays inside the panel")
    local motif
    for _, c in ipairs(collectTextures(panel)) do
        if type(c._texturePath) == "string" and c._texturePath:find("df%-motif") and c._h == 470 then
            motif = c
        end
    end
    assert(motif and motif._point and motif._point[5] == -90 and motif._point[5] * -1 + motif._h <= 560,
        "hero motif starts below the 90px header and fits the 560px panel")
    -- Hero -> internal map-only -> maximize returns to hero without stale list/rail.
    ui.ToggleMinimized()
    refresh()
    assert(ui.Minimized(), "internal map-only works from the hero state")
    assert(listScrollNow().shown == false, "minimized hero keeps the list hidden")
    buttonsByText()["maximize"].scripts.OnClick()
    refresh()
    assert(not ui.Minimized(), "maximize returns from minimized hero")
    assert(ui.Stats().heroCrest == true, "hero state returns after maximize")
    local heroAgain = buttonsByText()["hero:Plan pickups"]
    assert(heroAgain and heroAgain.shown and heroAgain._point[5] == -413,
        "hero CTA returns at its shifted anchor")
    -- Hero -> normal plan restores rail and gutter.
    setPlan({ stops = { s1, s2 }, hearth = hearth, travel = shortTravel })
    assert(ui.Stats().heroCrest == false, "normal plan leaves the hero state")
    assert(listScrollNow().shown == true, "normal plan restores the list scroll frame")
    assertRailGeometry("hero -> normal", 1)
    assertGutter("hero -> normal", true)
    assertHeaderFooter("hero -> normal")
    assertMapFrame("hero -> normal")

    -- Leave the shared harness in the neutral state later tests expect.
    setPlan({ hero = true })
    print("ok   layout regressions: spacious header, disjoint rail, scrollbar gutter (measured geometry)")
end
checkLayoutRegressions()

-- Legend pixel geometry: swatches center on their label's vertical midpoint,
-- label widths are the real measured widths (no 0.82 fudge), every item keeps
-- the same 14px gap, and all five stay inside the 536px map card. Minimized
-- mode at the 320px minimum width wraps rows and grows the viewport instead
-- of overflowing.
do
    local legendOk, legendErr = pcall(function()
    ns.SunkenTemple.lastPlan = { seconds = 600, origin = { z = 1444, x = 45, y = 25 },
        stops = { eggStop, graysonStop } }
    ns.SunkenTemple.lastActions = { stops = { eggStop, graysonStop }, counts = { completed = 0 } }
    ns.SunkenTemple.lastForecast = { steps = {} }
    ns.SunkenUI.Refresh()
    ns.SunkenUI.Refresh()

    local function findHolder()
        for _, fs in ipairs(fontStrings) do
            if fs.shown and plain(fs.text) == "walk" then return fs.parent end
        end
    end
    local function labelRect(fs)
        local p = fs._point
        if not p or type(fs.text) ~= "string" then return nil end
        local text = plain(fs.text)
        if text == "" then return nil end
        local size = type(fs._fontSize) == "number" and fs._fontSize or 12
        local w = fs._w
        if not w or w <= 0 then w = math.ceil(#text * size * 0.62) end
        local h = size * 1.2
        if p[1] ~= "LEFT" then return nil end
        return { l = p[4], r = p[4] + w, t = -p[5] - h / 2, b = -p[5] + h / 2, text = text }
    end
    local function checkLegendGeometry(tag, maxW)
        local st = ns.SunkenUI.Stats()
        local items = st.legendItems or {}
        assert(#items == 5, tag .. ": five legend items carry layout stats")
        assert(st.legendW <= maxW + 0.01, tag .. ": legend total width " .. tostring(st.legendW)
            .. " fits " .. tostring(maxW))
        local holder = findHolder()
        assert(holder, tag .. ": legend holder present")
        local texts = {}
        for _, fs in ipairs(fontStrings) do
            if fs.parent == holder and fs.shown then
                local r = labelRect(fs)
                if r then
                    texts[#texts + 1] = r
                    assert(r.r <= maxW + 0.01, tag .. ": legend text fits width: '" .. r.text .. "'")
                end
            end
        end
        for i, item in ipairs(items) do
            local lfs
            for _, fs in ipairs(fontStrings) do
                if fs.parent == holder and fs.shown and plain(fs.text) == item.label then lfs = fs end
            end
            assert(lfs, tag .. ": label fontstring exists for " .. item.label)
            local lr = labelRect(lfs)
            assert(lr and math.abs(lr.l - item.x) < 0.01,
                tag .. ": label '" .. item.label .. "' is anchored at its stats x")
            local pad = type(st.mapPad) == "number" and st.mapPad or 0
            assert(math.abs((lr.t + lr.b) / 2 - (349 + pad + item.rowY)) < 0.01,
                tag .. ": label vertical center is the row midpoint")
            assert(lr.r <= maxW + 0.01, tag .. ": label '" .. item.label .. "' ends at "
                .. tostring(lr.r) .. " <= " .. tostring(maxW))
            for _, s in ipairs(item.swatches) do
                assert(math.abs((s.y + s.h / 2) - item.rowY) < 1e-6,
                    tag .. ": swatch center sits on label midpoint for " .. item.label)
                local found
                for _, t in ipairs(holder.children or {}) do
                    if t.kind == "Texture" and t.shown and t._layer == "ARTWORK"
                        and t._sublevel == 1 and t._point and t._point[2] == holder
                        and math.abs(t._point[4] - s.x) < 0.01
                        and math.abs((-t._point[5]) - (349 + pad + s.y)) < 0.01
                        and math.abs(t._w - s.w) < 0.01 and math.abs(t._h - s.h) < 0.01 then
                        found = t
                    end
                end
                assert(found, tag .. ": swatch texture placed for " .. item.label)
                assert(math.abs(((-found._point[5]) + found._h / 2) - (-lfs._point[5])) < 0.01,
                    tag .. ": swatch vertical center equals label center for " .. item.label)
                assert(s.x >= -0.01 and s.x + s.w <= maxW + 0.01,
                    tag .. ": swatch inside legend width for " .. item.label)
            end
            for _, r in ipairs(texts) do
                if r.text == item.label then
                    for _, s in ipairs(item.swatches) do
                        assert(s.x + s.w <= r.l + 0.01 or s.x >= r.r - 0.01,
                            tag .. ": swatch does not overlap label " .. item.label)
                    end
                end
            end
            if i > 1 and items[i - 1].row == item.row then
                local gap = item.swatchX - (items[i - 1].x + items[i - 1].w)
                assert(gap == 14, tag .. ": 14px gap after '" .. items[i - 1].label
                    .. "' (got " .. tostring(gap) .. ")")
            end
        end
        assert(items[4].swatchX - (items[3].x + items[3].w) == 14,
            tag .. ": boat / tram -> portal gap matches every other chip (14px)")
        return st, holder
    end

    local st = checkLegendGeometry("536px legend", 536)
    assert(st.legendRows == 1, "536px map keeps the legend on one row")
    ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions, ns.SunkenTemple.lastForecast =
        nil, nil, nil
    ns.SunkenUI.Refresh()
    ns.SunkenUI.Refresh()
    print("ok   legend geometry: centered swatches, real-width 14px gaps at 536px")
    end)
    assert(legendOk, legendErr)
end

-- Map marker crowding: layer order, label collision, icon clearance, walk
-- contrast, identical/clustered/edge positions, zoom and the live ticker.
-- Runs inside pcall/function so the chunk stays under Lua 5.1's 200-local
-- limit; the assert re-raises the real message as a test failure.
local mapTestOk, mapTestErr = pcall(function()
    ns.SunkenUI.Open()
    assert(panelFrame().shown, "panel open for the map marker tests")
    -- Extra stub zones on the world map: an open field (clear endpoint), a
    -- side street (label collision), and a card-edge point.
    mapInfos[1498] = { mapID = 1498, name = "Open Field", mapType = 2, parentMapID = 1451 }
    worldRects[1498] = { 0.62, 0.66, 0.80, 0.84 }
    mapInfos[1497] = { mapID = 1497, name = "Side Street", mapType = 2, parentMapID = 1451 }
    worldRects[1497] = { 0.34, 0.36, 0.40, 0.43 }
    mapInfos[1499] = { mapID = 1499, name = "Edge Zone", mapType = 2, parentMapID = 1451 }
    worldRects[1499] = { 0.100, 0.103, 0.030, 0.045 }

    local function mapObjs(root, out)
        out = out or {}
        out[#out + 1] = root
        for _, c in ipairs(root.children or {}) do mapObjs(c, out) end
        return out
    end
    local function pointRectDist(px, py, rx, ry, rw, rh)
        local nx = px < rx and rx or (px > rx + rw and rx + rw or px)
        local ny = py < ry and ry or (py > ry + rh and ry + rh or py)
        local dx, dy = px - nx, py - ny
        return math.sqrt(dx * dx + dy * dy)
    end
    local function rectsTouch(ax, ay, aw, ah, bx, by, bw, bh, pad)
        pad = pad or 0
        return ax < bx + bw + pad and bx < ax + aw + pad
            and ay < by + bh + pad and by < ay + ah + pad
    end
    -- World-map projection at zoom 1 for the 1000x500 art layer in the
    -- 536x338 card: scale = max(536/1000, 338/500) = 0.676, art 676x338 at
    -- (-70, 0) (object-fit cover).
    local function worldPX(z, x, y)
        local r = worldRects[z]
        local fx = r[1] + (x / 100) * (r[2] - r[1])
        local fy = r[3] + (y / 100) * (r[4] - r[3])
        return -70 + fx * 676, fy * 338
    end
    local function badgeReserve(b)
        return b.current and 21 or 17   -- live halo 20 / dim rim 16 + 1px
    end
    local function checkMapGeometry(tag, st, skipIconPlayer)
        local pill = st.markerPill
        assert(pill, tag .. ": YOU pill placed")
        assert(pill.x >= 4 - 1e-6 and pill.x + pill.w <= 532 + 1e-6
            and pill.y >= 4 - 1e-6 and pill.y + pill.h <= 334 + 1e-6,
            tag .. ": YOU pill stays inside the 536x338 map card")
        for _, rc in ipairs(st.mapChrome or {}) do
            assert(not rectsTouch(pill.x, pill.y, pill.w, pill.h, rc[1], rc[2], rc[3], rc[4], 2),
                tag .. ": YOU pill clears map chrome (title pill / zoom bar)")
        end
        for _, b in ipairs(st.mapBadges) do
            -- Collision geometry follows the drawn (display) centre; the
            -- true anchor stays in b.x/b.y for geography/coverage checks.
            local bx, by = b.dx or b.x, b.dy or b.y
            local d = pointRectDist(bx, by, pill.x, pill.y, pill.w, pill.h)
            assert(d >= badgeReserve(b) + 3 - 0.01, tag .. ": YOU pill clears badge " .. b.label
                .. " (gap " .. tostring(d - badgeReserve(b)) .. ")")
        end
        for _, ic in ipairs(st.mapIcons) do
            assert(ic.x >= 12 - 1e-6 and ic.x <= 524 + 1e-6
                and ic.y >= 12 - 1e-6 and ic.y <= 326 + 1e-6,
                tag .. ": mode icon " .. ic.kind .. " stays inside the map card")
            assert(ic.shift <= 42 + 1e-6, tag .. ": mode icon shift bounded (got "
                .. tostring(ic.shift) .. ")")
            for _, b in ipairs(st.mapBadges) do
                local bx, by = b.dx or b.x, b.dy or b.y
                local dx, dy = ic.x - bx, ic.y - by
                local d = math.sqrt(dx * dx + dy * dy)
                assert(d >= badgeReserve(b) + 10 + 2 - 0.01, tag .. ": mode icon "
                    .. ic.kind .. " clears badge " .. b.label .. " (dist " .. tostring(d) .. ")")
            end
            if st.player and not skipIconPlayer then
                local dx, dy = ic.x - st.player.x, ic.y - st.player.y
                local d = math.sqrt(dx * dx + dy * dy)
                assert(d >= 12 + 10 + 2 - 0.01, tag .. ": mode icon " .. ic.kind
                    .. " clears the player marker (dist " .. tostring(d) .. ")")
            end
            local d = pointRectDist(ic.x, ic.y, pill.x, pill.y, pill.w, pill.h)
            assert(d >= 13.9, tag .. ": YOU pill clears mode icon " .. ic.kind
                .. " (gap " .. tostring(d) .. ")")
        end
    end
    local function setFixture(stops, travel, player, origin)
        ns.SunkenTemple.lastPlan = { seconds = 900, origin = origin or { z = 1425, x = 20, y = 20 },
            stops = stops, travel = travel or {} }
        ns.SunkenTemple.lastActions = { dungeonName = "Sunken Temple", stops = stops,
            completed = {}, inProgress = {}, inside = {}, itemSteps = {}, snapshotWarnings = {},
            counts = { completed = 0, unavailable = 0, blocked = 0, inProgress = 0,
                stops = #stops, quests = #stops }, notes = {} }
        ns.SunkenTemple.lastForecast = { steps = {} }
        ns.SunkenTemple.lastHearth = nil
        ns.PlayerSpot = player and function() return player end or nil
        ns.SunkenUI.Refresh()
        return ns.SunkenUI.Stats()
    end

    local eggStop = { z = 1425, x = 57.6, y = 86.8, npc = "Ancient Egg",
        actions = { "objective: The Ancient Egg" }, questIDs = { 3447 } }
    local graysonStop = { z = 1444, x = 48.4, y = 50.2, npc = "Lord Grayson Shadowbreaker",
        actions = { "take Chillwind Point" }, questIDs = { 9001 } }
    local origin = { z = 1444, x = 45.144, y = 25.366 }

    -- 1. Crowded mock plan: player near stop 2, zero-distance icon on stop 1,
    --    a second icon on stop 2, an open-field zero-shift endpoint and a walk
    --    leg (from stop 1 to the boat dock).
    local st = setFixture({ eggStop, graysonStop }, {
        [1] = { { mode = "flight", text = "Fly to Stormwind City", seconds = 125,
                  from = { z = 1425, x = 50, y = 50 }, to = { z = 1425, x = 57.6, y = 86.8 } } },
        [2] = { { mode = "boat", text = "Boat to Stormwind", seconds = 180,
                  from = { z = 1425, x = 55, y = 55 }, to = { z = 1444, x = 48.4, y = 50.2 } },
                { mode = "flight", text = "Fly to Open Field", seconds = 60,
                  from = { z = 1444, x = 48.4, y = 50.2 }, to = { z = 1498, x = 50, y = 50 } } },
    }, origin, origin)
    local canvasLevel = mapCanvasFrame._level or 1
    assert(st.badgeLayer and st.playerMarker, "badge layer frame and player marker exist")
    assert(st.badgeLayer._level == canvasLevel + 2,
        "badge layer sits two frame levels above the map canvas (got "
        .. tostring(st.badgeLayer._level) .. ")")
    assert(st.playerMarker._level == canvasLevel + 1,
        "player marker sits between map canvas and badge layer (got "
        .. tostring(st.playerMarker._level) .. ")")
    local zoomBarFrame
    for _, f in ipairs(mapCanvasFrame.children or {}) do
        if f.kind == "Frame" and f._h == 24 and f._w and f ~= st.badgeLayer
            and f ~= st.playerMarker then
            zoomBarFrame = f
        end
    end
    assert(zoomBarFrame and zoomBarFrame._level > st.badgeLayer._level,
        "map zoom bar draws above the badge layer")
    local numeral1, numeral2, badgeDiscs = nil, nil, 0
    for _, o in ipairs(mapObjs(st.badgeLayer)) do
        if o.kind == "FontString" and plain(o.text) == "1" then numeral1 = o end
        if o.kind == "FontString" and plain(o.text) == "2" then numeral2 = o end
        if o.kind == "Texture" and o._texturePath
            and tostring(o._texturePath):find("df%-disc") then
            badgeDiscs = badgeDiscs + 1
        end
    end
    assert(numeral1 and numeral2, "both stop numerals live on the badge layer")
    assert(numeral1._drawSublevel == 8 and numeral2._drawSublevel == 8,
        "numerals stay at OVERLAY sublevel 8 above the player marker")
    assert(badgeDiscs >= 5, "badge discs live on the badge layer (got " .. badgeDiscs .. ")")

    local ex, ey = worldPX(1425, 57.6, 86.8)
    local gx, gy = worldPX(1444, 48.4, 50.2)
    assert(#st.mapBadges == 2, "two stop badges plotted")
    assert(st.mapBadges[1].current == false and st.mapBadges[2].current == true,
        "non-current badge drawn first, current badge drawn last (on top)")
    assert(math.abs(st.mapBadges[1].x - gx) < 0.01 and math.abs(st.mapBadges[1].y - gy) < 0.01,
        "stop 2 badge stays on its true projected point")
    assert(math.abs(st.mapBadges[2].x - ex) < 0.01 and math.abs(st.mapBadges[2].y - ey) < 0.01,
        "stop 1 badge stays on its true projected point")

    -- Player near stop 2 (the screenshot case): covered, ring, label clear.
    local px0, py0 = worldPX(1444, 45.144, 25.366)
    assert(st.player and st.player.covered and st.player.atStop == 2,
        "player near stop 2 is detected as covered by that badge")
    assert(math.abs(st.player.x - px0) < 0.01 and math.abs(st.player.y - py0) < 0.01,
        "player dot keeps its true projected position (never nudged)")
    assert(st.youRing == true, "dim badge under the player gets the you-are-here ring")
    local ring38 = 0
    for _, o in ipairs(mapObjs(st.badgeLayer)) do
        if o.kind == "Texture" and o._w == 38 and o._h == 38 and o._vcolor
            and math.abs(o._vcolor[1] - AR) < 0.01 and math.abs(o._vcolor[4] - 0.70) < 0.01 then
            ring38 = ring38 + 1
        end
    end
    assert(ring38 == 1, "one 38px accent you-are-here ring on the badge layer (got "
        .. ring38 .. ")")
    checkMapGeometry("crowded plan", st)

    -- Open-field endpoint icon sits exactly on its endpoint (zero drift).
    local ox, oy = worldPX(1498, 50, 50)
    local zeroShift = false
    for _, ic in ipairs(st.mapIcons) do
        if math.abs(ic.ax - ox) < 0.01 and math.abs(ic.ay - oy) < 0.01 then
            assert(ic.shift < 0.01, "a mode icon at a clear endpoint sits exactly on it (shift "
                .. tostring(ic.shift) .. ")")
            zeroShift = true
        end
    end
    assert(zeroShift, "open-field endpoint icon rendered")

    -- Walk-line contrast: light 4px .22 casing, alpha .80 stroke, no heavy casing.
    local walkCasing, walkCore, rideCasing, heavyCasing, walkSwatch = 0, 0, 0, 0, false
    for _, t in ipairs(collectTextures(mapCanvasFrame)) do
        if hasRot(t) and t._rgba then
            local c = t._rgba
            if math.abs(c[1] - 0.012) < 0.01 and math.abs(c[2] - 0.018) < 0.01
                and math.abs(c[3] - 0.03) < 0.01 then
                if math.abs(c[4] - 0.22) < 0.01 and math.abs((t._h or 0) - 4) < 0.01 then
                    walkCasing = walkCasing + 1
                elseif math.abs(c[4] - 0.5) < 0.01 then
                    if (t._h or 0) >= 7 then rideCasing = rideCasing + 1 end
                    if (t._h or 0) == 6 then heavyCasing = heavyCasing + 1 end
                end
            elseif math.abs(c[1] - AR) < 0.01 and math.abs(c[4] - 0.80) < 0.01
                and math.abs((t._h or 0) - 2) < 0.01 then
                walkCore = walkCore + 1
            end
        end
    end
    for _, t in ipairs(collectTextures(panelFrame())) do
        if t.kind == "Texture" and t._w == 22 and t._h == 2 and t._rgba
            and math.abs(t._rgba[1] - AR) < 0.01 and math.abs(t._rgba[4] - 0.80) < 0.01 then
            walkSwatch = true
        end
    end
    assert(walkCasing >= 1, "walk legs carry the light 4px .22 casing (got " .. walkCasing .. ")")
    assert(walkCore >= 1, "walk legs draw the brighter accent stroke at alpha .80 (got "
        .. walkCore .. ")")
    assert(rideCasing >= 1, "rides keep the strong casing (got " .. rideCasing .. ")")
    assert(heavyCasing == 0, "no heavy 6px .5 casing on route lines (got " .. heavyCasing .. ")")
    assert(walkSwatch, "legend walk swatch matches the brighter stroke")

    -- 2. Label collision: player beside stop 2 so the default lower-left YOU
    --    slot would sit on the badge; the label (not the dot) moves clear.
    local sidePlayer = { z = 1497, x = 45, y = 55 }
    local spx, spy = worldPX(1497, 45, 55)
    st = setFixture({ eggStop, graysonStop }, {}, sidePlayer, origin)
    assert(st.player and not st.player.covered, "side-street player is near, not on, the stop")
    assert(math.abs(st.player.x - spx) < 0.01 and math.abs(st.player.y - spy) < 0.01,
        "side-street player dot stays at its projection")
    assert(st.markerPill.side ~= "ll", "YOU label slides off its default slot to clear the badge")
    checkMapGeometry("label collision", st)

    -- 3. Exactly identical player/stop location: dot under the badge, badge
    --    numeral on top, marker coordinates unchanged.
    local gx2, gy2 = worldPX(1444, 48.4, 50.2)
    st = setFixture({ eggStop, graysonStop }, {
        [1] = { { mode = "flight", text = "Fly to Stormwind City", seconds = 125,
                  from = { z = 1425, x = 50, y = 50 }, to = { z = 1444, x = 48.4, y = 50.2 } } },
    }, { z = 1444, x = 48.4, y = 50.2 }, origin)
    assert(st.player.covered and st.player.atStop == 2, "player exactly on stop 2 is covered")
    assert(math.abs(st.player.x - gx2) < 0.01 and math.abs(st.player.y - gy2) < 0.01,
        "player dot stays on the identical stop coordinates")
    assert(math.abs(st.mapBadges[1].x - gx2) < 0.01 and math.abs(st.mapBadges[1].y - gy2) < 0.01,
        "stop 2 badge is not displaced by the player marker")
    assert(st.youRing == true, "you-are-here ring shown under the dim badge")
    assert(st.markerPill.side == "ll", "covered you-label keeps its standard side, pushed clear")
    checkMapGeometry("player exactly on stop", st)
    local n2
    for _, o in ipairs(mapObjs(st.badgeLayer)) do
        if o.kind == "FontString" and plain(o.text) == "2" then n2 = o end
    end
    assert(n2 and n2._drawSublevel == 8, "covered stop numeral still draws above the marker")

    -- Player exactly on the current stop: its own halo suffices, no extra ring.
    local ex2, ey2 = worldPX(1425, 57.6, 86.8)
    st = setFixture({ eggStop, graysonStop }, {
        [1] = { { mode = "flight", text = "Fly to Stormwind City", seconds = 125,
                  from = { z = 1444, x = 48.4, y = 50.2 }, to = { z = 1425, x = 57.6, y = 86.8 } } },
    }, { z = 1425, x = 57.6, y = 86.8 }, origin)
    assert(st.player.covered and st.player.atStop == 1, "player exactly on stop 1 is covered")
    assert(st.youRing ~= true, "current badge already has its halo, no extra you ring")
    assert(math.abs(st.player.x - ex2) < 0.01 and math.abs(st.player.y - ey2) < 0.01,
        "player dot keeps the exact stop 1 coordinates")
    assert(st.markerPill.side ~= nil, "covered current badge still gets a placed you-label")
    checkMapGeometry("player exactly on current stop", st)

    -- 4. Three different mode icons on one endpoint: each gets its own slot,
    --    all clear of the badge, the player and each other.
    st = setFixture({ eggStop, graysonStop }, {
        [1] = { { mode = "flight", text = "Fly", seconds = 10,
                  from = { z = 1425, x = 50, y = 50 }, to = { z = 1444, x = 48.4, y = 50.2 } } },
        [2] = { { mode = "boat", text = "Boat", seconds = 10,
                  from = { z = 1425, x = 50, y = 50 }, to = { z = 1444, x = 48.4, y = 50.2 } },
                { mode = "teleport", text = "Portal", seconds = 10,
                  from = { z = 1425, x = 44, y = 80 }, to = { z = 1444, x = 48.4, y = 50.2 } } },
    }, { z = 1444, x = 20, y = 20 }, origin)
    local clustered = {}
    for _, ic in ipairs(st.mapIcons) do
        if math.abs(ic.ax - gx2) < 0.01 and math.abs(ic.ay - gy2) < 0.01 then
            clustered[#clustered + 1] = ic
        end
    end
    assert(#clustered == 3, "three distinct mode icons share the stop 2 endpoint (got "
        .. #clustered .. ")")
    for i = 1, #clustered do
        for j = i + 1, #clustered do
            local dx = clustered[i].x - clustered[j].x
            local dy = clustered[i].y - clustered[j].y
            local d = math.sqrt(dx * dx + dy * dy)
            assert(d >= 12 + 10 + 2 - 0.01, "clustered icons " .. clustered[i].kind .. "/"
                .. clustered[j].kind .. " keep separate slots (dist " .. tostring(d) .. ")")
        end
    end
    checkMapGeometry("clustered icons", st)

    -- 5. Identical stops: both stay on the exact shared point (no invented
    --    fan), current drawn last on top.
    local sameStop = { z = 1444, x = 48.4, y = 50.2, npc = "Same Spot",
        actions = { "same" }, questIDs = { 9002 } }
    st = setFixture({ graysonStop, sameStop }, {}, { z = 1444, x = 20, y = 20 }, origin)
    assert(#st.mapBadges == 2, "two identical stops both plot")
    assert(math.abs(st.mapBadges[1].x - st.mapBadges[2].x) < 0.01
        and math.abs(st.mapBadges[1].y - st.mapBadges[2].y) < 0.01,
        "identical stops keep their exact shared projection (no fabricated fan)")
    assert(st.mapBadges[1].current == false and st.mapBadges[2].current == true,
        "current stop badge is drawn last on top of an identical stop")
    checkMapGeometry("identical stops", st)

    -- 6. Map edge: player and a leg endpoint at the card's top-left corner.
    local edgePlayer = { z = 1499, x = 0, y = 0 }
    local epx, epy = worldPX(1499, 0, 0)
    st = setFixture({ eggStop, graysonStop }, {
        [1] = { { mode = "flight", text = "Fly from edge", seconds = 10,
                  from = { z = 1499, x = 0, y = 0 }, to = { z = 1425, x = 57.6, y = 86.8 } } },
    }, edgePlayer, origin)
    assert(st.player and math.abs(st.player.x - epx) < 0.01
        and math.abs(st.player.y - epy) < 0.01,
        "edge player dot sits at its true projected point")
    assert(st.markerPill.x >= 4 and st.markerPill.y >= 4,
        "edge YOU pill stays inside the map card")
    checkMapGeometry("edge player", st)
    local edgeIcon
    for _, ic in ipairs(st.mapIcons) do
        if math.abs(ic.ax - epx) < 0.01 and math.abs(ic.ay - epy) < 0.01 then edgeIcon = ic end
    end
    assert(edgeIcon, "edge leg endpoint icon placed")
    assert(edgeIcon.x >= 12 - 1e-6 and edgeIcon.y >= 12 - 1e-6,
        "edge icon clamped inside the map card")

    -- 7. Zoom: geometry invariants hold at 100%, zoomed in and after reset.
    st = setFixture({ eggStop, graysonStop }, {
        [1] = { { mode = "flight", text = "Fly to Stormwind City", seconds = 125,
                  from = { z = 1425, x = 50, y = 50 }, to = { z = 1444, x = 48.4, y = 50.2 } } },
    }, origin, origin)
    checkMapGeometry("zoom 100%", st)
    mapCanvasFrame.scripts.OnMouseWheel(mapCanvasFrame, 1)
    mapCanvasFrame.scripts.OnMouseWheel(mapCanvasFrame, 1)
    st = ns.SunkenUI.Stats()
    assert(ns.SunkenTemple.MapView() > 1, "map zoomed in before checking geometry")
    assert(#st.mapBadges == 2 and #st.mapIcons >= 1, "zoomed render still plots badges and icons")
    local zoomBadgeX = st.mapBadges[1].x
    checkMapGeometry("zoomed in", st)
    assert(math.abs(zoomBadgeX - gx) > 0.5, "zoomed badge moved with the zoomed projection")
    buttonsByText()["zoom:reset"].scripts.OnClick()
    assert(ns.SunkenTemple.MapView() == 1, "zoom reset returns to 100%")
    st = ns.SunkenUI.Stats()
    checkMapGeometry("zoom reset", st)
    assert(math.abs(st.mapBadges[1].x - gx) < 0.01 and math.abs(st.mapBadges[1].y - gy) < 0.01,
        "badge returns to its 100% projection after reset")

    -- 8. Live ticker: moves the marker AND recomputes the YOU pill slot and
    --    coverage ring against the cached layout, with no render / object churn.
    st = setFixture({ eggStop, graysonStop }, {
        [1] = { { mode = "flight", text = "Fly to Stormwind City", seconds = 125,
                  from = { z = 1425, x = 50, y = 50 }, to = { z = 1444, x = 48.4, y = 50.2 } } },
    }, origin, origin)
    local liveMarker = st.playerMarker
    assert(liveMarker and tickers[1] and tickers[1].fn, "player marker and live ticker exist")
    local layout0 = ns.SunkenUI.MapLayout()
    assert(layout0 and layout0.ring, "map layout snapshot and pooled cue ring exist")
    local objectsBeforeTick = descendants(panelFrame())
    local iconsBeforeTick, badgesBeforeTick = #st.mapIcons, #st.mapBadges
    local beforeX, beforeY = liveMarker._point[4], liveMarker._point[5]

    -- 8a. Moving to a clear spot: marker moves, no coverage ring, pill clear.
    ns.PlayerSpot = function() return { z = 1425, x = 20, y = 20 } end
    tickers[1].fn()
    local nx, ny = worldPX(1425, 20, 20)
    assert(liveMarker.shown == true, "live tick keeps the marker shown for an on-map spot")
    assert(liveMarker._point[1] == "CENTER" and liveMarker._point[4]
        and math.abs(liveMarker._point[4] - nx) < 0.01
        and math.abs(liveMarker._point[5] + ny) < 0.01,
        "live tick moves the marker frame to the new projected point")
    assert(math.abs(liveMarker._point[4] - beforeX) > 1
        or math.abs(liveMarker._point[5] - beforeY) > 1, "live tick actually moved the marker")
    local cue = ns.SunkenUI.MapCue()
    assert(cue and cue.covered == false and cue.ring == false, "tick off a stop clears coverage")
    assert(layout0.ring.shown == false, "coverage ring hides when the player leaves the stop")
    checkMapGeometry("tick clear spot", st, true)

    -- 8b. Crossing ONTO stop 2: coverage ring appears AT the stop, pill clears.
    ns.PlayerSpot = function() return { z = 1444, x = 48.4, y = 50.2 } end
    tickers[1].fn()
    cue = ns.SunkenUI.MapCue()
    assert(cue.covered == true and cue.atStop == 2 and cue.ring == true,
        "tick onto stop 2 raises the you-are-here cue")
    assert(ns.SunkenUI.Stats().youRing == true, "stats reflect the ticked coverage ring")
    assert(layout0.ring.shown == true, "coverage ring shows under the covered dim badge")
    assert(math.abs(layout0.ring._point[4] - gx2) < 0.01
        and math.abs(layout0.ring._point[5] + gy2) < 0.01
        and layout0.ring._w == 38 and layout0.ring._h == 38,
        "coverage ring sits on the stop badge centre at 38px")
    checkMapGeometry("tick onto stop", st, true)

    -- 8c. Tick unchanged location: no drift, no new objects.
    local fixedX, fixedY = liveMarker._point[4], liveMarker._point[5]
    local fixedSide = ns.SunkenUI.MapCue().side
    local fixedPillX, fixedPillY = st.markerPill.x, st.markerPill.y
    tickers[1].fn()
    assert(liveMarker._point[4] == fixedX and liveMarker._point[5] == fixedY,
        "repeated tick at the same location does not move the marker")
    assert(ns.SunkenUI.MapCue().side == fixedSide and st.markerPill.x == fixedPillX
        and st.markerPill.y == fixedPillY, "repeated tick at the same location keeps the pill slot")
    assert(descendants(panelFrame()) == objectsBeforeTick,
        "live ticks allocate no new UI objects (icons/badges/labels pooled)")

    -- 8d. Tick off the stop near a badge (label collision) and at the card edge.
    ns.PlayerSpot = function() return { z = 1497, x = 45, y = 55 } end
    tickers[1].fn()
    cue = ns.SunkenUI.MapCue()
    assert(cue.covered == false and cue.ring == false, "tick off the stop clears the ring")
    assert(cue.side ~= "ll", "tick next to a badge slides the YOU pill off the collision slot")
    assert(layout0.ring.shown == false, "ring hidden when not standing on a stop")
    checkMapGeometry("tick near badge", st, true)
    local tickPill = liveMarker._qrPill
    local tlx0, tly0 = 9 + tickPill.x, 9 + tickPill.y
    for i, t in ipairs(liveMarker._qrYouPill or {}) do
        if t.shown then
            assert(t._point and t._point[4] >= tlx0 - 0.01
                and t._point[4] <= tlx0 + tickPill.w + 0.01
                and t._point[5] <= -tly0 + 0.01
                and t._point[5] >= -(tly0 + 16) - 0.01,
                "tick re-anchored pill slice " .. i .. " at the new slot")
        end
    end
    ns.PlayerSpot = function() return { z = 1499, x = 0, y = 0 } end
    tickers[1].fn()
    local epx2, epy2 = worldPX(1499, 0, 0)
    assert(math.abs(liveMarker._point[4] - epx2) < 0.01
        and math.abs(liveMarker._point[5] + epy2) < 0.01, "tick moves the marker to the edge point")
    assert(st.markerPill.x >= 4 and st.markerPill.y >= 4
        and st.markerPill.x + st.markerPill.w <= 532
        and st.markerPill.y + st.markerPill.h <= 334,
        "tick near the card edge keeps the YOU label inside the card")
    checkMapGeometry("tick at edge", st, true)
    -- Returning home restores the same true position and coverage.
    ns.PlayerSpot = function() return origin end
    tickers[1].fn()
    assert(math.abs(liveMarker._point[4] - px0) < 0.01
        and math.abs(liveMarker._point[5] + py0) < 0.01, "tick returning home restores the true position")
    assert(ns.SunkenUI.MapCue().covered == true and layout0.ring.shown == true,
        "returning home restores coverage")
    checkMapGeometry("tick returned home", st, true)
    assert(descendants(panelFrame()) == objectsBeforeTick, "all ticks stayed allocation-free")
    assert(#st.mapIcons == iconsBeforeTick and #st.mapBadges == badgesBeforeTick,
        "ticks did not churn badges or mode icons")

    -- 8e. Leaving the map view hides marker + ring; returning shows them again.
    ns.PlayerSpot = function() return nil end
    tickers[1].fn()
    assert(liveMarker.shown == false, "live tick hides the marker when the player leaves the view")
    assert(layout0.ring.shown == false, "live tick hides the coverage ring off-map")
    assert(ns.SunkenUI.MapCue().offMap == true and ns.SunkenUI.Stats().youRing == false,
        "off-map tick clears the cue")
    ns.PlayerSpot = function() return { z = 1444, x = 48.4, y = 50.2 } end
    tickers[1].fn()
    assert(liveMarker.shown == true and layout0.ring.shown == true
        and ns.SunkenUI.MapCue().covered == true,
        "tick back on the map restores the marker and coverage ring")

    -- 8f. Secret PlayerSpot / origin sentinel: a protected value that reports
    -- type "number" and errors on any comparison or arithmetic must be rejected
    -- by the issecretvalue guard BEFORE those operations run. Also checks the
    -- source ordering so this cannot regress to a compare-then-guard shape.
    do
        local secretSentinel = setmetatable({}, {
            __eq = function() error("secret compared") end,
            __lt = function() error("secret compared") end,
            __le = function() error("secret compared") end,
            __concat = function() error("secret concatenated") end,
            __add = function() error("secret arithmetic") end,
            __sub = function() error("secret arithmetic") end,
            __mul = function() error("secret arithmetic") end,
            __div = function() error("secret arithmetic") end,
            __mod = function() error("secret arithmetic") end,
            __pow = function() error("secret arithmetic") end,
            __unm = function() error("secret arithmetic") end,
        })
        local realType, realIsSecret = type, issecretvalue
        local function secretType(v)
            if rawequal(v, secretSentinel) then return "number" end
            return realType(v)
        end
        local function secretIs(v)
            if rawequal(v, secretSentinel) then return true end
            return realIsSecret(v)
        end

        -- Source-level guard ordering in U.playerSpot.
        local srcFile = assert(io.open("DungeonPreflight/SunkenUI.lua", "r"))
        local src = srcFile:read("*a")
        srcFile:close()
        local body = src:match("U%.playerSpot = function%(%)%s*(.-)\nend")
        assert(body, "U.playerSpot source block is present")
        local tail = body:match("local z, x, y = spot%.z, spot%.x, spot%.y(.*)")
        assert(tail, "U.playerSpot extracts z/x/y for guarding")
        local secretAt = tail:find("isSecretValue", 1, true)
        local typeAt = tail:find("type(", 1, true)
        local nanAt = tail:find("~= z", 1, true)
        assert(secretAt and typeAt and nanAt and secretAt < typeAt and secretAt < nanAt,
            "U.playerSpot checks issecretvalue before type or NaN comparisons")

        -- Ticker map id / x / y: rejected before compare/projection.
        for _, key in ipairs({ "z", "x", "y" }) do
            local badSpot = { z = 1444, x = 48.4, y = 50.2 }
            badSpot[key] = secretSentinel
            ns.PlayerSpot = function() return badSpot end
            type, issecretvalue = secretType, secretIs
            tickers[1].fn()
            type, issecretvalue = realType, realIsSecret
            assert(liveMarker.shown == false and ns.SunkenUI.MapCue().offMap == true,
                "secret PlayerSpot " .. key .. " is rejected before compare/arithmetic")
            assert(layout0.ring.shown == false,
                "secret PlayerSpot " .. key .. " hides the coverage ring")
        end

        -- Render player spot fallback: secret PlayerSpot never displaces the
        -- plan-origin fallback or projects the sentinel.
        local oxBad, oyBad = worldPX(1444, 45.144, 25.366)
        local badSpot = { z = secretSentinel, x = 48.4, y = 50.2 }
        ns.PlayerSpot = function() return badSpot end
        type, issecretvalue = secretType, secretIs
        st = setFixture({ eggStop, graysonStop }, {}, badSpot, origin)
        type, issecretvalue = realType, realIsSecret
        assert(st.playerMarker and math.abs(st.playerMarker._point[4] - oxBad) < 0.01
            and math.abs(st.playerMarker._point[5] + oyBad) < 0.01,
            "secret PlayerSpot falls back to the plan origin, never arithmetic on it")

        -- Plan origin sentinel: guarded before any comparison/arithmetic.
        for _, key in ipairs({ "z", "x", "y" }) do
            local badOrigin = { z = 1444, x = 45.144, y = 25.366 }
            badOrigin[key] = secretSentinel
            ns.PlayerSpot = nil
            type, issecretvalue = secretType, secretIs
            st = setFixture({ eggStop, graysonStop }, {}, nil, badOrigin)
            type, issecretvalue = realType, realIsSecret
            assert(st.player == nil and ns.SunkenUI.MapCue() == nil,
                "secret plan origin " .. key .. " is discarded before compare/arithmetic")
        end
        ns.PlayerSpot = function() return origin end
    end

    -- 10. Per-render layout/cue state is cleared on hero, rebuilt on
    --     minimize/maximize, and the coverage ring never outlives a redraw.
    st = setFixture({ eggStop, graysonStop }, {}, { z = 1444, x = 48.4, y = 50.2 }, origin)
    assert(ns.SunkenUI.MapLayout().ring.shown == true, "ring shown before redraw")
    st = setFixture({ eggStop, graysonStop }, {}, { z = 1425, x = 20, y = 20 }, origin)
    assert(ns.SunkenUI.MapLayout().ring.shown == false, "redraw clears the previous coverage ring")
    assert(st.youRing == false and ns.SunkenUI.MapCue().ring == false,
        "redraw cue reflects the new location (no stale ring)")
    ns.SunkenUI.ToggleMinimized()
    local minLayout = ns.SunkenUI.MapLayout()
    assert(minLayout and minLayout.ring, "minimized map rebuilds the layout")
    ns.PlayerSpot = function() return { z = 1444, x = 48.4, y = 50.2 } end
    tickers[1].fn()
    assert(ns.SunkenUI.MapCue().covered == true and minLayout.ring.shown == true,
        "tick updates the cue while minimized")
    ns.SunkenUI.ToggleMinimized()
    local fullLayout = ns.SunkenUI.MapLayout()
    assert(fullLayout and fullLayout ~= minLayout and fullLayout.ring, "maximize rebuilds the layout")
    tickers[1].fn()
    assert(ns.SunkenUI.MapCue().covered == true and fullLayout.ring.shown == true,
        "tick updates the cue after maximize")
    local preHeroMarker = ns.SunkenUI.Stats().playerMarker
    local preHeroRing = fullLayout.ring
    ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions, ns.SunkenTemple.lastForecast = nil, nil, nil
    ns.SunkenUI.Refresh()
    assert(ns.SunkenUI.MapLayout() == nil and ns.SunkenUI.MapCue() == nil,
        "hero render clears the map layout and cue")
    assert(preHeroMarker.shown == false and preHeroRing.shown == false,
        "hero render hides the pooled marker and coverage ring")
    ns.PlayerSpot = function() return { z = 1444, x = 48.4, y = 50.2 } end
    tickers[1].fn()
    assert(preHeroMarker.shown == false and preHeroRing.shown == false
        and ns.SunkenUI.MapLayout() == nil, "tick in the hero state leaves nothing shown")

    -- 9. Pooled YOU pill slices must not keep stale anchors when the pill
    --    slides to another side or the rounded style falls back to flat.
    st = setFixture({ eggStop, graysonStop }, {}, origin, origin)
    local pillA = st.markerPill
    st = setFixture({ eggStop, graysonStop }, {}, { z = 1425, x = 57.6, y = 86.8 }, origin)
    local pillB = st.markerPill
    assert(pillA.side ~= pillB.side or math.abs(pillA.x - pillB.x) > 0.5
        or math.abs(pillA.y - pillB.y) > 0.5, "pill slot really changes between fixtures")
    local markerB = st.playerMarker
    local lx0 = 9 + markerB._qrPill.x
    local ly0 = 9 + markerB._qrPill.y
    local shownSlices = 0
    -- Pill is 34x16 with an 8px corner: 4 corner slices + top/bottom strips = 6.
    for i, t in ipairs(markerB._qrYouPill or {}) do
        if t.shown then
            shownSlices = shownSlices + 1
            assert(t._point and t._point[4] >= lx0 - 0.01
                and t._point[4] <= lx0 + markerB._qrPill.w + 0.01
                and t._point[5] <= -ly0 + 0.01
                and t._point[5] >= -(ly0 + 16) - 0.01,
                "shown pill slice " .. i .. " is anchored at the current pill rect")
        end
    end
    assert(shownSlices == 6, "rounded pill draws its six slices at the new slot (got "
        .. shownSlices .. ")")
    DungeonPreflightDB.ui = DungeonPreflightDB.ui or {}
    DungeonPreflightDB.ui.round = false
    ns.SunkenUI.Refresh()
    local flatMarker = ns.SunkenUI.Stats().playerMarker
    local flatStale = 0
    for i = 2, 9 do
        if flatMarker._qrYouPill[i] and flatMarker._qrYouPill[i].shown then
            flatStale = flatStale + 1
        end
    end
    assert(flatStale == 0, "flat style hides unused rounded pill slices (got "
        .. flatStale .. " stale)")
    assert(flatMarker._qrYouPill[1].shown, "flat style draws the single pill plate")
    DungeonPreflightDB.ui.round = nil
    ns.SunkenUI.Refresh()

    -- 9b. Clear map default: the YOU pill keeps its lower-left slot with a
    --     measured label width and explicit 2px clearance from the dot rect;
    --     near up/down slots accept after lower-left/lateral blockers, and a
    --     border player stays clamped inside the card.
    do
        local clearSpot = { z = 1498, x = 50, y = 50 }
        local baseX, baseY = worldPX(1498, 50, 50)
        assert(math.abs(baseX - 362.64) < 0.1 and math.abs(baseY - 277.16) < 0.1,
            "open-field projection fixture is where the geometry expects it")
        local function zoneAt(id, dx, dy, name)
            local fx = (baseX + dx + 70) / 676
            local fy = (baseY + dy) / 338
            mapInfos[id] = { mapID = id, name = name, mapType = 2, parentMapID = 1451 }
            worldRects[id] = { fx - 0.0005, fx + 0.0005, fy - 0.0005, fy + 0.0005 }
            return { z = id, x = 50, y = 50, npc = name,
                actions = { "block" }, questIDs = { 9500 + id } }
        end
        local function dotRectOf(marker, cx, cy)
            local dot = marker and marker._qrDot
            assert(dot and dot._w == 18 and dot._h == 18 and dot._point
                and dot._point[1] == "CENTER" and dot._point[2] == marker
                and dot._point[4] == 0 and dot._point[5] == 0,
                "player dot rect is the 18x18 centred df-you texture")
            return cx - dot._w / 2, cy - dot._h / 2, dot._w, dot._h
        end

        st = setFixture({ eggStop, graysonStop }, {}, clearSpot, origin)
        assert(st.player and not st.player.covered, "clear-map player is not covered")
        local clearCue = ns.SunkenUI.MapCue()
        local clearPill = st.markerPill
        assert(clearPill.side == "ll", "clear map uses the lower-left YOU default (got "
            .. tostring(clearPill.side) .. ")")
        assert(clearCue and clearCue.free == true and clearCue.score >= 2 - 1e-6,
            "clear lower-left slot reports a truly free >=2px placement")
        local clearMarker = st.playerMarker
        local clearLabel = clearMarker._qrYouLabel
        assert(clearLabel and clearLabel.parent == clearMarker
            and plain(clearLabel.text) == "YOU", "YOU label is parented to the marker")
        local measuredPillW = math.floor(#plain(clearLabel.text) * 6 + 2) + 14
        assert(clearMarker._qrYouW == measuredPillW and clearPill.w == measuredPillW
            and clearLabel._w == measuredPillW,
            "pill width is derived from the measured YOU label (got "
            .. tostring(clearPill.w) .. ", expected " .. tostring(measuredPillW) .. ")")
        local dotL, dotT = dotRectOf(clearMarker, st.player.x, st.player.y)
        assert(clearPill.x + clearPill.w <= dotL - 2 + 1e-6,
            "lower-left YOU pill clears the dot rect on its left by >=2px")
        assert(clearPill.y > st.player.y and clearPill.y >= dotT,
            "lower-left YOU pill sits below the dot centre")
        local dotGap = pointRectDist(st.player.x, st.player.y,
            clearPill.x, clearPill.y, clearPill.w, clearPill.h)
        assert(dotGap - 13 >= 2 - 1e-6,
            "clear default YOU pill keeps the explicit 2px dot clearance (score "
            .. tostring(dotGap - 13) .. ")")
        checkMapGeometry("clear default", st)

        -- One blocker centered on the lower-left slot: the next near slot (up)
        -- must be accepted rather than rejected by the own-dot score.
        local blockLL = zoneAt(1491, -44, 10, "Block Lower Left")
        st = setFixture({ blockLL }, {}, clearSpot, origin)
        assert(st.markerPill.side == "up", "near upper YOU slot is accepted when "
            .. "lower-left is blocked (got " .. tostring(st.markerPill.side) .. ")")
        assert(ns.SunkenUI.MapCue().free == true, "near upper slot is genuinely free")
        checkMapGeometry("near upper slot", st)

        -- Block lower-left, upper and lower-right: the near down slot must be
        -- accepted (down was also rejected before the clearance fix).
        local blockLL3 = zoneAt(1490, -44, 10, "Block Lower Left 2")
        local blockUp = zoneAt(1492, 0, -30, "Block Up")
        local blockLR = zoneAt(1493, 44, 10, "Block Lower Right")
        st = setFixture({ blockLL3, blockUp, blockLR }, {}, clearSpot, origin)
        assert(st.markerPill.side == "down", "near down YOU slot is accepted when "
            .. "ll/up/lr are blocked (got " .. tostring(st.markerPill.side) .. ")")
        assert(ns.SunkenUI.MapCue().free == true, "near down slot is genuinely free")
        checkMapGeometry("near down slot", st)

        -- Covered player: standard side, pushed clear of the badge it sits on.
        st = setFixture({ eggStop, graysonStop }, {}, { z = 1444, x = 48.4, y = 50.2 }, origin)
        assert(st.player.covered and st.markerPill.side ~= nil,
            "covered player still gets a YOU label")
        assert(st.markerPill.side == "ll", "covered lower-left near slot clears the badge")
        assert(ns.SunkenUI.MapCue().free == true, "covered placement is genuinely free")
        checkMapGeometry("covered lower-left", st)

        -- Card border: the pill stays clamped inside the 4px inset and clear of
        -- chrome/badges even when the preferred slot would fall outside.
        st = setFixture({ eggStop, graysonStop }, {},
            { z = 1499, x = 0, y = 0 }, origin)
        assert(st.markerPill.x >= 4 - 1e-6
            and st.markerPill.x + st.markerPill.w <= 532 + 1e-6
            and st.markerPill.y >= 4 - 1e-6
            and st.markerPill.y + st.markerPill.h <= 334 + 1e-6,
            "border YOU pill stays inside the map card inset")
        checkMapGeometry("border YOU slot", st)
    end
    print("ok   YOU pill review regressions: lower-left default, measured label, dot clearance, near slots, border")

    ns.PlayerSpot = nil
    ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions,
    ns.SunkenTemple.lastForecast, ns.SunkenTemple.lastHearth = nil, nil, nil, nil
    ns.SunkenUI.Refresh()
end)
assert(mapTestOk, mapTestErr)

-- Integrated UI review regressions: off-view/nil PlayerSpot marker entry and
-- exit, map shadow anchors, caption-aware YOU placement (same-projection
-- caption-chrome proof), ticker skip instrumentation, and clean restoration.
local reviewOk, reviewErr = pcall(function()
    local ui = ns.SunkenUI
    local panel = panelFrame()
    if not panel.shown then ns.SunkenUI.Open() end
    ns.SunkenTemple.currentDungeon = "Sunken Temple"
    ns.SunkenTemple.pricing = nil
    if ns.SunkenTemple.MapView and ns.SunkenTemple.MapView() ~= 1 then
        local resetZoom = buttonsByText()["zoom:reset"]
        if resetZoom and resetZoom.scripts and resetZoom.scripts.OnClick then
            resetZoom.scripts.OnClick()
        end
    end
    mapInfos[1496] = { mapID = 1496, name = "Caption Corner", mapType = 2, parentMapID = 1451 }
    worldRects[1496] = { 0.22, 0.24, 0.95, 0.97 }
    -- A zone far outside the world-view rect: plotPoint returns nil ("view")
    -- so it is genuinely off-view while its top map is still Azeroth.
    mapInfos[1495] = { mapID = 1495, name = "Far Off", mapType = 2, parentMapID = 1451 }
    worldRects[1495] = { 1.20, 1.30, 1.20, 1.30 }

    local function worldPX(z, x, y)
        local r = worldRects[z]
        local fx = r[1] + (x / 100) * (r[2] - r[1])
        local fy = r[3] + (y / 100) * (r[4] - r[3])
        return -70 + fx * 676, fy * 338
    end
    local function rectsTouch(ax, ay, aw, ah, bx, by, bw, bh)
        return ax < bx + bw + 2 and bx < ax + aw + 2
            and ay < by + bh + 2 and by < ay + ah + 2
    end
    local function mapScrollNow()
        for _, f in ipairs(frames) do
            if f.kind == "ScrollFrame" and f._point and f._point[4] == 412 then return f end
        end
    end
    local function mapCanvasNow()
        for _, f in ipairs(frames) do
            if f.kind == "Frame" and f.scripts and f.scripts.OnMouseWheel then return f end
        end
    end
    local eggStop = { z = 1425, x = 57.6, y = 86.8, npc = "Ancient Egg",
        actions = { "objective: The Ancient Egg" }, questIDs = { 3447 } }
    local graysonStop = { z = 1444, x = 48.4, y = 50.2, npc = "Lord Grayson Shadowbreaker",
        actions = { "take Chillwind Point" }, questIDs = { 9001 } }
    local origin = { z = 1444, x = 45.144, y = 25.366 }
    local function fixture(opts)
        opts = opts or {}
        local stops = opts.stops or { eggStop, graysonStop }
        local planOrigin = origin
        if opts.noOrigin then planOrigin = nil end
        ns.SunkenTemple.lastPlan = opts.plan or { seconds = 900, origin = planOrigin,
            stops = stops, travel = opts.travel or {} }
        if opts.plan and opts.noOrigin then opts.plan.origin = nil end
        local completedList = opts.completed or {}
        ns.SunkenTemple.lastActions = { dungeonName = "Sunken Temple", stops = stops,
            completed = completedList, inProgress = {}, inside = {}, itemSteps = {},
            snapshotWarnings = {}, counts = { completed = #completedList, unavailable = 0,
                blocked = 0, inProgress = 0, stops = #stops, quests = #stops }, notes = {} }
        ns.SunkenTemple.lastForecast = opts.forecast or { steps = {} }
        ns.SunkenTemple.lastHearth = opts.hearth
        ns.PlayerSpot = opts.player and (function() return opts.player end) or nil
        ns.SunkenUI.Refresh()
        return ns.SunkenUI.Stats()
    end

    -- 1. Map shadow follows the map column (old hardcoded y=88 was the 74px
    --    header position); every panel-level BACKGROUND region fits 960x560.
    local st = fixture({ player = origin })
    assert(ns.SunkenTemple.MapView() == 1, "map zoom is 100% for the review regressions")
    local mapScroll = mapScrollNow()
    assert(mapScroll and mapScroll._point[4] == 412 and mapScroll._point[5] == -92,
        "map column anchored at (412,92)")
    local mx, my = mapScroll._point[4], -mapScroll._point[5]
    local shadow
    for _, t in ipairs(collectTextures(panel)) do
        if t._owner == panel and t._w == 560 and t._h == 364 and t._texturePath
            and tostring(t._texturePath):find("df%-glow") then shadow = t end
    end
    assert(shadow, "map shadow region exists on the panel")
    local sx, sy = shadow._point[4], -shadow._point[5]
    assert(shadow._point[1] == "TOPLEFT" and shadow._point[2] == panel,
        "map shadow is anchored to the panel top-left")
    local shadowPad = type(st.mapPad) == "number" and st.mapPad or 0
    assert(sx == mx - 14 and sy == my + 12 + shadowPad,
        "map shadow follows the centered map column (x=mapX-14, y=mapY+mapPad+12; got "
        .. tostring(sx) .. "," .. tostring(sy) .. "; pad " .. tostring(shadowPad) .. ")")
    assert(sx >= 0 and sy >= 0 and sx + shadow._w <= 960 and sy + shadow._h <= 560,
        "map shadow stays inside the 960x560 shell (right " .. tostring(sx + shadow._w)
        .. ", bottom " .. tostring(sy + shadow._h) .. ")")
    for _, t in ipairs(collectTextures(panel)) do
        if t._owner == panel and t._layer == "BACKGROUND" and t.shown and t._point
            and t._point[1] == "TOPLEFT" and t._point[2] == panel
            and type(t._w) == "number" and type(t._h) == "number" then
            local l, top = t._point[4], -t._point[5]
            assert(l >= -0.01 and top >= -0.01 and l + t._w <= 960.01 and top + t._h <= 560.01,
                "panel BACKGROUND region fits 960x560 (x=" .. tostring(l) .. ", y="
                .. tostring(top) .. ", w=" .. tostring(t._w) .. ", h=" .. tostring(t._h) .. ")")
        end
    end

    -- 1b. Minimized window: the map shadow must not leak outside the smaller
    --     frame at default, minimum and maximum widths, and must return
    --     anchored to the map column after maximize.
    local function mapShadowNow()
        for _, t in ipairs(collectTextures(panel)) do
            if t._owner == panel and t._w == 560 and t._h == 364 and t._texturePath
                and tostring(t._texturePath):find("df%-glow") then return t end
        end
    end
    local function shownMapShadows()
        local out = {}
        for _, t in ipairs(collectTextures(panel)) do
            if t._owner == panel and t.shown and t._w == 560 and t._h == 364
                and t._texturePath and tostring(t._texturePath):find("df%-glow") then
                out[#out + 1] = t
            end
        end
        return out
    end
    local normalShadow = mapShadowNow()
    assert(normalShadow and normalShadow.shown == true, "normal mode draws the map shadow")
    local wheelCanvas = mapCanvasNow()
    ns.SunkenUI.ToggleMinimized()
    assert(panel._w == 552 and ns.SunkenUI.Minimized(), "fixture enters minimized mode")
    local minShadow = mapShadowNow()
    assert(minShadow and minShadow.shown == false, "minimized mode hides the map shadow")
    assert(#shownMapShadows() == 0, "no map shadow is visible at default minimized width")
    ctrlDown = true
    local function setMiniWidth(target)
        for _ = 1, 40 do
            local cur = panel._w - 16
            if cur == target then break end
            if cur < target then wheelCanvas.scripts.OnMouseWheel(wheelCanvas, 1)
            else wheelCanvas.scripts.OnMouseWheel(wheelCanvas, -1) end
        end
        return panel._w - 16
    end
    assert(setMiniWidth(320) == 320, "minimized window reaches min width 320")
    local minWidthShadow = mapShadowNow()
    assert(minWidthShadow and minWidthShadow.shown == false,
        "map shadow stays hidden at minimized min width 320")
    assert(#shownMapShadows() == 0, "no map shadow leaks at min minimized width")
    assert(setMiniWidth(820) == 820, "minimized window reaches max width 820")
    local maxWidthShadow = mapShadowNow()
    assert(maxWidthShadow and maxWidthShadow.shown == false,
        "map shadow stays hidden at minimized max width 820")
    assert(#shownMapShadows() == 0, "no map shadow leaks at max minimized width")
    ctrlDown = false
    ns.SunkenUI.ToggleMinimized()
    assert(panel._w == 960 and panel._h == 560 and not ns.SunkenUI.Minimized(),
        "panel restores full size")
    local restoredShadow = mapShadowNow()
    local restoredPad = type(ns.SunkenUI.Stats().mapPad) == "number"
        and ns.SunkenUI.Stats().mapPad or 0
    assert(restoredShadow and restoredShadow.shown == true
        and restoredShadow._point and restoredShadow._point[1] == "TOPLEFT"
        and restoredShadow._point[2] == panel
        and restoredShadow._point[4] == mx - 14
        and -restoredShadow._point[5] == my + 12 + restoredPad,
        "map shadow returns anchored to the centered map column after restore")
    st = fixture({ player = origin })

    local canvasF = mapCanvasNow()
    local function fontsUnder(root, out)
        out = out or {}
        for _, c in ipairs(root.children or {}) do
            if c.kind == "FontString" then out[#out + 1] = c end
            fontsUnder(c, out)
        end
        return out
    end
    local function captionFont()
        for _, fs in ipairs(fontsUnder(canvasF)) do
            local p = fs._point
            if fs.parent == canvasF and p and p[1] == "BOTTOMLEFT" and p[2] == canvasF
                and p[4] == 10 and p[5] == 6 then return fs end
        end
    end
    local function captionScrims()
        local out = {}
        for _, t in ipairs(collectTextures(canvasF)) do
            if t._owner == canvasF and t.shown and t._drawLayer == "ARTWORK"
                and t._drawSublevel == 3 and t._h == 20 and t._point
                and t._point[1] == "BOTTOMLEFT" and t._point[2] == canvasF
                and t._point[4] == 2 and t._point[5] == 0 then
                out[#out + 1] = t
            end
        end
        return out
    end
    local function captionScrim(rect)
        for _, t in ipairs(captionScrims()) do
            if t._w == rect[3] then return t end
        end
    end

    -- 2. No-route caption (bestTop nil): scrim, text and chrome rect are built
    --    from the real measured scrim width; no player projection exists.
    local cornerSpot = { z = 1496, x = 50, y = 50 }
    st = fixture({ stops = {}, player = cornerSpot,
        plan = { seconds = 900, origin = origin, stops = {}, travel = {} } })
    assert(hasExactFontText("No routeable stops yet - press Plan pickups"),
        "no-route caption text rendered")
    local capFs = captionFont()
    assert(capFs and capFs.parent == canvasF and capFs.shown == true
        and plain(capFs.text) == "No routeable stops yet - press Plan pickups",
        "no-route caption is a visible child of the map canvas with exact text")
    local emptyCapRect
    for _, rc in ipairs(st.mapChrome or {}) do
        if math.abs(rc[2] - 318) < 0.01 and rc[4] == 20 and rc[1] == 2 then emptyCapRect = rc end
    end
    assert(emptyCapRect and emptyCapRect[3] > 100, "no-route caption rect is map chrome")
    assert(st.playerMarker and st.playerMarker.shown == false,
        "no-route map keeps a hidden marker (no projection source)")
    local emptyScrim = captionScrim(emptyCapRect)
    assert(emptyScrim and emptyScrim.shown == true,
        "no-route caption scrim is visible on ARTWORK/3")
    assert(emptyScrim._owner == canvasF and emptyScrim._point
        and emptyScrim._point[1] == "BOTTOMLEFT" and emptyScrim._point[2] == canvasF
        and emptyScrim._point[4] == 2 and emptyScrim._point[5] == 0,
        "caption scrim is owned/parented to the map canvas and anchored at BOTTOMLEFT (2,0)")
    assert(emptyCapRect[3] == emptyScrim._w,
        "caption chrome width equals the measured scrim width")
    assert(#captionScrims() == 1, "exactly one visible caption scrim")

    -- 3. Art-failure caption is the case where the caption and a projected
    --    player coexist. YOU avoids the caption scrim; removing that chrome
    --    from the SAME layout/projection lets the pill fall into the caption
    --    area, proving the chrome rect (not luck) drives the placement.
    failTileTextureID = 13
    st = fixture({ player = cornerSpot })
    assert(hasExactFontText("Map artwork unavailable - schematic positions"),
        "art-failure caption rendered")
    capFs = captionFont()
    assert(capFs and capFs.parent == canvasF and capFs.shown == true
        and plain(capFs.text) == "Map artwork unavailable - schematic positions",
        "art-failure caption is a visible child of the map canvas with exact text")
    local capRect
    for _, rc in ipairs(st.mapChrome or {}) do
        if math.abs(rc[2] - 318) < 0.01 and rc[4] == 20 and rc[1] == 2 then capRect = rc end
    end
    assert(capRect and capRect[3] > 100, "art-failure caption rect is map chrome")
    local capPill = st.markerPill
    local capCue = ns.SunkenUI.MapCue()
    assert(capPill, "art-failure caption fixture places a YOU pill")
    assert(capCue and capCue.free == true, "caption placement reports a genuinely free slot")
    assert(not rectsTouch(capPill.x, capPill.y, capPill.w, capPill.h,
        capRect[1], capRect[2], capRect[3], capRect[4]),
        "YOU pill clears the caption scrim while it is shown")
    local capScrim = captionScrim(capRect)
    assert(capScrim and capScrim.shown == true and capScrim._owner == canvasF
        and capScrim._point and capScrim._point[2] == canvasF
        and capScrim._w == capRect[3],
        "art-failure caption scrim is visible, map-canvas-parented, and matches its chrome rect")
    assert(#captionScrims() == 1, "art-failure caption draws exactly one visible scrim")
    local layout = ns.SunkenUI.MapLayout()
    local savedChrome = layout.chrome
    local withoutCaption = {}
    for _, rc in ipairs(savedChrome) do
        if rc ~= capRect then withoutCaption[#withoutCaption + 1] = rc end
    end
    assert(#withoutCaption == #savedChrome - 1, "caption chrome removed for the control tick")
    layout.chrome = withoutCaption
    ns.PlayerSpot = function() return { z = 1496, x = 50.01, y = 50 } end
    tickers[1].fn()
    local ctlPill = ns.SunkenUI.Stats().markerPill
    local ctlCue = ns.SunkenUI.MapCue()
    assert(ctlPill and ctlCue and ctlCue.free == true, "control placement is free")
    assert(rectsTouch(ctlPill.x, ctlPill.y, ctlPill.w, ctlPill.h,
        capRect[1], capRect[2], capRect[3], capRect[4]),
        "without caption chrome the pill occupies the caption area")
    assert(ctlPill.side ~= capPill.side or math.abs(ctlPill.x - capPill.x) > 1
        or math.abs(ctlPill.y - capPill.y) > 1,
        "caption chrome actually changes YOU placement")
    layout.chrome = savedChrome
    failTileTextureID = nil

    -- 4. No-caption render: caption font string and scrim are hidden, caption
    --    chrome is absent and placement stays free.
    st = fixture({ player = cornerSpot })
    assert(not hasExactFontText("No routeable stops yet - press Plan pickups")
        and not hasExactFontText("Map artwork unavailable - schematic positions"),
        "no caption rendered when the map and route draw normally")
    capFs = captionFont()
    assert(capFs and capFs.parent == canvasF and capFs.shown == false
        and plain(capFs.text) == "",
        "hidden caption FontString is map-canvas-parented, hidden and empty")
    assert(#captionScrims() == 0, "hidden caption draws no visible scrim")
    for _, rc in ipairs(st.mapChrome or {}) do
        assert(not (rc[1] == 2 and math.abs(rc[2] - 318) < 0.01 and rc[4] == 20
            and rc[3] > 100), "no caption rect in chrome when the caption is hidden")
    end
    assert(st.markerPill and ns.SunkenUI.MapCue().free == true,
        "no-caption placement is free")
    for _, rc in ipairs(st.mapChrome or {}) do
        assert(not rectsTouch(st.markerPill.x, st.markerPill.y, st.markerPill.w,
            st.markerPill.h, rc[1], rc[2], rc[3], rc[4]),
            "no-caption YOU pill still clears title/zoom chrome")
    end

    -- 5. Honest fallback: when no candidate slot is free (chrome covers the
    --    whole card), the least-overlapping clamped slot is used and
    --    MapCue().free reports false.
    st = fixture({ player = cornerSpot })
    layout = ns.SunkenUI.MapLayout()
    savedChrome = layout.chrome
    layout.chrome = { { 0, 0, layout.plotW, layout.plotH } }
    ns.PlayerSpot = function() return { z = 1444, x = 48.4, y = 50.2 } end
    tickers[1].fn()
    local fbPill = ns.SunkenUI.Stats().markerPill
    local fbCue = ns.SunkenUI.MapCue()
    assert(fbPill, "fallback still places a YOU pill")
    assert(fbCue and fbCue.free == false, "no free slot reports free=false honestly")
    assert(fbPill.x >= 4 - 1e-6 and fbPill.x + fbPill.w <= 532 + 1e-6
        and fbPill.y >= 4 - 1e-6 and fbPill.y + fbPill.h <= 334 + 1e-6,
        "fallback pill stays clamped inside the map card")
    layout.chrome = savedChrome

    -- 6. Off-view render keeps a pooled hidden marker; the ticker brings the
    --    same frame in when the player walks onto the map, hides it off-view
    --    or on nil PlayerSpot, and restores it on return.
    st = fixture({ player = { z = 1495, x = 50, y = 50 } })
    local offMarker = st.playerMarker
    assert(offMarker, "off-view render keeps a pooled marker frame")
    assert(offMarker.shown == false, "off-view render hides the marker")
    assert(st.player == nil and st.markerPill == nil, "off-view render has no player cue")
    assert(ns.SunkenUI.MapCue() == nil, "off-view render leaves no stale cue")
    local objectsBefore = descendants(panel)
    ns.PlayerSpot = function() return { z = 1444, x = 48.4, y = 50.2 } end
    tickers[1].fn()
    local ex, ey = worldPX(1444, 48.4, 50.2)
    assert(offMarker.shown == true, "tick reveals the hidden marker on entering the map")
    assert(offMarker._point[1] == "CENTER" and math.abs(offMarker._point[4] - ex) < 0.01
        and math.abs(offMarker._point[5] + ey) < 0.01,
        "revealed marker sits at the projected point")
    assert(ns.SunkenUI.MapCue() and ns.SunkenUI.MapCue().covered == true,
        "entering the map computes the coverage cue")
    assert(ns.SunkenUI.Stats().playerMarker == offMarker,
        "tick reuses the marker frame created by the off-view render")
    assert(descendants(panel) == objectsBefore, "off-view -> on-map tick allocates no objects")
    ns.PlayerSpot = nil
    tickers[1].fn()
    assert(offMarker.shown == false and ns.SunkenUI.MapCue().offMap == true,
        "tick hides the marker and clears the cue when PlayerSpot becomes nil")
    ns.PlayerSpot = function() return { z = 1444, x = 48.4, y = 50.2 } end
    tickers[1].fn()
    assert(offMarker.shown == true and ns.SunkenUI.MapCue().covered == true,
        "tick restores the marker after a nil-PlayerSpot exit")

    -- 7. Render with nil PlayerSpot and no fallback origin: hidden marker,
    --    then tick enters, exits off-view and returns.
    st = fixture({ player = nil, noOrigin = true })
    local nilMarker = st.playerMarker
    assert(nilMarker and nilMarker.shown == false,
        "nil PlayerSpot render with no plan origin hides its marker")
    assert(st.player == nil and ns.SunkenUI.MapLayout() ~= nil,
        "map layout stays active for the ticker without a player position")
    ns.PlayerSpot = function() return { z = 1425, x = 57.6, y = 86.8 } end
    tickers[1].fn()
    local nx2, ny2 = worldPX(1425, 57.6, 86.8)
    assert(nilMarker.shown == true and math.abs(nilMarker._point[4] - nx2) < 0.01
        and math.abs(nilMarker._point[5] + ny2) < 0.01,
        "tick enters the map from a nil-PlayerSpot render")
    ns.PlayerSpot = function() return { z = 1495, x = 50, y = 50 } end
    tickers[1].fn()
    assert(nilMarker.shown == false and ns.SunkenUI.MapCue().offMap == true,
        "tick exits when the player moves off this map")
    ns.PlayerSpot = function() return { z = 1425, x = 57.6, y = 86.8 } end
    tickers[1].fn()
    assert(nilMarker.shown == true and ns.SunkenUI.MapCue().covered == true,
        "tick returns after an off-view exit")

    -- 8. Plan-origin fallback (PlayerSpot nil) still renders at the origin,
    --    and the first tick reconciles/hides it instead of skipping.
    st = fixture({ player = nil })
    local fbMarker = st.playerMarker
    assert(fbMarker and fbMarker.shown == true, "plan origin fallback renders a marker")
    tickers[1].fn()
    assert(fbMarker.shown == false and ns.SunkenUI.MapCue().offMap == true,
        "first tick with nil PlayerSpot reconciles the origin-fallback marker")

    -- 9. Ticker skip instrumentation: unchanged ticks skip projection and
    --    placement; movement updates once; redraw invalidates the cache.
    local spotA = { z = 1444, x = 48.4, y = 50.2 }
    local spotB = { z = 1425, x = 57.6, y = 86.8 }
    st = fixture({ player = spotA })
    assert(st.tickSkips == 0 and st.tickUpdates == 0, "render starts tick counters at zero")
    local marker = st.playerMarker
    local ax, ay = marker._point[4], marker._point[5]
    local objectsBeforeSkips = descendants(panel)
    local pillBefore = { st.markerPill.x, st.markerPill.y, st.markerPill.side }
    for _ = 1, 25 do tickers[1].fn() end
    st = ns.SunkenUI.Stats()
    assert(st.tickSkips == 25 and st.tickUpdates == 0,
        "25 unchanged ticks skip projection/placement (skips=" .. tostring(st.tickSkips)
        .. ", updates=" .. tostring(st.tickUpdates) .. ")")
    assert(marker._point[4] == ax and marker._point[5] == ay,
        "unchanged ticks leave the marker anchor alone")
    assert(st.markerPill.x == pillBefore[1] and st.markerPill.y == pillBefore[2]
        and st.markerPill.side == pillBefore[3], "unchanged ticks keep the pill slot")
    assert(descendants(panel) == objectsBeforeSkips, "unchanged ticks allocate no objects")
    ns.PlayerSpot = function() return { z = 1444, x = 48.4, y = 50.2 } end
    tickers[1].fn()
    st = ns.SunkenUI.Stats()
    assert(st.tickSkips == 26 and st.tickUpdates == 0,
        "a fresh table with the same position still skips (value comparison)")
    ns.PlayerSpot = function() return { z = 1425, x = 57.6, y = 86.8 } end
    tickers[1].fn()
    st = ns.SunkenUI.Stats()
    local bx, by = worldPX(1425, 57.6, 86.8)
    assert(st.tickUpdates == 1 and st.tickSkips == 26, "real movement runs exactly one update")
    assert(math.abs(marker._point[4] - bx) < 0.01 and math.abs(marker._point[5] + by) < 0.01,
        "real movement updates the marker anchor")
    tickers[1].fn()
    st = ns.SunkenUI.Stats()
    assert(st.tickSkips == 27 and st.tickUpdates == 1,
        "stationary tick after movement skips again")
    ns.SunkenUI.Refresh()
    st = ns.SunkenUI.Stats()
    assert(st.tickSkips == 0 and st.tickUpdates == 0, "redraw resets ticker instrumentation")
    tickers[1].fn()
    st = ns.SunkenUI.Stats()
    assert(st.tickSkips == 1, "render seeds the cache for its own player spot")
    ns.PlayerSpot = function() return { z = 1444, x = 48.4, y = 50.2 } end
    tickers[1].fn()
    assert(ns.SunkenUI.Stats().tickUpdates == 1,
        "moved player after a redraw updates against the new layout")

    ns.PlayerSpot = nil
    failTileTextureID = nil
    DungeonPreflightDB.ui = DungeonPreflightDB.ui or {}
    DungeonPreflightDB.ui.round = nil
    ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions,
    ns.SunkenTemple.lastForecast, ns.SunkenTemple.lastHearth = nil, nil, nil, nil
    ns.SunkenUI.Refresh()
    print("ok   review regressions: off-view marker entry, shadow anchor, caption chrome, ticker skips")
end)
assert(reviewOk, reviewErr)
print("ok   map marker crowding: layer order, label collision, icon clearance, edges, zoom, live tick")

-- Zoomed offscreen route clipping: a visible leg keeps its clipped span when
-- one or both endpoints leave the viewport, bounds its texture allocation,
-- preserves dashed phase across panning, keeps tram/cross-world semantics,
-- hides offscreen markers/icons, and reports off-map stops.
do
    local oldZoneName = ns.ZoneName
    local savedCursorX, savedCursorY, savedTime = cursorX, cursorY, fakeTime
    local clipOk, clipErr = pcall(function()
        local ui = ns.SunkenUI
        if not ui.IsOpen() then ui.Open() end
        if panelFrame().shown ~= true then ui.Open() end
        if ui.Minimized() then ui.ToggleMinimized() end
        assert(panelFrame().shown and not ui.Minimized(), "clip tests open in full map mode")
        ns.SunkenTemple.pricing = nil

        mapInfos[2000] = { mapID = 2000, name = "Test Canvas", mapType = 2, parentMapID = 1451 }
        worldRects[2000] = { 0.0, 1.0, 0.0, 1.0 }
        mapInfos[2003] = { mapID = 2003, name = "Far Zone", mapType = 2, parentMapID = 1451 }
        worldRects[2003] = { 100.0, 101.0, 0.50, 0.60 }
        mapInfos[2001] = { mapID = 2001, name = "Other World", mapType = 0, parentMapID = 0 }
        mapInfos[2002] = { mapID = 2002, name = "Other Zone", mapType = 2, parentMapID = 2001 }
        worldRects[2002] = { 0.1, 0.3, 0.1, 0.3 }
        mapInfos[369] = { mapID = 369, name = "Deeprun Tram", mapType = 3, parentMapID = 0 }
        ns.ZoneName = function(z)
            return ({ [2000] = "Test Canvas", [2002] = "Other Zone", [2003] = "Far Zone",
                [369] = "Deeprun Tram" })[z] or oldZoneName(z)
        end

        mapCanvasFrame.GetLeft = function() return 0 end
        mapCanvasFrame.GetTop = function() return 1000 end
        mapCanvasFrame.GetEffectiveScale = function() return 1 end
        local function centerCursor() cursorX, cursorY = 268, 831 end
        centerCursor()

        local function resetZoom()
            local b = buttonsByText()["zoom:reset"]
            assert(b and b.scripts and b.scripts.OnClick, "zoom reset button available")
            b.scripts.OnClick()
        end
        local function zoomSteps(n)
            centerCursor()
            for _ = 1, n do mapCanvasFrame.scripts.OnMouseWheel(mapCanvasFrame, 1) end
        end
        local function dragMap(dx, dy)
            local ox, oy = cursorX, cursorY
            cursorX, cursorY = 300, 300
            fakeTime = fakeTime + 1
            mapCanvasFrame.scripts.OnMouseDown(mapCanvasFrame, "LeftButton")
            cursorX, cursorY = 300 + (dx or 0), 300 + (dy or 0)
            fakeTime = fakeTime + 1
            if mapCanvasFrame.scripts.OnUpdate then mapCanvasFrame.scripts.OnUpdate(mapCanvasFrame) end
            if mapCanvasFrame.scripts.OnMouseUp then mapCanvasFrame.scripts.OnMouseUp(mapCanvasFrame) end
            cursorX, cursorY = ox, oy
        end
        local function stopAt(z, x, y, name)
            return { z = z, x = x, y = y, npc = name or "Stop",
                actions = { "objective: " .. (name or "Stop") }, questIDs = { 9001 } }
        end
        local function boatTravel(fx, fy, tx, ty, fz, tz)
            return { [2] = { { mode = "boat", text = "Boat", seconds = 60,
                from = { z = fz or 2000, x = fx, y = fy },
                to = { z = tz or 2000, x = tx, y = ty } } } }
        end
        local function near(t, r, g, b)
            local c = t._vcolor or t._rgba
            return c and math.abs(c[1] - r) < 0.012 and math.abs(c[2] - g) < 0.012
                and math.abs(c[3] - b) < 0.012
        end
        local function collectRoute()
            local a = { accent = 0, casing = 0, boat = 0, zepp = 0, lift = 0, tram = 0,
                portal = 0, other = 0, hiShown = 0, mapTex = 0,
                minx = math.huge, maxx = -math.huge, miny = math.huge, maxy = -math.huge,
                tramMinX = math.huge, tramMaxX = -math.huge }
            local function isRouteTexture(c)
                if c.kind ~= "Texture" or c._owner ~= mapCanvasFrame or not c.shown or not c._rgba then
                    return false
                end
                if hasRot(c) then return true end
                -- Horizontal/tangent curve pieces can have rotation exactly 0;
                -- keep them, excluding long 1px map ring/grid lines.
                if c._drawSublevel ~= 4 and c._drawSublevel ~= 5 then return false end
                if type(c._h) ~= "number" or c._h > 8 then return false end
                if type(c._w) ~= "number" or (c._w > 400 and c._h <= 2) then return false end
                return true
            end
            local function walk(obj)
                for _, c in ipairs(obj.children or {}) do
                    if c.kind == "Texture" and c._owner == mapCanvasFrame then
                        a.mapTex = a.mapTex + 1
                        if c.shown and c.qrHighlight then
                            a.hiShown = a.hiShown + 1
                        elseif isRouteTexture(c) then
                            local cat
                            if near(c, 0.012, 0.018, 0.03) then cat = "casing"
                            elseif near(c, 0.35, 0.70, 1.00) then cat = "boat"
                            elseif near(c, 0.72, 0.72, 0.80) then cat = "zepp"
                            elseif near(c, 0.55, 0.90, 0.55) then cat = "lift"
                            elseif near(c, 1.00, 0.78, 0.30) then cat = "tram"
                            elseif near(c, 0.78, 0.62, 1.00) then cat = "portal"
                            elseif near(c, 111 / 255, 220 / 255, 240 / 255) then cat = "accent"
                            else cat = "other" end
                            a[cat] = a[cat] + 1
                            local px, py = c._point[4], -c._point[5]
                            if px < a.minx then a.minx = px end
                            if px > a.maxx then a.maxx = px end
                            if py < a.miny then a.miny = py end
                            if py > a.maxy then a.maxy = py end
                            if cat == "tram" then
                                if px < a.tramMinX then a.tramMinX = px end
                                if px > a.tramMaxX then a.tramMaxX = px end
                            end
                        end
                    end
                    walk(c)
                end
            end
            walk(mapCanvasFrame)
            a.route = a.accent + a.casing + a.boat + a.zepp + a.lift + a.tram + a.portal + a.other
            return a
        end
        local function fixture(stops, travel, player, origin)
            local actions = { dungeonName = "Sunken Temple", stops = stops, completed = {},
                inProgress = {}, inside = {}, itemSteps = {}, snapshotWarnings = {},
                counts = { completed = 0, unavailable = 0, blocked = 0, inProgress = 0,
                    stops = #stops, quests = #stops }, notes = {} }
            ns.SunkenTemple.lastActions = actions
            ns.SunkenTemple.lastForecast = { steps = {} }
            ns.SunkenTemple.lastPlan = { seconds = 900, origin = origin or player, stops = stops,
                travel = travel or {} }
            ns.SunkenTemple.lastHearth = nil
            ns.PlayerSpot = player and (function() return player end) or nil
            -- Fake texture stubs start hidden; a second render gives every
            -- pooled map region the real client's default-visible state.
            ui.Refresh()
            ui.Refresh()
            local st = ui.Stats()
            local a = collectRoute()
            a.badges = #(st.mapBadges or {})
            a.icons = #(st.mapIcons or {})
            a.markerShown = (st.playerMarker and st.playerMarker.shown) and true or false
            a.st = st
            return a, st
        end
        local function hoverDest(dest, on)
            local hit = false
            for _, f in ipairs(frames) do
                if f._qrDest == dest and f.scripts and f.scripts.OnEnter then
                    if on then
                        f.scripts.OnEnter(f)
                    elseif f.scripts.OnLeave then
                        f.scripts.OnLeave(f)
                    end
                    hit = true
                end
            end
            return hit
        end
        local function assertClipped(tag, a)
            assert(a.minx >= -5.01 and a.maxx <= 541.01,
                tag .. ": clipped x range stays inside plot+pad (got "
                .. tostring(a.minx) .. ".." .. tostring(a.maxx) .. ")")
            assert(a.miny >= -5.01 and a.maxy <= 343.01,
                tag .. ": clipped y range stays inside plot+pad (got "
                .. tostring(a.miny) .. ".." .. tostring(a.maxy) .. ")")
        end
        local function shownFontText(wanted)
            for _, fs in ipairs(fontStrings) do
                if fs.shown and plain(fs.text) == wanted then return true end
            end
            return false
        end
        local function boatSegments()
            local segs = {}
            for _, c in ipairs(collectTextures(mapCanvasFrame)) do
                if c.kind == "Texture" and c._owner == mapCanvasFrame and c.shown
                    and c._rgba and near(c, 0.35, 0.70, 1.00) then
                    local cx, cy = c._point[4], -c._point[5]
                    local half = (c._w or 0) / 2
                    local dx = math.cos(c._rot or 0) * half
                    local dy = -math.sin(c._rot or 0) * half
                    segs[#segs + 1] = { x1 = cx - dx, x2 = cx + dx, y1 = cy - dy, y2 = cy + dy }
                end
            end
            return segs
        end
        local function mergedX(segs)
            local list = {}
            for _, s in ipairs(segs) do
                local a, b = math.min(s.x1, s.x2), math.max(s.x1, s.x2)
                if b - a > 0.05 then list[#list + 1] = { a, b } end
            end
            table.sort(list, function(p, q) return p[1] < q[1] end)
            local merged = {}
            for _, iv in ipairs(list) do
                local last = merged[#merged]
                if last and iv[1] <= last[2] + 0.25 then
                    if iv[2] > last[2] then last[2] = iv[2] end
                else
                    merged[#merged + 1] = { iv[1], iv[2] }
                end
            end
            return merged
        end
        local function badgeX(st, label)
            for _, b in ipairs(st.mapBadges or {}) do
                if b.label == label then return b.x end
            end
            return nil
        end

        -- 1. Baseline at 100%: boat leg + hover highlight still draw.
        resetZoom()
        local baseStops = { stopAt(2000, 50, 50, "A"), stopAt(2000, 60, 50, "B") }
        local a = fixture(baseStops, boatTravel(50, 50, 60, 50), { z = 2000, x = 50, y = 45 })
        assert(a.route > 0 and a.boat > 0 and a.casing > 0, "zoom 100% boat leg draws")
        assert(a.badges == 2 and a.icons == 2, "zoom 100% plots both badges/icons")
        assert(hoverDest(2, true), "baseline card hover target exists")
        assert(collectRoute().hiShown > 0, "baseline hover shows highlight")
        hoverDest(2, false)
        assert(collectRoute().hiShown == 0, "baseline hover hides highlight")
        assert(not shownFontText("Off this map: Other Zone (1)"), "no stale off-map note for visible zones")

        -- 2. Zoomed, one endpoint outside: every direction and corner keeps
        -- the visible clipped leg; only the on-screen badge/icon remains.
        resetZoom()
        zoomSteps(3)
        local outs = {
            { "left", 20, 50 }, { "right", 80, 50 }, { "top", 50, 12 },
            { "bottom", 50, 88 }, { "tl", 20, 12 }, { "tr", 80, 12 },
            { "bl", 20, 88 }, { "br", 80, 88 },
        }
        for _, o in ipairs(outs) do
            a = fixture({ stopAt(2000, 50, 50, "A"), stopAt(2000, o[2], o[3], "B") },
                boatTravel(50, 50, o[2], o[3]), { z = 2000, x = 50, y = 45 })
            assert(a.route > 0 and a.boat > 0 and a.casing > 0,
                "one endpoint out (" .. o[1] .. "): visible clipped leg draws")
            assert(a.badges == 1 and a.icons == 1,
                "one endpoint out (" .. o[1] .. "): only on-view badge/icon plots (got "
                .. tostring(a.badges) .. "/" .. tostring(a.icons) .. ")")
            assertClipped("one out " .. o[1], a)
            assert(hoverDest(2, true), "one out (" .. o[1] .. "): hover target exists")
            assert(collectRoute().hiShown > 0,
                "one endpoint out (" .. o[1] .. "): hover highlight clips with the leg")
            hoverDest(2, false)
            assert(collectRoute().hiShown == 0, "one out (" .. o[1] .. "): hover hides")
        end
        -- Reverse order (offscreen stop 1 -> visible stop 2).
        a = fixture({ stopAt(2000, 20, 50, "A"), stopAt(2000, 50, 50, "B") },
            boatTravel(20, 50, 50, 50), { z = 2000, x = 50, y = 45 })
        assert(a.route > 0 and a.boat > 0, "offscreen stop 1 -> visible stop 2 keeps clipped leg")
        assert(a.badges == 1 and a.icons == 1, "reverse one-out plots one badge/icon")
        assertClipped("reverse one out", a)
        -- Plain stop-to-stop connector (no travel legs) clips too.
        a = fixture({ stopAt(2000, 50, 50, "A"), stopAt(2000, 20, 50, "B") }, nil,
            { z = 2000, x = 50, y = 45 })
        assert(a.accent > 0 and a.casing > 0, "plain connector clips when one stop is offscreen")
        assert(a.badges == 1, "plain connector hides the offscreen stop badge")
        assertClipped("plain connector", a)
        -- Off-view player marker stays hidden (not clamped to the card).
        a = fixture({ stopAt(2000, 50, 50, "A"), stopAt(2000, 20, 50, "B") }, nil,
            { z = 2000, x = 20, y = 50 })
        assert(a.badges == 1 and a.markerShown == false, "off-view player marker stays hidden")

        -- 3. Both endpoints outside: crossing leg draws; same-side leg is
        -- empty; far-offscreen data allocates no curve textures.
        resetZoom()
        zoomSteps(3)
        a = fixture({ stopAt(2000, 20, 50, "A"), stopAt(2000, 80, 50, "B") },
            boatTravel(20, 50, 80, 50), { z = 2000, x = 50, y = 45 })
        assert(a.route > 0 and a.boat > 0 and a.casing > 0,
            "both endpoints out across the viewport keeps the clipped middle span")
        assert(a.badges == 0 and a.icons == 0, "both-out crossing hides both markers/icons")
        assertClipped("both out across", a)
        assert(hoverDest(2, true) and collectRoute().hiShown > 0,
            "both-out crossing hover highlight clips with the leg")
        hoverDest(2, false)
        a = fixture({ stopAt(2000, 20, 50, "A"), stopAt(2000, 25, 50, "B") },
            boatTravel(20, 50, 25, 50), { z = 2000, x = 50, y = 45 })
        assert(a.route == 0 and a.badges == 0 and a.icons == 0,
            "both endpoints out same side draws nothing")
        -- Far zone rect outside the top map: both offscreen same side → empty
        -- and no new frame resources.
        local beforeFar = descendants(panelFrame())
        a = fixture({ stopAt(2003, 10, 50, "A"), stopAt(2003, 90, 50, "B") },
            { [2] = { { mode = "boat", text = "Boat", seconds = 60,
                from = { z = 2003, x = 10, y = 50 },
                to = { z = 2003, x = 90, y = 50 } } } }, { z = 2000, x = 50, y = 45 })
        assert(a.route == 0 and a.badges == 0, "far offscreen leg draws nothing")
        assert(descendants(panelFrame()) == beforeFar,
            "far offscreen leg allocates no extra UI/frame resources")
        -- Far zone point on the same top map is not discarded before clipping:
        -- a leg from a visible stop to it draws only the bounded visible span.
        a = fixture({ stopAt(2000, 50, 50, "A"), stopAt(2003, 50, 50, "B") },
            boatTravel(50, 50, 50, 50, 2000, 2003), { z = 2000, x = 50, y = 45 })
        assert(a.route > 0 and a.boat > 0, "far same-top zone point keeps its clipped visible span")
        assert(a.badges == 1 and a.icons == 1, "far offscreen endpoint gets no badge/edge icon")
        assert(a.route <= 400, "far offscreen span stays bounded (got " .. tostring(a.route) .. ")")
        assertClipped("far one out", a)
        local farWarm = descendants(panelFrame())
        for _ = 1, 4 do ui.Refresh() end
        assert(descendants(panelFrame()) == farWarm, "repeated far-offscreen redraw plateaus")

        -- 4. High zoom (800%): visible clipped path stays bounded and repeated
        -- redraws do not inflate frame resources.
        resetZoom()
        zoomSteps(10)
        assert(ns.SunkenTemple.MapView() > 7.9,
            "map reached max zoom (got " .. tostring(ns.SunkenTemple.MapView()) .. ")")
        a = fixture({ stopAt(2000, 50, 50, "A"), stopAt(2000, 60, 50, "B") },
            boatTravel(50, 50, 60, 50), { z = 2000, x = 50, y = 49 })
        assert(a.route > 0 and a.route <= 400,
            "high zoom visible leg stays bounded (got " .. tostring(a.route) .. ")")
        assertClipped("high zoom", a)
        local hiWarm = descendants(panelFrame())
        for _ = 1, 4 do ui.Refresh() end
        assert(descendants(panelFrame()) == hiWarm, "high zoom repeated redraw plateaus")
        resetZoom()
        zoomSteps(10)
        beforeFar = descendants(panelFrame())
        a = fixture({ stopAt(2003, 10, 50, "A"), stopAt(2003, 90, 50, "B") },
            { [2] = { { mode = "boat", text = "Boat", seconds = 60,
                from = { z = 2003, x = 10, y = 50 },
                to = { z = 2003, x = 90, y = 50 } } } }, { z = 2000, x = 50, y = 45 })
        assert(a.route == 0, "high zoom far offscreen leg draws nothing")
        assert(descendants(panelFrame()) == beforeFar,
            "high zoom far offscreen leg allocates no extra resources")

        -- 5. Dashed phase across zoom clipping + pan: interior dash/gap
        -- boundaries in the overlapping span line up after shifting by the pan.
        resetZoom()
        zoomSteps(5)
        local pA, pB = stopAt(2000, 35, 50, "A"), stopAt(2000, 55, 50, "B")
        local ptrav = boatTravel(35, 50, 55, 50)
        local aC = fixture({ pA, pB }, ptrav, { z = 2000, x = 50, y = 50 })
        assert(aC.route > 0 and aC.boat > 0, "pan fixture clipped leg draws before pan")
        assertClipped("pan centered", aC)
        local segC = boatSegments()
        local badgeC = badgeX(aC.st, 2)
        dragMap(140, 0)
        ui.Refresh()
        ui.Refresh()
        local aP = collectRoute()
        local stP = ui.Stats()
        local badgeP = badgeX(stP, 2)
        assert(aP.route > 0 and aP.boat > 0,
            "pan fixture leg draws after pan (route=" .. tostring(aP.route) .. " boat="
            .. tostring(aP.boat) .. " view=" .. table.concat({ ns.SunkenTemple.MapView() }, "/") .. ")")
        assertClipped("pan dragged", aP)
        assert(badgeC and badgeP, "pan fixture stop badge visible for shift reference")
        local shiftX = badgeP - badgeC
        assert(math.abs(shiftX - 140) < 2, "drag moved the map by the pan delta")
        local mC, mP = mergedX(segC), mergedX(boatSegments())
        assert(#mC >= 2 and #mP >= 2, "dash pieces produced on both sides of pan")
        local boundsP = {}
        for _, iv in ipairs(mP) do boundsP[#boundsP + 1] = iv[1]; boundsP[#boundsP + 1] = iv[2] end
        local compared, maxDiff = 0, 0
        local worst = ""
        for _, iv in ipairs(mC) do
            for _, bx in ipairs({ iv[1], iv[2] }) do
                local sx = bx + shiftX
                -- Only compare interior boundaries away from clipped edges.
                local nearest, nd = nil, math.huge
                for _, pb in ipairs(boundsP) do
                    local d = math.abs(pb - sx)
                    if d < nd then nearest, nd = pb, d end
                end
                if nearest and nd < 6 and sx > 150 and sx < 450 then
                    compared = compared + 1
                    if nd > maxDiff then
                        maxDiff = nd
                        worst = string.format("sx=%.2f panned=%.2f diff=%.2f", sx, nearest, nd)
                    end
                end
            end
        end
        assert(compared >= 4, "dash phase comparison found enough interior boundaries")
        assert(maxDiff < 0.75, "dashed phase stays continuous across clip/pan (max diff "
            .. tostring(maxDiff) .. "px; " .. worst .. ")")

        -- 6. Different world top / unknown map: never fabricate a route or
        -- icons; destinations on another top stay in the off-map note.
        resetZoom()
        a = fixture({ stopAt(2000, 50, 50, "A"), stopAt(2000, 60, 50, "B") },
            { [2] = { { mode = "boat", text = "Other-world boat",
                from = { z = 2002, x = 50, y = 50 }, to = { z = 2000, x = 60, y = 50 } } } },
            { z = 2000, x = 50, y = 45 })
        assert(a.route == 0 and a.boat == 0 and a.icons == 0,
            "other-world leg source draws no fabricated boat line/icons")
        a = fixture({ stopAt(2000, 50, 50, "A"), stopAt(2002, 50, 50, "B") },
            { [2] = { { mode = "boat", text = "Other-world boat",
                from = { z = 2000, x = 50, y = 50 }, to = { z = 2002, x = 50, y = 50 } } } },
            { z = 2000, x = 50, y = 45 })
        assert(a.route == 0 and a.badges == 1 and a.icons == 0,
            "other-world destination stop plots no route/badge")
        assert(shownFontText("Off this map: Other Zone (1)"),
            "other-world destination is listed under Off this map")
        a = fixture({ stopAt(2000, 50, 50, "A"), stopAt(9999, 50, 50, "B") },
            { [2] = { { mode = "walk", text = "Walk", from = { z = 2000, x = 50, y = 50 },
                to = { z = 9999, x = 50, y = 50 } } } }, { z = 2000, x = 50, y = 45 })
        assert(a.route == 0 and a.badges == 1, "unknown/inaccessible map draws no route")
        assert(shownFontText("Off this map: Zone 9999 (1)"),
            "unknown/inaccessible destination is listed under Off this map")

        -- 7. Tram interior collapse: surface endpoints outside the viewport
        -- still clip the tram span from edge to edge; never substitute the
        -- origin or destination stop for the missing surface passage.
        local function tramTravel(ifx, swx)
            return { [1] = {
                { mode = "flight", text = "Fly to Ironforge", seconds = 60,
                  from = { z = 2000, x = 50, y = 40 }, to = { z = 2000, x = ifx, y = 50 } },
                { mode = "teleport", text = "Passage to Deeprun Tram (Ironforge)", seconds = 5,
                  from = { z = 2000, x = ifx, y = 50 }, to = { z = 369, interior = true } },
                { mode = "walk", text = "Walk to Deeprun Tram", seconds = 13,
                  from = { z = 369, interior = true }, to = { z = 369, interior = true } },
                { mode = "tram", text = "Take the Deeprun Tram", seconds = 130,
                  from = { z = 369, interior = true }, to = { z = 369, interior = true } },
                { mode = "walk", text = "Walk to Passage to Stormwind", seconds = 14,
                  from = { z = 369, interior = true }, to = { z = 369, interior = true } },
                { mode = "teleport", text = "Passage to Stormwind", seconds = 5,
                  from = { z = 369, interior = true }, to = { z = 2000, x = swx, y = 50 } },
                { mode = "walk", text = "Walk to Stop", seconds = 16,
                  from = { z = 2000, x = swx, y = 50 }, to = { z = 2000, x = 50, y = 50 } },
            } }
        end
        resetZoom()
        a = fixture({ stopAt(2000, 50, 50, "Stop") }, tramTravel(40, 60), { z = 2000, x = 50, y = 40 })
        assert(a.tram > 0, "zoom 100% tram span draws")
        resetZoom()
        zoomSteps(5)
        a = fixture({ stopAt(2000, 50, 50, "Stop") }, tramTravel(35, 55), { z = 2000, x = 50, y = 40 })
        assert(a.tram > 0, "tram with entry passage offscreen left still draws")
        assert(a.tramMinX <= 1 and a.tramMaxX >= 300,
            "tram span clips to the left edge and reaches the visible exit (got "
            .. tostring(a.tramMinX) .. ".." .. tostring(a.tramMaxX) .. ")")
        assertClipped("tram one out", a)
        a = fixture({ stopAt(2000, 50, 50, "Stop") }, tramTravel(30, 70), { z = 2000, x = 50, y = 40 })
        assert(a.tram > 0, "tram with both passages offscreen still draws")
        assert(a.tramMinX <= 1 and a.tramMaxX >= 535,
            "tram span clips edge-to-edge across the card (got "
            .. tostring(a.tramMinX) .. ".." .. tostring(a.tramMaxX) .. ")")
        assertClipped("tram both out", a)
        assert(a.badges == 1, "visible destination stop badge remains on tram zoom")

        -- Leave the panel in the clean 100% full state for the legend tests.
        resetZoom()
        ns.PlayerSpot = nil
        ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions, ns.SunkenTemple.lastForecast =
            nil, nil, nil
        cursorX, cursorY, fakeTime = savedCursorX, savedCursorY, savedTime
        ui.Refresh()
    end)
    ns.ZoneName = oldZoneName
    cursorX, cursorY, fakeTime = savedCursorX, savedCursorY, savedTime
    assert(clipOk, clipErr)
    print("ok   zoomed offscreen route clipping: all edges/corners, both-out, tram, cross-world, hover, dashed phase, bounded resources")
end

-- 320px minimum-width legend (last: Ctrl+wheel changes the saved min width in
-- 40px steps, so this block restores nothing the earlier geometry tests read).
do
    local wrapOk, wrapErr = pcall(function()
        local ui = ns.SunkenUI
        ns.SunkenTemple.lastPlan = { seconds = 600, origin = { z = 1444, x = 45, y = 25 },
            stops = { eggStop, graysonStop } }
        ns.SunkenTemple.lastActions = { stops = { eggStop, graysonStop }, counts = { completed = 0 } }
        ns.SunkenTemple.lastForecast = { steps = {} }
        if not panelFrame().shown then ui.Open() end
        if not ui.Minimized() then ui.ToggleMinimized() end
        local mc = mapCanvasFrame
        local function setMiniWidth(target)
            for _ = 1, 40 do
                local cur = panelFrame()._w - 16
                if cur == target then break end
                if cur < target then mc.scripts.OnMouseWheel(mc, 1)
                else mc.scripts.OnMouseWheel(mc, -1) end
            end
        end
        ctrlDown = true
        setMiniWidth(320)
        ctrlDown = false
        ui.Refresh()
        ui.Refresh()
        local st = ui.Stats()
        local items = st.legendItems or {}
        assert(#items == 5 and st.legendRows >= 2, "320px viewport wraps the legend to multiple rows")
        assert(st.legendW <= 320.01, "wrapped legend total width " .. tostring(st.legendW) .. " fits 320px")
        local holder, scroll
        for _, fs in ipairs(fontStrings) do
            if fs.shown and plain(fs.text) == "walk" then holder = fs.parent end
        end
        for _, f in ipairs(frames) do
            if f.kind == "ScrollFrame" and f.parent == panelFrame() and f._w == 320 then scroll = f end
        end
        assert(holder and scroll, "320px legend holder and scroll viewport exist")
        assert(scroll._h and scroll._h == 338 + 46 + (st.legendRows - 1) * 18,
            "wrapped legend grows the map viewport height (got " .. tostring(scroll._h) .. ")")
        assert(panelFrame()._w == 336 and panelFrame()._h == 30 + 338 + 46
            + (st.legendRows - 1) * 18 + 8, "minimized window wraps its 320px map and legend")
        for i, item in ipairs(items) do
            assert(item.x >= 27.99 and item.x + item.w <= 320.01,
                "320px label fits: '" .. item.label .. "' ends at "
                .. tostring(item.x + item.w))
            for _, s in ipairs(item.swatches) do
                assert(math.abs((s.y + s.h / 2) - item.rowY) < 1e-6,
                    "320px swatch stays centered on row midpoint: " .. item.label)
                assert(s.x >= -0.01 and s.x + s.w <= 320.01,
                    "320px swatch fits: " .. item.label)
            end
            if i > 1 and items[i - 1].row == item.row then
                assert(item.swatchX - (items[i - 1].x + items[i - 1].w) == 14,
                    "320px row keeps the 14px gap after '" .. items[i - 1].label .. "'")
            end
        end
        for _, fs in ipairs(fontStrings) do
            if fs.parent == holder and fs.shown and fs._point and fs._point[1] == "LEFT"
                and type(fs.text) == "string" and plain(fs.text) ~= "" then
                local size = type(fs._fontSize) == "number" and fs._fontSize or 12
                local text = plain(fs.text)
                local w = fs._w
                if not w or w <= 0 then w = math.ceil(#text * size * 0.62) end
                local bottom = -fs._point[5] + size * 1.2 / 2
                assert(fs._point[4] + w <= 320.01, "320px legend/hint text fits width: '" .. text .. "'")
                assert(bottom <= scroll._h + 0.01, "320px legend/hint text fits viewport bottom: '"
                    .. text .. "' b=" .. tostring(bottom) .. " h=" .. tostring(scroll._h))
            end
        end
        ctrlDown = true
        setMiniWidth(536)
        ctrlDown = false
        ui.ToggleMinimized()
        if DungeonPreflightDB.ui then DungeonPreflightDB.ui.minW = 536 end
        print("ok   legend geometry at 320px: wraps inside viewport, 14px gaps kept")
    end)
    assert(wrapOk, wrapErr)
end

-- Hint ellipsis with a real GetStringWidth-like fake: the measurement always
-- reads the FontString's CURRENT text (the client behaviour), so every
-- candidate must be put on the FontString before measuring. Multibyte middle
-- dots stay intact, and an extremely narrow slot falls back to just the
-- ellipsis instead of repainting the overflowing full hint.
do
    local fitOk, fitErr = pcall(function()
        local ui = ns.SunkenUI
        local db = DungeonPreflightDB
        db.ui = db.ui or {}
        db.ui.minW = 536
        ns.SunkenTemple.currentDungeon = "Sunken Temple"
        ns.SunkenTemple.lastPlan = { seconds = 600, origin = { z = 1444, x = 45, y = 25 },
            stops = { eggStop, graysonStop } }
        ns.SunkenTemple.lastActions = { stops = { eggStop, graysonStop },
            counts = { completed = 0 } }
        ns.SunkenTemple.lastForecast = { steps = {} }
        ns.SunkenTemple.lastHearth = nil
        if not panelFrame().shown then ui.Open() end
        if ui.Minimized() then ui.ToggleMinimized() end
        ctrlDown = true
        local mc = mapCanvasFrame
        local function setMiniWidth(target)
            for _ = 1, 40 do
                local cur = panelFrame()._w - 16
                if cur == target then break end
                if cur < target then mc.scripts.OnMouseWheel(mc, 1)
                else mc.scripts.OnMouseWheel(mc, -1) end
            end
        end
        setMiniWidth(536)
        ctrlDown = false
        ui.Refresh()
        ui.Refresh()
        local hint
        for _, fs in ipairs(fontStrings) do
            if type(fs.text) == "string" and plain(fs.text):find("Wheel to zoom", 1, true) then
                hint = fs
                break
            end
        end
        assert(hint, "wheel hint FontString exists for the measured-ellipsis check")
        local function utf8Count(s)
            local i, n = 1, 0
            while i <= #s do
                local b = s:byte(i)
                local step
                if b < 128 then step = 1
                elseif b >= 194 and b <= 223 then step = 2
                elseif b >= 224 and b <= 239 then step = 3
                elseif b >= 240 and b <= 244 then step = 4
                else return nil end
                for j = 1, step - 1 do
                    local cc = s:byte(i + j)
                    if not cc or cc < 128 or cc > 191 then return nil end
                end
                n = n + 1
                i = i + step
            end
            return n
        end
        local fullHint = plain(hint.text)
        assert(utf8Count(fullHint), "baseline hint is valid UTF-8")
        hint.GetStringWidth = function(self)
            local txt = plain(self.text or "")
            if self._qrVeryNarrow then return 500 end
            return (utf8Count(txt) or 0) * 10
        end
        -- Force the narrow 320px map-only viewport; the full hint is 510px
        -- wide under this metric, so props (including the middle dots) must
        -- be dropped until the ellipsis fits.
        if not ui.Minimized() then ui.ToggleMinimized() end
        ctrlDown = true
        setMiniWidth(320)
        ctrlDown = false
        ui.Refresh()
        local shownHint = plain(hint.text)
        assert(shownHint ~= fullHint and #shownHint < #fullHint,
            "hint is truncated at 320px (got '" .. shownHint .. "')")
        assert(shownHint:sub(-3) == "\226\128\166", "truncated hint ends with an ellipsis")
        local shownCp = utf8Count(shownHint)
        assert(shownCp, "truncated hint stays valid UTF-8 (multibyte dots intact)")
        assert(shownCp * 10 <= 320, "truncated hint measured width fits 320px (got "
            .. tostring(shownCp * 10) .. ")")
        assert(hint:GetStringWidth() <= 320,
            "FontString's current-text width matches the fitted candidate")
        assert(shownHint:sub(1, #shownHint - 3) == fullHint:sub(1, #shownHint - 3),
            "ellipsis only trims a whole-codepoint suffix of the original hint")
        -- Even when the ellipsis itself cannot fit (forced extremely narrow),
        -- paint just the ellipsis rather than leaving the full hint overflowing.
        hint._qrVeryNarrow = true
        ui.Refresh()
        assert(plain(hint.text) == "\226\128\166",
            "very narrow slot paints only the ellipsis (got '" .. plain(hint.text) .. "')")
        assert(utf8Count(plain(hint.text)), "ellipsis-only fallback is valid UTF-8")
        hint._qrVeryNarrow = nil
        hint.GetStringWidth = nil
        ctrlDown = true
        setMiniWidth(536)
        ctrlDown = false
        ui.ToggleMinimized()
        if db.ui then db.ui.minW = 536 end
        ui.Refresh()
        assert(plain(hint.text) == fullHint, "full hint returns at the normal width")
        print("ok   hint ellipsis: current-text GetStringWidth, multibyte safe, narrow fallback")
    end)
    assert(fitOk, fitErr)
end

-- Map badge separation: clustered/identical/edge stops keep their true
-- projection in mapBadges.x/y, draw at deterministic separated display coords,
-- and displaced badges show an anchor dot + leader at the true point.
do
    local sepOk, sepErr = pcall(function()
        local ui = ns.SunkenUI
        if not panelFrame().shown then ui.Open() end
        if ui.Minimized() then ui.ToggleMinimized() end
        ns.SunkenTemple.pricing = nil
        ns.SunkenTemple.currentDungeon = "Sunken Temple"
        if ns.SunkenTemple.MapView() ~= 1 then
            local rz = buttonsByText()["zoom:reset"]
            if rz and rz.scripts and rz.scripts.OnClick then rz.scripts.OnClick() end
        end
        local function zoneAt(id, px, py, name)
            local fx = (px + 70) / 676
            local fy = py / 338
            mapInfos[id] = { mapID = id, name = name, mapType = 2, parentMapID = 1451 }
            worldRects[id] = { fx - 0.0005, fx + 0.0005, fy - 0.0005, fy + 0.0005 }
        end
        local function worldPX(z, x, y)
            local r = worldRects[z]
            local fx = r[1] + (x / 100) * (r[2] - r[1])
            local fy = r[3] + (y / 100) * (r[4] - r[3])
            return -70 + fx * 676, fy * 338
        end
        local function fixture(stops, forecast)
            ns.SunkenTemple.lastPlan = { seconds = 900, origin = { z = 1444, x = 20, y = 20 },
                stops = stops, travel = {} }
            ns.SunkenTemple.lastActions = { dungeonName = "Sunken Temple", stops = stops,
                completed = {}, inProgress = {}, inside = {}, itemSteps = {},
                snapshotWarnings = {}, counts = { completed = 0, unavailable = 0, blocked = 0,
                    inProgress = 0, stops = #stops, quests = #stops }, notes = {} }
            ns.SunkenTemple.lastForecast = forecast or { steps = {} }
            ns.SunkenTemple.lastHearth = nil
            ns.PlayerSpot = function() return { z = 1444, x = 20, y = 20 } end
            ui.Refresh()
            return ui.Stats()
        end
        local function badge(label, st)
            for _, b in ipairs(st.mapBadges or {}) do
                if b.label == label then return b end
            end
        end
        local function insideCanvas(b, r, w, h)
            return b.dx >= r + 2 - 1e-6 and b.dx <= w - r - 2 + 1e-6
                and b.dy >= r + 2 - 1e-6 and b.dy <= h - r - 2 + 1e-6
        end
        local function mapObjs(root, out)
            out = out or {}
            out[#out + 1] = root
            for _, c in ipairs(root.children or {}) do mapObjs(c, out) end
            return out
        end
        zoneAt(1481, 180, 150, "Cluster Point")
        local function mkStop(z, tag, i)
            return { z = z, x = 50, y = 50, npc = "Giver " .. tag,
                actions = { "Objective " .. tag }, questIDs = { 8800 + i } }
        end

        -- 1. Two identical stops: true anchors preserved, displays separated,
        --    current stays on the anchor, displaced badge gets anchor + leader.
        local st = fixture({ mkStop(1481, "A", 1), mkStop(1481, "B", 2) })
        local tx, ty = worldPX(1481, 50, 50)
        assert(#st.mapBadges == 2, "two identical stops both plot")
        for _, b in ipairs(st.mapBadges) do
            assert(math.abs(b.x - tx) < 0.01 and math.abs(b.y - ty) < 0.01,
                "true mapBadges x/y stay at the shared projection")
        end
        local cur, dim = badge(1, st), badge(2, st)
        assert(cur and dim and type(cur.dx) == "number" and type(dim.dx) == "number",
            "badges carry display coords alongside true coords")
        assert(cur.current == true and dim.current == false, "current badge identified")
        assert(math.abs(cur.dx - tx) < 0.01 and math.abs(cur.dy - ty) < 0.01,
            "current badge stays on its true anchor when clear")
        assert(dim.displaced == true and dim.shift > 30, "second badge is displaced in display")
        local d0 = math.sqrt((dim.dx - cur.dx)^2 + (dim.dy - cur.dy)^2)
        assert(d0 >= 20 + 16 + 2 - 0.01,
            "current + dim badges do not overlap (dist " .. tostring(d0) .. ")")
        assert(insideCanvas(cur, 20, 536, 338) and insideCanvas(dim, 16, 536, 338),
            "display centres stay inside the map card")
        local anchorDots, leaders = 0, 0
        for _, t in ipairs(collectTextures(mapCanvasFrame)) do
            if t.shown and t.kind == "Texture" then
                if t._w == 5 and t._h == 5 and t._drawSublevel == 8 then
                    anchorDots = anchorDots + 1
                end
                if type(t._rot) == "number" and math.abs(t._h - 1.5) < 0.01 then
                    leaders = leaders + 1
                end
            end
        end
        assert(anchorDots >= 1, "displaced badge draws an anchor dot at the true point")
        assert(leaders >= 1, "displaced badge draws a leader from anchor to badge")
        local dimNumeral
        for _, o in ipairs(mapObjs(st.badgeLayer)) do
            if o.kind == "FontString" and plain(o.text) == "2" then dimNumeral = o end
        end
        assert(dimNumeral and dimNumeral._point, "dim badge numeral exists")
        assert(math.abs(dimNumeral._point[4] - dim.dx) < 0.01
            and math.abs(dimNumeral._point[5] + dim.dy) < 0.01,
            "badge numeral is painted at the display position")

        -- 2. Heavy clustering: 24 stops at one point separate deterministically.
        local many = {}
        for i = 1, 24 do many[i] = mkStop(1481, "C" .. i, i) end
        st = fixture(many)
        assert(#st.mapBadges == 24, "all 24 clustered stops plot")
        for _, b in ipairs(st.mapBadges) do
            local r = b.current and 20 or 16
            assert(b.r == r, "badge stores its collision radius")
            assert(math.abs(b.x - tx) < 0.01 and math.abs(b.y - ty) < 0.01,
                "heavy cluster badge keeps its true point")
            assert(insideCanvas(b, r, 536, 338), "heavy cluster badge " .. b.label
                .. " stays inside the card (" .. tostring(b.dx) .. "," .. tostring(b.dy) .. ")")
        end
        for i = 1, #st.mapBadges do
            for j = i + 1, #st.mapBadges do
                local a, b = st.mapBadges[i], st.mapBadges[j]
                local dd = math.sqrt((a.dx - b.dx)^2 + (a.dy - b.dy)^2)
                assert(dd >= a.r + b.r + 2 - 0.05, "clustered badges " .. a.label .. "/"
                    .. b.label .. " stay separated (dist " .. string.format("%.2f", dd) .. ")")
            end
        end
        local curMany = badge(1, st)
        assert(math.abs(curMany.dx - tx) < 0.01 and math.abs(curMany.dy - ty) < 0.01,
            "current badge keeps the anchor at the head of a heavy cluster")
        local snap = {}
        for i, b in ipairs(st.mapBadges) do snap[i] = { b.label, b.dx, b.dy } end
        local warm = descendants(panelFrame())
        for _ = 1, 3 do st = fixture(many) end
        assert(#st.mapBadges == 24, "repeat renders keep 24 badges")
        for i, b in ipairs(st.mapBadges) do
            assert(b.label == snap[i][1] and math.abs(b.dx - snap[i][2]) < 1e-6
                and math.abs(b.dy - snap[i][3]) < 1e-6,
                "clustered badge display coords are deterministic across renders")
        end
        assert(descendants(panelFrame()) == warm,
            "heavy-cluster repeated renders plateau (got " .. tostring(descendants(panelFrame()))
            .. " vs " .. tostring(warm) .. ")")

        -- 3. Edge clusters: top-left and bottom-right corners stay inside + separated.
        zoneAt(1482, 2, 2, "Corner TL")
        zoneAt(1483, 534, 336, "Corner BR")
        for _, zz in ipairs({ 1482, 1483 }) do
            local edgeStops = {}
            for i = 1, 6 do edgeStops[i] = mkStop(zz, "E" .. i, i) end
            st = fixture(edgeStops)
            assert(#st.mapBadges == 6, "six edge stops plot at zone " .. zz)
            for _, b in ipairs(st.mapBadges) do
                assert(insideCanvas(b, b.r, 536, 338),
                    "edge cluster badge stays inside the card at zone " .. zz)
            end
            for i = 1, #st.mapBadges do
                for j = i + 1, #st.mapBadges do
                    local a, b = st.mapBadges[i], st.mapBadges[j]
                    local dd = math.sqrt((a.dx - b.dx)^2 + (a.dy - b.dy)^2)
                    assert(dd >= a.r + b.r + 2 - 0.05,
                        "edge cluster pair stays separated (zone " .. zz .. " pair "
                        .. tostring(a.label) .. "@" .. string.format("%.1f,%.1f", a.dx, a.dy)
                        .. " / " .. tostring(b.label) .. "@" .. string.format("%.1f,%.1f", b.dx, b.dy)
                        .. " dist " .. string.format("%.2f", dd) .. ")")
                end
            end
        end
        ns.PlayerSpot = nil
        print("ok   map badge separation: identical/24-cluster/edge clusters, anchors+leaders, deterministic, pooled")
    end)
    assert(sepOk, sepErr)
end

-- Map hover tooltips: per-visible-badge cursor hit-testing through the
-- cancellable C_Timer ticker armed by mapCanvas OnEnter; tooltip payloads use
-- substeps[].label -> actions -> npc, current/upcoming/locked states, and
-- restore the map hint when the cursor leaves a badge.
do
    local hoverOk, hoverErr = pcall(function()
        local ui = ns.SunkenUI
        if not panelFrame().shown then ui.Open() end
        if ui.Minimized() then ui.ToggleMinimized() end
        ns.SunkenTemple.pricing = nil
        ns.SunkenTemple.currentDungeon = "Sunken Temple"
        if ns.SunkenTemple.MapView() ~= 1 then
            local rz = buttonsByText()["zoom:reset"]
            if rz and rz.scripts and rz.scripts.OnClick then rz.scripts.OnClick() end
        end
        mapCanvasFrame.GetLeft = function() return 0 end
        mapCanvasFrame.GetTop = function() return 1000 end
        mapCanvasFrame.GetEffectiveScale = function() return 1 end
        local function zoneAt(id, px, py, name)
            local fx = (px + 70) / 676
            local fy = py / 338
            mapInfos[id] = { mapID = id, name = name, mapType = 2, parentMapID = 1451 }
            worldRects[id] = { fx - 0.0005, fx + 0.0005, fy - 0.0005, fy + 0.0005 }
        end
        local function worldPX(z, x, y)
            local r = worldRects[z]
            local fx = r[1] + (x / 100) * (r[2] - r[1])
            local fy = r[3] + (y / 100) * (r[4] - r[3])
            return -70 + fx * 676, fy * 338
        end
        local function fixture(stops, forecast)
            ns.SunkenTemple.lastPlan = { seconds = 900, origin = { z = 1444, x = 20, y = 20 },
                stops = stops, travel = {} }
            ns.SunkenTemple.lastActions = { dungeonName = "Sunken Temple", stops = stops,
                completed = {}, inProgress = {}, inside = {}, itemSteps = {},
                snapshotWarnings = {}, counts = { completed = 0, unavailable = 0, blocked = 0,
                    inProgress = 0, stops = #stops, quests = #stops }, notes = {} }
            ns.SunkenTemple.lastForecast = forecast or { steps = {} }
            ns.SunkenTemple.lastHearth = nil
            ns.PlayerSpot = function() return { z = 1444, x = 20, y = 20 } end
            ui.Refresh()
            return ui.Stats()
        end
        local function badge(label, st)
            for _, b in ipairs(st.mapBadges or {}) do
                if b.label == label then return b end
            end
        end
        local function resetTip()
            GameTooltip.owner = nil
            GameTooltip.anchor = nil
            GameTooltip.title = nil
            GameTooltip.lines = {}
            GameTooltip.lineColors = {}
            GameTooltip.shown = false
            GameTooltip.showCount = 0
            GameTooltip.ownerLog = {}
            GameTooltip.showLog = {}
        end
        local function tipText()
            local out = { GameTooltip.title or "" }
            for _, l in ipairs(GameTooltip.lines or {}) do out[#out + 1] = l end
            return table.concat(out, "\n")
        end
        local function activeHoverTicker()
            for i = #tickers, 2, -1 do
                local t = tickers[i]
                if t and not t.cancelled and t.interval
                    and math.abs(t.interval - 0.1) < 1e-6 then
                    return t, i
                end
            end
        end
        local function mapLeave()
            mapCanvasFrame.scripts.OnLeave(mapCanvasFrame)
        end
        local function enterAt(x, y)
            mapLeave()
            cursorX, cursorY = x, 1000 - y
            resetTip()
            mapCanvasFrame.scripts.OnEnter(mapCanvasFrame)
            local t = activeHoverTicker()
            assert(t and type(t.fn) == "function", "OnEnter arms the hover ticker")
            t.fn()
            return t
        end
        local function hoverAt(x, y)
            cursorX, cursorY = x, 1000 - y
            local t = activeHoverTicker()
            assert(t, "hover ticker active")
            t.fn()
            return t
        end

        zoneAt(1481, 120, 90, "Spot A")
        zoneAt(1482, 280, 100, "Spot B")
        zoneAt(1483, 400, 220, "Spot C")
        zoneAt(1484, 160, 260, "Spot D")
        local stopA = { z = 1481, x = 50, y = 50, npc = "Lord Grayson Shadowbreaker",
            substeps = { { label = "Sub one" }, { label = "Sub two" } },
            actions = { "Action only A" }, questIDs = { 9101 } }
        local stopB = { z = 1482, x = 50, y = 50, npc = "Innkeeper Farley",
            actions = { "Action one", "Action two" }, questIDs = { 9102 } }
        local stopC = { z = 1483, x = 50, y = 50, npc = "Old Man Hemet", questIDs = { 9103 } }
        local stopD = { z = 1484, x = 50, y = 50, npc = "", actions = {}, questIDs = { 9104 } }
        local st = fixture({ stopA, stopB, stopC, stopD })

        -- 1. Current stop: substeps labels win over actions; on-map hint replaced.
        local a = badge(1, st)
        assert(a and type(a.dx) == "number", "hover fixture badge has display coords")
        local t = enterAt(a.dx, a.dy)
        assert(GameTooltip.shown == true and GameTooltip.owner == mapCanvasFrame,
            "hovering a badge shows the tooltip owned by the map canvas")
        assert(GameTooltip.anchor == "ANCHOR_CURSOR", "badge tooltip is anchored at the cursor")
        local txt = tipText()
        assert(txt:find("Step 1 of 4", 1, true), "badge tooltip names the route step")
        assert(txt:find("Lord Grayson Shadowbreaker", 1, true), "tooltip names the stop NPC")
        assert(txt:find("Current step", 1, true), "current stop is labelled as current")
        assert(txt:find("Sub one", 1, true) and txt:find("Sub two", 1, true),
            "tooltip lists real stop.substeps labels")
        assert(not txt:find("Action only A", 1, true),
            "actions are the fallback, not shown when substeps exist")
        assert(txt:find("50.0, 50.0", 1, true), "tooltip includes the stop coordinates")
        local shows = GameTooltip.showCount
        t.fn()
        assert(GameTooltip.showCount == shows, "same-target tick does not re-own/re-show the tooltip")

        -- 2. Actions fallback when there are no substeps.
        local b = badge(2, st)
        hoverAt(b.dx, b.dy)
        txt = tipText()
        assert(txt:find("Step 2 of 4", 1, true), "second badge tooltip updates to the hovered stop")
        assert(txt:find("Upcoming step", 1, true), "non-current stop is labelled upcoming")
        assert(txt:find("Innkeeper Farley", 1, true) and txt:find("Action one", 1, true)
            and txt:find("Action two", 1, true), "tooltip falls back to stop.actions strings")
        assert(not txt:find("Sub one", 1, true), "previous stop's objectives are gone")

        -- 3. NPC fallback when both substeps and actions are absent.
        local c = badge(3, st)
        hoverAt(c.dx, c.dy)
        txt = tipText()
        assert(txt:find("Step 3 of 4", 1, true) and txt:find("Old Man Hemet", 1, true),
            "tooltip falls back to the stop NPC")
        assert(not txt:find("No objectives listed", 1, true),
            "NPC fallback counts as an objective line")
        assert(txt:find("Upcoming step", 1, true), "third stop is upcoming")

        -- 4. Empty stop: explicit empty state.
        local d = badge(4, st)
        hoverAt(d.dx, d.dy)
        txt = tipText()
        assert(txt:find("Step 4 of 4", 1, true), "empty stop tooltip names the step")
        assert(txt:find("No objectives listed", 1, true), "empty stop says no objectives listed")
        assert(txt:find("Quest stop", 1, true), "empty stop title falls back to Quest stop")

        -- 5. Off-badge on the map restores the map-controls hint.
        hoverAt(500, 60)
        assert(GameTooltip.title == "Dungeon Preflight map", "empty map area restores the map hint")
        txt = tipText()
        assert(txt:find("Wheel: zoom   Drag: pan   Double-click: reset", 1, true),
            "restored map hint keeps the controls line")
        mapLeave()
        assert(t.cancelled == true, "OnLeave cancels the hover ticker")
        assert(activeHoverTicker() == nil, "no hover ticker survives OnLeave")
        assert(GameTooltip.shown == false, "OnLeave hides the owned tooltip")
        assert(GameTooltip.owner == mapCanvasFrame,
            "OnLeave leaves the hidden fake's retained owner unchanged")

        -- 6. Displaced badge: hover follows the display coord; true anchor holds current.
        zoneAt(1485, 250, 180, "Cluster Hover")
        local ca = { z = 1485, x = 50, y = 50, npc = "Cluster One",
            actions = { "Cluster obj one" }, questIDs = { 9201 } }
        local cb = { z = 1485, x = 50, y = 50, npc = "Cluster Two",
            actions = { "Cluster obj two" }, questIDs = { 9202 } }
        st = fixture({ ca, cb })
        local ba, bb = badge(1, st), badge(2, st)
        assert(bb.displaced == true, "cluster hover fixture has a displaced badge")
        enterAt(bb.dx, bb.dy)
        txt = tipText()
        assert(txt:find("Step 2 of 2", 1, true) and txt:find("Cluster Two", 1, true)
            and txt:find("Cluster obj two", 1, true),
            "hovering the displaced badge shows that stop's tooltip")
        hoverAt(ba.dx, ba.dy)
        txt = tipText()
        assert(txt:find("Step 1 of 2", 1, true) and txt:find("Current step", 1, true)
            and txt:find("Cluster obj one", 1, true),
            "hovering the true anchor hits the current badge on top")
        mapLeave()

        -- 7. Locked future steps are hoverable with their lock reason.
        zoneAt(1486, 300, 200, "Locked Deep")
        zoneAt(1487, 360, 120, "Locked Root")
        st = fixture({ stopA }, { steps = {
            { id = 5, name = "Deep Chain Quest", kind = "take", future = true, depth = 2,
              location = { kind = "outside", z = 1486, x = 50, y = 50, npc = "Brohann Caskbelly" } },
            { id = 6, name = "Root Quest", kind = "take", future = true, depth = 1,
              location = { kind = "outside", z = 1487, x = 50, y = 50, npc = "Marvon Rivetseeker" } },
        } })
        assert(#(st.mapLocked or {}) == 2, "locked future-step markers are tracked for hover")
        enterAt(300, 200)
        txt = tipText()
        assert(GameTooltip.title == "Locked step", "locked marker tooltip states Locked")
        assert(txt:find("Deep Chain Quest", 1, true) and
            txt:find("Unlocks after prerequisite quests", 1, true) and
            txt:find("Brohann Caskbelly", 1, true),
            "locked tooltip shows quest, reason and quest giver")
        hoverAt(360, 120)
        txt = tipText()
        assert(txt:find("Root Quest", 1, true) and txt:find("Not taken yet", 1, true),
            "root locked step shows its own lock reason")
        mapLeave()

        -- 7b. Multiple co-located locked future markers aggregate all of
        --     their objectives instead of exposing only the last marker.
        zoneAt(1590, 300, 200, "Locked Shared")
        st = fixture({ stopA }, { steps = {
            { id = 15, name = "Shared Lock Alpha", kind = "take", future = true, depth = 2,
              location = { kind = "outside", z = 1590, x = 50, y = 50, npc = "Alpha Giver" } },
            { id = 16, name = "Shared Lock Beta", kind = "take", future = true, depth = 1,
              location = { kind = "outside", z = 1590, x = 50, y = 50, npc = "Beta Giver" } },
        } })
        assert(#(st.mapLocked or {}) == 2, "co-located locked markers stay individually tracked")
        assert(math.abs(st.mapLocked[1].x - 300) < 0.01
            and math.abs(st.mapLocked[1].y - 200) < 0.01
            and math.abs(st.mapLocked[2].x - 300) < 0.01
            and math.abs(st.mapLocked[2].y - 200) < 0.01,
            "co-located locked markers keep their true projected geometry")
        enterAt(300, 200)
        txt = tipText()
        assert(GameTooltip.title == "Locked steps",
            "co-located locked markers aggregate under a Locked steps title")
        assert(txt:find("Shared Lock Alpha", 1, true) ~= nil
            and txt:find("Shared Lock Beta", 1, true) ~= nil,
            "co-located locked tooltip lists both distinct objectives")
        assert(txt:find("Unlocks after prerequisite quests", 1, true) ~= nil
            and txt:find("Not taken yet", 1, true) ~= nil,
            "co-located locked tooltip keeps each step's lock reason")
        mapLeave()

        -- 8. Only plotted (visible) badges are hoverable: an off-view stop never
        --    produces a tooltip; an on-view stop does.
        zoneAt(1488, 700, 180, "Far Off Stop")
        local far = { z = 1488, x = 50, y = 50, npc = "Far Stop", actions = { "Far objective" },
            questIDs = { 9301 } }
        st = fixture({ stopA, far })
        assert(#st.mapBadges == 1, "off-view stop is not plotted")
        enterAt(st.mapBadges[1].dx, st.mapBadges[1].dy)
        assert(tipText():find("Far Stop", 1, true) == nil, "far off-view stop has no tooltip")
        hoverAt(500, 180)
        assert(tipText():find("Far Stop", 1, true) == nil,
            "cursor near the edge never hits the off-view stop")
        mapLeave()
        ns.PlayerSpot = nil
        print("ok   map hover tooltips: substeps/actions/npc fallback, empty, cluster, locked, visible-only, hint restore, OnLeave")
    end)
    assert(hoverOk, hoverErr)
end

-- Map hover tooltip hardening + lifecycle: long/UTF-8 and secret payloads,
-- cancellable ticker lifecycle (OnLeave, re-render, panel hide), GameTooltip
-- owner arbitration, no OnUpdate polling, zoom/pan/drag/double-click/min-max
-- still working, and pooled/profiled object counts.
do
    local lifeOk, lifeErr = pcall(function()
        local ui = ns.SunkenUI
        if not panelFrame().shown then ui.Open() end
        if ui.Minimized() then ui.ToggleMinimized() end
        ns.SunkenTemple.pricing = nil
        ns.SunkenTemple.currentDungeon = "Sunken Temple"
        if ns.SunkenTemple.MapView() ~= 1 then
            local rz = buttonsByText()["zoom:reset"]
            if rz and rz.scripts and rz.scripts.OnClick then rz.scripts.OnClick() end
        end
        local savedCursorX, savedCursorY, savedTime = cursorX, cursorY, fakeTime
        local realIsSecret = issecretvalue
        local realGetCursor = GetCursorPosition
        local realGetLeft = mapCanvasFrame.GetLeft
        local realGetTop = mapCanvasFrame.GetTop
        local realGetScale = mapCanvasFrame.GetEffectiveScale
        local function zoneAt(id, px, py, name)
            local fx = (px + 70) / 676
            local fy = py / 338
            mapInfos[id] = { mapID = id, name = name, mapType = 2, parentMapID = 1451 }
            worldRects[id] = { fx - 0.0005, fx + 0.0005, fy - 0.0005, fy + 0.0005 }
        end
        local function fixture(stops, forecast)
            ns.SunkenTemple.lastPlan = { seconds = 900, origin = { z = 1444, x = 20, y = 20 },
                stops = stops, travel = {} }
            ns.SunkenTemple.lastActions = { dungeonName = "Sunken Temple", stops = stops,
                completed = {}, inProgress = {}, inside = {}, itemSteps = {},
                snapshotWarnings = {}, counts = { completed = 0, unavailable = 0, blocked = 0,
                    inProgress = 0, stops = #stops, quests = #stops }, notes = {} }
            ns.SunkenTemple.lastForecast = forecast or { steps = {} }
            ns.SunkenTemple.lastHearth = nil
            ns.PlayerSpot = function() return { z = 1444, x = 20, y = 20 } end
            ui.Refresh()
            return ui.Stats()
        end
        local function badge(label, st)
            for _, b in ipairs(st.mapBadges or {}) do
                if b.label == label then return b end
            end
        end
        local function resetTip()
            GameTooltip.owner = nil
            GameTooltip.anchor = nil
            GameTooltip.title = nil
            GameTooltip.lines = {}
            GameTooltip.lineColors = {}
            GameTooltip.shown = false
            GameTooltip.showCount = 0
            GameTooltip.ownerLog = {}
            GameTooltip.showLog = {}
        end
        local function tipText()
            local out = { GameTooltip.title or "" }
            for _, l in ipairs(GameTooltip.lines or {}) do out[#out + 1] = l end
            return table.concat(out, "\n")
        end
        local function activeHoverTicker()
            for i = #tickers, 2, -1 do
                local t = tickers[i]
                if t and not t.cancelled and t.interval
                    and math.abs(t.interval - 0.1) < 1e-6 then
                    return t, i
                end
            end
        end
        local function mapLeave()
            mapCanvasFrame.scripts.OnLeave(mapCanvasFrame)
        end
        local function enterAt(x, y)
            mapLeave()
            cursorX, cursorY = x, 1000 - y
            resetTip()
            mapCanvasFrame.scripts.OnEnter(mapCanvasFrame)
            local t = activeHoverTicker()
            assert(t and type(t.fn) == "function", "OnEnter arms the hover ticker")
            t.fn()
            return t
        end
        local function hoverAt(x, y)
            cursorX, cursorY = x, 1000 - y
            local t = activeHoverTicker()
            assert(t, "hover ticker active")
            t.fn()
            return t
        end
        local function validUtf8(s)
            local i, n = 1, #s
            while i <= n do
                local c = s:byte(i)
                local extra
                if c < 128 then extra = 0
                elseif c >= 194 and c <= 223 then extra = 1
                elseif c >= 224 and c <= 239 then extra = 2
                elseif c >= 240 and c <= 244 then extra = 3
                else return false end
                for j = 1, extra do
                    local cc = s:byte(i + j)
                    if not cc or cc < 128 or cc > 191 then return false end
                end
                i = i + extra + 1
            end
            return true
        end
        mapCanvasFrame.GetLeft = function() return 0 end
        mapCanvasFrame.GetTop = function() return 1000 end
        mapCanvasFrame.GetEffectiveScale = function() return 1 end

        local function stopAt(id, px, py, name, npc, subs, actions)
            zoneAt(id, px, py, name)
            return { z = id, x = 50, y = 50, npc = npc, substeps = subs, actions = actions,
                questIDs = { 9400 + id } }
        end
        local stop1 = stopAt(1490, 120, 90, "Lifecycle Spot", "Lifecycle Giver",
            { { label = "Lifecycle objective" } }, { "Lifecycle action" })
        local stop2 = stopAt(1496, 320, 200, "Second Spot", "Second Giver",
            { { label = "Second objective" } }, { "Second action" })
        local st = fixture({ stop1, stop2 })

        -- 1. Long payload: bounded line count, UTF-8-safe clipping, overflow note.
        local longSubs = {}
        for i = 1, 30 do
            longSubs[i] = { label = "Objective " .. i .. " "
                .. string.rep("Long clause \226\128\148 caf\195\169 \195\156berland ", 8) .. i }
        end
        local longStop = stopAt(1491, 200, 170, "Long Spot",
            string.rep("Very Long Quest Giver Name \195\169 ", 20), longSubs, {})
        fixture({ longStop })
        local lb = badge(1, ui.Stats())
        local lt = enterAt(lb.dx, lb.dy)
        assert(GameTooltip.shown == true, "long tooltip is shown")
        assert(#GameTooltip.lines <= 16, "long objective list is capped (got "
            .. tostring(#GameTooltip.lines) .. " lines)")
        local ltText = tipText()
        assert(ltText:find("Objective 1", 1, true) ~= nil, "long tooltip lists the first objective")
        assert(ltText:find("more", 1, true) ~= nil, "long tooltip reports the hidden overflow")
        for _, line in ipairs(GameTooltip.lines) do
            assert(type(line) == "string" and #line <= 260,
                "long tooltip line is bounded (bytes " .. tostring(#line) .. ")")
            assert(validUtf8(line), "long tooltip line stays valid UTF-8")
        end
        assert(#(GameTooltip.title or "") <= 60, "tooltip title stays short")
        mapLeave()

        -- 2. Secret strings never leak into tooltip text.
        local SECRET_SUB = "SECRET_SUBSTEPS_VALUE"
        local SECRET_ACT = "SECRET_ACTION_VALUE"
        local SECRET_NPC = "SECRET_NPC_VALUE"
        local secretStop1 = stopAt(1492, 150, 240, "Secret Spot",
            SECRET_NPC, { { label = SECRET_SUB }, { label = "Visible objective" } },
            { SECRET_ACT, "Visible action" })
        local secretStop2 = stopAt(1493, 320, 250, "Secret Spot 2",
            SECRET_NPC, { { label = SECRET_SUB } }, { SECRET_ACT })
        issecretvalue = function(v)
            return realIsSecret(v) or v == SECRET_SUB or v == SECRET_ACT or v == SECRET_NPC
        end
        local secretOk, secretErr = pcall(function()
            fixture({ secretStop1, secretStop2 })
        end)
        issecretvalue = realIsSecret
        assert(secretOk, "fixture with secret stop strings renders without error: "
            .. tostring(secretErr))
        st = ui.Stats()
        local sb1, sb2 = badge(1, st), badge(2, st)
        assert(sb1 and sb2, "secret fixture badges plotted")
        enterAt(sb1.dx, sb1.dy)
        local stxt = tipText()
        assert(stxt:find("Visible objective", 1, true) ~= nil,
            "safe substeps still show next to secret ones")
        assert(not stxt:find("SECRET", 1, true), "secret substeps/actions/npc never reach the tooltip")
        hoverAt(sb2.dx, sb2.dy)
        local s2txt = tipText()
        assert(not s2txt:find("SECRET", 1, true),
            "all-secret stop tooltip leaks no secret text")
        assert(s2txt:find("No objectives listed", 1, true) ~= nil,
            "all-secret stop falls back to the empty objective line")
        mapLeave()

        -- 3. Secret cursor / scale / left values fail closed without arithmetic.
        local curT = enterAt(sb1.dx, sb1.dy)
        assert(GameTooltip.shown == true, "tooltip shown before the secret-coordinate probes")
        local function secretProbe(label, install, restore)
            install()
            local okTick = pcall(curT.fn)
            restore()
            assert(okTick, label .. ": secret coordinate rejected without error")
            assert(GameTooltip.shown == false, label .. ": secret coordinate hides the tooltip")
            -- Restore a live hover for the next probe.
            cursorX, cursorY = sb1.dx, 1000 - sb1.dy
            curT.fn()
            assert(GameTooltip.shown == true, label .. ": normal hover still works afterwards")
        end
        secretProbe("secret cursor",
            function()
                GetCursorPosition = function() return "SECRET_CURSOR_VALUE", "SECRET_CURSOR_VALUE" end
                issecretvalue = function(v)
                    return realIsSecret(v) or v == "SECRET_CURSOR_VALUE"
                end
            end,
            function()
                GetCursorPosition = realGetCursor
                issecretvalue = realIsSecret
            end)
        secretProbe("secret scale",
            function()
                mapCanvasFrame.GetEffectiveScale = function() return "SECRET_SCALE_VALUE" end
                issecretvalue = function(v)
                    return realIsSecret(v) or v == "SECRET_SCALE_VALUE"
                end
            end,
            function()
                mapCanvasFrame.GetEffectiveScale = realGetScale
                issecretvalue = realIsSecret
            end)
        secretProbe("secret left",
            function()
                mapCanvasFrame.GetLeft = function() return "SECRET_LEFT_VALUE" end
                issecretvalue = function(v)
                    return realIsSecret(v) or v == "SECRET_LEFT_VALUE"
                end
            end,
            function()
                mapCanvasFrame.GetLeft = realGetLeft
                issecretvalue = realIsSecret
            end)
        -- Restore the normal fixture for the lifecycle checks.
        mapLeave()
        st = fixture({ stop1, stop2 })
        local a1, a2 = badge(1, st), badge(2, st)
        assert(a1 and a2, "lifecycle fixture badges plotted")

        -- 4. Ticker lifecycle + no permanent OnUpdate polling.
        local t1 = enterAt(a1.dx, a1.dy)
        assert(t1.interval and math.abs(t1.interval - 0.1) < 1e-6,
            "hover ticker is throttled (0.1s interval)")
        assert(t1.cancelled == false, "hover ticker active while the map is hovered")
        assert(mapCanvasFrame.scripts.OnUpdate == nil, "hover adds no OnUpdate polling")
        assert(mapCanvasFrame.scripts.OnMouseDown and mapCanvasFrame.scripts.OnMouseUp
            and mapCanvasFrame.scripts.OnMouseWheel, "map drag/wheel scripts remain installed")
        assert(GameTooltip.shown == true and GameTooltip.owner == mapCanvasFrame,
            "badge tooltip shown while hovered")

        -- 5. GameTooltip owner arbitration: another owner's tooltip is never
        --    hidden or stolen by map OnLeave / hover ticks.
        local other = buttonsByText()["Plan pickups"]
        assert(other, "other tooltip owner frame exists")
        GameTooltip:SetOwner(other, "ANCHOR_LEFT")
        GameTooltip:SetText("Other owner")
        GameTooltip:Show()
        mapLeave()
        assert(GameTooltip.shown == true and GameTooltip.owner == other
            and GameTooltip.title == "Other owner",
            "map OnLeave never hides another owner's tooltip")
        cursorX, cursorY = a1.dx, 1000 - a1.dy
        mapCanvasFrame.scripts.OnEnter(mapCanvasFrame)
        local tOther = activeHoverTicker()
        assert(tOther, "hover ticker rearmed while another tooltip owner is active")
        cursorX, cursorY = a1.dx, 1000 - a1.dy
        tOther.fn()
        assert(GameTooltip.owner == other and GameTooltip.title == "Other owner"
            and GameTooltip.shown == true, "hover tick never steals another tooltip owner")
        GameTooltip:Hide()
        tOther.fn()
        assert(GameTooltip.shown == true and GameTooltip.owner == mapCanvasFrame
            and tipText():find("Step 1 of 2", 1, true) ~= nil,
            "map tooltip resumes once the other owner releases the tooltip")
        -- Explicit Refresh while held: ticker re-arms on the fresh layout, and
        -- a foreign tooltip owner is still neither hidden nor stolen.
        GameTooltip:SetOwner(other, "ANCHOR_LEFT")
        GameTooltip:SetText("Other owner after refresh")
        GameTooltip:Show()
        ui.Refresh()
        assert(tOther.cancelled == true, "refresh cancels the old hover ticker")
        local tForeign = activeHoverTicker()
        assert(tForeign and tForeign ~= tOther,
            "refresh re-arms the hover ticker while held over the map")
        assert(GameTooltip.shown == true and GameTooltip.owner == other
            and GameTooltip.title == "Other owner after refresh",
            "refresh never hides or steals another owner's tooltip")
        cursorX, cursorY = a1.dx, 1000 - a1.dy
        tForeign.fn()
        assert(GameTooltip.owner == other and GameTooltip.title == "Other owner after refresh"
            and GameTooltip.shown == true,
            "resumed ticker still yields to a foreign tooltip owner")
        GameTooltip:Hide()
        tForeign.fn()
        assert(GameTooltip.shown == true and GameTooltip.owner == mapCanvasFrame
            and tipText():find("Step 1 of 2", 1, true) ~= nil,
            "resumed hover returns after the foreign owner releases")
        mapLeave()
        assert(GameTooltip.shown == false and GameTooltip.owner == mapCanvasFrame,
            "OnLeave hides its own tooltip and the hidden fake retains the last owner")

        -- 5b. Real GameTooltip:Hide() keeps GetOwner(). A hidden stale owner is
        --     not a visible foreign tooltip: map hover must take ownership,
        --     without hiding or stealing a tooltip that is actually shown.
        resetTip()
        GameTooltip:SetOwner(other, "ANCHOR_LEFT")
        GameTooltip:SetText("Hidden foreign owner")
        GameTooltip:Show()
        GameTooltip:Hide()
        assert(GameTooltip.shown == false and GameTooltip.owner == other,
            "fake Hide keeps the foreign owner while hidden, like the real client")
        cursorX, cursorY = a1.dx, 1000 - a1.dy
        mapCanvasFrame.scripts.OnEnter(mapCanvasFrame)
        local tHiddenForeign = activeHoverTicker()
        assert(tHiddenForeign, "hidden foreign owner still arms map hover")
        assert(GameTooltip.shown == true and GameTooltip.owner == mapCanvasFrame
            and tipText():find("Step 1 of 2", 1, true) ~= nil,
            "map hover takes ownership when the previous owner is hidden")
        assert(GameTooltip.title ~= "Hidden foreign owner",
            "taking over a hidden owner replaces its stale text")
        mapLeave()
        assert(GameTooltip.shown == false and GameTooltip.owner == mapCanvasFrame,
            "map leaves its own hidden tooltip after taking the stale owner")

        -- 6. Re-render (SunkenUI.Refresh) cancels and re-arms hover while the
        --    pointer stays on the map; an owned tooltip returns on the next tick.
        local tRe = enterAt(a1.dx, a1.dy)
        assert(GameTooltip.shown == true, "tooltip shown before re-render")
        local tickerCount = #tickers
        ui.Refresh()
        assert(tRe.cancelled == true, "re-render cancels the old hover ticker")
        local tRefresh = activeHoverTicker()
        assert(tRefresh and tRefresh ~= tRe and #tickers == tickerCount + 1,
            "non-drag re-render re-arms the hover ticker on the fresh layout")
        assert(GameTooltip.shown == false, "re-render hides the stale owned badge tooltip")
        assert(mapCanvasFrame.scripts.OnUpdate == nil, "re-render leaves no OnUpdate polling")
        cursorX, cursorY = a1.dx, 1000 - a1.dy
        tRefresh.fn()
        assert(GameTooltip.shown == true and tipText():find("Step 1 of 2", 1, true),
            "hover resumes after an automatic refresh without re-entering the map")
        local tAgain = tRefresh
        assert(tAgain ~= tRe, "resumed ticker is a fresh instance")

        -- 7. Wheel zoom + zoom reset rebuild the layout and re-arm hover.
        cursorX, cursorY = a1.dx, 1000 - a1.dy
        mapCanvasFrame.scripts.OnMouseWheel(mapCanvasFrame, 1)
        assert(ns.SunkenTemple.MapView() > 1, "wheel zoom still zooms while hovered")
        assert(tAgain.cancelled == true, "wheel re-render cancels the old hover ticker")
        local tZoom = activeHoverTicker()
        assert(tZoom and tZoom ~= tAgain, "zoom re-arms the hover ticker on the new layout")
        local az = badge(1, ui.Stats())
        assert(az, "zoom layout keeps badge 1")
        hoverAt(az.dx, az.dy)
        assert(GameTooltip.shown == true and tipText():find("Step 1 of 2", 1, true),
            "hover hit-testing follows the zoomed badge position")
        local rz = buttonsByText()["zoom:reset"]
        rz.scripts.OnClick()
        assert(ns.SunkenTemple.MapView() == 1, "zoom reset button still works")
        local tReset = activeHoverTicker()
        assert(tZoom.cancelled == true and tReset and tReset ~= tZoom,
            "zoom reset cancels and re-arms the hover ticker")
        local aReset = badge(1, ui.Stats())
        hoverAt(aReset.dx, aReset.dy)
        assert(tipText():find("Step 1 of 2", 1, true) ~= nil,
            "hover works at 100% after zoom reset")
        mapLeave()

        -- 8. Left-drag pan: hover suspends during the drag and resumes on mouse up.
        fakeTime = fakeTime + 10
        local tDrag = enterAt(a1.dx, a1.dy)
        local beforeX = select(2, ns.SunkenTemple.MapView())
        mapCanvasFrame.scripts.OnMouseDown(mapCanvasFrame, "LeftButton")
        assert(tDrag.cancelled == true, "drag start cancels the hover ticker")
        assert(GameTooltip.shown == false, "drag start hides the badge tooltip")
        assert(type(mapCanvasFrame.scripts.OnUpdate) == "function",
            "drag still installs its temporary pan OnUpdate")
        cursorX = cursorX + 40
        mapCanvasFrame.scripts.OnUpdate(mapCanvasFrame)
        local afterX = select(2, ns.SunkenTemple.MapView())
        assert(afterX < beforeX, "drag pan still moves the map")
        assert(activeHoverTicker() == nil, "hover stays suspended during the drag")
        ui.Refresh()
        assert(activeHoverTicker() == nil,
            "re-render during an active drag does not re-arm hover polling")
        assert(GameTooltip.shown == false, "drag/refresh keeps the badge tooltip hidden")
        mapCanvasFrame.scripts.OnMouseUp(mapCanvasFrame, "LeftButton")
        assert(mapCanvasFrame.scripts.OnUpdate == nil, "drag end removes the pan OnUpdate")
        local tAfterDrag = activeHoverTicker()
        assert(tAfterDrag, "hover ticker resumes after the drag ends")
        local aDrag = badge(1, ui.Stats())
        assert(math.abs(aDrag.dx - a1.dx) > 10, "panned badge moved with the map")
        hoverAt(aDrag.dx, aDrag.dy)
        assert(GameTooltip.shown == true and tipText():find("Step 1 of 2", 1, true),
            "hover hit-testing follows the panned badge position")

        -- 8b. Release outside the canvas: OnLeave and a button-up check end the
        --     pan, clear OnUpdate, restore hover, and render a throttled final
        --     pan frame instead of leaving badges stale or dragging stuck.
        local rzReset = buttonsByText()["zoom:reset"]
        rzReset.scripts.OnClick()
        ui.Refresh()
        a1 = badge(1, ui.Stats())
        mapLeave()
        fakeTime = 10000
        local pLeave0 = select(2, ns.SunkenTemple.MapView())
        local tDragLeave = enterAt(a1.dx, a1.dy)
        cursorX, cursorY = a1.dx, 1000 - a1.dy
        mapCanvasFrame.scripts.OnMouseDown(mapCanvasFrame, "LeftButton")
        assert(tDragLeave.cancelled == true, "leave test drag cancels hover")
        cursorX = cursorX + 40
        mapCanvasFrame.scripts.OnUpdate(mapCanvasFrame)
        local pLeavePan = select(2, ns.SunkenTemple.MapView())
        assert(pLeavePan ~= pLeave0, "leave test drag moved the pan")
        mapCanvasFrame.scripts.OnLeave(mapCanvasFrame)
        assert(mapCanvasFrame.scripts.OnUpdate == nil,
            "OnLeave terminates an active map drag and removes OnUpdate")
        assert(activeHoverTicker() == nil and GameTooltip.shown == false,
            "OnLeave stops drag hover cleanly")
        cursorX = cursorX + 80
        mapCanvasFrame.scripts.OnMouseUp(mapCanvasFrame, "LeftButton")
        assert(select(2, ns.SunkenTemple.MapView()) == pLeavePan,
            "pan stays frozen after OnLeave terminated the drag")
        assert(mapCanvasFrame.scripts.OnUpdate == nil,
            "a late mouse-up after OnLeave leaves no pan handler")

        -- Throttled pan changed, then the left button is released without
        -- delivering OnMouseUp to the canvas: OnUpdate ends the drag and the
        -- final render catches up the badge layout.
        fakeTime = 11000
        mouseDown = true
        ui.Refresh()
        a1 = badge(1, ui.Stats())
        enterAt(a1.dx, a1.dy)
        cursorX, cursorY = a1.dx, 1000 - a1.dy
        mapCanvasFrame.scripts.OnMouseDown(mapCanvasFrame, "LeftButton")
        cursorX = cursorX + 20
        fakeTime = 11000.10
        mapCanvasFrame.scripts.OnUpdate(mapCanvasFrame)
        local pOne = select(2, ns.SunkenTemple.MapView())
        local bOne = badge(1, ui.Stats()).dx
        cursorX = cursorX + 20
        fakeTime = 11000.11
        mapCanvasFrame.scripts.OnUpdate(mapCanvasFrame)
        local pTwo = select(2, ns.SunkenTemple.MapView())
        local bTwoThrottled = badge(1, ui.Stats()).dx
        assert(pTwo ~= pOne, "second drag move updates live pan inside the throttle")
        assert(math.abs(bTwoThrottled - bOne) < 0.01 and bTwoThrottled == bOne,
            "throttled pan leaves the rendered badge layout one frame behind")
        mouseDown = false
        fakeTime = 11000.20
        mapCanvasFrame.scripts.OnUpdate(mapCanvasFrame)
        assert(mapCanvasFrame.scripts.OnUpdate == nil,
            "button no longer down terminates the drag from OnUpdate")
        assert(select(2, ns.SunkenTemple.MapView()) == pTwo,
            "button-up termination keeps the final live pan")
        local bTwoFinal = badge(1, ui.Stats()).dx
        assert(math.abs(bTwoFinal - bTwoThrottled) > 0.01,
            "button-up termination renders the throttled final pan frame")
        assert(activeHoverTicker() ~= nil,
            "button-up termination restores the hover ticker while still over the map")
        mapLeave()

        -- Same throttled final-frame guarantee when OnMouseUp does arrive.
        fakeTime = 12000
        mouseDown = false
        rzReset.scripts.OnClick()
        ui.Refresh()
        a1 = badge(1, ui.Stats())
        enterAt(a1.dx, a1.dy)
        cursorX, cursorY = a1.dx, 1000 - a1.dy
        mapCanvasFrame.scripts.OnMouseDown(mapCanvasFrame, "LeftButton")
        cursorX = cursorX + 20
        fakeTime = 12000.10
        mapCanvasFrame.scripts.OnUpdate(mapCanvasFrame)
        local pUpOne = select(2, ns.SunkenTemple.MapView())
        local bUpOne = badge(1, ui.Stats()).dx
        cursorX = cursorX + 20
        fakeTime = 12000.11
        mapCanvasFrame.scripts.OnUpdate(mapCanvasFrame)
        local pUpTwo = select(2, ns.SunkenTemple.MapView())
        local bUpThrottled = badge(1, ui.Stats()).dx
        assert(pUpTwo ~= pUpOne, "mouse-up scenario moves pan in the throttled frame ("
            .. tostring(pUpOne) .. " -> " .. tostring(pUpTwo) .. ", click " .. tostring(lastClickAt) .. ")")
        assert(math.abs(bUpThrottled - bUpOne) < 0.01,
            "mouse-up scenario has a stale throttled badge layout")
        mapCanvasFrame.scripts.OnMouseUp(mapCanvasFrame, "LeftButton")
        assert(mapCanvasFrame.scripts.OnUpdate == nil,
            "OnMouseUp removes the pan handler")
        local bUpFinal = badge(1, ui.Stats()).dx
        assert(math.abs(bUpFinal - bUpThrottled) > 0.01,
            "OnMouseUp renders the throttled final pan frame before resuming hover")
        local tAfterPanUp = activeHoverTicker()
        assert(tAfterPanUp, "OnMouseUp restores hover after the final pan render")
        hoverAt(badge(1, ui.Stats()).dx, badge(1, ui.Stats()).dy)
        rzReset.scripts.OnClick()
        ui.Refresh()
        a1 = badge(1, ui.Stats())

        -- 9. Manual double-click reset still works with hover active.
        fakeTime = fakeTime + 10
        mapCanvasFrame.scripts.OnMouseDown(mapCanvasFrame, "LeftButton")
        mapCanvasFrame.scripts.OnMouseUp(mapCanvasFrame, "LeftButton")
        fakeTime = fakeTime + 0.2
        mapCanvasFrame.scripts.OnMouseDown(mapCanvasFrame, "LeftButton")
        assert(ns.SunkenTemple.MapView() == 1, "manual double-click still resets zoom/pan")
        assert(mapCanvasFrame.scripts.OnUpdate == nil, "double-click never leaves a pan OnUpdate")
        mapCanvasFrame.scripts.OnMouseUp(mapCanvasFrame, "LeftButton")
        assert(mapCanvasFrame.scripts.OnUpdate == nil and activeHoverTicker() ~= nil,
            "double-click reset leaves a clean, re-armed hover state")
        mapLeave()

        -- 10. Minimize/maximize re-renders keep hover hit-testing correct.
        local tMin = enterAt(a1.dx, a1.dy)
        ui.ToggleMinimized()
        assert(ui.Minimized() == true, "minimize works while hovering")
        assert(tMin.cancelled == true, "minimize re-render cancels the old hover ticker")
        local tMin2 = activeHoverTicker()
        assert(tMin2 and tMin2 ~= tMin, "minimized map re-arms the hover ticker")
        local minBadge = badge(1, ui.Stats())
        assert(minBadge, "minimized map plots badge 1")
        hoverAt(minBadge.dx, minBadge.dy)
        assert(GameTooltip.shown == true and tipText():find("Step 1 of 2", 1, true),
            "hover hit-testing follows the minimized layout")
        ui.ToggleMinimized()
        assert(ui.Minimized() == false and panelFrame()._w == 960, "maximize restores the panel")
        assert(tMin2.cancelled == true and activeHoverTicker() ~= nil,
            "maximize re-renders and re-arms the hover ticker")
        mapLeave()

        -- 10b. Map chrome (title pill / zoom toolbar) rejects badge placement
        --      and does not forward hover tooltips to markers behind it.
        zoneAt(1581, 22, 22, "Title Chrome Spot")
        zoneAt(1582, 518, 320, "Toolbar Chrome Spot")
        local titleChromeStop = { z = 1581, x = 50, y = 50, npc = "Title Chrome Stop",
            actions = { "Title chrome objective" }, questIDs = { 9581 } }
        local toolChromeStop = { z = 1582, x = 50, y = 50, npc = "Toolbar Chrome Stop",
            actions = { "Toolbar chrome objective" }, questIDs = { 9582 } }
        st = fixture({ titleChromeStop, toolChromeStop })
        local titleRect, zoomRect
        for _, rc in ipairs(st.mapChrome or {}) do
            if rc[1] <= 22 and rc[2] <= 22 and 22 <= rc[1] + rc[3] and 22 <= rc[2] + rc[4] then
                titleRect = rc
            end
            if 518 >= rc[1] and 518 <= rc[1] + rc[3]
                and 320 >= rc[2] and 320 <= rc[2] + rc[4] then
                zoomRect = rc
            end
        end
        assert(titleRect and zoomRect, "fixture anchors lie inside title-pill and zoom-toolbar chrome")
        local function chromeGap(px, py, rc)
            local nx = px < rc[1] and rc[1] or (px > rc[1] + rc[3] and rc[1] + rc[3] or px)
            local ny = py < rc[2] and rc[2] or (py > rc[2] + rc[4] and rc[2] + rc[4] or py)
            local dx, dy = px - nx, py - ny
            return math.sqrt(dx * dx + dy * dy)
        end
        for _, b in ipairs(st.mapBadges or {}) do
            for _, rc in ipairs(st.mapChrome or {}) do
                assert(chromeGap(b.dx, b.dy, rc) >= b.r - 0.01,
                    "badge " .. tostring(b.label) .. " moves clear of map chrome (gap "
                    .. string.format("%.1f", chromeGap(b.dx, b.dy, rc) - b.r) .. ")")
            end
        end
        local zx, zy = zoomRect[1] + zoomRect[3] / 2, zoomRect[2] + zoomRect[4] / 2
        local tChrome = enterAt(zx, zy)
        assert(tChrome and GameTooltip.shown == false,
            "pointer over the zoom toolbar fires no tooltip through chrome")
        -- Even if a fallback layout leaves a display badge under chrome, hover
        -- must skip it rather than exposing the marker behind the toolbar.
        local layoutC = ui.MapLayout()
        local forcedBadge = layoutC and layoutC.badges[1]
        assert(forcedBadge, "layout badge available for chrome hover check")
        local olddx, olddy = forcedBadge.dx, forcedBadge.dy
        forcedBadge.dx, forcedBadge.dy = zx, zy
        local tChrome2 = enterAt(zx, zy)
        assert(tChrome2 and GameTooltip.shown == false,
            "hover skips a badge behind toolbar chrome in fallback layout")
        mapLeave()
        forcedBadge.dx, forcedBadge.dy = olddx, olddy
        st = fixture({ stop1, stop2 })
        a1, a2 = badge(1, st), badge(2, st)

        -- 11. Panel hide stops hover polling and hides the owned tooltip.
        local tHide = enterAt(a1.dx, a1.dy)
        assert(GameTooltip.shown == true, "tooltip shown before hiding the panel")
        panelFrame():Hide()
        panelFrame().scripts.OnHide(panelFrame())
        assert(tHide.cancelled == true, "panel hide cancels the hover ticker")
        assert(activeHoverTicker() == nil, "panel hide leaves no active hover ticker")
        assert(GameTooltip.shown == false, "panel hide hides the owned tooltip")
        assert(ui.IsOpen() == false, "panel hide closes the panel state")
        ui.Refresh()
        assert(activeHoverTicker() == nil and GameTooltip.shown == false,
            "refresh while the panel is hidden does not re-arm hover or show a tooltip")
        ns.SunkenTemple.Open()
        assert(ui.IsOpen() == true and panelFrame().shown, "panel reopens for the pooling check")
        local reopened = badge(1, ui.Stats())
        assert(reopened, "reopened panel still plots the badges")
        local tPool = enterAt(reopened.dx, reopened.dy)
        assert(tPool and GameTooltip.shown, "hover works again after reopening the panel")
        mapLeave()

        -- 12. Bounded growth: hover cycles allocate no new UI objects.
        local warm = descendants(panelFrame())
        for i = 1, 5 do
          local b1 = badge(1, ui.Stats()) or a1
          local b2 = badge(2, ui.Stats()) or a2
          enterAt(b1.dx, b1.dy)
          hoverAt(b2.dx, b2.dy)
          mapLeave()
        end
        assert(descendants(panelFrame()) == warm,
            "hover cycles keep the frame-object count flat (got "
            .. tostring(descendants(panelFrame())) .. " vs " .. tostring(warm) .. ")")

        ns.PlayerSpot = nil
        ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions,
        ns.SunkenTemple.lastForecast, ns.SunkenTemple.lastHearth = nil, nil, nil, nil
        cursorX, cursorY, fakeTime = savedCursorX, savedCursorY, savedTime
        ui.Refresh()
        print("ok   map hover lifecycle: long/secret tooltips, owner arbitration, ticker stop on leave/render/hide, drag/zoom/double-click/minimize, pooled")
    end)
    assert(lifeOk, lifeErr)
end

-- Path/clip hardening + dense-cluster honesty:
--  * secret place/map coordinates and secret curve params fail closed before
--    any comparison or arithmetic (curveFinite guards issecretvalue first);
--  * invalid/tiny dash-gap values fall back to a bounded solid stroke;
--  * a point too dense to separate stays bounded, deterministic, and keeps a
--    unique per-badge tooltip payload instead of pretending all are separated.
do
    local hardOk, hardErr = pcall(function()
        local ui = ns.SunkenUI
        if not panelFrame().shown then ui.Open() end
        if ui.Minimized() then ui.ToggleMinimized() end
        ns.SunkenTemple.pricing = nil
        ns.SunkenTemple.currentDungeon = "Sunken Temple"
        if ns.SunkenTemple.MapView() ~= 1 then
            local rz = buttonsByText()["zoom:reset"]
            if rz and rz.scripts and rz.scripts.OnClick then rz.scripts.OnClick() end
        end
        local savedCursorX, savedCursorY, savedTime = cursorX, cursorY, fakeTime
        local realType, realIsSecret = type, issecretvalue
        local secret = setmetatable({}, {
            __eq = function() error("secret compared") end,
            __lt = function() error("secret compared") end,
            __le = function() error("secret compared") end,
            __concat = function() error("secret concatenated") end,
            __add = function() error("secret arithmetic") end,
            __sub = function() error("secret arithmetic") end,
            __mul = function() error("secret arithmetic") end,
            __div = function() error("secret arithmetic") end,
            __mod = function() error("secret arithmetic") end,
            __pow = function() error("secret arithmetic") end,
            __unm = function() error("secret arithmetic") end,
        })
        local function secretType(v)
            if rawequal(v, secret) then return "number" end
            return realType(v)
        end
        local function secretIs(v)
            if rawequal(v, secret) then return true end
            return realIsSecret(v)
        end
        local function withSecret(fn)
            type, issecretvalue = secretType, secretIs
            local ok, err = pcall(fn)
            type, issecretvalue = realType, realIsSecret
            assert(ok, "secret sentinel path must not error: " .. tostring(err))
        end
        local function mapTextures()
            local out = {}
            for _, t in ipairs(collectTextures(mapCanvasFrame)) do
                if t.kind == "Texture" then out[#out + 1] = t end
            end
            return out
        end
        local function curve(dash, gap, useSecretArgs)
            local made = {}
            local function reg(tex) made[#made + 1] = tex end
            local x1, y1, x2, y2 = 100, 100, 300, 100
            if useSecretArgs then
                withSecret(function()
                    ui.MapCurve(x1, y1, secret, secret, 2, 7, 1, 1, 1, 1, reg, dash, gap)
                end)
            else
                local ok, err = pcall(function()
                    ui.MapCurve(x1, y1, x2, y2, 2, 7, 1, 1, 1, 1, reg, dash, gap)
                end)
                assert(ok, "drawCurve with dash=" .. tostring(dash) .. " gap="
                    .. tostring(gap) .. " must not error: " .. tostring(err))
            end
            for _, t in ipairs(made) do
                if t.Hide then t.Hide(t) end
            end
            return #made
        end

        -- 1. Dash/gap guards: invalid/tiny values never hang or explode.
        local solidN = curve(nil, nil)
        assert(solidN > 0 and solidN <= 100, "baseline solid curve is bounded (got "
            .. tostring(solidN) .. ")")
        local dashedN = curve(7, 5)
        assert(dashedN > 0 and dashedN <= 200, "normal dashed curve stays bounded (got "
            .. tostring(dashedN) .. ")")
        for _, bad in ipairs({
            { 0, 0 }, { -5, -5 }, { 1e-9, 1e-9 }, { 0.1, 0.1 }, { 3, -1 },
            { 3, 0 }, { 0 / 0, 5 }, { 5, 0 / 0 }, { math.huge, 5 }, { 5, math.huge },
        }) do
            local n = curve(bad[1], bad[2])
            assert(n >= 0 and n <= 200, "invalid dash/gap (" .. tostring(bad[1]) .. ","
                .. tostring(bad[2]) .. ") stays bounded (got " .. tostring(n) .. ")")
        end
        -- Secret curve coordinates and dash/gap fail closed before compare/arith.
        local secretCurveN = curve(secret, secret, true)
        assert(secretCurveN >= 0 and secretCurveN <= 200,
            "secret curve arguments return without error/explosion")
        withSecret(function()
            local made = {}
            ui.MapCurve(100, 100, 300, 100, 2, 7, 1, 1, 1, 1,
                function(tex) made[#made + 1] = tex end, secret, secret)
            assert(#made > 0 and #made <= 100,
                "secret dash/gap with normal endpoints falls back to a bounded solid stroke")
            for _, tex in ipairs(made) do
                if tex.Hide then tex.Hide(tex) end
            end
        end)
        local beforeCurve = #mapTextures()
        withSecret(function()
            ui.MapCurve(0, 0, secret, secret, 2, 7, 1, 1, 1, 1, function(tex)
                if tex.Hide then tex.Hide(tex) end
            end)
        end)
        assert(#mapTextures() == beforeCurve,
            "secret curve coordinates draw no textures")

        -- 2. Secret off-screen route place coordinates: render must not error
        --    and must not fabricate a route/icon from the secret endpoint.
        local function zoneAt(id, px, py, name)
            local fx = (px + 70) / 676
            local fy = py / 338
            mapInfos[id] = { mapID = id, name = name, mapType = 2, parentMapID = 1451 }
            worldRects[id] = { fx - 0.0005, fx + 0.0005, fy - 0.0005, fy + 0.0005 }
        end
        zoneAt(1497, 320, 160, "Secret Route Spot")
        local s1 = { z = 1497, x = 50, y = 50, npc = "Route One", actions = { "Route obj one" },
            questIDs = { 9501 } }
        local s2 = { z = 1444, x = 48.4, y = 50.2, npc = "Route Two", actions = { "Route obj two" },
            questIDs = { 9502 } }
        local goodFrom = { z = 1444, x = 48.4, y = 50.2 }
        local secretPlace = { z = 1444, x = secret, y = secret }
        local secretMap = { z = secret, x = 48.4, y = 50.2 }
        local function fixture(stops, forecast)
            ns.SunkenTemple.lastPlan = { seconds = 900, origin = { z = 1444, x = 20, y = 20 },
                stops = stops, travel = {} }
            ns.SunkenTemple.lastActions = { dungeonName = "Sunken Temple", stops = stops,
                completed = {}, inProgress = {}, inside = {}, itemSteps = {},
                snapshotWarnings = {}, counts = { completed = 0, unavailable = 0, blocked = 0,
                    inProgress = 0, stops = #stops, quests = #stops }, notes = {} }
            ns.SunkenTemple.lastForecast = forecast or { steps = {} }
            ns.SunkenTemple.lastHearth = nil
            ns.PlayerSpot = function() return { z = 1444, x = 20, y = 20 } end
            ui.Refresh()
            return ui.Stats()
        end
        local st
        withSecret(function()
            ns.SunkenTemple.lastPlan = { seconds = 900, origin = { z = 1444, x = 20, y = 20 },
                stops = { s1, s2 }, travel = { [2] = {
                    { mode = "boat", text = "Boat from secret", seconds = 60,
                      from = secretPlace, to = goodFrom },
                    { mode = "flight", text = "Fly from good", seconds = 60,
                      from = goodFrom, to = secretMap },
                    { mode = "walk", text = "Walk to secret", seconds = 10,
                      from = goodFrom, to = secretPlace },
                } } }
            ns.SunkenTemple.lastActions = { dungeonName = "Sunken Temple", stops = { s1, s2 },
                completed = {}, inProgress = {}, inside = {}, itemSteps = {},
                snapshotWarnings = {}, counts = { completed = 0, unavailable = 0, blocked = 0,
                    inProgress = 0, stops = 2, quests = 2 }, notes = {} }
            ns.SunkenTemple.lastForecast = { steps = {} }
            ns.SunkenTemple.lastHearth = nil
            ns.PlayerSpot = function() return { z = 1444, x = 20, y = 20 } end
            ui.Refresh()
        end)
        st = ui.Stats()
        assert(#st.mapBadges == 2, "secret travel endpoints never hide the real stop badges")
        assert(#st.mapIcons == 0, "secret place coordinates fabricate no mode icons")
        print("ok   path guards: secret curve/place coordinates fail closed; invalid dash/gap bounded")

        -- 3. Too-dense cluster: honest bounded fallback with per-badge tooltips.
        zoneAt(1499, 268, 169, "Dense Point")
        local dense = {}
        for i = 1, 64 do
            dense[i] = { z = 1499, x = 50, y = 50, npc = "Dense " .. i,
                actions = { "Dense objective " .. i }, questIDs = { 9600 + i } }
        end
        st = fixture(dense)
        assert(#st.mapBadges == 64, "all 64 dense stops keep a badge slot")
        assert(st.badgeCandidateCount == 433 and st.badgeCandidates and #st.badgeCandidates == 433,
            "static badge candidate ring has 433 cached polar candidates")
        local candidateCacheTable = st.badgeCandidates
        local overlaps = 0
        for i = 1, #st.mapBadges do
            local a = st.mapBadges[i]
            assert(a.dx >= (a.r or 16) + 2 - 1e-6 and a.dx <= 536 - (a.r or 16) - 2 + 1e-6
                and a.dy >= (a.r or 16) + 2 - 1e-6 and a.dy <= 338 - (a.r or 16) - 2 + 1e-6,
                "dense badge stays inside the card")
            for j = i + 1, #st.mapBadges do
                local b = st.mapBadges[j]
                local dd = math.sqrt((a.dx - b.dx)^2 + (a.dy - b.dy)^2)
                if dd < a.r + b.r + 2 - 0.05 then overlaps = overlaps + 1 end
            end
        end
        assert(overlaps > 0, "too-dense cluster honestly falls back instead of claiming separation")
        local layout = ui.MapLayout()
        local keys, titles = {}, {}
        for _, b in ipairs(layout.badges) do
            assert(b.tip and b.tip.lines and #b.tip.lines >= 3 and b.key,
                "dense badge keeps its individual tooltip payload")
            keys[b.key] = (keys[b.key] or 0) + 1
            titles[b.tip.title] = true
        end
        for key, n in pairs(keys) do
            assert(n == 1, "dense tooltip key stays unique: " .. tostring(key))
        end
        for i = 1, 64 do
            assert(titles["Step " .. i .. " of 64"], "dense tooltip title names step " .. i)
        end
        local snap = {}
        for i, b in ipairs(st.mapBadges) do snap[i] = { b.label, b.dx, b.dy } end
        local warm = descendants(panelFrame())
        st = fixture(dense)
        assert(st.badgeCandidates == candidateCacheTable,
            "static badge candidate ring is reused across refreshes (no per-render rebuild)")
        for i, b in ipairs(st.mapBadges) do
            assert(b.label == snap[i][1] and math.abs(b.dx - snap[i][2]) < 1e-6
                and math.abs(b.dy - snap[i][3]) < 1e-6,
                "dense fallback layout is deterministic across renders")
        end
        assert(descendants(panelFrame()) == warm,
            "dense fallback re-render plateaus (pooled objects)")
        ns.PlayerSpot = nil
        ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions,
        ns.SunkenTemple.lastForecast, ns.SunkenTemple.lastHearth = nil, nil, nil, nil
        cursorX, cursorY, fakeTime = savedCursorX, savedCursorY, savedTime
        type, issecretvalue = realType, realIsSecret
        ui.Refresh()
        print("ok   dense cluster fallback: 64 co-located stops bounded, deterministic, unique tooltips (overlaps=" .. tostring(overlaps) .. ")")
    end)
    assert(hardOk, hardErr)
end

-- Loaded-addon version in the panel titlebars (normal, hero and map-only).
-- Source must be the real TOC metadata via addonName, never a hardcoded
-- string; missing/secret/empty metadata renders an honest "?".
do
    local versionOk, versionErr = pcall(function()
        local ui = ns.SunkenUI
        local savedCAddOns, savedLegacy = C_AddOns, GetAddOnMetadata
        local savedIsSecret = issecretvalue
        local savedDungeon = ns.SunkenTemple.currentDungeon
        local savedMinW = DungeonPreflightDB.ui and DungeonPreflightDB.ui.minW
        if not ui.IsOpen() then ui.Open() end
        if ui.Minimized() then ui.ToggleMinimized() end
        -- Hit the explicit normal-mode show path so pooled fake fonts are
        -- marked shown just like the client's child regions.
        ui.ToggleMinimized()
        ui.ToggleMinimized()
        ns.SunkenTemple.pricing = nil
        ns.API, ns.Nav = nil, nil
        ns.PlayerSpot = nil

        local stopA = { z = 1444, x = 48.4, y = 50.2, npc = "Stormwind Giver",
            actions = { "Take the sample quest" }, questIDs = { 9901 } }
        local stopB = { z = 1425, x = 57.6, y = 86.8, npc = "Hinterlands Giver",
            actions = { "Finish the sample quest" }, questIDs = { 9902 } }
        local function setNormalState()
            ns.SunkenTemple.currentDungeon = "Sunken Temple"
            ns.SunkenTemple.lastPlan = { seconds = 600, origin = { z = 1444, x = 45, y = 25 },
                stops = { stopA, stopB }, travel = {} }
            ns.SunkenTemple.lastActions = { dungeonName = "Sunken Temple",
                stops = { stopA, stopB }, completed = {}, inProgress = {}, inside = {},
                itemSteps = {}, snapshotWarnings = {},
                counts = { completed = 0, stops = 2, quests = 2 }, notes = {} }
            ns.SunkenTemple.lastForecast = { steps = {} }
            ns.SunkenTemple.lastHearth = nil
        end
        local function refresh()
            fontStrings = {}
            ui.Refresh()
            ui.Refresh()
        end
        local function fsRect(fs)
            local p = fs._point
            if not p or type(fs.text) ~= "string" then return nil end
            local text = plain(fs.text)
            if text == "" then return nil end
            local size = type(fs._fontSize) == "number" and fs._fontSize or 12
            local w = fs._w
            if not w or w <= 0 then w = math.ceil(#text * size * 0.62) end
            local h = size * 1.2
            local x, y = p[4], p[5]
            if type(x) ~= "number" or type(y) ~= "number" then return nil end
            local l, r, t, b
            if p[1] == "TOPLEFT" then
                l, r, t, b = x, x + w, -y, -y + h
            elseif p[1] == "TOPRIGHT" then
                l, r, t, b = x - w, x, -y, -y + h
            elseif p[1] == "LEFT" then
                l, r, t, b = x, x + w, -y - h / 2, -y + h / 2
            elseif p[1] == "RIGHT" then
                local pw = (p[2] and p[2]._w) or 0
                local ax = pw + x
                l, r, t, b = ax - w, ax, -y - h / 2, -y + h / 2
            elseif p[1] == "CENTER" then
                l, r, t, b = x - w / 2, x + w / 2, -y - h / 2, -y + h / 2
            else
                return nil
            end
            return { l = l, r = r, t = t, b = b, text = text, fs = fs }
        end
        local function shownExact(text)
            local out = {}
            for _, fs in ipairs(fontStrings) do
                if fs.shown and plain(fs.text) == text then out[#out + 1] = fs end
            end
            return out
        end
        local function parentFs(matcher)
            local out = {}
            for _, fs in ipairs(fontStrings) do
                if matcher(fs) then out[#out + 1] = fs end
            end
            return out
        end
        local calls = {}
        C_AddOns = { GetAddOnMetadata = function(addon, field)
            calls[#calls + 1] = { addon, field }
            if addon ~= "DungeonPreflight" or field ~= "Version" then return nil end
            return "0.8.92-dev"
        end }
        GetAddOnMetadata = nil

        setNormalState()
        refresh()
        assert(#calls > 0, "version is read through C_AddOns.GetAddOnMetadata")
        local sawCall = false
        for _, c in ipairs(calls) do
            if c[1] == "DungeonPreflight" and c[2] == "Version" then sawCall = true end
        end
        assert(sawCall, "version metadata is requested from the loaded addonName and Version field")
        local vfs = shownExact("0.8.92-dev")
        assert(#vfs == 1, "normal titlebar shows the loaded version exactly once (got " .. #vfs .. ")")
        local version = vfs[1]
        assert(version._justify == "LEFT", "normal titlebar version is left-aligned")
        assert(version._fontSize and version._fontSize <= 10, "normal titlebar version is small and unobtrusive")
        local brand, title
        for _, fs in ipairs(fontStrings) do
            if fs.shown and plain(fs.text) == "DUNGEON PREFLIGHT" and fs._point and fs._point[5] == -12 then
                brand = fs
            end
            if fs.shown and plain(fs.text) == "Sunken Temple" and fs._point and fs._point[5] == -25 then
                title = fs
            end
        end
        assert(brand and title, "normal header brand and dungeon title remain rendered")
        assert(plain(title.text) == "Sunken Temple", "dungeon title is not duplicated or suffixed with the version")
        assert(title._justify == "LEFT", "dungeon title keeps its left alignment")
        local vr, br, tr = fsRect(version), fsRect(brand), fsRect(title)
        assert(vr and br and tr, "version, brand and title have measurable header bounds")
        assert(vr.l >= br.r + 6, "version sits clear to the right of the brand overline (gap "
            .. string.format("%.1f", vr.l - br.r) .. ")")
        assert(vr.t >= 11 and vr.b <= 24.5, "version sits on the brand row clear of the title row")
        assert(vr.r <= 862 and vr.b <= tr.t, "normal version stays in the header titlebar slot")
        local closeBtn = buttonsByText()["close"]
        local closeLeft = panelFrame()._w + closeBtn._point[4] - closeBtn._w
        assert(buttonsByText()["minimize"] == nil, "normal header has no minimize button")
        assert(vr.r <= closeLeft - 8, "normal version clears the Close control and empty slot")
        assert(version._color and version._color[1] < 0.95,
            "normal version is muted rather than competing with the white title")

        -- Long dungeon names keep the header collision-free.
        local longName = string.rep("The Extremely Long Sunken Temple of the Atal'ai Caf\195\169 ", 4)
        ns.SunkenTemple.currentDungeon = longName
        refresh()
        vfs = shownExact("0.8.92-dev")
        assert(#vfs == 1, "long dungeon title keeps the version visible once")
        version = vfs[1]
        vr = fsRect(version)
        local longTitle
        for _, fs in ipairs(fontStrings) do
            if fs.shown and fs._point and fs._point[2] == panelFrame() and fs._point[5] == -25 then
                longTitle = fs
            end
        end
        assert(longTitle and plain(longTitle.text) ~= longName
            and plain(longTitle.text):sub(-3) == "\226\128\166",
            "long dungeon title remains ellipsis-fitted without absorbing the version")
        assert(plain(longTitle.text) ~= "0.8.92-dev" and not plain(longTitle.text):find("0.8.92-dev", 1, true),
            "version is not appended to the dungeon title")
        local ltr = fsRect(longTitle)
        assert(ltr and vr and ltr.r <= 862 and vr.r <= 862
            and vr.r <= closeLeft - 8 and vr.b <= ltr.t,
            "long title and version both stay clear of each other and the window controls")
        ns.SunkenTemple.currentDungeon = "Sunken Temple"
        refresh()

        -- Version updates from independently loaded metadata (no hardcoding).
        C_AddOns.GetAddOnMetadata = function() return "1.4.0-rc2" end
        refresh()
        assert(#shownExact("1.4.0-rc2") == 1, "a different loaded version updates the titlebar label")
        assert(#shownExact("0.8.92-dev") == 0, "the previous version text is not retained")
        C_AddOns = nil
        GetAddOnMetadata = function(addon, field)
            if addon == "DungeonPreflight" and field == "Version" then return "2.0.0-dev" end
        end
        refresh()
        assert(#shownExact("2.0.0-dev") == 1, "legacy GetAddOnMetadata fallback read is supported")
        assert(("2.0.0-dev"):sub(-4) == "-dev", "whole source identifier including -dev is preserved")

        -- Unknown, empty, throwing, non-string and secret metadata fall back to "?".
        local function expectFallback(label, setup)
            setup()
            refresh()
            local q = shownExact("?")
            assert(#q == 1, label .. ": titlebar shows the honest '?' fallback (got " .. #q .. ")")
            assert(#shownExact("2.0.0-dev") == 0, label .. ": stale version text is cleared")
        end
        expectFallback("nil metadata", function()
            C_AddOns = { GetAddOnMetadata = function() return nil end }
            GetAddOnMetadata = nil
        end)
        expectFallback("empty metadata", function()
            C_AddOns = { GetAddOnMetadata = function() return "" end }
            GetAddOnMetadata = nil
        end)
        expectFallback("non-string metadata", function()
            C_AddOns = { GetAddOnMetadata = function() return 42 end }
            GetAddOnMetadata = nil
        end)
        expectFallback("throwing metadata", function()
            C_AddOns = { GetAddOnMetadata = function() error("metadata denied") end }
            GetAddOnMetadata = function() error("legacy denied") end
        end)
        expectFallback("secret metadata", function()
            C_AddOns = { GetAddOnMetadata = function() return 999 end }
            GetAddOnMetadata = nil
        end)
        expectFallback("secret string metadata", function()
            issecretvalue = function(v) return v == 999 or v == "secret-version" end
            C_AddOns = { GetAddOnMetadata = function() return "secret-version" end }
            GetAddOnMetadata = nil
        end)
        issecretvalue = savedIsSecret

        -- Normal hero states still show the version.
        C_AddOns = { GetAddOnMetadata = function() return "0.8.92-dev" end }
        GetAddOnMetadata = nil
        ns.SunkenTemple.currentDungeon = nil
        ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions, ns.SunkenTemple.lastForecast = nil, nil, nil
        ns.SunkenTemple.lastHearth = nil
        refresh()
        assert(ui.Stats().heroCrest == true, "no-dungeon state renders the hero")
        assert(#shownExact("0.8.92-dev") == 1, "no-dungeon hero titlebar shows the version once")
        ns.SunkenTemple.currentDungeon = "Sunken Temple"
        refresh()
        assert(ui.Stats().heroCrest == true, "no-plan state renders the hero")
        assert(#shownExact("0.8.92-dev") == 1, "no-plan hero titlebar shows the version once")

        -- Minimized/map-only titlebar: version visible, label left, no collisions
        -- with the Maximize control at 320..820 px and long dungeon names.
        setNormalState()
        refresh()
        ui.ToggleMinimized()
        local canvas = mapCanvasFrame
        local function setMiniWidth(target)
            ctrlDown = true
            for _ = 1, 40 do
                local cur = panelFrame()._w - 16
                if cur == target then break end
                if cur < target then canvas.scripts.OnMouseWheel(canvas, 1)
                else canvas.scripts.OnMouseWheel(canvas, -1) end
            end
            ctrlDown = false
        end
        for _, target in ipairs({ 320, 520, 820 }) do
            setMiniWidth(target)
            refresh()
            assert(ui.Minimized(), "map-only mode active at " .. target)
            assert(panelFrame()._w == target + 16,
                "map-only width reaches " .. target .. " (got " .. tostring(panelFrame()._w - 16) .. ")")
            local mv = shownExact("0.8.92-dev")
            assert(#mv == 1, "map-only titlebar at " .. target .. " shows the version once (got " .. #mv .. ")")
            version = mv[1]
            local minBar = version.parent
            assert(minBar and minBar.scripts and minBar.scripts.OnDragStart,
                "minimized version is parented to the map-only titlebar")
            local labels = parentFs(function(fs)
                return fs.parent == minBar and type(fs.text) == "string"
                    and plain(fs.text):find("Dungeon Preflight - ", 1, true) == 1
            end)
            assert(#labels == 1, "minimized dungeon label exists once at " .. target)
            local label = labels[1]
            assert(label._justify == "LEFT", "minimized dungeon label stays left-aligned")
            local lr, mvr = fsRect(label), fsRect(version)
            assert(lr and mvr, "minimized label and version have measurable bounds at " .. target)
            local maxBtn = buttonsByText()["maximize"]
            local maxLeft = panelFrame()._w + maxBtn._point[4] - maxBtn._w
            assert(mvr.l >= lr.r + 6, "minimized version clears the dungeon label at " .. target
                .. " (gap " .. string.format("%.1f", mvr.l - lr.r) .. ")")
            local minBarLeft = (minBar._point and minBar._point[4]) or 8
            assert(mvr.r <= minBar._w - 2 and minBarLeft + mvr.r <= maxLeft - 4,
                "minimized version stays inside its titlebar and clear of Maximize at " .. target)
            assert(12 + mvr.t >= 2 and 12 + mvr.b <= 26,
                "minimized version stays inside the 24px strip at " .. target)
            assert(version._fontSize and version._fontSize <= 10,
                "minimized version stays small at " .. target)
        end
        -- Long dungeon names ellipsis-fit instead of colliding with the version.
        ns.SunkenTemple.currentDungeon = string.rep("The Extremely Long Sunken Temple of the Atal'ai ", 3)
        setMiniWidth(320)
        refresh()
        local vlong = shownExact("0.8.92-dev")
        assert(#vlong == 1, "long minimized dungeon name keeps the version visible once")
        version = vlong[1]
        local minBar = version.parent
        local labelLong
        for _, fs in ipairs(fontStrings) do
            if fs.parent == minBar and plain(fs.text or ""):find("Dungeon Preflight - ", 1, true) == 1 then
                labelLong = fs
            end
        end
        assert(labelLong, "long minimized dungeon label exists")
        local lr, vr2 = fsRect(labelLong), fsRect(version)
        assert(lr and vr2 and lr.r <= vr2.l - 6,
            "long minimized dungeon label is truncated clear of the version")
        assert(plain(labelLong.text):sub(-3) == "\226\128\166",
            "truncated minimized dungeon label ends with an ellipsis")
        assert(plain(version.text) == "0.8.92-dev", "version identifier is not truncated")
        -- Nil metadata still shows "?" in the map-only titlebar.
        C_AddOns = nil
        GetAddOnMetadata = nil
        refresh()
        assert(#shownExact("?") == 1, "map-only titlebar shows '?' when metadata is unavailable")
        setMiniWidth(536)
        ui.ToggleMinimized()
        setNormalState()
        refresh()

        -- Restore shared globals/state.
        C_AddOns, GetAddOnMetadata = savedCAddOns, savedLegacy
        issecretvalue = savedIsSecret
        ns.SunkenTemple.currentDungeon = savedDungeon
        ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions,
        ns.SunkenTemple.lastForecast, ns.SunkenTemple.lastHearth = nil, nil, nil, nil
        if DungeonPreflightDB.ui then DungeonPreflightDB.ui.minW = savedMinW end
        ui.Refresh()
        print("ok   titlebar version: loaded TOC metadata, fallbacks, hero + map-only, long names and controls")
    end)
    assert(versionOk, versionErr)
end

-- Map group vertical centering: the complete map card + legend + wheel hint
-- group sits balanced in the visible map viewport (not the scrolling content),
-- with overflow clamped, dynamic legend wrapping intact, shadow following the
-- card, and map input/projection untouched.
do
    local centerOk, centerErr = pcall(function()
        local ui = ns.SunkenUI
        local savedDungeon = ns.SunkenTemple.currentDungeon
        local savedMinW = DungeonPreflightDB.ui and DungeonPreflightDB.ui.minW
        if not ui.IsOpen() then ui.Open() end
        if ui.Minimized() then ui.ToggleMinimized() end
        ns.SunkenTemple.pricing = nil
        ns.API, ns.Nav = nil, nil
        ns.PlayerSpot = nil
        local function stopAt(i, z, x, y, npc)
            return { z = z, x = x, y = y, npc = npc or ("Route Stop " .. i),
                actions = { "Objective " .. i }, questIDs = { 9700 + i } }
        end
        local stop1 = stopAt(1, 1444, 48.4, 50.2, "Stormwind Giver")
        local stop2 = stopAt(2, 1425, 57.6, 86.8, "Hinterlands Giver")
        local function setMapPlan(stops, forecast)
            stops = stops or { stop1, stop2 }
            ns.SunkenTemple.currentDungeon = "Sunken Temple"
            ns.SunkenTemple.lastPlan = { seconds = 600, origin = { z = 1444, x = 45, y = 25 },
                stops = stops, travel = {} }
            ns.SunkenTemple.lastActions = { dungeonName = "Sunken Temple", stops = stops,
                completed = {}, inProgress = {}, inside = {}, itemSteps = {},
                snapshotWarnings = {}, counts = { completed = 0, stops = #stops, quests = #stops },
                notes = {} }
            ns.SunkenTemple.lastForecast = forecast or { steps = {} }
            ns.SunkenTemple.lastHearth = nil
        end
        local function refresh()
            fontStrings = {}
            ui.Refresh()
            ui.Refresh()
            return ui.Stats()
        end
        local function mapParts()
            local canvas
            for _, f in ipairs(frames) do
                if f.kind == "Frame" and f.scripts and f.scripts.OnMouseWheel then canvas = f end
            end
            local holder = canvas.parent
            local scroll = holder.parent
            return canvas, holder, scroll
        end
        local function fsRect(fs)
            local p = fs._point
            if not p or type(fs.text) ~= "string" then return nil end
            local text = plain(fs.text)
            if text == "" then return nil end
            local size = type(fs._fontSize) == "number" and fs._fontSize or 12
            local w = fs._w
            if not w or w <= 0 then w = math.ceil(#text * size * 0.62) end
            local h = size * 1.2
            local x, y = p[4], p[5]
            if type(x) ~= "number" or type(y) ~= "number" then return nil end
            local l, r, t, b
            if p[1] == "TOPLEFT" then
                l, r, t, b = x, x + w, -y, -y + h
            elseif p[1] == "TOPRIGHT" then
                l, r, t, b = x - w, x, -y, -y + h
            elseif p[1] == "LEFT" then
                l, r, t, b = x, x + w, -y - h / 2, -y + h / 2
            elseif p[1] == "RIGHT" then
                local pw = (p[2] and p[2]._w) or 0
                local ax = pw + x
                l, r, t, b = ax - w, ax, -y - h / 2, -y + h / 2
            elseif p[1] == "CENTER" then
                l, r, t, b = x - w / 2, x + w / 2, -y - h / 2, -y + h / 2
            else
                return nil
            end
            return { l = l, r = r, t = t, b = b, text = text, fs = fs }
        end
        local function hintRect(holder)
            for _, fs in ipairs(fontStrings) do
                if fs.parent == holder and type(fs.text) == "string"
                    and plain(fs.text):find("Wheel to zoom", 1, true) then
                    local r = fsRect(fs)
                    if r then return r end
                end
            end
        end
        local function shadowRect(panel)
            for _, t in ipairs(collectTextures(panel)) do
                if t._owner == panel and t._w == 560 and t._h == 364 and t._texturePath
                    and tostring(t._texturePath):find("df%-glow") then
                    return t
                end
            end
        end
        local function assertCentered(label, st)
            local panel = panelFrame()
            local canvas, holder, scroll = mapParts()
            assert(canvas and holder and scroll, label .. ": map frames exist")
            assert(scroll._point[1] == "TOPLEFT" and scroll._point[4] == 412
                and scroll._point[5] == -92 and scroll._w == 536,
                label .. ": map viewport stays anchored at (412,92)")
            assert(canvas._point and canvas._point[1] == "TOPLEFT"
                and canvas._point[2] == holder and canvas._point[4] == 0,
                label .. ": map canvas remains anchored to the holder")
            local pad = -canvas._point[5]
            assert(pad >= 0, label .. ": map top padding is never negative")
            assert(type(st.mapPad) == "number" and math.abs(st.mapPad - pad) < 0.001,
                label .. ": Stats().mapPad matches the rendered canvas offset")
            local hint = hintRect(holder)
            assert(hint, label .. ": wheel hint is rendered in the map holder")
            local groupTop = pad
            local groupBottom = hint.b
            for _, fs in ipairs(fontStrings) do
                if fs.parent == holder and fs.shown then
                    local r = fsRect(fs)
                    if r and r.b > groupBottom then groupBottom = r.b end
                end
            end
            local gapTop = groupTop
            local gapBottom = scroll._h - groupBottom
            assert(gapTop >= -0.01 and gapBottom >= -0.01,
                label .. ": group fits inside the visible viewport (top " .. tostring(gapTop)
                .. ", bottom " .. tostring(gapBottom) .. ")")
            assert(math.abs(gapTop - gapBottom) <= 1.01,
                label .. ": top and bottom padding are balanced (top " .. string.format("%.2f", gapTop)
                .. ", bottom " .. string.format("%.2f", gapBottom) .. ")")
            assert(pad + canvas._h <= scroll._h + 0.01,
                label .. ": map card bottom stays inside the viewport")
            assert(groupBottom <= scroll._h + 0.01,
                label .. ": legend/hint bottom stays inside the viewport")
            assert(92 + scroll._h == 514 and groupBottom + 92 < 520,
                label .. ": group clears the footer dock")
            for _, fs in ipairs(fontStrings) do
                if fs.parent == holder and fs.shown then
                    local r = fsRect(fs)
                    if r then
                        assert(r.l >= -0.01 and r.r <= scroll._w + 0.01,
                            label .. ": map text fits width: '" .. r.text .. "'")
                        assert(r.t >= -0.01 and r.b <= scroll._h + 0.01,
                            label .. ": map text fits viewport: '" .. r.text .. "' bottom="
                            .. tostring(r.b))
                    end
                end
            end
            local stLegend = st.legendItems or {}
            if #stLegend > 0 then
                assert(st.legendRows >= 1 and #stLegend == 5,
                    label .. ": legend items/rows remain rendered")
            end
            return canvas, holder, scroll, pad, hint
        end
        local function assertShadowFollows(label, pad, scroll)
            local panel = panelFrame()
            local shadow = shadowRect(panel)
            assert(shadow and shadow.shown == true, label .. ": full panel draws the map shadow")
            local sx, sy = shadow._point[4], -shadow._point[5]
            local scrollTop = -scroll._point[5]
            assert(sx == scroll._point[4] - 14 and sy == scrollTop + pad + 12,
                label .. ": shadow follows the centered map (expected y="
                .. tostring(scrollTop + pad + 12) .. ", got " .. tostring(sy) .. ")")
            assert(sx >= 0 and sy >= 0 and sx + shadow._w <= 960 and sy + shadow._h <= 560,
                label .. ": shadow stays inside the 960x560 shell")
        end

        -- 1) Normal panel with one legend row: balanced, no clipping, shadow synced.
        setMapPlan()
        local st = refresh()
        local canvas, holder, scroll, pad, hint = assertCentered("normal 1-row legend", st)
        assert(pad > 0, "normal panel shifts the map group down from the top edge")
        assertShadowFollows("normal 1-row legend", pad, scroll)
        local baselinePad = pad
        assert(st.legendRows == 1, "536px panel keeps one legend row")
        -- True projected coordinates stay in map-canvas pixels (not shifted by centering).
        local badge1
        for _, b in ipairs(st.mapBadges or {}) do
            if b.label == 1 then badge1 = b end
        end
        assert(badge1, "first stop badge rendered")
        local wr = worldRects[1444]
        local expX = -70 + (wr[1] + 0.484 * (wr[2] - wr[1])) * 676
        local expY = (wr[3] + 0.502 * (wr[4] - wr[3])) * 338
        assert(math.abs(badge1.x - expX) < 0.01 and math.abs(badge1.y - expY) < 0.01,
            "map coordinates remain in unchanged canvas-local projection space")

        -- 2) Normal panel with a forced multi-row legend: geometry recomputes.
        local legendNames = { walk = true, flight = true, ["boat / tram"] = true,
            portal = true, locked = true }
        local hooked = {}
        for _, fs in ipairs(fontStrings) do
            if fs.parent == holder and type(fs.text) == "string" and legendNames[plain(fs.text)] then
                fs.GetStringWidth = function(self)
                    if type(self.text) == "string" and #self.text > 0 then return 80 end
                    return 0
                end
                hooked[#hooked + 1] = fs
            end
        end
        assert(#hooked >= 5, "legend label font strings found for multi-row measurement")
        st = refresh()
        assert(st.legendRows >= 2, "normal panel can wrap the legend to multiple rows (" .. tostring(st.legendRows) .. ")")
        canvas, holder, scroll, pad, hint = assertCentered("normal multi-row legend", st)
        assert(pad > 0 and pad ~= baselinePad,
            "multi-row legend recomputes the centering offset (" .. tostring(baselinePad)
            .. " -> " .. tostring(pad) .. ")")
        assertShadowFollows("normal multi-row legend", pad, scroll)
        for _, fs in ipairs(hooked) do fs.GetStringWidth = nil end
        st = refresh()
        assert(st.legendRows == 1, "legend returns to one row after the width hook is removed")

        -- 3) Unavailable artwork / small art aspect still centers the same group.
        local savedArtLayers = C_Map.GetMapArtLayers
        failTileTextureID = 13
        st = refresh()
        assert(hasExactFontText("Map artwork unavailable - schematic positions"),
            "art-failure caption renders in the fallback map")
        assertCentered("no artwork", st)
        assertShadowFollows("no artwork", st.mapPad, select(3, mapParts()))
        failTileTextureID = nil
        C_Map.GetMapArtLayers = function()
            return { { layerWidth = 100, layerHeight = 300, tileWidth = 100, tileHeight = 100 } }
        end
        st = refresh()
        assertCentered("small/tall art layer", st)
        assertShadowFollows("small/tall art layer", st.mapPad, select(3, mapParts()))
        C_Map.GetMapArtLayers = savedArtLayers
        st = refresh()

        -- 4) One and several off-map labels: included in the group height; overflow clamps safely.
        local off1 = stopAt(11, 9998, 50, 50, "Off Map One")
        setMapPlan({ stop1, off1 })
        st = refresh()
        assert(hasExactFontText("Off this map: Zone 9998 (1)"), "one off-map label renders")
        canvas, holder, scroll, pad, hint = assertCentered("one off-map label", st)
        assertShadowFollows("one off-map label", pad, scroll)
        local off2 = stopAt(12, 9999, 50, 50, "Off Map Two")
        local off3 = stopAt(13, 9997, 50, 50, "Off Map Three")
        setMapPlan({ stop1, off1, off2, off3 })
        st = refresh()
        assert(hasExactFontText("Off this map: Zone 9999 (1)")
            and hasExactFontText("Off this map: Zone 9997 (1)"), "multiple off-map labels render")
        canvas, holder, scroll = mapParts()
        local overflowPad = -canvas._point[5]
        assert(type(st.mapPad) == "number" and math.abs(st.mapPad - overflowPad) < 0.001,
            "overflow render records its clamped pad in stats")
        assert(overflowPad == 0 and canvas._point[5] == 0,
            "content taller than the viewport clamps to the top instead of shifting into the header")
        assert(st.mapContentH and st.mapContentH > scroll._h,
            "overflow content is measured taller than the viewport")
        assert(holder._h and holder._h >= st.mapContentH,
            "holder height covers overflowing content without clipping it")
        local hintOverflow = hintRect(holder)
        assert(hintOverflow and hintOverflow.b <= scroll._h + 0.01,
            "overflow clamp keeps map/legend/hint visible at the top of the viewport")
        assertShadowFollows("overflow clamp", overflowPad, scroll)

        -- Overflowing off-map rows are reachable through the map scroll
        -- viewport: a visible thumb appears (not a hidden static region),
        -- wheel scrolling on the footer viewport moves the offset within the
        -- real child range, and every off-map row fits at some legal offset.
        local function mapThumbNow()
            for _, f in ipairs(frames) do
                if f.kind == "Button" and f.parent == scroll and f._w == 3 then return f end
            end
        end
        local mapRange = math.max(0, holder._h - scroll._h)
        assert(mapRange > 0, "overflow content produces a positive map scroll range ("
            .. tostring(mapRange) .. ")")
        scroll._qrRange = mapRange
        scroll._qrV = 0
        if scroll.scripts.OnScrollRangeChanged then scroll.scripts.OnScrollRangeChanged(scroll) end
        local mapThumb = mapThumbNow()
        assert(mapThumb and mapThumb.shown == true,
            "overflowing off-map rows show the discoverable map scroll thumb")
        assert(scroll.scripts.OnMouseWheel, "map scroll viewport owns a wheel handler")
        local zoomBefore = ns.SunkenTemple.MapView()
        scroll.scripts.OnMouseWheel(scroll, -1)
        local vDown = scroll._qrV or 0
        assert(vDown > 0 and vDown <= mapRange,
            "footer wheel scrolls the map overflow instead of zooming (got " .. tostring(vDown) .. ")")
        assert(ns.SunkenTemple.MapView() == zoomBefore,
            "map overflow wheel does not change map zoom")
        for _ = 1, 20 do scroll.scripts.OnMouseWheel(scroll, -1) end
        assert(math.abs((scroll._qrV or 0) - mapRange) < 1e-6,
            "map wheel clamps at the bottom of the child range")
        local offFs = {}
        for _, fs in ipairs(fontStrings) do
            if fs.parent == holder and type(fs.text) == "string"
                and plain(fs.text):find("Off this map:", 1, true) then
                offFs[#offFs + 1] = fs
            end
        end
        assert(#offFs >= 3, "three or more off-map rows are rendered")
        for _, fs in ipairs(offFs) do
            local r = fsRect(fs)
            assert(r, "off-map row has measurable bounds")
            local need = r.b - scroll._h
            local off = need > 0 and need or 0
            if off > mapRange then off = mapRange end
            assert(r.t - off >= -0.01 and r.b - off <= scroll._h + 0.01,
                "off-map row is reachable inside the viewport: '" .. r.text
                .. "' top=" .. tostring(r.t - off) .. " bottom=" .. tostring(r.b - off))
        end
        scroll.scripts.OnMouseWheel(scroll, 1)
        assert((scroll._qrV or 0) < mapRange, "map wheel scrolls back up")
        scroll._qrRange = 0
        scroll._qrV = 0
        if scroll.scripts.OnScrollRangeChanged then scroll.scripts.OnScrollRangeChanged(scroll) end
        assert(mapThumb.shown == false, "map thumb hides again when the range is zero")

        -- 5) Map-only at 320..820 px, dynamic wrapping, restore and hero round-trip.
        setMapPlan()
        st = refresh()
        canvas, holder, scroll, pad = assertCentered("before map-only", st)
        assert((scroll._qrV or 0) == 0,
            "shrinking back to fitting content resets the map scroll offset")
        assert((scroll._qrRange or 0) == 0,
            "fitting content leaves no stale map scroll range")
        baselinePad = pad
        local savedCanvas = mapCanvasFrame
        local function setMiniWidth(target)
            ctrlDown = true
            for _ = 1, 40 do
                local cur = panelFrame()._w - 16
                if cur == target then break end
                if cur < target then savedCanvas.scripts.OnMouseWheel(savedCanvas, 1)
                else savedCanvas.scripts.OnMouseWheel(savedCanvas, -1) end
            end
            ctrlDown = false
        end
        ui.ToggleMinimized()
        for _, target in ipairs({ 320, 400, 520, 680, 800, 820 }) do
            setMiniWidth(target)
            st = refresh()
            assert(panelFrame()._w == target + 16 and ui.Minimized(),
                "map-only width reaches " .. target .. " (got " .. tostring(panelFrame()._w - 16) .. ")")
            canvas, holder, scroll = mapParts()
            local wide = -canvas._point[5]
            assert(type(st.mapPad) == "number" and math.abs(st.mapPad - wide) < 0.001,
                "map-only centering pad matches stats at " .. target)
            local hintM = hintRect(holder)
            assert(hintM, "map-only wheel hint exists at " .. target)
            local gapTopM = wide
            local gapBottomM = scroll._h - hintM.b
            assert(gapTopM >= -0.01 and gapBottomM >= -0.01,
                "map-only group fits visible pane at " .. target)
            assert(math.abs(gapTopM - gapBottomM) <= 1.01,
                "map-only group is vertically balanced at " .. target .. " (" .. string.format("%.2f", gapTopM)
                .. " / " .. string.format("%.2f", gapBottomM) .. ")")
            assert(scroll._h == 338 + 46 + (st.legendRows - 1) * 18,
                "map-only viewport grows with wrapped legend rows at " .. target)
            assert(not shadowRect(panelFrame()).shown,
                "map shadow stays hidden in map-only mode at " .. target)
            assert(#(st.legendItems or {}) == 5, "map legend stays rendered at " .. target)
        end
        setMiniWidth(320)
        ui.ToggleMinimized()
        st = refresh()
        canvas, holder, scroll, pad = assertCentered("restore after map-only", st)
        assert(math.abs(pad - baselinePad) < 0.001,
            "maximize restores the exact centered map offset")
        assertShadowFollows("restore after map-only", pad, scroll)

        -- Pointer zoom / drag still work after centering, and the layout stays centered.
        local z0 = ui and ns.SunkenTemple.MapView()
        savedCanvas.GetLeft = function() return 0 end
        savedCanvas.GetTop = function() return 1000 end
        savedCanvas.GetEffectiveScale = function() return 1 end
        cursorX, cursorY = 200, 850
        savedCanvas.scripts.OnMouseWheel(savedCanvas, 1)
        local z1 = ns.SunkenTemple.MapView()
        assert(z1 > z0, "wheel zoom still zooms the centered map")
        st = refresh()
        canvas, holder, scroll, pad = assertCentered("after wheel zoom", st)
        assertShadowFollows("after wheel zoom", pad, scroll)
        cursorX, cursorY = 100, 100
        savedCanvas.scripts.OnMouseDown(savedCanvas, "LeftButton")
        cursorX = 150
        savedCanvas.scripts.OnUpdate(savedCanvas)
        savedCanvas.scripts.OnMouseUp(savedCanvas, "LeftButton")
        local z2, panXAfter = ns.SunkenTemple.MapView()
        assert(panXAfter ~= 0.5, "drag pan still moves the centered map")
        st = refresh()
        canvas, holder, scroll, pad = assertCentered("after drag pan", st)
        assertShadowFollows("after drag pan", pad, scroll)
        local resetBtn = buttonsByText()["zoom:reset"]
        if resetBtn and resetBtn.scripts and resetBtn.scripts.OnClick then resetBtn.scripts.OnClick() end
        refresh()

        -- Hero states hide the map; returning restores centered map + shadow.
        ns.SunkenTemple.currentDungeon = nil
        ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions, ns.SunkenTemple.lastForecast = nil, nil, nil
        st = refresh()
        assert(st.heroCrest == true and select(3, mapParts()).shown == false,
            "no-dungeon hero hides the map pane")
        ns.SunkenTemple.currentDungeon = "Sunken Temple"
        st = refresh()
        assert(st.heroCrest == true and select(3, mapParts()).shown == false,
            "no-plan hero hides the map pane")
        setMapPlan()
        st = refresh()
        canvas, holder, scroll, pad = assertCentered("return from hero", st)
        assert(math.abs(pad - baselinePad) < 0.001, "hero return restores the centered map offset")
        assertShadowFollows("return from hero", pad, scroll)

        -- Restore shared state.
        ns.SunkenTemple.currentDungeon = savedDungeon
        ns.SunkenTemple.lastPlan, ns.SunkenTemple.lastActions,
        ns.SunkenTemple.lastForecast, ns.SunkenTemple.lastHearth = nil, nil, nil, nil
        if DungeonPreflightDB.ui then DungeonPreflightDB.ui.minW = savedMinW end
        C_Map.GetMapArtLayers = savedArtLayers
        failTileTextureID = nil
        ns.PlayerSpot = nil
        ui.Refresh()
        print("ok   map group centering: balanced card+legend+hint, multi-row, off-map clamp, map-only 320..820, shadow and input")
    end)
    assert(centerOk, centerErr)
end
