-- HUD contract: current step + PathLab ETA text, the EUI-icon Map toggle
-- (expands the HUD with a zoomed world map showing player + goal), the Panel
-- button (toggles the main panel), EllesmereUI Unlock Mode registration and
-- the Blizzard Edit Mode drag fallback, against a fake frame/EUI/PathLab/C_Map.
local ns = { SunkenTemple = {} }
ns.SunkenTemple.lastPlan = nil
ns.SunkenTemple.pricing = nil
ns.ZoneName = function(z)
    return ({ [1444] = "Stormwind City" })[z] or ("Zone " .. tostring(z))
end

-- Main panel state machine: mirrors SunkenUI.lua's real lazy frame and
-- isOpen state (Sunken.Open builds/shows the frame; Hide fires OnHide and
-- clears isOpen; SunkenUI.Toggle flips the panel, hiding it when open).
local panelState = { open = false, frame = nil, framesCreated = 0,
    opens = 0, toggles = 0, hideCalls = 0 }
local function panelFrame()
    if not panelState.frame then
        panelState.framesCreated = panelState.framesCreated + 1
        local f = { shown = false }
        f.Show = function(self) self.shown = true end
        f.Hide = function(self)
            self.shown = false
            panelState.open = false -- SunkenUI's OnHide handler
            panelState.hideCalls = panelState.hideCalls + 1
        end
        panelState.frame = f
    end
    return panelState.frame
end
local function panelOpen()
    panelState.opens = panelState.opens + 1
    panelState.open = true
    panelFrame():Show()
end
local function panelToggle()
    panelState.toggles = panelState.toggles + 1
    if panelState.open then
        panelState.open = false
        if panelState.frame then panelState.frame:Hide() end
    else
        ns.SunkenTemple.Open()
    end
end
ns.SunkenTemple.Open = panelOpen
ns.SunkenUI = {
    Skin = function() return nil end,
    Open = panelOpen,
    IsOpen = function() return panelState.open end,
    Toggle = panelToggle,
    -- Sentinels: the panel button must never enter map-only/minimized mode.
    ToggleMapOnly = function() error("HUD panel button must not use ToggleMapOnly") end,
    ToggleMinimized = function() error("HUD panel button must not minimize the panel") end,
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
-- Combat lockdown model matching wowlua/camelot:
--  * protection propagates UPWARD through secure descendants (the HUD owning
--    the secure Mark child is protected; the Mark button is protected; plain
--    Button/Texture/FontString children such as the HUD's own FontStrings are
--    NOT protected);
--  * only documented protected widget methods (+ SetAttribute, which wowlua
--    also refuses, see protection.rs) are refused on protected widgets.
-- Any such call while inCombat is recorded; the addon must make zero.
local inCombat = false
local protectedCalls = 0
local protectedMethods = {}
local PROTECTED_METHODS = {}
for _, name in ipairs({
    "SetSize", "SetWidth", "SetHeight", "SetPoint", "ClearAllPoints",
    "SetAllPoints", "Show", "Hide", "SetShown", "Enable", "Disable",
    "RegisterForClicks", "RegisterForMouse", "SetFrameStrata", "SetFrameLevel",
    "SetFixedFrameStrata", "SetFixedFrameLevel", "SetClampedToScreen",
    "EnableMouse", "EnableMouseMotion", "EnableMouseWheel", "EnableKeyboard",
    "StartMoving", "StopMovingOrSizing", "StartSizing", "SetParent",
    "SetScale", "SetID", "SetToplevel", "SetUsingParentLevel",
    "SetMouseClickEnabled", "SetMouseMotionEnabled", "SetPassThroughButtons",
    "SetClampRectInsets", "SetHitRectInsets", "SetPropagateMouseClicks",
    "SetPropagateMouseMotion", "SetAttribute",
}) do
    PROTECTED_METHODS[name] = true
end
local function widgetProtected(f, seen)
    if type(f) ~= "table" then return false end
    if f._explicitProtected then return true end
    if type(f.template) == "string"
        and f.template:find("SecureActionButtonTemplate", 1, true) then
        return true
    end
    seen = seen or {}
    if seen[f] then return false end
    seen[f] = true
    -- Upward propagation only: a frame holding a protected child (however
    -- deep) is protected; a child of a protected frame is not on its own.
    for _, c in ipairs(f.children or {}) do
        if widgetProtected(c, seen) then return true end
    end
    return false
end
local function noteProtected(f, what)
    local method = tostring(what or ""):match("^([^:]+)")
    if inCombat and method and PROTECTED_METHODS[method] and widgetProtected(f) then
        protectedCalls = protectedCalls + 1
        f._protectedInCombat = f._protectedInCombat or {}
        f._protectedInCombat[#f._protectedInCombat + 1] = what
        protectedMethods[#protectedMethods + 1] = what
    end
end
InCombatLockdown = function() return inCombat end
local function newObject(kind, template)
    local f = { kind = kind, template = template, scripts = {}, children = {}, shown = false }
    f.IsProtected = function() return widgetProtected(f), false end
    f.SetSize = function(_, w, h)
        noteProtected(f, "SetSize")
        f._w, f._h = w, h
    end
    f.GetSize = function() return f._w or 0, f._h or 0 end
    f.SetWidth = function(_, w)
        noteProtected(f, "SetWidth")
        f._w = w
    end
    f.SetHeight = function(_, h)
        noteProtected(f, "SetHeight")
        f._h = h
    end
    f.SetPoint = function(_, ...)
        noteProtected(f, "SetPoint")
        f._point = { ... }
    end
    f.ClearAllPoints = function()
        noteProtected(f, "ClearAllPoints")
        f._point = nil
    end
    f.GetParent = function() return f.parent end
    f.GetCenter = function()
        if f._cx then return f._cx, f._cy end
        return nil, nil
    end
    f.GetFrameLevel = function() return 1 end
    f.SetFrameLevel = function() noteProtected(f, "SetFrameLevel") end
    f.SetFrameStrata = function() noteProtected(f, "SetFrameStrata") end
    f.SetClampedToScreen = function() noteProtected(f, "SetClampedToScreen") end
    f.EnableMouse = function() noteProtected(f, "EnableMouse") end
    f.SetMovable = function() noteProtected(f, "SetMovable") end
    f.RegisterForDrag = function() noteProtected(f, "RegisterForDrag") end
    f.StartMoving = function()
        noteProtected(f, "StartMoving")
        f.moving = true
    end
    f.StopMovingOrSizing = function()
        noteProtected(f, "StopMovingOrSizing")
        f.moving = false
    end
    f.SetScript = function(_, name, fn)
        noteProtected(f, "SetScript:" .. tostring(name))
        if f.kind == "Frame" and (name == "OnDoubleClick" or name == "OnEscapePressed") then
            error("script type not supported by this object")
        end
        f.scripts[name] = fn
    end
    f.Show = function()
        noteProtected(f, "Show")
        f.shown = true
    end
    f.Hide = function()
        noteProtected(f, "Hide")
        f.shown = false
        if f.scripts and f.scripts.OnHide then f.scripts.OnHide(f) end
    end
    f.RegisterEvent = function(_, event)
        f._events = f._events or {}
        f._events[#f._events + 1] = event
    end
    f.UnregisterEvent = function() end
    f.IsShown = function() return f.shown == true end
    f.SetJustifyH = function() noteProtected(f, "SetJustifyH") end
    f.SetNonSpaceWrap = function() noteProtected(f, "SetNonSpaceWrap") end
    f.SetText = function(_, text)
        noteProtected(f, "SetText")
        f.text = text
        if kind == "FontString" then
            local seen = false
            for _, fs in ipairs(fontStrings) do if fs == f then seen = true break end end
            if not seen then fontStrings[#fontStrings + 1] = f end
        end
    end
    f.GetText = function() return f.text end
    f.SetTextColor = function(_, r, g, b, a)
        noteProtected(f, "SetTextColor")
        f._color = { r, g, b, a }
    end
    f.SetFont = function(_, path, size, flags)
        noteProtected(f, "SetFont")
        f._font = { path, size, flags }
    end
    f.SetColorTexture = function(_, r, g, b, a)
        noteProtected(f, "SetColorTexture")
        assert(type(r) == "number" and type(g) == "number" and type(b) == "number")
        f._rgba = { r, g, b, a or 1 }
        -- Client behaviour: a solid-colour texture replaces any file/texcoord.
        f._texturePath = nil
        f._texcoord = nil
    end
    f.SetAllPoints = function() noteProtected(f, "SetAllPoints") end
    f.SetTexture = function(_, p)
        noteProtected(f, "SetTexture")
        assert(type(p) == "number" or type(p) == "string")
        f._texturePath = p
        f._rgba = nil
        return true
    end
    f.SetTexCoord = function(_, ...)
        noteProtected(f, "SetTexCoord")
        f._texcoord = { ... }
    end
    f.SetVertexColor = function(_, r, g, b, a)
        noteProtected(f, "SetVertexColor")
        f._vcolor = { r, g, b, a }
    end
    f.RegisterForClicks = function(_, ...)
        noteProtected(f, "RegisterForClicks")
        f._clicks = { ... }
    end
    f.SetAttribute = function(_, k, v)
        noteProtected(f, "SetAttribute:" .. tostring(k))
        f._attrs = f._attrs or {}
        f._attrs[k] = v
    end
    f.GetAttribute = function(_, k) return f._attrs and f._attrs[k] or nil end
    f.SetMask = function(_, p) noteProtected(f, "SetMask") f._mask = p end
    f.CreateMaskTexture = function(self)
        noteProtected(self, "CreateMaskTexture")
        local m = newObject("MaskTexture")
        m.parent = self
        self.children[#self.children + 1] = m
        return m
    end
    f.AddMaskTexture = function() noteProtected(f, "AddMaskTexture") end
    if type(template) == "string" and template:find("BackdropTemplate", 1, true) then
        f.SetBackdrop = function() noteProtected(f, "SetBackdrop") end
        f.SetBackdropColor = function(_, r, g, b, a)
            noteProtected(f, "SetBackdropColor")
            f._bdColor = { r, g, b, a }
        end
        f.SetBackdropBorderColor = function(_, r, g, b, a)
            noteProtected(f, "SetBackdropBorderColor")
            f._bdBorder = { r, g, b, a }
        end
    end
    f.CreateFontString = function(self)
        noteProtected(self, "CreateFontString")
        local fs = newObject("FontString")
        fs.parent = self
        -- Regions are shown by default in the client/wowlua; layout hides
        -- objective fontstrings it does not use.
        fs.shown = true
        self.children[#self.children + 1] = fs
        return fs
    end
    f.CreateTexture = function(self, name, layer, template, sublevel)
        noteProtected(self, "CreateTexture")
        local tex = newObject("Texture")
        tex.parent = self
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

-- Target marker stubs: localized slash globals (same names as Blizzard's
-- cached FrameXML strings: SLASH_CLEARTARGET1, SLASH_TARGET_EXACT1,
-- SLASH_TARGET_MARKER1), unit names / nameplates, marker state.
SLASH_TARGET_MARKER1 = "/tm"
SLASH_CLEARTARGET1 = "/cleartarget"
SLASH_TARGET_EXACT1 = "/targetexact"
SLASH_TARGETEXACT1 = nil -- wrong name: must never be consulted
local unitNames, plates, targetMarkers = {}, {}, {}
UnitExists = function(unit) return unitNames[unit] ~= nil end
UnitName = function(unit) return unitNames[unit] end
C_NamePlate = { GetNamePlates = function() return plates end }
GetRaidTargetIndex = function(unit) return targetMarkers[unit] end
-- Mirrors the client helper in Blizzard's TargetFrame.lua: it calls
-- SetSpriteSheetCell(index, 4 rows, 4 columns). The fake records the cell
-- request; the addon must set the explicit Star texcoord itself so the
-- emulator (and any SetRaidTargetIconTexture stub) does not draw the sheet.
SetRaidTargetIconTexture = function(tex, idx)
    tex._raidIdx = idx
    tex._spriteCell = { cell = idx, rows = 4, columns = 4 }
end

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
local rails = {}
for _, c in ipairs(hud.children) do
    if c.qrSurface == "accentRail" then rails[#rails + 1] = c end
end
local rail, track, fill = rails[1], findSurface("progressTrack"), findSurface("progressFill")
assert(#rails == 3, "3-piece accent rail pool (top corner, middle strip, bottom corner)")
assert(track and track._h == 2 and fill and fill._h == 2 and fill._w > 0 and fill.shown,
    "2px progress track and accent fill under the header")
assert(math.abs(fill._w - 290 / 3) < 0.01,
    "preview progress fill width = HUD_W * 1/3 (got " .. tostring(fill._w) .. ")")
-- Rounded rail: top/bottom 3 x 9 pieces sample df-round's left corner column
-- (u 0..0.25 * 3/9, v 0..0.25 / 0.75..1), middle strip is flat; all 3 wide.
local function near(a, b) return type(a) == "number" and type(b) == "number" and math.abs(a - b) < 0.001 end
local function isRoundedTex(t)
    return type(t._texturePath) == "string" and t._texturePath:find("df%-round") ~= nil
end
local hPlain = hud._h
local topRail, midRail, botRail = rails[1], rails[2], rails[3]
assert(topRail and topRail.shown and midRail and midRail.shown and botRail and botRail.shown,
    "rounded rail shows top, middle and bottom pieces")
assert(topRail._w == 3 and topRail._h == 9 and near(topRail._point[5], 0)
    and topRail._point[1] == "TOPLEFT" and topRail._point[2] == hud,
    "top rail piece is 3x9 at the card's top-left corner")
assert(midRail._w == 3 and near(midRail._h, hPlain - 18) and near(midRail._point[5], -9),
    "middle rail strip spans the straight left edge")
assert(botRail._w == 3 and botRail._h == 9 and near(botRail._point[5], -(hPlain - 9))
    and botRail._point[1] == "TOPLEFT" and botRail._point[2] == hud,
    "bottom rail piece sits at the card's bottom-left corner (follows height)")
assert(isRoundedTex(topRail) and isRoundedTex(botRail)
    and topRail._texcoord and near(topRail._texcoord[1], 0) and near(topRail._texcoord[2], 0.25 * 3 / 9)
    and near(topRail._texcoord[3], 0) and near(topRail._texcoord[4], 0.25),
    "top rail piece clips to df-round's top-left arc column")
assert(botRail._texcoord and near(botRail._texcoord[1], 0) and near(botRail._texcoord[2], 0.25 * 3 / 9)
    and near(botRail._texcoord[3], 0.75) and near(botRail._texcoord[4], 1),
    "bottom rail piece clips to df-round's bottom-left arc column")
assert(topRail._vcolor and near(topRail._vcolor[1], 0.22) and near(topRail._vcolor[2], 0.85)
    and near(topRail._vcolor[3], 0.97) and near(topRail._vcolor[4], 0.95),
    "rail corners are tinted by the live accent at 0.95")
assert(midRail._rgba and near(midRail._rgba[1], 0.22) and near(midRail._rgba[2], 0.85)
    and near(midRail._rgba[3], 0.97) and near(midRail._rgba[4], 0.95),
    "rail middle strip uses the same live accent")
assert(rail == topRail)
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
-- plate when ns.Round.enabled = false or the TGA is missing. The accent rail
-- follows the same switch: 3 clipped pieces when rounded, one square plate
-- (full height, no rounded texture) when flat.
assert(ns.Round and ns.Round.enabled == true, "Round module loaded and enabled")
local shown, total = surfaceCount("hudBg")
assert(shown == 9 and total == 9, "rounded bg slices drawn when Round is available")
local function railFlat()
    local s, t = surfaceCount("accentRail")
    local r = rails[1]
    return s == 1 and t == 3 and r.shown and not rails[2].shown and not rails[3].shown
        and r._w == 3 and near(r._h, hud._h) and near(r._point[5], 0)
        and r._rgba and not r._texturePath
        and r._vcolor and near(r._vcolor[1], 1) and near(r._vcolor[4], 1)
end
ns.Round.enabled = false
ns.Round.Reset()
ns.Hud.Refresh()
shown, total = surfaceCount("hudBg")
assert(shown == 1 and total == 9, "single flat plate when ns.Round.enabled = false")
assert(railFlat(), "square fallback: rail is one flat 3 x full-height plate")
ns.Round.enabled = true
ns.Round.Reset()
ns.Round.available = false -- Round.lua's state when the TGA fails to load
ns.Hud.Refresh()
assert(surfaceCount("hudBg") == 1, "missing TGA falls back to one flat plate")
assert(railFlat(), "missing TGA: rail falls back to the square plate")
DungeonPreflightDB.ui = { round = false }
ns.Round.Reset()
ns.Hud.Refresh()
assert(surfaceCount("hudBg") == 1, "saved square switch (db.ui.round = false) flattens the card")
assert(railFlat(), "saved square switch: rail stays square")
DungeonPreflightDB.ui = nil
ns.Round.Reset()
ns.Hud.Refresh()
assert(surfaceCount("hudBg") == 9, "rounded bg slices return when the TGA loads")
assert(surfaceCount("accentRail") == 3, "rounded rail pieces return with the card")
assert(isRoundedTex(rails[1]) and isRoundedTex(rails[3]) and rails[1].shown and rails[3].shown,
    "rounded rail restores its clipped corner pieces after square fallback")
print("ok   rounded 9-slice card + clipped rail with square fallback")

-- Accent follows the live EUI accent: global EllesmereUI.GetAccentColor (the
-- real client publishes it globally in EllesmereUI_UICore.lua), the Skin
-- facade only when it exposes one, else the EUI Forever fallback. The HUD must
-- never hardcode the mockup cyan.
local originalSkin = ns.SunkenUI.Skin
local originalAccent = EllesmereUI.GetAccentColor
local function railAccentIs(r0, g0, b0)
    local c = rails[1]._vcolor or rails[1]._rgba
    return c and near(c[1], r0) and near(c[2], g0) and near(c[3], b0) and near(c[4], 0.95)
end
assert(ns.SunkenUI.Skin() == nil, "self-styled panel exposes no Skin facade (HUD uses global EUI accent)")
EllesmereUI.GetAccentColor = function() return 0.6, 0.3, 0.1 end
ns.Hud.Refresh()
assert(railAccentIs(0.6, 0.3, 0.1), "HUD rail follows the live global EUI accent")
assert(headChild._color and near(headChild._color[1], 0.6) and near(headChild._color[2], 0.3)
    and near(headChild._color[3], 0.1), "HUD header follows the live global EUI accent")
ns.SunkenUI.Skin = function() return { GetAccentColor = function() return 0.11, 0.22, 0.33 end } end
ns.Hud.Refresh()
assert(railAccentIs(0.11, 0.22, 0.33), "a Skin facade with GetAccentColor supplies the accent")
ns.SunkenUI.Skin = function() return {} end
ns.Hud.Refresh()
assert(railAccentIs(0.6, 0.3, 0.1), "a Skin facade without GetAccentColor falls through to global EUI")
ns.SunkenUI.Skin = originalSkin
EllesmereUI.GetAccentColor = nil
ns.Hud.Refresh()
assert(railAccentIs(220 / 255, 167 / 255, 127 / 255),
    "no EUI accent anywhere falls back to the Forever bronze #DCA77F")
ns.SunkenUI.Skin = originalSkin
EllesmereUI.GetAccentColor = originalAccent
ns.Hud.Refresh()
assert(railAccentIs(0.22, 0.85, 0.97), "restored EUI accent returns to the fixture colour")
print("ok   accent follows global EUI, Skin facade and fallback (never forced cyan)")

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
assert(math.abs(rail._h - 9) < 0.01 and math.abs(midRail._h - (hud._h - 18)) < 0.01
    and math.abs(-botRail._point[5] - (hud._h - 9)) < 0.01
    and topRail._point[5] == 0 and isRoundedTex(topRail) and isRoundedTex(botRail),
    "accent rail keeps both rounded ends and follows the expanded HUD height")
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

-- 6a. HUD map player spot guard: PlayerSpot may throw, return secret values
-- that report type "number" and error on comparison/arithmetic, return
-- NaN/non-numbers, or issecretvalue itself may throw. Secret checks run before
-- any comparison/arithmetic; an invalid spot hides only the player marker
-- (goal marker and HUD update survive) and a later valid spot restores it.
do
    local function spotPosition()
        local p = whiteDot._point
        return p and p[4], p and -p[5]
    end
    local validPx, validPy = spotPosition()
    assert(whiteDot.shown and playerGlow.shown and type(validPx) == "number"
        and type(validPy) == "number", "valid PlayerSpot draws the white player marker")

    -- Source ordering in the local helper: secret guard before type/NaN.
    local srcFile = assert(io.open("DungeonPreflight/Hud.lua", "r"))
    local src = srcFile:read("*a")
    srcFile:close()
    local body = src:match("local function safePlayerSpot%(%)%s*(.-)\nend")
    assert(body, "safePlayerSpot source block is present")
    local tail = body:match("local z, x, y = s%.z, s%.x, s%.y(.*)")
    assert(tail, "safePlayerSpot extracts z/x/y for guarding")
    local secretAt = tail:find("isSecretValue", 1, true)
    local typeAt = tail:find("type(", 1, true)
    local nanAt = tail:find("~= z", 1, true)
    assert(secretAt and typeAt and nanAt and secretAt < typeAt and secretAt < nanAt,
        "safePlayerSpot checks issecretvalue before type or NaN comparisons")
    assert(body:find("pcall(function()", 1, true),
        "safePlayerSpot wraps the PlayerSpot getter and field reads in pcall")

    -- Secret sentinel: reports type "number", errors on any compare/arithmetic.
    local sentinel = setmetatable({}, {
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
        if rawequal(v, sentinel) then return "number" end
        return realType(v)
    end
    local function secretIs(v)
        if rawequal(v, sentinel) then return true end
        if realIsSecret then return realIsSecret(v) end
        return false
    end
    for _, key in ipairs({ "z", "x", "y" }) do
        local badSpot = { z = 1444, x = 30, y = 60 }
        badSpot[key] = sentinel
        ns.PlayerSpot = function() return badSpot end
        type, issecretvalue = secretType, secretIs
        ns.Hud.Refresh()
        type, issecretvalue = realType, realIsSecret
        assert(whiteDot.shown == false and playerGlow.shown == false,
            "secret PlayerSpot " .. key .. " hides the player marker")
        assert(accentDot.shown and area.shown and hud.shown and
            hudText():find("NEXT 1/1", 1, true),
            "secret PlayerSpot " .. key .. " leaves goal marker and HUD update intact")
    end

    -- Sibling goal path: a secret stop coordinate must not abort the update
    -- either; the goal marker/map hides cleanly until the plan is readable.
    local savedPlan = ns.SunkenTemple.lastPlan
    ns.SunkenTemple.lastPlan = { stops = {
        { npc = "Goal Secret", z = 1444, x = sentinel, y = 60 },
    } }
    type, issecretvalue = secretType, secretIs
    ns.Hud.Refresh()
    type, issecretvalue = realType, realIsSecret
    assert(hudText():find("Goal Secret - Stormwind City", 1, true)
        and not hudText():find("45.2", 1, true),
        "secret goal coordinate is dropped without aborting the HUD update")
    assert(area.shown == false, "map view hides when the goal coordinate is unreadable")
    ns.SunkenTemple.lastPlan = savedPlan
    ns.PlayerSpot = function() return { z = 1444, x = 30, y = 60 } end
    ns.Hud.Refresh()
    assert(area.shown and accentDot.shown and whiteDot.shown,
        "map and both markers return when goal and player spots are readable")

    -- Throwing getter: catch and treat the spot as nil.
    ns.PlayerSpot = function() error("PlayerSpot exploded") end
    ns.Hud.Refresh()
    assert(whiteDot.shown == false and playerGlow.shown == false
        and accentDot.shown and area.shown,
        "throwing PlayerSpot is treated as nil (marker hidden, goal still drawn)")

    -- Throwing issecretvalue: fail closed, reject the spot without aborting.
    local faultValue = {}
    local priorIsSecret = issecretvalue
    issecretvalue = function(v)
        if rawequal(v, faultValue) then error("issecretvalue exploded") end
        if priorIsSecret then return priorIsSecret(v) end
        return false
    end
    ns.PlayerSpot = function() return { z = 1444, x = faultValue, y = 60 } end
    ns.Hud.Refresh()
    issecretvalue = priorIsSecret
    assert(whiteDot.shown == false and playerGlow.shown == false
        and accentDot.shown and area.shown,
        "throwing issecretvalue fails closed (spot rejected, no abort)")

    -- NaN / non-number fields and an absent getter: invalid spot -> nil.
    for _, bad in ipairs({
        { z = 1444, x = 0 / 0, y = 60 },
        { z = 0 / 0, x = 30, y = 60 },
        { z = 1444, x = 30, y = 0 / 0 },
        { z = 1444, x = "30", y = 60 },
        { z = 1444, x = 30 },
    }) do
        ns.PlayerSpot = function() return bad end
        ns.Hud.Refresh()
        assert(whiteDot.shown == false and playerGlow.shown == false
            and accentDot.shown and area.shown,
            "NaN/non-number PlayerSpot is rejected as nil")
    end
    ns.PlayerSpot = nil
    ns.Hud.Refresh()
    assert(whiteDot.shown == false and accentDot.shown and area.shown,
        "absent PlayerSpot hides only the player marker")

    -- Recovery: the valid spot redraws the same marker position.
    ns.PlayerSpot = function() return { z = 1444, x = 30, y = 60 } end
    ns.Hud.Refresh()
    local recoveredPx, recoveredPy = spotPosition()
    assert(whiteDot.shown and playerGlow.shown and accentDot.shown and area.shown,
        "valid PlayerSpot restores the player marker after invalid spots")
    assert(near(recoveredPx, validPx) and near(recoveredPy, validPy),
        "recovered player marker returns to the same map position")
end

assert(mapBtn.qrPlate._vcolor and mapBtn.qrPlate._vcolor[1] > 0.055 + 0.22 * 0.20
    and mapBtn.qrPlate._vcolor[4] == 0.80,
    "expanded map button plate is accent-lit")
mapBtn.scripts.OnClick(mapBtn)
assert(hud._h == hCollapsed, "Map button collapses the HUD back")
assert(hud._point[1] == "TOP" and hud._point[5] == anchorBefore[4],
    "collapsed map keeps the TOP anchor (shrinks upwards from the bottom)")
assert(midRail._h == hCollapsed - 18 and math.abs(-botRail._point[5] - (hCollapsed - 9)) < 0.01
    and isRoundedTex(botRail), "collapsed HUD re-fits the rail's rounded bottom end")
assert(not area.shown, "inline map hidden when collapsed")
-- Panel button toggles the main panel via SunkenUI.Toggle (full panel only,
-- never map-only/minimized): same button opens, closes and reopens; clicks
-- after external open/close follow the real panel state; late-installed
-- Toggle is resolved at click time; partial/nil APIs stay safe.
local tipText
GameTooltip = {
    SetOwner = function() end,
    SetText = function(_, text) tipText = text end,
    Show = function() end,
    Hide = function() end,
    IsOwned = function() return true end,
}
panelBtn.scripts.OnEnter(panelBtn)
panelBtn.scripts.OnLeave(panelBtn)
GameTooltip = nil
assert(tipText == "Toggle the Dungeon Preflight panel",
    "Panel tooltip says Toggle (got " .. tostring(tipText) .. ")")
assert(not panelState.open and panelState.framesCreated == 0,
    "main panel starts closed and its frame is lazily unbuilt")
local panelHudHeight = hud._h
panelBtn.scripts.OnClick(panelBtn) -- 1st click: RED would only increment Open
assert(panelState.open and panelState.frame and panelState.frame.shown
    and panelState.toggles == 1 and panelState.opens == 1,
    "first HUD click opens the main panel via Toggle")
assert(panelState.framesCreated == 1, "first open lazily creates exactly one panel frame")
assert(hud._h == panelHudHeight and not area.shown,
    "panel toggle leaves the HUD inline map collapsed")
panelBtn.scripts.OnClick(panelBtn) -- 2nd click on the same button closes it
assert(not panelState.open and panelState.frame.shown == false
    and panelState.toggles == 2 and panelState.opens == 1,
    "second click on the same HUD button closes the panel without reopening it")
panelBtn.scripts.OnClick(panelBtn) -- reopen reuses the lazy frame
assert(panelState.open and panelState.frame.shown
    and panelState.toggles == 3 and panelState.opens == 2
    and panelState.framesCreated == 1,
    "third click reopens the panel on the existing lazy frame")
-- External close (ESC/close button calls Hide -> OnHide), then external open.
panelState.frame:Hide()
assert(not panelState.open, "external hide clears the panel open state")
panelOpen()
assert(panelState.open and panelState.frame.shown and panelState.opens == 3,
    "external open shows the main panel")
panelBtn.scripts.OnClick(panelBtn)
assert(not panelState.open and panelState.frame.shown == false
    and panelState.toggles == 4 and panelState.opens == 3,
    "HUD click closes a panel opened externally")
panelBtn.scripts.OnClick(panelBtn)
assert(panelState.open and panelState.frame.shown
    and panelState.toggles == 5 and panelState.opens == 4,
    "HUD click opens a panel closed externally")
panelBtn.scripts.OnClick(panelBtn)
assert(not panelState.open and panelState.toggles == 6,
    "HUD click closes the externally opened panel session again")
-- Late-bound facade: the HUD resolves ns.SunkenUI.Toggle at click time.
local savedToggle, savedOpen, savedIsOpen = ns.SunkenUI.Toggle, ns.SunkenUI.Open, ns.SunkenUI.IsOpen
local savedTempleOpen = ns.SunkenTemple.Open
local lateToggleCalls = 0
ns.SunkenUI.Toggle = function()
    lateToggleCalls = lateToggleCalls + 1
    savedToggle()
end
panelBtn.scripts.OnClick(panelBtn)
assert(lateToggleCalls == 1 and panelState.open,
    "HUD click uses a late-installed SunkenUI.Toggle")
ns.SunkenUI.Toggle = savedToggle
panelState.frame:Hide()
assert(not panelState.open, "panel closed externally before partial-API checks")
-- No Toggle: IsOpen + Close closes an open panel, IsOpen + Open opens a closed one.
ns.SunkenUI.Toggle = nil
local closeCalls = 0
ns.SunkenUI.Close = function()
    closeCalls = closeCalls + 1
    panelState.frame:Hide()
end
panelOpen()
local opensBeforeClose = panelState.opens
panelBtn.scripts.OnClick(panelBtn)
assert(closeCalls == 1 and not panelState.open and panelState.opens == opensBeforeClose,
    "without Toggle, an externally opened panel is closed through SunkenUI.Close")
panelBtn.scripts.OnClick(panelBtn)
assert(panelState.open and panelState.opens == opensBeforeClose + 1 and closeCalls == 1,
    "without Toggle, a closed panel opens through SunkenUI.Open")
panelBtn.scripts.OnClick(panelBtn)
assert(closeCalls == 2 and not panelState.open, "repeated click still toggles via IsOpen/Close")
ns.SunkenUI.Close = nil
ns.SunkenUI.IsOpen = nil
ns.SunkenUI.Toggle = nil
ns.SunkenTemple.Open = nil
local opensBeforeUiOpen = panelState.opens
panelBtn.scripts.OnClick(panelBtn)
assert(panelState.open and panelState.opens == opensBeforeUiOpen + 1,
    "without Toggle/IsOpen/SunkenTemple.Open, SunkenUI.Open still opens")
ns.SunkenUI.Open = nil
local opensBeforeFallback = panelState.opens
local okClick = pcall(panelBtn.scripts.OnClick, panelBtn)
assert(okClick and panelState.opens == opensBeforeFallback,
    "missing panel API functions are a safe no-op")
ns.SunkenTemple.Open = savedTempleOpen
ns.SunkenUI.Toggle, ns.SunkenUI.Open, ns.SunkenUI.IsOpen =
    savedToggle, savedOpen, savedIsOpen
panelOpen()
assert(panelState.open, "panel fixture reopens after partial-API checks")
panelBtn.scripts.OnClick(panelBtn)
assert(not panelState.open, "restored Toggle closes the panel")
print("ok   Map icon expands the zoomed inline map; Panel icon toggles the panel")

-- 6b. Secure quest-NPC marker: the Mark button is a SecureActionButtonTemplate
-- macro button that finds an UNSELECTED quest NPC by exact name at click time,
-- then marks it. No nameplate-token snapshot and no @target fallback: a failed
-- exact-name lookup must leave nothing marked. Tooltip discloses the target
-- change, duplicate-name ambiguity and combat behaviour; dynamic plan names
-- are sanitized before entering macrotext; secure state never changes during
-- combat and is queued for PLAYER_REGEN_ENABLED.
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
assert(mark.icon and mark.icon._spriteCell and mark.icon._spriteCell.cell == 1
    and mark.icon._spriteCell.rows == 4 and mark.icon._spriteCell.columns == 4,
    "Mark button requests the Star cell of the 4 x 4 raid-target sheet")
assert(mark.icon and mark.icon._texcoord and #mark.icon._texcoord == 4
    and near(mark.icon._texcoord[1], 0) and near(mark.icon._texcoord[2], 0.25)
    and near(mark.icon._texcoord[3], 0) and near(mark.icon._texcoord[4], 0.25),
    "Mark button sets the Star texcoord to the top-left 4x4 cell (0,0.25,0,0.25); "
    .. "the old (0,0.125,0,1) squashed the icon")
assert(#(mark._clicks or {}) >= 1, "Mark button registers secure clicks")

-- Slash aliases must come from Blizzard's real localized globals: the exact
-- target command is SLASH_TARGET_EXACT1 (verified in cached FrameXML strings),
-- not SLASH_TARGETEXACT1. Missing/invalid globals fail closed (no English
-- fallback), and valid UTF-8 localized aliases are accepted.
local function expectedMark(name, leftClick)
    local clear = assert(SLASH_CLEARTARGET1, "SLASH_CLEARTARGET1 stub")
    local exact = assert(SLASH_TARGET_EXACT1, "SLASH_TARGET_EXACT1 stub")
    local tm = assert(SLASH_TARGET_MARKER1, "SLASH_TARGET_MARKER1 stub")
    return clear .. " [nocombat]\n" .. exact .. " [nocombat] " .. name .. "\n"
        .. tm .. " [@target,exists,nocombat] " .. (leftClick and "!1" or "0")
end
local function markMacro1() return mark._attrs and mark._attrs.macrotext1 end
local function markMacro2() return mark._attrs and mark._attrs.macrotext2 end
local function assertSafeMarkMacro(m1, m2, name, label)
    local expected1, expected2 = expectedMark(name, true), expectedMark(name, false)
    assert(m1 == expected1, (label or "mark macro") .. ": left-click macro expected "
        .. string.format("%q", expected1) .. ", got " .. string.format("%q", tostring(m1)))
    assert(m2 == expected2, (label or "mark macro") .. ": right-click macro expected "
        .. string.format("%q", expected2) .. ", got " .. string.format("%q", tostring(m2)))
    assert(not m1:find("@nameplate", 1, true) and not m2:find("@nameplate", 1, true),
        "macrotext never snapshots a dynamic nameplate token")
    assert(not m1:find("[@target,exists] !1", 1, true)
        and not m2:find("[@target,exists] 0", 1, true),
        "no bare @target fallback: only @target,exists,nocombat after cleartarget+targetexact")
    local lines = {}
    for line in m1:gmatch("[^\n]+") do lines[#lines + 1] = line end
    assert(#lines == 3 and lines[1] == SLASH_CLEARTARGET1 .. " [nocombat]"
        and lines[2] == SLASH_TARGET_EXACT1 .. " [nocombat] " .. name
        and lines[3] == SLASH_TARGET_MARKER1 .. " [@target,exists,nocombat] !1",
        "macro order is cleartarget -> target exact -> target marker")
    assert(m1:find("[nocombat]", 1, true) and m1:find("[@target,exists,nocombat]", 1, true),
        "every step is gated by [nocombat] so a combat click is a no-op")
end

local savedPlanMark = ns.SunkenTemple.lastPlan
api.CurrentStop = function() return nil, "none" end
local function setNpc(npc)
    ns.SunkenTemple.lastPlan = { stops = {
        { npc = npc, z = 1444, x = 45.2, y = 71.1, actions = { "take X" } },
    } }
    ns.Hud.Refresh()
end
unitNames, plates, targetMarkers = { target = "Somebody" }, {}, {}
setNpc("Giver")
assert(mark.shown, "Mark button shows for a step with a valid NPC name")
assertSafeMarkMacro(markMacro1(), markMacro2(), "Giver", "unselected NPC")
assert(type(mark.tipText) == "string" and mark.tipText:find("Giver", 1, true),
    "tooltip names the quest NPC being tagged")
assert(mark.tipText:find("changes your target", 1, true),
    "tooltip discloses that clicking changes the player's target")
assert(mark.tipText:find("cleared", 1, true) and mark.tipText:find("nothing is marked", 1, true),
    "tooltip discloses that no exact-name match clears target and marks nothing")
assert(mark.tipText:find("cannot tell them apart", 1, true),
    "tooltip honestly discloses exact-name duplicates cannot be distinguished")
assert(not mark.tipText:find("nearest", 1, true),
    "tooltip makes no unverified nearest-match claim")
assert(mark.tipText:find("combat", 1, true), "tooltip discloses combat unavailability")

-- Unrelated current target + matching nameplate: macro must still use the
-- exact-name path (not the target, not the snapshot nameplate token).
unitNames = { target = "Somebody", nameplate2 = "Guard", nameplate5 = "Giver" }
plates = { { namePlateUnitToken = "nameplate2" }, { unitToken = "nameplate5" } }
setNpc("Giver")
assert(mark.shown, "Mark button still shown with unrelated target and matching nameplate")
assertSafeMarkMacro(markMacro1(), markMacro2(), "Giver", "unrelated target + nameplate")
unitNames = { target = "Giver" }
plates = {}
setNpc("Giver")
assertSafeMarkMacro(markMacro1(), markMacro2(), "Giver", "NPC already targeted")
assert(mark.tipText:find("changes your target", 1, true),
    "target-change disclosure remains even when the NPC is already targeted")

-- Read-only active highlight: a Star on the matching target or a nameplate
-- (unitToken / GetUnit / namePlateUnitToken) lights the button, never macro.
targetMarkers = { target = 1 }
setNpc("Giver")
assert(mark.qrPlate._vcolor and mark.qrPlate._vcolor[1] > 0.055 + 0.22 * 0.20,
    "Mark button plate is accent-lit when the NPC target already wears the Star")
targetMarkers = { nameplate7 = 1 }
unitNames = { nameplate7 = "Giver" }
plates = { { unitToken = "nameplate7" } }
setNpc("Giver")
assert(mark.qrPlate._vcolor and mark.qrPlate._vcolor[1] > 0.055 + 0.22 * 0.20,
    "nameplate star (unitToken) lights the button as a read-only highlight")
plates = { { GetUnit = function() return "nameplate8" end } }
unitNames = { nameplate8 = "Giver" }
targetMarkers = { nameplate8 = 1 }
setNpc("Giver")
assert(mark.qrPlate._vcolor and mark.qrPlate._vcolor[1] > 0.055 + 0.22 * 0.20,
    "nameplate star (GetUnit) lights the button as a read-only highlight")
assertSafeMarkMacro(markMacro1(), markMacro2(), "Giver", "highlight never changes macro")
targetMarkers, unitNames, plates = {}, {}, {}

-- Legitimate exact names (apostrophe, hyphen, period, comma, parentheses,
-- UTF-8) survive; surrounding spaces are trimmed. A trailing <title> suffix
-- is display-only and the secure macro targets the base name.
for _, case in ipairs({
    { "Kel'Thuzad", "Kel'Thuzad", "Kel'Thuzad" },
    { "Mr. Smite", "Mr. Smite", "Mr. Smite" },
    { "High-Inquisitor", "High-Inquisitor", "High-Inquisitor" },
    { "Giver, Elder (Retired)", "Giver, Elder (Retired)", "Giver, Elder (Retired)" },
    { "  Giver  ", "Giver", "Giver" },
    { "Thrall <Warchief>", "Thrall", "Thrall <Warchief>" },
    { "Brohann Caskbelly <Explorers' League>", "Brohann Caskbelly",
        "Brohann Caskbelly <Explorers' League>" },
    { "General Marcus Jonathan <High Commander of Stormwind Defense>",
        "General Marcus Jonathan", "General Marcus Jonathan <High Commander of Stormwind Defense>" },
}) do
    setNpc(case[1])
    assert(mark.shown, "legitimate name stays markable: " .. case[1])
    assertSafeMarkMacro(markMacro1(), markMacro2(), case[2], case[1])
    assert(mark.tipText:find(case[3], 1, true),
        "tooltip keeps the original display name: " .. case[3])
    if case[2] ~= case[3] then
        assert(not markMacro1():find("<", 1, true) and not markMacro1():find(">", 1, true),
            "title suffix is never injected into the target macro")
    end
end
setNpc("Ändré")
assert(mark.shown, "UTF-8 NPC name stays markable")
assertSafeMarkMacro(markMacro1(), markMacro2(), "Ändré", "UTF-8 name")

-- Malformed / injection / placeholder / oversized names hide the button and
-- clear macrotext; no untrusted bytes ever enter a macro.
for _, bad in ipairs({
    "Giver\n/cast Fireball",
    "Giver\r/tm",
    "Giver; /cast Fireball",
    "Giver [@target,exists] !1",
    "Giver|/tm",
    "/cast Fireball",
    "Giver  Two",
    "Giver\tTwo",
    "Giver%t",
    "Giver@target",
    "Giver\"",
    "",
    "stop",
    "quest stop",
    "Quest stop",
    "quest giver",
    "Unknown",
    string.rep("A", 129),
    string.rep("A", 161),
    "Thrall <Warchief",
    "Thrall Warchief>",
    "<Warchief>",
    "Thrall <>",
    "Thrall <A> <B>",
    "Thrall < Warchief >",
    "Thrall <Warchief> extra",
    "Thrall  <Warchief>",
    "Thrall<Warchief>",
    "Lady Dena Kennedy <?K>>",
}) do
    setNpc(bad)
    assert(not mark.shown, "unsafe/invalid NPC name hides Mark: " .. string.format("%q", bad))
    assert(markMacro1() == "" and markMacro2() == "",
        "unsafe/invalid NPC name clears macrotext: " .. string.format("%q", bad))
    assert(type(mark.tipText) == "string" and mark.tipText:find("No valid", 1, true),
        "invalid name gets the no-valid-NPC tooltip")
end
-- Non-string and absent NPC values are rejected, not coerced.
for _, bad in ipairs({ 42, true, {}, function() end }) do
    setNpc(bad)
    assert(not mark.shown and markMacro1() == "" and markMacro2() == "",
        "non-string NPC value is rejected without coercion")
end
setNpc(nil)
assert(not mark.shown and markMacro1() == "" and markMacro2() == "",
    "no NPC on the step hides Mark and clears macrotext (even with an unrelated target)")
unitNames = { target = "Somebody" }
setNpc("Giver")
assertSafeMarkMacro(markMacro1(), markMacro2(), "Giver", "restored after invalid names")

-- Trust boundary: only a plan stop's npc field is a targeting source. The
-- active-journey cur.title fallback (which can be a generic quest title or a
-- placeholder) is display-only and must never produce a target macro.
api.CurrentStop = function()
    return { index = 1, total = 1, map = 1444, title = "Second", x = 10, y = 20 }
end
ns.SunkenTemple.lastPlan = nil
ns.Hud.Refresh()
assert(hudText():find("Second", 1, true), "HUD still shows the facade title")
assert(not mark.shown and markMacro1() == "" and markMacro2() == "",
    "cur.title fallback is not a trusted targeting source")
api.CurrentStop = function() return nil, "none" end
setNpc("Giver")
assertSafeMarkMacro(markMacro1(), markMacro2(), "Giver", "plan stop source restored")
-- A real stop npc is used for an active journey too.
api.CurrentStop = function()
    return { index = 1, total = 1, map = 1444, title = "Giver", x = 0.45, y = 0.71 }
end
setNpc("Giver")
assert(mark.shown, "active journey with a plan stop npc stays markable")
assertSafeMarkMacro(markMacro1(), markMacro2(), "Giver", "active plan stop npc")
api.CurrentStop = function() return nil, "none" end
setNpc("Giver")
assertSafeMarkMacro(markMacro1(), markMacro2(), "Giver", "preview after active check")

-- Secret names fail closed: sanitizer consults issecretvalue first and a
-- throwing issecretvalue never aborts the refresh or leaks into macrotext.
local secretName = "SecretGiver"
local realType, realIsSecret = type, issecretvalue
issecretvalue = function(v)
    if v == secretName then return true end
    if realIsSecret then return realIsSecret(v) end
    return false
end
local okSecret = pcall(setNpc, secretName)
issecretvalue = realIsSecret
assert(okSecret, "secret NPC name is handled without aborting")
assert(not mark.shown and markMacro1() == "" and markMacro2() == "",
    "secret NPC name hides Mark and clears macrotext")
issecretvalue = function(v)
    if v == secretName then error("issecretvalue exploded") end
    if realIsSecret then return realIsSecret(v) end
    return false
end
local okThrow = pcall(setNpc, secretName)
issecretvalue = realIsSecret
assert(okThrow, "throwing issecretvalue does not abort the HUD refresh")
assert(not mark.shown and markMacro1() == "" and markMacro2() == "",
    "throwing issecretvalue fails closed for the NPC name")
setNpc("Giver")
assertSafeMarkMacro(markMacro1(), markMacro2(), "Giver", "restored after secret name")

-- Slash aliases: use Blizzard's real localized globals only. Missing or
-- malformed globals hide Mark and clear macrotext (no unverified English
-- fallback); UTF-8 localized aliases work; a wrong global name is ignored; a
-- too-long generated macro is rejected rather than truncating the NPC name.
local savedClear, savedExact, savedTm =
    SLASH_CLEARTARGET1, SLASH_TARGET_EXACT1, SLASH_TARGET_MARKER1
SLASH_TARGET_EXACT1 = nil
SLASH_TARGETEXACT1 = "/targetexact" -- wrong old global: must be ignored
setNpc("Giver")
assert(not mark.shown and markMacro1() == "" and markMacro2() == "",
    "missing SLASH_TARGET_EXACT1 hides Mark (wrong global name ignored; no fallback)")
assert(mark.tipText:find("slash command", 1, true), "missing slash alias is disclosed")
SLASH_TARGET_EXACT1 = "/targetexact"
SLASH_CLEARTARGET1 = nil
setNpc("Giver")
assert(not mark.shown and markMacro1() == "" and markMacro2() == "",
    "missing SLASH_CLEARTARGET1 hides Mark (no fallback)")
SLASH_CLEARTARGET1 = "/cleartarget"
SLASH_TARGET_MARKER1 = nil
setNpc("Giver")
assert(not mark.shown and markMacro1() == "" and markMacro2() == "",
    "missing SLASH_TARGET_MARKER1 hides Mark (no fallback)")
SLASH_TARGET_MARKER1 = "/tm"
for _, badSlash in ipairs({
    "/targetexact /cast Fireball",
    "/target\nexact",
    "/",
    "/targetexact[x]",
    "/targetexact%t",
    "/\195", -- truncated UTF-8 sequence
}) do
    SLASH_TARGET_EXACT1 = badSlash
    setNpc("Giver")
    assert(not mark.shown and markMacro1() == "" and markMacro2() == "",
        "malformed slash alias is rejected: " .. string.format("%q", badSlash))
end
SLASH_CLEARTARGET1 = "/viderla"
SLASH_TARGET_EXACT1 = "/cibleé"
SLASH_TARGET_MARKER1 = "/étoile"
setNpc("Giver")
assert(mark.shown, "valid UTF-8 localized slash aliases are accepted")
assertSafeMarkMacro(markMacro1(), markMacro2(), "Giver", "localized UTF-8 slash aliases")
-- Long valid aliases plus a long (but valid) 128-byte name exceed 255 bytes:
-- fail closed, never truncate the NPC name.
local longAlias = "/" .. string.rep("a", 63) -- 64 bytes, at the token cap
SLASH_CLEARTARGET1, SLASH_TARGET_EXACT1, SLASH_TARGET_MARKER1 =
    longAlias, longAlias, longAlias
setNpc(string.rep("A", 128))
assert(not mark.shown and markMacro1() == "" and markMacro2() == "",
    "overlong macro hides Mark instead of truncating the NPC name")
assert(mark.tipText:find("length", 1, true), "overlong macro is disclosed")
SLASH_CLEARTARGET1, SLASH_TARGET_EXACT1, SLASH_TARGET_MARKER1 =
    savedClear, savedExact, savedTm
SLASH_TARGETEXACT1 = nil
setNpc("Giver")
assertSafeMarkMacro(markMacro1(), markMacro2(), "Giver", "restored slash globals")

-- Test-side macro semantics interpreter (NOT a client proof: it encodes the
-- expected meaning of the generated lines so a reordering/fallback regression
-- fails even if the string still looks plausible). `units` are the exact-name
-- candidates; `@target` resolves to targetUnit.
local function simState(units)
    return { units = units or { npc1 = "Guard", npc2 = "Giver" }, targetUnit = nil,
        markers = {}, combat = false }
end
local function evalMacroConds(list, state)
    local unit = "target"
    for term in list:gmatch("[^,]+") do
        if term:sub(1, 1) == "@" then
            unit = term:sub(2)
        elseif term == "nocombat" then
            if state.combat then return false, unit end
        elseif term == "exists" then
            local exists = (unit == "target") and state.targetUnit ~= nil
                or (state.units[unit] ~= nil)
            if not exists then return false, unit end
        else
            return false, unit
        end
    end
    return true, unit
end
local function runMarkMacro(macro, state)
    for line in macro:gmatch("[^\n]+") do
        local cmd, rest = line:match("^(/[%a]+)%s*(.*)$")
        if cmd then
            local cond, args = rest:match("^(%b[])%s*(.*)$")
            if not cond then args = rest end
            local ok, unit = true, "target"
            if cond then ok, unit = evalMacroConds(cond:sub(2, -2), state) end
            if ok then
                if cmd == "/cleartarget" then
                    state.targetUnit = nil
                elseif cmd == "/targetexact" then
                    local match
                    for u, knownName in pairs(state.units) do
                        if knownName == args then match = u break end
                    end
                    state.targetUnit = match
                elseif cmd == "/tm" then
                    if state.targetUnit then
                        if args == "!1" then
                            state.markers[state.targetUnit] = 1
                        elseif args == "0" then
                            state.markers[state.targetUnit] = nil
                        end
                    end
                end
            end
        end
    end
    return state
end
do
    -- Unselected target: must switch to the exact NPC and mark only it.
    local st = simState()
    st.targetUnit = "npc1" -- unrelated unit the player had selected
    runMarkMacro(markMacro1(), st)
    assert(st.targetUnit == "npc2" and st.markers.npc2 == 1 and st.markers.npc1 == nil,
        "macro semantics: unselected NPC is selected then marked; previous target is untouched")
    -- No exact-name match: previous target is cleared and nothing is marked.
    st = simState({ npc1 = "Guard" })
    st.targetUnit = "npc1"
    runMarkMacro(markMacro1(), st)
    assert(st.targetUnit == nil and next(st.markers) == nil,
        "macro semantics: no exact-name match clears target and marks nothing (no wrong target)")
    -- Duplicate exact names cannot be distinguished: one same-named unit wins.
    st = simState({ npc1 = "Guard", npc2 = "Giver", npc3 = "Giver" })
    st.targetUnit = "npc1"
    runMarkMacro(markMacro1(), st)
    assert(st.targetUnit == "npc2" or st.targetUnit == "npc3",
        "macro semantics: duplicate exact names resolve to one same-named unit")
    assert(st.markers.npc1 == nil, "macro semantics: duplicate-name lookup never marks the prior target")
    -- Right-click clears the marker on the same exact NPC.
    st = simState()
    st.markers.npc2 = 1
    st.targetUnit = "npc1"
    runMarkMacro(markMacro2(), st)
    assert(st.targetUnit == "npc2" and st.markers.npc2 == nil and st.markers.npc1 == nil,
        "macro semantics: right-click selects the exact NPC and clears only its Star")
    -- Combat: every line is gated; prior target stays but is never marked.
    st = simState()
    st.targetUnit = "npc1"
    st.combat = true
    runMarkMacro(markMacro1(), st)
    assert(st.targetUnit == "npc1" and next(st.markers) == nil,
        "macro semantics: combat click is a complete no-op (no target change, no wrong mark)")
end

-- Combat: the HUD owns the secure Mark child, so the HUD frame and Mark are
-- protected while the HUD's FontStrings are NOT. Combat refresh must:
--  * update head/ETA/title/first/rest from the live model using ONLY
--    existing FontString SetText/SetTextColor inside the existing geometry;
--  * never Show/Hide/SetPoint/SetSize/SetAttribute protected widgets;
--  * keep marker macro/visibility untouched until regen, then regenerate;
--  * queue geometry (resize, map, hide) for PLAYER_REGEN_ENABLED.
assert(hud.IsProtected and hud:IsProtected() == true,
    "fake models upward propagation: HUD owning the secure Mark child is protected")
assert(mark.IsProtected and mark:IsProtected() == true, "Mark secure button is protected")
assert(headChild and not headChild.IsProtected(),
    "fake models wowlua: HUD FontString child is NOT protected")

local eventFrame
for _, f in ipairs(frames) do
    for _, ev in ipairs(f._events or {}) do
        if ev == "PLAYER_REGEN_ENABLED" then eventFrame = f end
    end
end
assert(eventFrame and type(eventFrame.scripts.OnEvent) == "function",
    "PLAYER_REGEN_ENABLED is registered to reapply queued HUD/Mark state")
local function assertNoProtected(label)
    assert(protectedCalls == 0, label .. ": expected no protected widget calls, got "
        .. tostring(protectedCalls) .. " (" .. table.concat(protectedMethods, ",") .. ")")
end
local function findMapArea()
    for _, c in ipairs(hud.children) do
        if c.kind == "Frame" and c._w == 274 and c._h == 170 then return c end
    end
end
local function isValidUtf8(s)
    local i = 1
    while i <= #s do
        local b = s:byte(i)
        local extra
        if b < 0x80 then extra = 0
        elseif b >= 0xC2 and b <= 0xDF then extra = 1
        elseif b >= 0xE0 and b <= 0xEF then extra = 2
        elseif b >= 0xF0 and b <= 0xF4 then extra = 3
        else return false end
        for k = 1, extra do
            local c = s:byte(i + k)
            if not c or c < 0x80 or c > 0xBF then return false end
        end
        i = i + extra + 1
    end
    return true
end
local combatMapBtn = findQr("Map")
assert(combatMapBtn, "Map button exists")
local savedGoal6b = goal
local function setCombatPlan(index, seconds, stopsOverride)
    local stops = stopsOverride or {
        { npc = "Giver", z = 1444, x = 45.2, y = 71.1, actions = { "take Alpha", "turn in Beta" } },
        { npc = "Second", z = 1444, x = 10, y = 20, actions = { "take Gamma", "turn in Delta" } },
    }
    ns.SunkenTemple.lastPlan = { stops = stops }
    local stop = stops[index]
    api.CurrentStop = function()
        return { index = index, total = #stops, map = 1444, title = stop.npc,
            x = stop.x / 100, y = stop.y / 100, stop = stop }
    end
    if seconds then
        goal = { owner = "DungeonPreflight", state = "route", seconds = seconds }
    else
        goal = nil
    end
    ns.Hud.Refresh()
end
unitNames, plates, targetMarkers = {}, {}, {}
setCombatPlan(1, 95.4)
local baseH = hud._h
local basePoint = hud._point and { unpack(hud._point) } or nil
local baseText = hudText()
assert(hud.shown and baseText:find("STEP 1/2", 1, true)
    and baseText:find("Giver", 1, true) and baseText:find("- Take Alpha", 1, true)
    and baseText:find("- Turn in Beta", 1, true) and baseText:find("ETA 1m 36s", 1, true),
    "baseline HUD shows step 1/2, actions and ETA")
protectedCalls, protectedMethods = 0, {}
inCombat = true
setCombatPlan(2, 45)
assertNoProtected("combat text refresh")
local combatText = hudText()
assert(combatText:find("STEP 2/2", 1, true), "combat header updates: " .. combatText)
assert(combatText:find("Second", 1, true) and not combatText:find("Giver", 1, true),
    "combat title updates to live stop")
assert(combatText:find("- Take Gamma", 1, true) and combatText:find("- Turn in Delta", 1, true)
    and not combatText:find("Alpha", 1, true) and not combatText:find("Beta", 1, true),
    "combat objectives update to live actions")
assert(combatText:find("ETA 45s", 1, true) and not combatText:find("ETA 1m 36s", 1, true),
    "combat ETA updates to live goal")
assert(hud._h == baseH, "combat text refresh does not resize the protected HUD")
assert(hud._point and basePoint and hud._point[1] == basePoint[1]
    and hud._point[5] == basePoint[5], "combat text refresh does not move the protected HUD")
assert(hud.shown, "combat text refresh does not hide/show the protected HUD")
assert(markMacro1() == expectedMark("Giver", true) and markMacro2() == expectedMark("Giver", false),
    "in combat the old marker macrotext stays (secure attributes cannot change)")
assert(mark.shown == true, "in combat the Mark button cannot be shown/hidden")
assert(mark.tipText:find("Second", 1, true) and mark.tipText:find("changes your target", 1, true),
    "tooltip reflects the new step NPC in combat")
-- Ticker in combat: text (ETA) keeps refreshing, halo pulse is skipped.
goal.seconds = 30
local liveTickerC
for i = #tickers, 1, -1 do
    if not tickers[i].canceled then liveTickerC = tickers[i] break end
end
assert(liveTickerC, "active ticker exists in combat")
liveTickerC.fn()
assertNoProtected("combat ticker refresh")
assert(hudText():find("ETA 30s", 1, true), "ticker updates ETA text during combat")
assert(hud._h == baseH and hud._point[5] == basePoint[5],
    "ticker text refresh keeps existing geometry in combat")
goal.seconds = 45
ns.Hud.Refresh()
-- Map expand clicked in combat queues; geometry/text-cap state waits for regen.
combatMapBtn.scripts.OnClick(combatMapBtn)
assertNoProtected("combat map expand click")
assert(hud._h == baseH, "map expand in combat leaves the protected HUD untouched")
local mapArea = findMapArea()
assert(not (mapArea and mapArea.shown), "inline map stays hidden until regen")
-- Combat ends: PLAYER_REGEN_ENABLED repaints geometry and marker attributes.
inCombat = false
eventFrame.scripts.OnEvent(eventFrame, "PLAYER_REGEN_ENABLED")
assertNoProtected("regen apply")
assert(markMacro1() == expectedMark("Second", true) and markMacro2() == expectedMark("Second", false),
    "PLAYER_REGEN_ENABLED applies the queued macro for the new NPC")
assert(hudText():find("STEP 2/2", 1, true) and hudText():find("Second", 1, true),
    "PLAYER_REGEN_ENABLED repaints the HUD text")
assert(hud.shown and mark.shown, "HUD and Mark are shown after regen")
assert(hud._h > baseH, "queued map expansion applies on PLAYER_REGEN_ENABLED")
mapArea = findMapArea()
assert(mapArea and mapArea.shown, "queued inline map is shown after regen")
-- Click map to collapse during combat: height unchanged until regen.
local expandedH = hud._h
protectedCalls, protectedMethods = 0, {}
inCombat = true
combatMapBtn.scripts.OnClick(combatMapBtn)
assertNoProtected("combat map collapse click")
assert(hud._h == expandedH, "map collapse in combat leaves the protected HUD untouched")
assert(mapArea.shown, "inline map stays open until regen")
inCombat = false
eventFrame.scripts.OnEvent(eventFrame, "PLAYER_REGEN_ENABLED")
assertNoProtected("regen collapse")
assert(hud._h == baseH and not mapArea.shown, "queued map collapse applies on PLAYER_REGEN_ENABLED")

-- Long UTF-8 text in combat is clipped/fitted inside the EXISTING line caps
-- without resizing, and truncation never splits a multi-byte character.
local longTitle = string.rep("\195\169", 40) -- é x 40 = 80 bytes
local longDetail = string.rep("\195\169", 60)
local longStops = {
    { npc = longTitle, z = 1444, x = 45.2, y = 71.1, actions = { "take A", longDetail } },
    { npc = string.rep("\195\188", 60), z = 1444, x = 10, y = 20,
        actions = { string.rep("\195\169", 80), string.rep("\195\188", 80) } },
}
setCombatPlan(1, nil, longStops)
local longH = hud._h
protectedCalls, protectedMethods = 0, {}
inCombat = true
setCombatPlan(2, nil, longStops)
assertNoProtected("combat long Unicode refresh")
local longText = hudText()
assert(hud._h == longH, "long Unicode combat text does not resize the HUD")
assert(longText:find("STEP 2/2", 1, true), "long Unicode fixture updated header")
assert(longText:find("...", 1, true), "long Unicode text is ellipsized to existing caps")
assert(isValidUtf8(longText), "long Unicode clipping never produces invalid UTF-8")
assert(not longText:find(string.rep("\195\188", 60), 1, true),
    "oversized title is clipped to existing geometry, not printed whole")
assert(not longText:find("Giver", 1, true) and not longText:find("Take A", 1, true),
    "long Unicode combat refresh replaces stale text")
inCombat = false
setCombatPlan(1, 45)
assert(hud._h > 0 and hud.shown, "restored out of combat after Unicode check")

-- Planning/unknown and no-model states in combat: no stale step/action/ETA;
-- normal layout would hide, so visible FontStrings are cleared in place and
-- the protected Hide is queued for regen.
protectedCalls, protectedMethods = 0, {}
inCombat = true
ns.SunkenTemple.lastPlan = nil
ns.SunkenTemple.pricing = { phase = "before", stops = 1, mode = "estimate", done = 0, total = 1 }
api.CurrentStop = function() return nil, "none" end
ns.Hud.Refresh()
assertNoProtected("combat planning refresh")
local planningText = hudText()
assert(planningText:find("Planning route...", 1, true) and planningText:find("ETA -", 1, true),
    "planning state stays visible and current in combat")
assert(not planningText:find("STEP 2/2", 1, true) and not planningText:find("Second", 1, true)
    and not planningText:find("Take Gamma", 1, true),
    "planning combat text clears stale step/action")
ns.SunkenTemple.pricing = nil
goal = nil
ns.Hud.Refresh()
assertNoProtected("combat no-model clear")
assert(hud.shown, "HUD cannot be hidden in combat")
assert(hudText() == "", "no-model combat refresh clears visible text instead of leaving stale data: "
    .. hudText())
assert(hud.shown == true, "protected HUD hide is queued in combat")
inCombat = false
eventFrame.scripts.OnEvent(eventFrame, "PLAYER_REGEN_ENABLED")
assertNoProtected("regen hide")
assert(not hud.shown, "queued HUD hide applies on PLAYER_REGEN_ENABLED")

-- Marker no-combat state and regeneration: missing NPC queues hide/clear.
api.CurrentStop = function() return nil, "none" end
setNpc("Giver")
assert(hud.shown and mark.shown and markMacro1() == expectedMark("Giver", true),
    "HUD and Mark restore out of combat")
protectedCalls, protectedMethods = 0, {}
inCombat = true
setNpc(nil)
assertNoProtected("combat no-NPC mark queue")
assert(mark.shown and markMacro1() == expectedMark("Giver", true),
    "no-NPC queue stays gated during combat")
assert(mark.tipText:find("No valid", 1, true), "missing-NPC tooltip updates in combat")
inCombat = false
eventFrame.scripts.OnEvent(eventFrame, "PLAYER_REGEN_ENABLED")
assertNoProtected("regen hide mark")
assert(not mark.shown and markMacro1() == "" and markMacro2() == "",
    "PLAYER_REGEN_ENABLED applies the queued Mark hide and macro clear")
unitNames, plates, targetMarkers = {}, {}, {}
goal = savedGoal6b
api.CurrentStop = function() return nil, "none" end
ns.SunkenTemple.lastPlan = savedPlanMark
ns.Hud.Refresh()
assert(hud.shown, "HUD returns with the restored plan")
print("ok   Mark button builds the exact-name secure macro (unselected-NPC targeting; live client unverified)")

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
assert(topRail._point[2] == hud and midRail._point[2] == hud and botRail._point[2] == hud
    and topRail._point[5] == 0 and math.abs(-botRail._point[5] - (hud._h - 9)) < 0.01
    and isRoundedTex(topRail) and isRoundedTex(botRail),
    "rounded rail stays clipped and frame-relative while the HUD is moved")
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
