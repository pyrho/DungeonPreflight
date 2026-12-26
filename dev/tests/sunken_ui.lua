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
local cursorX, cursorY = 100, 100
local fakeTime = 100
local facingStub = nil
local ctrlDown = false
IsControlKeyDown = function() return ctrlDown end
GetPlayerFacing = function() return facingStub end
issecretvalue = function(v) return v == 999 end
GetCursorPosition = function() return cursorX, cursorY end
GetTime = function() return fakeTime end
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
    f.RegisterEvent = function() end
    f.StartMoving = function() end
    f.StopMovingOrSizing = function() end
    f.SetJustifyH = function(_, value) f._justify = value end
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
assert(buttons["minimize"] and buttons["maximize"], "minimize/maximize are matching icon buttons")
assert(buttons["Plan pickups"]._qrStyle == "outline", "Plan pickups is the outlined secondary action")
assert(buttons["Go pickups"]._qrStyle == "primary", "Go pickups is the accent-filled primary action")
assert(buttons["Go hand-ins"]._qrStyle == "quiet", "Go hand-ins is the quiet action")
assert(buttons["Cancel journey"]._qrStyle == "danger", "Cancel journey carries the danger style")
do
    local closeBars, minBars, maxBars = 0, 0, 0
    for _, c in ipairs(buttons["close"].children) do
        if hasRot(c) then closeBars = closeBars + 1 end
    end
    for _, c in ipairs(buttons["minimize"].children) do
        if c.kind == "Texture" and c._w == 10 and c._h == 1.5 then minBars = minBars + 1 end
    end
    for _, c in ipairs(buttons["maximize"].children) do
        if c.kind == "Texture" and c._w == 10 and c._h == 1 then maxBars = maxBars + 1 end
    end
    assert(closeBars == 2, "close icon is two drawn bars (no font glyph)")
    assert(minBars == 1, "minimize icon is one drawn bar")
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
    if child._w == 556 and child._h == 1 and child._point and child._point[5] == -73 then
        hairlineFound = true
    end
    if child.kind == "Texture" and child._w == 372 and child._h == 1 and child._point
        and child._point[5] == -73 then
        hair2Found = true
    end
end
assert(hairlineFound and hair2Found, "accent hairline at y=73 in two gradient stops")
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
        and fs._point and fs._point[5] == -10 then
        brandPadded = true
    end
    if type(fs.text) == "string" and fs.text == "Sunken Temple"
        and fs._point and fs._point[5] == -21 then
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
local tipTitle, tipBody, tipArrow
for _, c in ipairs(tipFrame.children) do
    if c.kind == "FontString" and plain(c.text) == "Dungeon Preflight" then tipTitle = c end
    if c.kind == "FontString" and type(c.text) == "string"
        and plain(c.text):find("Plan this dungeon's quests", 1, true) then tipBody = c end
    if c.kind == "Texture" and hasRot(c) and math.abs(c._rot - math.pi / 4) < 1e-6 then tipArrow = c end
end
assert(tipTitle, "tutorial title present")
assert(tipBody and tipBody._color and tipBody._color[3] > 0.85, "tutorial body in body text tone")
assert(tipArrow, "tutorial diamond pointer rotated 45 degrees")
assert(tipFrame._point and tipFrame._point[1] == "TOPLEFT" and tipFrame._point[2] == slot
    and tipFrame._point[3] == "BOTTOMLEFT" and tipFrame._point[4] == -14 and tipFrame._point[5] == -9,
    "tutorial bubble anchored under the entry tile")
local tipClose = buttonByLabel("Dismiss tutorial", true)
assert(tipClose, "tutorial has a dismiss button")
assert(tipClose.parent == tipFrame, "dismiss button lives on the bubble")
-- clicking the tile opens the panel and marks the tutorial as seen
slot.scripts.OnClick()
assert(calls[#calls][1] == "SetDungeon" and calls[#calls][2] == "Deadmines",
    "slot tile selects the journal's current dungeon")
assert(calls[#calls][1] == "SetDungeon" and ns.SunkenTemple.currentDungeon == "Deadmines",
    "slot tile drives the panel dungeon")
assert(tipFrame.shown == false, "tutorial hidden once the tile is clicked")
assert(DungeonPreflightDB.djTipSeen == true, "tutorial dismissal persisted")
fdjNs.UpdateRouteButton("Deadmines")
assert(tipFrame.shown == false, "tutorial stays hidden after an update once seen")
-- DJ hiding its route button (dungeon with no quests) hides our slot tile too
djDJRoute:Hide()
fdjNs.UpdateRouteButton("Deadmines")
assert(slot.shown == false, "slot tile hides with DJ's route button")
djDJRoute:Show()
fdjNs.UpdateRouteButton("Deadmines")
assert(slot.shown, "slot tile returns when DJ shows its route button again")
-- title text fallback selects the dungeon when the getter is absent
fdjNs.GetSelectedDungeon = nil
ns.SunkenTemple.currentDungeon = "Sunken Temple"
slot.scripts.OnClick()
assert(calls[#calls][1] == "SetDungeon" and calls[#calls][2] == "Deadmines",
    "title text fallback selects the dungeon when the getter is absent")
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
    assert(heroTitleFs._point and heroTitleFs._point[1] == "TOPLEFT" and heroTitleFs._point[5] == -300,
        "hero title sits centred in the panel body")
    assert(heroTitleFs._color and heroTitleFs._color[1] > 0.95 and heroTitleFs._color[2] > 0.95
        and heroTitleFs._color[3] > 0.95, "hero title is white over the crest")
    assert(ns.SunkenUI.Stats() and ns.SunkenUI.Stats().heroCrest == true,
        "hero crest tile drawn in the empty state")
    assert(emptyText:find("Open the Dungeon Journal, choose a dungeon, then press the gold Dungeon Preflight button in its header to plan and preview its route here.", 1, true),
        "hero body explains the journal step")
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
assert(heroCta._qrStyle == "primary" and heroCta._point[1] == "TOPLEFT"
    and math.abs(heroCta._point[4] - (480 - heroCta._w / 2)) < 0.01 and heroCta._point[5] == -401,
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
ns.SunkenUI.Refresh()
local deadThumb = ns.SunkenUI.ScrollThumb()
assert(deadThumb and deadThumb.shown == false, "no thumb while the list fits")
listScrollFrame._qrRange = 440
listScrollFrame._qrTop = 100
listScrollFrame._qrBottom = -340
ns.SunkenUI.Refresh()
local listThumb = ns.SunkenUI.ScrollThumb()
assert(listThumb and listThumb.shown, "overflowing list shows the scroll thumb")
assert(listThumb._w == 3, "thumb is the mockup's 3px accent pill")
assert(listThumb._point and listThumb._point[4] == 374 - 5,
    "thumb sits at the list's right edge (x = width - 5)")
local th = listThumb._h
assert(th == 120, "thumb height caps at the mockup's 120px .list-thumb (got " .. tostring(th) .. ")")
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
assert(math.abs(listScrollFrame._qrV - 50 / 314 * 440) < 0.5,
    "off-centre grab moves by the pointer delta only (got " .. tostring(listScrollFrame._qrV) .. ")")
-- bottom endpoint: travel = 440 - 6 - 120 = 314, thumb bottom on list bottom
pressAt(thumbTopOff() + 60)
listThumb.scripts.OnMouseDown(listThumb, "LeftButton")
dragTo(2000)
assert(math.abs(listScrollFrame._qrV - 440) < 0.5,
    "drag past the bottom clamps to the full range (got " .. tostring(listScrollFrame._qrV) .. ")")
assert(thumbTopOff() == 6 + 314,
    "thumb top stops at 6 + travel (got " .. tostring(thumbTopOff()) .. ")")
assert(thumbTopOff() + th == 440, "thumb bottom lands exactly on the list bottom")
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
assert(thumbTopOff() == 6 + math.floor(120 / 10000 * (440 - 6 - 24)),
    "fractional scroll position is floored for drawing")
pressAt(thumbTopOff() + 12)
listThumb.scripts.OnMouseDown(listThumb, "LeftButton")
listThumb.scripts.OnUpdate(listThumb)
assert(listScrollFrame._qrV == 120,
    "stationary re-grab keeps the exact scroll offset (got " .. tostring(listScrollFrame._qrV) .. ")")
-- pointer movement applies as a delta from the grab point
pressAt(thumbTopOff() + 12 + 41)
listThumb.scripts.OnUpdate(listThumb)
assert(math.abs(listScrollFrame._qrV - (120 + 41 / 410 * 10000)) < 0.5,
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
assert(math.abs(listScrollFrame._qrV - (1 / 410 * 10000)) < 0.5,
    "refresh during drag: 1px move applies delta to the live scroll (got "
    .. tostring(listScrollFrame._qrV) .. ")")
listThumb.scripts.OnMouseUp(listThumb, "LeftButton")
listScrollFrame._qrRange = 0
listScrollFrame._qrV = 0
ns.SunkenUI.Refresh()
assert(listThumb.shown == false, "thumb hides again when the list fits")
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
        assert(f._qrW == 374 and f._qrH and f._qrH > 1, "card ground sized to the finished card")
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
        if f._qrBg and f._qrW == 374 and f._qrWash then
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
-- Mockup .rail: 2x330 accent connector behind the medallions (BACKGROUND -4).
local railFound = 0
for _, t in ipairs(panelTexs) do
    if t._layer == "BACKGROUND" and t._sublevel == -4 and t._w == 2 and t._h == 330 then
        railFound = railFound + 1
    end
end
assert(railFound >= 1, "medallion rail drawn behind the list content")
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

-- Minimized mode: map only + Maximize; Ctrl+wheel resizes the window.
local miniBtn = buttonsByText()["minimize"]
assert(miniBtn, "minimize button exists in full mode")
miniBtn.scripts.OnClick()
assert(ns.SunkenUI.Minimized(), "minimized state set")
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
assert(noPlanText:find("Press Plan pickups to route this dungeon's quests and price the travel order; full notes still print in chat.", 1, true),
    "no-plan hero body rendered")
assert(not noPlanText:find("WORLD MAP \194\183 ROUTE OVERVIEW", 1, true),
    "world map panel not drawn in the no-plan empty state")
local heroPlan = buttonsByText()["hero:Plan pickups"]
assert(heroPlan and heroPlan.shown == true and heroPlan._qrStyle == "primary",
    "single Plan pickups hero CTA shown in the no-plan state")
assert(buttonsByText()["Plan pickups"].shown == false, "bottom action bar hidden in the no-plan state")
do
    local heroPlan = buttonsByText()["hero:Plan pickups"]
    local callsBefore = #calls
    heroPlan.scripts.OnClick()
    assert(#calls > callsBefore and calls[#calls][1] == "Begin"
        and calls[#calls][2] == "before" and calls[#calls][3] == false,
        "hero Plan pickups CTA starts the before-run plan")
    buttonsByText()["minimize"].scripts.OnClick()
    assert(ns.SunkenUI.Minimized(), "minimize enters map-only while in the hero state")
    buttonsByText()["maximize"].scripts.OnClick()
    assert(not ns.SunkenUI.Minimized(), "maximize restores the hero state")
    local heroAgain = buttonsByText()["hero:Plan pickups"]
    assert(heroAgain and heroAgain.shown == true, "hero CTA returns after minimize/maximize")
    callsBefore = #calls
    heroAgain.scripts.OnClick()
    assert(#calls > callsBefore and calls[#calls][1] == "Begin"
        and calls[#calls][2] == "before" and calls[#calls][3] == false,
        "hero CTA stays clickable after being pooled across minimize/maximize")
    print("ok   hero CTA click and minimize/maximize toggle")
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
