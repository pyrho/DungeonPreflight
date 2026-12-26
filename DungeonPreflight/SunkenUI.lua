local addonName, ns = ...

local Sunken = ns.SunkenTemple
if not Sunken then return end

-- Panel presentation only: the planner decides the route, this frame
-- renders the last computed plan. Normal actions stay buttons, not slash
-- commands. When EllesmereUI is present the panel registers with its
-- documented Skinning API (Shell/Panel/Button/Font primitives, live accent
-- and font), so it follows the player's own EUI theme. Without EUI (or with
-- third-party skinning off for DungeonPreflight) it falls back to a flat dark
-- style in the EUI accent colour, re-read on every render.

local skin -- captured EllesmereUI skinning table S, or nil

-- Media/ ships inside the addon folder next to the toc; build paths from the
-- loaded addon folder name so a renamed install folder still resolves them.
local ADDON_TEXTURE_DIR = "Interface\\AddOns\\" .. tostring(addonName) .. "\\Media\\"

local C = {
    muted = "dcd9e6",
    dim = "9c96ab",
    faint = "6e6980",
    done = "8cc47a",
    warn = "e8ae5c",
    danger = "e8796c",
    text = "ffffff",
}

-- The panel is self-styled now: the Nightglass accent token is the mockup's
-- #6FDCF0 and no longer follows EllesmereUI (only the HUD stays EUI-styled).
local MOCKUP_ACCENT = { 111 / 255, 220 / 255, 240 / 255 } -- #6FDCF0
local FALLBACK_PANEL = { 0.094, 0.110, 0.145, 0.97 }

local function accent()
    return MOCKUP_ACCENT[1], MOCKUP_ACCENT[2], MOCKUP_ACCENT[3]
end

local function accentHex()
    local r, g, b = accent()
    local function byte(v)
        local n = math.floor(v * 255 + 0.5)
        if n < 0 then n = 0 elseif n > 255 then n = 255 end
        return string.format("%02x", n)
    end
    return byte(r) .. byte(g) .. byte(b)
end

local function panelColor()
    return FALLBACK_PANEL[1], FALLBACK_PANEL[2], FALLBACK_PANEL[3], FALLBACK_PANEL[4]
end

local function fmtTime(seconds)
    if ns.fmtTime then return ns.fmtTime(seconds) end
    if type(seconds) ~= "number" then return "?" end
    local m = math.floor(seconds / 60)
    return string.format("%dm%02ds", m, math.floor(seconds - m * 60 + 0.5))
end

local function zoneName(z)
    if ns.ZoneName then
        local ok, name = pcall(ns.ZoneName, z)
        if ok and type(name) == "string" and name ~= "" then return name end
    end
    return "Zone " .. tostring(z)
end

local function esc(text)
    return tostring(text or ""):gsub("|", "/")
end

local function dungeonName()
    local name
    if Sunken.DungeonName then
        local ok, value = pcall(Sunken.DungeonName)
        if ok and type(value) == "string" and value ~= "" then name = value end
    end
    if not name and type(Sunken.currentDungeon) == "string" and Sunken.currentDungeon ~= "" then
        name = Sunken.currentDungeon
    end
    return name
end

-- Open DungeonJournal (ExehnTV ForeverDungeonJournal). Prefer its own
-- ToggleJournal only while the journal is closed, so the player's show logic
-- runs; fall back to the journal frame's Show.
local function openDungeonJournal()
    local djFrame = _G.ForeverDungeonJournalFrame
    if type(djFrame) == "table" and type(djFrame.IsShown) == "function" then
        local okShown, shown = pcall(djFrame.IsShown, djFrame)
        if okShown and shown then return true end
    end
    local fdj = _G.ForeverDungeonJournal_NS
    if type(fdj) == "table" and type(fdj.ToggleJournal) == "function" then
        local ok = pcall(fdj.ToggleJournal)
        if ok then return true end
    end
    if type(_G.ForeverDungeonJournal_Toggle) == "function" then
        local ok = pcall(_G.ForeverDungeonJournal_Toggle)
        if ok then return true end
    end
    if type(djFrame) == "table" and type(djFrame.Show) == "function" then
        local ok = pcall(djFrame.Show, djFrame)
        if ok then return true end
    end
    return false
end

local function secureCount(value)
    if type(value) ~= "number" then return 0 end
    if type(issecretvalue) == "function" and issecretvalue(value) then return 0 end
    return value
end

local frame, title, subtitle, listScroll, listHolder, mapScroll, mapHolder
local hairline, dividerTex
local minBar, maximizeBtn, minimizeBtn
local loaderFrame, loaderText
local loaderActive, loaderAngle = false, 0
local liveDot, liveLabel, mapProjectFn, liveTicker, minimapButton
local mapCanvas, mapCanvasTitle, mapCanvasCaption
local djButton, tryInjectDJButton, closeButton
local flatButtons = {}
local isOpen = false
local listPool, mapPool = {}, {}

local function hidePool(pool)
    for _, obj in ipairs(pool) do
        if obj.Hide then obj:Hide() end
    end
end

-- The panel no longer asks EllesmereUI for fonts/colours: U.paintText sets the
-- Inter face and the exact palette colour itself. Keep this as a no-op so the
-- remaining call sites stay harmless.
local function skinFont(fs, size, r, g, b)
end

-- "rrggbb" -> numeric r, g, b.
-- Helpers shared by render() live on one table so Lua 5.1's 60-upvalue
-- limit for the big render closure is not blown by new module locals.
local U = {}
U.panelColor = panelColor
U.logoPath = ADDON_TEXTURE_DIR .. "Logo"
-- Anti-aliased white disc baked by dev/tools/make_textures.py; every round
-- badge/chip/dot is this texture tinted with SetVertexColor, so edges stay
-- smooth instead of the client's low-res portrait alpha mask.
U.discPath = ADDON_TEXTURE_DIR .. "df-disc"
U.glowPath = ADDON_TEXTURE_DIR .. "df-glow"
U.cornerPath = ADDON_TEXTURE_DIR .. "df-corner"
U.shellPath = ADDON_TEXTURE_DIR .. "df-shell"
U.mapVigPath = ADDON_TEXTURE_DIR .. "df-mapvig"
U.youPath = ADDON_TEXTURE_DIR .. "df-you"
U.ringPath = ADDON_TEXTURE_DIR .. "df-ring"
U.haloPath = ADDON_TEXTURE_DIR .. "df-halo"
U.flamePath = ADDON_TEXTURE_DIR .. "df-flame"
U.motifAPath = ADDON_TEXTURE_DIR .. "df-motif-a"
U.motifBPath = ADDON_TEXTURE_DIR .. "df-motif-b"
U.dotPath = ADDON_TEXTURE_DIR .. "df-dot"
-- Mockup geometry (CSS px == game UI px at the 960x560 shell).
U.GEO = {
    W = 960, H = 560, HDR = 74,
    listX = 16, listY = 74, listW = 374, listH = 440,
    divX = 397, divY = 80, divH = 430,
    mapX = 412, mapY = 76, mapW = 536, mapH = 338, mapScrollH = 438,
    footerY = 520, footerH = 40,
}
-- Shell background colour at a y offset (the baked df-shell gradient stops),
-- used to tint the rounded map-corner cut-outs.
U.shellTint = function(y)
    local t = (y or 0) / 559
    local stops = { { 0, 24, 28, 37 }, { 0.46, 17, 20, 28 }, { 1, 10, 12, 18 } }
    local a, b = stops[1], stops[2]
    if t >= 0.46 then a, b = stops[2], stops[3] end
    local u = (t - a[1]) / (b[1] - a[1])
    if u < 0 then u = 0 elseif u > 1 then u = 1 end
    return (a[2] + (b[2] - a[2]) * u) / 255,
        (a[3] + (b[3] - a[3]) * u) / 255,
        (a[4] + (b[4] - a[4]) * u) / 255
end
-- Inter (OFL) faces shipped in Media/Fonts: the mockup's clean sans with a
-- semibold/medium/regular ladder. Skinning still sets the colour above it.
U.fonts = {
    regular = ADDON_TEXTURE_DIR .. "Fonts\\Inter-Regular.ttf",
    medium = ADDON_TEXTURE_DIR .. "Fonts\\Inter-Medium.ttf",
    semibold = ADDON_TEXTURE_DIR .. "Fonts\\Inter-SemiBold.ttf",
}
-- Face, tracked spacing and the soft 1,-1 drop shadow (false = no shadow,
-- number = shadow alpha).
U.face = function(fs, weight, size, spacing, shadow)
    if not fs then return end
    local path = U.fonts[weight or "regular"]
    if path and fs.SetFont then
        pcall(fs.SetFont, fs, path, size or 11, "")
    end
    if fs.SetShadowOffset then
        if shadow == false then
            pcall(fs.SetShadowColor, fs, 0, 0, 0, 0)
        else
            pcall(fs.SetShadowOffset, fs, 1, -1)
            pcall(fs.SetShadowColor, fs, 0, 0, 0, shadow or 0.55)
        end
    end
end
-- Each render borrows by role, parent and creation order. Objects retain their
-- parent, so never reuse a map region as a list region or across draw layers.
U.renderObjects, U.renderUsed = {}, {}
U.acquire = function(key, create, layer, sublevel)
    local group = U.renderObjects[key]
    if not group then group = {}; U.renderObjects[key] = group end
    local index = (U.renderUsed[key] or 0) + 1
    U.renderUsed[key] = index
    local obj = group[index]
    local reused = obj ~= nil
    if not obj then
        obj = create()
        group[index] = obj
    else
        if obj.ClearAllPoints then obj:ClearAllPoints() end
        if obj.SetAlpha then obj:SetAlpha(1) end
        if obj.Show then obj:Show() end
        -- Fallback disc strips raise a default-role texture to OVERLAY/3;
        -- restore the layer/sublevel this pool slot was created for.
        if layer and obj.SetDrawLayer then
            pcall(obj.SetDrawLayer, obj, layer, sublevel or 0)
        end
    end
    return obj, reused
end
U.texture = function(parent, layer, sublevel, role)
    local key = tostring(parent) .. ":texture:" .. tostring(layer) .. ":" .. tostring(sublevel) .. ":" .. tostring(role or "default")
    local tex, reused = U.acquire(key, function() return parent:CreateTexture(nil, layer, nil, sublevel) end, layer, sublevel)
    -- Map artwork and line segments have separate roles so only icon textures
    -- need their cropped coordinates reset when reused.
    if role == "icon" then
        if tex.SetTexCoord then pcall(tex.SetTexCoord, tex, 0, 1, 0, 1) end
        if tex.SetVertexColor then pcall(tex.SetVertexColor, tex, 1, 1, 1, 1) end
    end
    -- Rotated line segments and axis-aligned ring bars share the default
    -- OVERLAY role; clear rotation before a reused texture is positioned.
    if reused and tex.SetRotation then pcall(tex.SetRotation, tex, 0) end
    tex.qrHighlight = nil
    return tex
end
-- A pooled texture that will carry only a SetGradient: it needs a base
-- colour (white) first, otherwise the engine has no quad to shade and the
-- gradient never draws (nor does the real client draw a texture-less region).
U.gradTex = function(parent, layer, sublevel, role)
    local t = U.texture(parent, layer, sublevel, role)
    if t.SetColorTexture then t:SetColorTexture(1, 1, 1, 1) end
    return t
end
U.fontString = function(parent)
    local fs = U.acquire(tostring(parent) .. ":font", function()
        return parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    end)
    fs._qrChip = nil
    if fs.SetWidth then fs:SetWidth(0) end
    if fs.SetJustifyH then fs:SetJustifyH("LEFT") end
    if fs.SetDrawLayer then pcall(fs.SetDrawLayer, fs, "OVERLAY", 0) end
    return fs
end
U.button = function(parent, role)
    local button = U.acquire(tostring(parent) .. ":button:" .. role, function()
        return CreateFrame("Button", nil, parent)
    end)
    if button.SetScript then
        button:SetScript("OnEnter", nil)
        button:SetScript("OnLeave", nil)
        button:SetScript("OnClick", nil)
    end
    return button
end
U.EMPTY_TITLE = "no dungeon selected"
U.hexRGB = function(hex)
    if type(hex) == "string" and #hex >= 6 then
        local r = tonumber(hex:sub(1, 2), 16)
        local g = tonumber(hex:sub(3, 4), 16)
        local b = tonumber(hex:sub(5, 6), 16)
        if r and g and b then return r / 255, g / 255, b / 255 end
    end
    return 1, 1, 1
end

-- Nightglass palette (kept on U so render() borrows no new upvalues).
U.GLASS = {
    ink = "06222a",
    chipAccentText = "e6fbff",
    chipNeutralText = "d2d6e0",
    chipGoodText = "c4e8b6",
    chipFaintText = "938da4",
    cardTop = { 0.141, 0.157, 0.220 },
    cardBot = { 0.078, 0.090, 0.125 },
    cardMuted = { 0.102, 0.114, 0.157 },
    edge = { 1, 1, 1, 0.07 },
}
-- Per-render structural facts (read by the UI tests; never used in game logic).
U.stats = {}

-- Rounded (9-slice) or flat plate through ns.Round. get(i) pulls a pooled
-- texture from U.texture under this surface's own role key.
U.surface = function(parent, pool, layer, sublevel, role, x, y, w, h, corner, r, g, b, a, made)
    local function get(i)
        local tex = U.texture(parent, layer or "BACKGROUND", sublevel or 0, role .. ":" .. tostring(i))
        tex.qrSurface = role
        pool[#pool + 1] = tex
        if made then made[#made + 1] = tex end
        return tex
    end
    if ns.Round and ns.Round.Rect then
        return ns.Round.Rect(parent, get, x, y, w, h, corner, r, g, b, a)
    end
    local tex = get(1)
    tex:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    tex:SetSize(w, h)
    tex:SetColorTexture(r, g, b, a or 1)
    return "flat"
end

-- Texture:SetGradient when the client has it (CreateColor ColorMixins), flat
-- first-stop colour otherwise. Call contract: stop 1 is the TOP for VERTICAL
-- (or LEFT for HORIZONTAL), stop 2 the BOTTOM/RIGHT. The engine puts the
-- minimum colour at the bottom/left, so VERTICAL swaps the two stops here.
U.gradient = function(tex, dir, r1, g1, b1, a1, r2, g2, b2, a2)
    if not tex then return end
    a1 = a1 or 1
    a2 = a2 or 1
    if tex.SetGradient then
        local c1r, c1g, c1b, c1a, c2r, c2g, c2b, c2a = r1, g1, b1, a1, r2, g2, b2, a2
        if dir == "VERTICAL" then
            c1r, c1g, c1b, c1a, c2r, c2g, c2b, c2a = r2, g2, b2, a2, r1, g1, b1, a1
        end
        if type(CreateColor) == "function" then
            local ok = pcall(tex.SetGradient, tex, dir,
                CreateColor(c1r, c1g, c1b, c1a), CreateColor(c2r, c2g, c2b, c2a))
            if ok then return end
        end
        local ok = pcall(tex.SetGradient, tex, dir, c1r, c1g, c1b, c1a, c2r, c2g, c2b, c2a)
        if ok then return end
    end
    tex:SetColorTexture(r1, g1, b1, a1)
end

-- Rounded 9-slice whose body carries a vertical two-stop gradient (mockup
-- CSS linear-gradient(180deg, ...)): the top row keeps the top colour, the
-- bottom row the bottom colour, and the three middle slices are white-tinted
-- vertices with a real gradient between the two stops.
U.surfaceGrad = function(parent, pool, layer, sublevel, role, x, y, w, h, corner,
    tr, tg, tb, ta, br, bg, bb, ba, made)
    local slices = {}
    local function get(i)
        local tex = U.texture(parent, layer or "BACKGROUND", sublevel or 0, role .. ":" .. tostring(i))
        tex.qrSurface = role
        pool[#pool + 1] = tex
        if made then made[#made + 1] = tex end
        slices[i] = tex
        return tex
    end
    if ns.Round and ns.Round.Rect then
        local mode = ns.Round.Rect(parent, get, x, y, w, h, corner, tr, tg, tb, ta)
        if mode == "round" then
            for i = 4, 6 do
                local t = slices[i]
                if t then
                    if t.SetVertexColor then pcall(t.SetVertexColor, t, 1, 1, 1, 1) end
                    U.gradient(t, "VERTICAL", tr, tg, tb, ta, br, bg, bb, ba)
                end
            end
            for i = 7, 9 do
                local t = slices[i]
                if t and t.SetVertexColor then pcall(t.SetVertexColor, t, br, bg, bb, ba) end
            end
            return mode
        end
    end
    local tex = get(1)
    tex:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    tex:SetSize(w, h)
    tex:SetColorTexture(1, 1, 1, 1)
    U.gradient(tex, "VERTICAL", tr, tg, tb, ta, br, bg, bb, ba)
    return "flat"
end

-- df-disc filled with a vertical gradient (mockup .med.cur / .pbadge.cur).
U.discGrad = function(parent, pool, layer, sub, role, cx, cy, d,
    tr, tg, tb, ta, br, bg, bb, ba)
    local tex = U.disc(parent, pool, layer, sub, role, cx, cy, d, 1, 1, 1, 1)
    if tex then U.gradient(tex, "VERTICAL", tr, tg, tb, ta, br, bg, bb, ba) end
    return tex
end

-- 1px-ish rounded OUTLINE (df-ring.tga 9-slice): the ring sits on top of a
-- fill without tinting the interior (a solid ring-coloured plate behind a
-- translucent fill doubled every button/card brightness). Hides its slices
-- when the texture or the rounded style is unavailable.
U.ring = function(parent, pool, layer, sublevel, role, x, y, w, h, corner, r, g, b, a)
    local function get(i)
        local tex = U.texture(parent, layer or "BACKGROUND", sublevel or 0,
            role .. ":ring:" .. tostring(i))
        tex.qrSurface = role
        pool[#pool + 1] = tex
        return tex
    end
    if ns.Round and ns.Round.RectTex then
        local mode = ns.Round.RectTex(U.ringPath, parent, get, x, y, w, h, corner, r, g, b, a)
        if mode == "round" then return mode end
    end
    for _, t in ipairs(pool) do
        if t.qrSurface == role and t.Hide then t:Hide() end
    end
    return nil
end

-- Small tinted df-disc circle centred on (cx, cy) in the parent's TOPLEFT
-- space (chips' dots, the meta pin, etc.).
U.disc = function(parent, pool, layer, sub, role, cx, cy, d, r, g, b, a)
    local tex = U.texture(parent, layer or "ARTWORK", sub or 0, role or "dot")
    tex:SetPoint("CENTER", parent, "TOPLEFT", cx, -cy)
    tex:SetSize(d, d)
    local ok, res = false, false
    if tex.SetTexture then ok, res = pcall(tex.SetTexture, tex, U.discPath) end
    if ok and res ~= false then
        if tex.SetVertexColor then pcall(tex.SetVertexColor, tex, r, g, b, a or 1) end
    else
        tex:SetColorTexture(r, g, b, a or 1)
    end
    if pool then pool[#pool + 1] = tex end
    return tex
end

-- Soft radial glow (df-glow, tinted) in the parent's TOPLEFT space.
U.glow = function(parent, pool, layer, sub, role, x, y, w, h, r, g, b, a)
    local tex = U.texture(parent, layer or "BACKGROUND", sub or 0, role or "glow")
    tex:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    tex:SetSize(w, h)
    local ok, res = false, false
    if tex.SetTexture then ok, res = pcall(tex.SetTexture, tex, U.glowPath) end
    if ok and res ~= false then
        if tex.SetVertexColor then pcall(tex.SetVertexColor, tex, r, g, b, a or 1) end
        tex._qrVertexColor = true
    else
        tex:SetColorTexture(r, g, b, (a or 1) * 0.25)
    end
    if pool then pool[#pool + 1] = tex end
    return tex
end

U.measure = function(fs, text)
    if fs and fs.GetStringWidth then
        local ok, sw = pcall(fs.GetStringWidth, fs)
        if ok and type(sw) == "number" and sw > 0 then return sw end
    end
    return #tostring(text or "") * 6 + 2
end

-- Write a FontString's text in an explicit palette colour. Inline |cff codes
-- multiply by the FontString's own vertex colour, which EUI's skin primitive
-- or a template can tint (that is what greyed the NEXT cards); setting the
-- colour directly keeps the palette true in game. EUI's S.Font also takes a
-- colour, so the same numbers go to skinFont.
-- WoW FontStrings have no letter-spacing control (SetSpacing is LINE spacing),
-- so CSS tracking is emulated with hair spaces (U+200A, ~0.08em) between
-- glyphs: spacing .7-1.99 -> one hair, >= 2 -> three.
U.tracked = function(text, spacing)
    if type(text) ~= "string" or #text < 2 or not spacing or spacing < 0.7 then return text end
    local n = spacing >= 2.0 and 3 or 1
    local gap = string.rep("\226\128\138", n)
    local out, i, len = {}, 1, #text
    while i <= len do
        local b = string.byte(text, i)
        local step = 1
        if b >= 240 then step = 4 elseif b >= 224 then step = 3
        elseif b >= 192 then step = 2 end
        out[#out + 1] = string.sub(text, i, i + step - 1)
        i = i + step
    end
    return table.concat(out, gap)
end
U.paintText = function(fs, text, hex, size, weight, spacing, shadow)
    if not fs then return end
    local r, g, b = U.hexRGB(hex or C.text)
    fs:SetText(U.tracked(text, spacing))
    skinFont(fs, size or 11, r, g, b)
    pcall(function()
        if fs.SetTextColor then fs:SetTextColor(r, g, b, 1)
        elseif fs.SetVertexColor then fs:SetVertexColor(r, g, b, 1) end
    end)
    U.face(fs, weight, size, spacing, shadow)
    -- CSS line-height 1.4-1.45: base line box is ~1.16*size, so add 0.27*size.
    if fs.SetSpacing then pcall(fs.SetSpacing, fs, (size or 11) * 0.27) end
    return r, g, b
end

local function darken(r, g, b, f)
    return r * f, g * f, b * f
end

-- Shared button builder. style: "primary" (accent fill, dark label),
-- "outline" (dark plate, accent label), "quiet" (subtle plate), "danger"
-- (red-tinted plate) or nil (plain plate). The plate is a BACKGROUND
-- texture at sublevel 2, above any EUI skin background and below the
-- OVERLAY label. noRegister keeps transient buttons (the empty-state CTA
-- rebuilt on every render) out of the persistent list.
local function flatButton(parent, label, point, relPoint, rx, ry, w, h, onClick, alignLeft, style, noRegister)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h)
    b:SetPoint(point, parent, relPoint, rx, ry)
    b.qrText = label
    b._qrStyle = style
    local r, g, bl = accent()
    -- The plates must exist before skinning and be handed to EUI as kept
    -- regions: EUI's restrip fades every direct texture on a skinned button
    -- it does not know about, which erased the accent fill in game (black
    -- label on the skin's dark fill for Go pickups / the empty-state CTA).
    local plates = {}
    local plateKind
    local ringPlates, fillPlates = {}, {}
    local function mkGet(dest, sublevel)
        return function(i)
            local tex = dest[i]
            if not tex then
                tex = b:CreateTexture(nil, "BACKGROUND", nil, sublevel)
                dest[i] = tex
                plates[#plates + 1] = tex
            end
            return tex
        end
    end
    local ringGet = mkGet(ringPlates, 2)   -- ring above the fill
    local fillGet = mkGet(fillPlates, 1)
    -- Mockup .btn: 1px ring (inset box-shadow) around a translucent wash of
    -- the button colour over the dark footer.
    local function ringColors(hover, dim)
        local a = dim and 0.38 or 1
        if style == "primary" then
            return r, g, bl, (hover and 0.80 or 0.62) * a
        elseif style == "outline" then
            return r, g, bl, (hover and 0.66 or 0.45) * a
        elseif style == "quiet" then
            return 1, 1, 1, (hover and 0.16 or 0.09) * a
        elseif style == "danger" then
            return 232 / 255, 121 / 255, 108 / 255, (hover and 0.60 or 0.42) * a
        end
        return 1, 1, 1, 0.09 * a
    end
    -- .btn fills straight from the mockup CSS: pure translucent colours over
    -- the footer band; primary is a vertical accent gradient .30 -> .16
    -- (hover .42 -> .24). Disabled = opacity .38.
    local function colors(hover, dim)
        local a = dim and 0.38 or 1
        if style == "primary" then
            local top = (hover and 0.42 or 0.30) * a
            local bot = (hover and 0.24 or 0.16) * a
            return r, g, bl, top, r, g, bl, bot, true
        elseif style == "outline" then
            local al = (hover and 0.13 or 0.07) * a
            return r, g, bl, al, r, g, bl, al, false
        elseif style == "quiet" then
            local al = (hover and 0.11 or 0.06) * a
            return 1, 1, 1, al, 1, 1, 1, al, false
        elseif style == "danger" then
            local al = (hover and 0.16 or 0.10) * a
            return 232 / 255, 121 / 255, 108 / 255, al,
                232 / 255, 121 / 255, 108 / 255, al, false
        end
        local al = 0.06 * a
        return 1, 1, 1, al, 1, 1, 1, al, false
    end
    local glowTex
    if style == "primary" then
        glowTex = b:CreateTexture(nil, "BACKGROUND", nil, 0)
        b._qrGlow = glowTex
        if glowTex.SetTexture then pcall(glowTex.SetTexture, glowTex, U.glowPath) end
        glowTex:SetPoint("TOPLEFT", b, "TOPLEFT", -14, 14)
        glowTex:SetSize(w + 28, h + 28)
    end
    local function paintFill(tr, tg, tb, ta, br, bg, bb, ba, grad)
        if plateKind == "round" then
            for i, t in ipairs(fillPlates) do
                if t then
                    if grad and i >= 4 and i <= 6 then
                        if t.SetVertexColor then pcall(t.SetVertexColor, t, 1, 1, 1, 1) end
                        U.gradient(t, "VERTICAL", tr, tg, tb, ta, br, bg, bb, ba)
                    elseif grad and i >= 7 then
                        if t.SetVertexColor then pcall(t.SetVertexColor, t, br, bg, bb, ba) end
                    else
                        if t.SetVertexColor then pcall(t.SetVertexColor, t, tr, tg, tb, ta) end
                    end
                end
            end
        else
            local fT = fillPlates[1]
            if fT then
                if grad then
                    fT:SetColorTexture(1, 1, 1, 1)
                    U.gradient(fT, "VERTICAL", tr, tg, tb, ta, br, bg, bb, ba)
                else
                    fT:SetColorTexture(tr, tg, tb, ta)
                end
            end
        end
    end
    local function paintRing(rr, rg, rb, ra)
        local mode = nil
        if ns.Round and ns.Round.RectTex then
            mode = ns.Round.RectTex(U.ringPath, b, ringGet, 0, 0, w, h, 7, rr, rg, rb, ra)
        end
        if mode ~= "round" then
            for _, t in ipairs(ringPlates) do
                if t.Hide then t:Hide() end
            end
        end
    end
    local function paint(hover)
        local dim = b._qrDisabled and true or false
        local rr, rg, rb, ra = ringColors(hover, dim)
        local tr, tg, tb, ta, br, bg, bb, ba, grad = colors(hover, dim)
        if not plateKind then
            paintRing(rr, rg, rb, ra)
            if ns.Round and ns.Round.Rect then
                local mode = ns.Round.Rect(b, fillGet, 0, 0, w, h, 7, tr, tg, tb, ta)
                plateKind = mode or "flat"
            else
                local fT = fillGet(1)
                fT:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
                fT:SetSize(w, h)
                fT:SetColorTexture(tr, tg, tb, ta)
                plateKind = "flat"
            end
        else
            paintRing(rr, rg, rb, ra)
        end
        paintFill(tr, tg, tb, ta, br, bg, bb, ba, grad)
        if glowTex then
            local ga = (hover and 0.30 or 0.22) * (dim and 0.4 or 1)
            if glowTex.SetVertexColor then pcall(glowTex.SetVertexColor, glowTex, r, g, bl, ga) end
        end
    end
    b._qrPaint = paint
    paint(false)
    local bg = ringPlates[1]
    b.qrPlate = bg
    b._qrPlate = bg
    b._qrPlates = plates
    for i = 2, #plates do b["qrPlate" .. i] = plates[i] end
    -- Self-styled buttons (no EUI skinning): the plates are our own regions
    -- at BACKGROUND 0/2 and nothing restrips them.
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if alignLeft then
        fs:SetPoint("LEFT", b, "LEFT", 8, 0)
    else
        fs:SetPoint("CENTER", b, "CENTER", 0, 0)
    end
    fs:SetText(label)
    skinFont(fs, 12)
    U.face(fs, "semibold", 11.5, 0.2, 0.45)
    local tr, tg, tb = 0.94, 0.94, 0.96
    if style == "primary" then
        tr, tg, tb = 0.96, 0.96, 0.97
    elseif style == "outline" then
        tr, tg, tb = r, g, bl
    elseif style == "danger" then
        tr, tg, tb = 0.96, 0.70, 0.62
    end
    pcall(fs.SetTextColor, fs, tr, tg, tb, 1)
    b._qrLabel = fs
    b:SetScript("OnEnter", function() if not b._qrDisabled then paint(true) end end)
    b:SetScript("OnLeave", function() paint(false) end)
    b:SetScript("OnClick", function()
        if b._qrDisabled then return end
        onClick()
    end)
    if not noRegister then flatButtons[#flatButtons + 1] = b end
    return b
end
U.flatButton = flatButton
U.accent = accent
-- Clear-then-SetPoint for pooled font strings: a pooled FontString that served
-- another role this session can carry a stale anchor, and WoW keeps points
-- with different names (LEFT vs TOPLEFT), which distorts the text box.
U.place = function(obj, point, rel, relPoint, x, y)
    if not obj then return end
    if obj.ClearAllPoints then pcall(obj.ClearAllPoints, obj) end
    obj:SetPoint(point, rel, relPoint, x, y)
end

U.openJournal = function()
    if openDungeonJournal() then
        isOpen = false
        if frame then frame:Hide() end
    elseif ns.Print then
        ns.Print("Dungeon Preflight: Dungeon Journal is not available; open it with /dj.")
    end
end

U.setButtonEnabled = function(b, on)
    if not b then return end
    b._qrDisabled = not on
    if b._qrPaint then b._qrPaint(false) end
end

-- 24px icon button for the window chrome (minimize / maximize / close):
-- drawn glyph bars, no font glyph, idle plate 0.05/0.65 with an accent-lit
-- hover, the same recipe the HUD header uses.
-- .wbtn of the mockup: 26x26 radius 7, white .045 plate with a 1px white .08
-- ring and a 12px #c9c6d4 glyph.
local function iconButton(parent, kind, point, relPoint, rx, ry, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(26, 26)
    b:SetPoint(point, parent, relPoint, rx, ry)
    b.qrText = kind
    local r, g, bl = accent()
    local plates = {}
    local ringPlates, fillPlates = {}, {}
    local plateKind
    local function mkGet(dest, sublevel)
        return function(i)
            local t = dest[i]
            if not t then
                t = b:CreateTexture(nil, "BACKGROUND", nil, sublevel)
                dest[i] = t
                plates[#plates + 1] = t
            end
            return t
        end
    end
    local ringGet, fillGet = mkGet(ringPlates, 2), mkGet(fillPlates, 1)
    local function plate(hover)
        local rr, rg, rb, ra
        local fr, fg, fb, fa
        if hover then
            rr, rg, rb, ra = r, g, bl, 0.55
            fr, fg, fb, fa = 0.10 + r * 0.16, 0.11 + g * 0.16, 0.13 + bl * 0.16, 0.96
        else
            rr, rg, rb, ra = 1, 1, 1, 0.08
            fr, fg, fb, fa = 0.105, 0.114, 0.134, 0.92
        end
        if not plateKind then
            if ns.Round and ns.Round.RectTex then
                ns.Round.RectTex(U.ringPath, b, ringGet, 0, 0, 26, 26, 7, rr, rg, rb, ra)
            end
            if ns.Round and ns.Round.Rect then
                plateKind = ns.Round.Rect(b, fillGet, 0, 0, 26, 26, 7, fr, fg, fb, fa) or "flat"
            else
                local f = fillGet(1)
                f:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
                f:SetSize(26, 26)
                f:SetColorTexture(fr, fg, fb, fa)
                plateKind = "flat"
            end
        else
            if ns.Round and ns.Round.RectTex then
                ns.Round.RectTex(U.ringPath, b, ringGet, 0, 0, 26, 26, 7, rr, rg, rb, ra)
            end
            if plateKind == "round" then
                for _, t in ipairs(fillPlates) do
                    if t and t.SetVertexColor then pcall(t.SetVertexColor, t, fr, fg, fb, fa) end
                end
            else
                if fillPlates[1] then fillPlates[1]:SetColorTexture(fr, fg, fb, fa) end
            end
        end
    end
    plate(false)
    plate(false)
    local function bar(w, h, ang, ox, oy)
        local t = b:CreateTexture(nil, "OVERLAY")
        t:SetSize(w, h)
        t:SetPoint("CENTER", b, "CENTER", ox or 0, oy or 0)
        if ang and t.SetRotation then pcall(t.SetRotation, t, ang) end
        t:SetColorTexture(0.788, 0.776, 0.831, 1)
    end
    if kind == "close" then
        bar(11, 1.5, 0.785398, 0, 0)
        bar(11, 1.5, -0.785398, 0, 0)
    elseif kind == "minimize" then
        bar(10, 1.5, 0, 0, 0)
    elseif kind == "maximize" then
        bar(10, 1, 0, 0, 4.5)
        bar(10, 1, 0, 0, -4.5)
        bar(1, 10, 0, -4.5, 0)
        bar(1, 10, 0, 4.5, 0)
    end
    b:SetScript("OnEnter", function() plate(true) end)
    b:SetScript("OnLeave", function() plate(false) end)
    b:SetScript("OnClick", onClick)
    return b
end

local scrollThumbUpdaters = {}
local function makeScroll(parent, x, y, width, height, showBar)
    local scroll = CreateFrame("ScrollFrame", nil, parent, "ScrollFrameTemplate")
    local viewH = height or 404
    scroll:SetSize(width, viewH)
    scroll:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -(y or 74))
    local inner = CreateFrame("Frame", nil, scroll)
    inner:SetWidth(width)
    inner:SetHeight(10)
    scroll:SetScrollChild(inner)
    -- Custom slim scrollbar in the theme accent; the template's stock
    -- wooden one is hidden (its mechanics stay disabled with it hidden,
    -- wheel/drag below drive scrolling).
    local stockBar = scroll.ScrollBar
    if not stockBar and scroll.GetName then
        local nm = scroll:GetName()
        if nm then stockBar = _G[nm .. "ScrollBar"] end
    end
    if stockBar and stockBar.Hide then stockBar:Hide() end
    if showBar ~= false then
    local ar, ag, ab = accent()
    -- Mockup .list-thumb: 3px accent-gradient pill at right:2, top 6, no track.
    local thumb = CreateFrame("Button", nil, scroll)
    thumb:SetWidth(3)
    thumb:SetHeight(40)
    local thumbTex = thumb:CreateTexture(nil, "ARTWORK")
    thumbTex:SetAllPoints(thumb)
    thumbTex:SetColorTexture(1, 1, 1, 1)
    U.gradient(thumbTex, "VERTICAL", ar, ag, ab, 0.55, ar, ag, ab, 0.12)
    local thumbH = 40
    local THUMB_INSET = 6
    local thumbTopOff = THUMB_INSET
    U.listThumb = thumb
    local function scrollRangeOf()
        if scroll.GetVerticalScrollRange then
            local ok, r = pcall(scroll.GetVerticalScrollRange, scroll)
            if ok and type(r) == "number" and r > 0 then return r end
        end
        if scroll.GetScrollRange then
            local ok, r = pcall(scroll.GetScrollRange, scroll)
            if ok and type(r) == "number" and r > 0 then return r end
        end
        return 0
    end
    local function updateThumb()
        local range = scrollRangeOf()
        local v = 0
        if scroll.GetVerticalScroll then
            local ok, cur = pcall(scroll.GetVerticalScroll, scroll)
            if ok and type(cur) == "number" then v = cur end
        end
        if range > 0 then
            -- Mockup .list-thumb is a fixed 120px pill: cap the proportional
            -- height at 120 so the thumb matches (and still shrinks for
            -- very long lists).
            thumbH = math.min(120, math.max(24, math.floor(viewH * viewH / (viewH + range))))
            thumb:Show()
        else
            thumbH = viewH
            thumb:Hide()
        end
        -- The thumb lives inside a 6px top inset; its travel is the same
        -- inset-adjusted distance the drag handler uses, so the bottom edge
        -- lands exactly on the list bottom (viewH) instead of past it.
        local travel = math.max(0, viewH - THUMB_INSET - thumbH)
        local off = 0
        if range > 0 and travel > 0 then
            off = math.floor(v / range * travel)
        end
        thumbTopOff = THUMB_INSET + off
        thumb:SetSize(3, thumbH)
        if thumb.ClearAllPoints then thumb:ClearAllPoints() end
        local tw = type(width) == "number" and width or 374
        thumb:SetPoint("TOPLEFT", scroll, "TOPLEFT", tw - 5, -thumbTopOff)
    end
    local function thumbScale(self)
        if self and self.GetEffectiveScale then
            local okS, s = pcall(self.GetEffectiveScale, self)
            if okS and type(s) == "number" and s > 0 then return s end
        end
        return 1
    end
    thumb:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" then return end
        self._qrDrag = true
        -- Delta drag: remember the scroll offset and the pointer position at
        -- mouse-down, then apply only the pointer movement. updateThumb floors
        -- the drawn thumb offset, so deriving scroll from the drawn thumb
        -- snapped content by up to one thumb pixel on a stationary re-grab.
        self._qrDragPx = nil
        if scroll.GetTop and GetCursorPosition then
            local top = scroll:GetTop()
            local _, cy = GetCursorPosition()
            if type(top) == "number" and type(cy) == "number" then
                self._qrDragPx = top - cy / thumbScale(self)
            end
        end
        self:SetScript("OnUpdate", function()
            if not (scroll.GetTop and scroll.GetBottom and GetCursorPosition) then return end
            local top, bottom = scroll:GetTop(), scroll:GetBottom()
            if type(top) ~= "number" or type(bottom) ~= "number" or top <= bottom then return end
            local _, cy = GetCursorPosition()
            if type(cy) ~= "number" then return end
            local px = top - cy / thumbScale(self)
            local startPx = self._qrDragPx or px
            self._qrDragPx = px
            local range = scrollRangeOf()
            if type(range) ~= "number" or range <= 0 then return end
            -- Same inset-adjusted travel as updateThumb: 6px top inset, and
            -- the thumb's bottom stops at the list bottom.
            local travel = (top - bottom) - THUMB_INSET - thumbH
            if travel <= 0 then return end
            local delta = px - startPx
            if delta == 0 then return end
            -- Apply the pointer delta to the CURRENT scroll offset, not a
            -- value cached at mouse-down: a render during the hold (e.g.
            -- pricing progress) resets the list to 0, and a cached base
            -- would jump the content back by the old offset on the next px.
            local curV = nil
            if scroll.GetVerticalScroll then
                local okV, cur = pcall(scroll.GetVerticalScroll, scroll)
                if okV and type(cur) == "number" then curV = cur end
            end
            if curV == nil then
                curV = self._qrDragV or 0
            end
            local vNew = curV + (delta / travel) * range
            if vNew < 0 then vNew = 0 elseif vNew > range then vNew = range end
            self._qrDragV = vNew
            scroll:SetVerticalScroll(vNew)
            updateThumb()
        end)
    end)
    thumb:SetScript("OnMouseUp", function(self)
        self._qrDrag = nil
        self:SetScript("OnUpdate", nil)
    end)
    scroll:SetScript("OnVerticalScroll", function() updateThumb() end)
    scroll:SetScript("OnScrollRangeChanged", function() updateThumb() end)
    scrollThumbUpdaters[#scrollThumbUpdaters + 1] = updateThumb
    updateThumb()
    end
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local v = (self.GetVerticalScroll and self:GetVerticalScroll()) or 0
        self:SetVerticalScroll(math.max(0, v - (delta or 0) * 30))
    end)
    return scroll, inner
end

-- C_Map helpers, all guarded: the continent map and zone rects come from
-- the client API documented for Forever 1.60.1 (71542).
local function cmap()
    local m = _G.C_Map
    if type(m) == "table" then return m end
    return nil
end

local function mapInfo(mapID)
    local m = cmap()
    if not m or type(m.GetMapInfo) ~= "function" or type(mapID) ~= "number" then return nil end
    local ok, info = pcall(m.GetMapInfo, mapID)
    if ok and type(info) == "table" then return info end
    return nil
end

local function ancestors(mapID)
    local chain, seen = {}, {}
    local cur = mapID
    while type(cur) == "number" and cur ~= 0 and not seen[cur] do
        seen[cur] = true
        chain[#chain + 1] = cur
        local info = mapInfo(cur)
        cur = info and info.parentMapID or nil
    end
    return chain
end

local function continentOf(mapID)
    local chain = ancestors(mapID)
    if #chain == 0 then return nil end
    local worldType
    if Enum and Enum.UIMapType and type(Enum.UIMapType.World) == "number" then
        worldType = Enum.UIMapType.World
    end
    local found
    for i = 1, #chain do
        local info = mapInfo(chain[i])
        if worldType ~= nil then
            if info and info.mapType ~= worldType then found = chain[i] end
        else
            found = chain[i]
        end
    end
    if worldType == nil and #chain >= 3 then
        return chain[#chain - 1]
    end
    return found or chain[1]
end

local function topOf(mapID)
    local chain = ancestors(mapID)
    if #chain == 0 then return nil end
    if Enum and Enum.UIMapType and type(Enum.UIMapType.World) == "number" then
        for i = #chain, 1, -1 do
            local info = mapInfo(chain[i])
            if info and info.mapType == Enum.UIMapType.World then return chain[i] end
        end
    end
    return chain[#chain]
end

local function rectOnContinent(mapID, continentID)
    local m = cmap()
    if not m or type(m.GetMapRectOnMap) ~= "function" then return nil end
    local ok, minX, maxX, minY, maxY = pcall(m.GetMapRectOnMap, mapID, continentID)
    if not ok then return nil end
    if type(minX) ~= "number" or type(maxX) ~= "number"
        or type(minY) ~= "number" or type(maxY) ~= "number" then return nil end
    if maxX <= minX or maxY <= minY then return nil end
    return minX, maxX, minY, maxY
end

local PLOT_X, PLOT_Y = 0, 0
local CANVAS_W = 536
local curCanvasH = 320
local mapZoom, mapPanX, mapPanY = 1, 0.5, 0.5
local mapViewDungeon
local curPlotW, curPlotH, curArtW, curArtH = 536, 338, 0, 0
local curBaseArtW, curBaseArtH = 0, 0

local function artLayer(mapID)
    local m = cmap()
    if not m or type(m.GetMapArtLayers) ~= "function"
        or type(m.GetMapArtLayerTextures) ~= "function" then return nil end
    local ok, layers = pcall(m.GetMapArtLayers, mapID)
    if not ok or type(layers) ~= "table" then return nil end
    local layer = layers[1]
    if type(layer) ~= "table" then return nil end
    local lw, lh, tw, th = layer.layerWidth, layer.layerHeight, layer.tileWidth, layer.tileHeight
    if type(lw) ~= "number" or type(lh) ~= "number" or type(tw) ~= "number" or type(th) ~= "number" then
        return nil
    end
    if lw <= 0 or lh <= 0 or tw <= 0 or th <= 0 then return nil end
    local okT, textures = pcall(m.GetMapArtLayerTextures, mapID, 1)
    if not okT or type(textures) ~= "table" then return nil end
    local cols = math.ceil(lw / tw)
    local rows = math.ceil(lh / th)
    if cols * rows > 128 or cols * rows < 1 then return nil end
    for i = 1, cols * rows do
        if not textures[i] or textures[i] == 0 then return nil end
    end
    return layer, textures, cols, rows
end

-- Tiles one map's art layer into the canvas, the same contract Blizzard's
-- own map canvas uses. Returns the plotted art rect, or nil when the art
-- cannot be loaded (caller falls back to schematic positions).
local function drawMapArt(mapID, plotW, plotH, zoom, panX, panY)
    local layer, textures, cols, rows = artLayer(mapID)
    if not layer then return nil end
    local lw, lh, tw, th = layer.layerWidth, layer.layerHeight, layer.tileWidth, layer.tileHeight
    -- object-fit: cover — the art always fills the 536x338 card (a 'contain'
    -- fit letterboxed dark gutters down both sides).
    local scale = math.max(plotW / lw, plotH / lh) * (zoom or 1)
    local artW, artH = lw * scale, lh * scale
    local left = PLOT_X + plotW / 2 - (panX or 0.5) * artW
    local top = PLOT_Y + plotH / 2 - (panY or 0.5) * artH
    local visL, visT, visR, visB = PLOT_X, PLOT_Y, PLOT_X + plotW, PLOT_Y + plotH
    local created = {}
    for row = 1, rows do
        for col = 1, cols do
            local i = (row - 1) * cols + col
            local x = (col - 1) * tw
            local y = (row - 1) * th
            local w = math.min(tw, lw - x)
            local h = math.min(th, lh - y)
            local tileLeft, tileTop = left + x * scale, top + y * scale
            local cl = math.max(visL, tileLeft)
            local ct = math.max(visT, tileTop)
            local cr = math.min(visR, tileLeft + w * scale)
            local cb = math.min(visB, tileTop + h * scale)
            if cr > cl and cb > ct then
                local tex = U.texture(mapCanvas, "ARTWORK")
                tex:SetPoint("TOPLEFT", mapCanvas, "TOPLEFT", cl, -ct)
                tex:SetSize(cr - cl, cb - ct)
                if tex.SetTexCoord then
                    tex:SetTexCoord((cl - tileLeft) / (scale * tw), (cr - tileLeft) / (scale * tw),
                        (ct - tileTop) / (scale * th), (cb - tileTop) / (scale * th))
                end
                local okSet, res
                if tex.SetTexture then okSet, res = pcall(tex.SetTexture, tex, textures[i]) end
                if not okSet or res == false then
                    if tex.Hide then tex:Hide() end
                    for _, t in ipairs(created) do t:Hide() end
                    return nil
                end
                tex:Show()
                created[#created + 1] = tex
                mapPool[#mapPool + 1] = tex
            end
        end
    end
    return { left = left, top = top, w = artW, h = artH }
end

local function clampMapPan()
    local aw = (curBaseArtW and curBaseArtW > 0) and curBaseArtW * mapZoom or curArtW
    local ah = (curBaseArtH and curBaseArtH > 0) and curBaseArtH * mapZoom or curArtH
    if aw and aw > curPlotW then
        local hx = (curPlotW / 2) / aw
        if mapPanX < hx then mapPanX = hx elseif mapPanX > 1 - hx then mapPanX = 1 - hx end
    else
        mapPanX = 0.5
    end
    if ah and ah > curPlotH then
        local hy = (curPlotH / 2) / ah
        if mapPanY < hy then mapPanY = hy elseif mapPanY > 1 - hy then mapPanY = 1 - hy end
    else
        mapPanY = 0.5
    end
end

local function overlayTex(parent, sublevel, role)
    local tex = U.texture(parent, "OVERLAY", nil, role)
    if tex.SetDrawLayer then pcall(tex.SetDrawLayer, tex, "OVERLAY", sublevel) end
    return tex
end

-- One solid straight piece between two points: a stretched, rotated colour
-- texture (rotation is counter-clockwise in WoW's y-up frame space, hence
-- the negated dy). Offline fakes without Texture:SetRotation fall back to
-- overlapping squares, which still reads as a solid band.
local function solidSeg(x1, y1, x2, y2, thickness, sublevel, r, g, b, a, register)
    local dx, dy = x2 - x1, y2 - y1
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist < 0.5 then return end
    local tex = overlayTex(mapCanvas, sublevel)
    if tex.SetRotation then
        tex:SetSize(dist + 1.5, thickness)
        tex:SetPoint("CENTER", mapCanvas, "TOPLEFT", (x1 + x2) / 2, -(y1 + y2) / 2)
        tex:SetColorTexture(r, g, b, a)
        pcall(tex.SetRotation, tex, math.atan2(-dy, dx))
        register(tex)
    else
        if tex.Hide then tex:Hide() end
        local half = (thickness + 1) / 2
        local steps = math.max(1, math.ceil(dist))
        for i = 0, steps do
            local t = i / steps
            local sq = overlayTex(mapCanvas, sublevel)
            sq:SetSize(thickness + 1, thickness + 1)
            sq:SetPoint("TOPLEFT", mapCanvas, "TOPLEFT",
                x1 + dx * t - half, -(y1 + dy * t - half))
            sq:SetColorTexture(r, g, b, a)
            register(sq)
        end
    end
end

-- The bowed route curve: the same quadratic bezier shape as before
-- (control point pushed off the midpoint by 16% of the distance, at most
-- 48px), sampled into short rotated segments that share their endpoints, so
-- it reads as one continuous line instead of a dotted chain. Optional
-- dash/gap pixel lengths turn it into a dashed (vehicle) or dotted (portal)
-- stroke; pieces stay short so the curve still bends.
U.drawCurve = function(x1, y1, x2, y2, thickness, sublevel, r, g, b, a, register, dash, gap)
    local dx, dy = x2 - x1, y2 - y1
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist < 2 then return end
    local nx, ny = -dy / dist, dx / dist
    local bend = math.min(48, dist * 0.16)
    local cx, cy = (x1 + x2) / 2 + nx * bend, (y1 + y2) / 2 + ny * bend
    local steps = math.max(2, math.ceil(dist / 6))
    local pts = {}
    for i = 0, steps do
        local t = i / steps
        local u = 1 - t
        local x = u * u * x1 + 2 * u * t * cx + t * t * x2
        local y = u * u * y1 + 2 * u * t * cy + t * t * y2
        pts[#pts + 1] = { x, y }
    end
    if not dash or dash <= 0 then
        for i = 2, #pts do
            solidSeg(pts[i - 1][1], pts[i - 1][2], pts[i][1], pts[i][2],
                thickness, sublevel, r, g, b, a, register)
        end
        return
    end
    local period = dash + (gap or dash)
    local travelled = 0
    for i = 2, #pts do
        local ax, ay = pts[i - 1][1], pts[i - 1][2]
        local bx, by = pts[i][1], pts[i][2]
        local segLen = math.sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay))
        if segLen > 0.01 then
            local s = 0
            while s < segLen - 0.01 do
                local phase = (travelled + s) % period
                if phase < dash then
                    local take = math.min(dash - phase, segLen - s)
                    local t0, t1 = s / segLen, (s + take) / segLen
                    solidSeg(ax + (bx - ax) * t0, ay + (by - ay) * t0,
                        ax + (bx - ax) * t1, ay + (by - ay) * t1,
                        thickness, sublevel, r, g, b, a, register)
                    s = s + take
                else
                    s = s + math.min(period - phase, segLen - s)
                end
            end
            travelled = travelled + segLen
        end
    end
end

U.connector = function(x1, y1, x2, y2, r, g, b, a)
    -- Dark under-stroke so the accent line reads over bright map art.
    U.drawCurve(x1, y1, x2, y2, 6, 4, 0.012, 0.018, 0.03, 0.5,
        function(tex) mapPool[#mapPool + 1] = tex end)
    U.drawCurve(x1, y1, x2, y2, 2, 5, r, g, b, a,
        function(tex) mapPool[#mapPool + 1] = tex end)
end

-- Round pins on the map: a colour texture cut to a circle by a portrait alpha
-- mask (the same mask the list discs use). Without mask support the texture
-- stays a square, which still reads.
U.circleMask = function(parent, tex)
    if tex._qrCircleMasked then return true end
    if parent.CreateMaskTexture and tex.AddMaskTexture then
        local okM, mask = pcall(parent.CreateMaskTexture, parent)
        if okM and mask then
            if mask.SetAllPoints then pcall(mask.SetAllPoints, mask, tex) end
            if mask.SetTexture then
                pcall(mask.SetTexture, mask,
                    "Interface\\CharacterFrame\\TempPortraitAlphaMask",
                    "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            end
            local okA = pcall(tex.AddMaskTexture, tex, mask)
            if okA == true then tex._qrCircleMasked = true; return true end
        end
    end
    if tex.SetMask then
        local okS = pcall(tex.SetMask, tex, "Interface\\CharacterFrame\\TempPortraitAlphaMask")
        if okS == true then tex._qrCircleMasked = true; return true end
    end
    return false
end

U.plotDisc = function(px, py, size, r, g, b, a, sublevel)
    local tex = overlayTex(mapCanvas, sublevel or 6, "disc")
    tex:SetSize(size, size)
    tex:SetPoint("CENTER", mapCanvas, "TOPLEFT", px, -py)
    local drawn = false
    if tex.SetTexture then
        local okT, resT = pcall(tex.SetTexture, tex, U.discPath)
        drawn = okT and resT ~= false
    end
    if drawn then
        if tex.SetVertexColor then pcall(tex.SetVertexColor, tex, r, g, b, a) end
        tex._qrVertexColor = true
    else
        tex:SetColorTexture(r, g, b, a)
        U.circleMask(mapCanvas, tex)
    end
    mapPool[#mapPool + 1] = tex
    return tex
end

-- A route stop (.pbadge): 26px disc — live: accent fill with accent-ink
-- numeral, 40px halo ring + white .5 ring; other: 24px #0b0e14 fill inside a
-- white .22 ring and a 3px dark outer ring, #f0eef7 numeral.
-- The live badge's .halo: 1.5px accent ring (df-halo annulus) drawn 40px.
U.plotHalo = function(px, py, d, r, g, b, a, sub)
    local tex = U.texture(mapCanvas, "ARTWORK", sub or 5, "badgehalo")
    local ok, res = false, false
    if tex.SetTexture then ok, res = pcall(tex.SetTexture, tex, U.haloPath) end
    if not ok or res == false then
        if tex.Hide then tex:Hide() end
        mapPool[#mapPool + 1] = tex
        return nil
    end
    if tex.ClearAllPoints then tex:ClearAllPoints() end
    tex:SetPoint("CENTER", mapCanvas, "TOPLEFT", px, -py)
    tex:SetSize(d, d)
    if tex.SetVertexColor then pcall(tex.SetVertexColor, tex, r, g, b, a or 1) end
    if tex.Show then tex:Show() end
    mapPool[#mapPool + 1] = tex
    return tex
end

U.plotBadge = function(px, py, label, accR, accG, accB, isCurrent)
    if isCurrent then
        -- .pbadge.cur: gradient disc + 1px white .5 ring + .halo (1.5px accent
        -- .55 ring at inset -7 with an 18px accent glow)
        local haloGlow = U.glow(mapCanvas, mapPool, "ARTWORK", 4, "haloglow",
            px - 23, py - 23, 46, 46, accR, accG, accB, 0.55)
        U.halos = U.halos or {}
        U.halos[#U.halos + 1] = haloGlow
        U.plotHalo(px, py, 40, accR, accG, accB, 0.55, 5)
        U.plotDisc(px, py, 28, 1, 1, 1, 0.50, 5)
        local g = U.plotDisc(px, py, 26, 1, 1, 1, 1, 6)
        if g then U.gradient(g, "VERTICAL", 156 / 255, 235 / 255, 247 / 255, 1,
            87 / 255, 199 / 255, 219 / 255, 1) end
    else
        -- .pbadge.dim: #0e1118 inside a 1px white .14 ring and a soft dark rim
        U.plotDisc(px, py, 32, 0, 0, 0, 0.50, 5)
        U.plotDisc(px, py, 26, 1, 1, 1, 0.14, 5)
        U.plotDisc(px, py, 24, 14 / 255, 17 / 255, 24 / 255, 1, 6)
    end
    local fs = U.fontString(mapCanvas)
    U.place(fs, "CENTER", mapCanvas, "TOPLEFT", px, -py)
    if fs.SetDrawLayer then pcall(fs.SetDrawLayer, fs, "OVERLAY", 8) end
    if isCurrent then
        U.paintText(fs, tostring(label), "06222a", 11, "semibold", 0, false)
    else
        U.paintText(fs, tostring(label), "f0eef7", 11, "semibold", 0, 0.35)
    end
    mapPool[#mapPool + 1] = fs
end

-- The player's facing: radians counter-clockwise from north (client
-- GetPlayerFacing, no event). nil when unavailable or a secret value, so
-- nothing ever does arithmetic on it.
U.facing = function()
    if type(GetPlayerFacing) ~= "function" then return nil end
    local ok, value = pcall(GetPlayerFacing)
    if not ok or type(value) ~= "number" then return nil end
    if type(issecretvalue) == "function" then
        local okS, secret = pcall(issecretvalue, value)
        if okS and secret then return nil end
    end
    return value
end

-- Point the map arrow along the player's facing. The art points north (up)
-- at rotation 0 and WoW rotation is counter-clockwise in y-up frame space,
-- so the facing angle (also counter-clockwise from north) is the rotation.
U.aimArrow = function(arrow)
    if not arrow or type(arrow.SetRotation) ~= "function" then return end
    local facing = U.facing()
    if facing then pcall(arrow.SetRotation, arrow, facing) end
end

-- The player (.you): 18px dot — white core, accent ring, dark 2px ring and
-- accent glow — with the YOU pill floating above it.
U.plotPlayerMarker = function(px, py)
    local marker = U.acquire(tostring(mapCanvas) .. ":player-marker", function()
        return CreateFrame("Frame", nil, mapCanvas)
    end)
    marker:SetSize(18, 18)
    marker:SetPoint("CENTER", mapCanvas, "TOPLEFT", px, -py)
    local ar, ag, ab = U.accent()
    local function discLayer(key, size, r, g, b, a, sub)
        local t = marker[key]
        if not t then
            t = marker:CreateTexture(nil, "OVERLAY", nil, sub or 3)
            marker[key] = t
            if t.SetTexture then pcall(t.SetTexture, t, U.discPath) end
        end
        t:SetSize(size, size)
        if t.ClearAllPoints then t:ClearAllPoints() end
        t:SetPoint("CENTER", marker, "CENTER", 0, 0)
        local okV = pcall(t.SetVertexColor, t, r, g, b, a)
        if not okV then pcall(t.SetColorTexture, t, r, g, b, a) end
        if t.Show then t:Show() end
        return t
    end
    local glow = marker._qrGlow
    if not glow then
        glow = marker._qrGlow or marker:CreateTexture(nil, "OVERLAY", nil, 1)
        marker._qrGlow = glow
        if glow.SetTexture then pcall(glow.SetTexture, glow, U.glowPath) end
    end
    glow:SetSize(34, 34)
    if glow.ClearAllPoints then glow:ClearAllPoints() end
    glow:SetPoint("CENTER", marker, "CENTER", 0, 0)
    local okG = pcall(glow.SetVertexColor, glow, ar, ag, ab, 0.75)
    if not okG then pcall(glow.SetColorTexture, glow, ar, ag, ab, 0.35) end
    glow:Show()
    -- .you radial-gradient circle baked as df-you.tga (white core 34%, accent to
    -- 58%, accent .25 to the edge), drawn 18px.
    local dot = marker._qrDot
    if not dot then
        dot = marker:CreateTexture(nil, "OVERLAY", nil, 3)
        marker._qrDot = dot
    end
    local okD, resD = false, false
    if dot.SetTexture then okD, resD = pcall(dot.SetTexture, dot, U.youPath) end
    if okD and resD ~= false then
        -- box-shadow 0 0 0 2px rgba(8,10,15,.55)
        discLayer("_qrRing", 22, 0.031, 0.039, 0.059, 0.55, 2)
        dot:SetSize(18, 18)
        if dot.ClearAllPoints then dot:ClearAllPoints() end
        dot:SetPoint("CENTER", marker, "CENTER", 0, 0)
        if dot.SetVertexColor then pcall(dot.SetVertexColor, dot, 1, 1, 1, 1) end
        if dot.Show then dot:Show() end
        for _, key in ipairs({ "_qrA", "_qrB", "_qrC" }) do
            local old = marker[key]
            if old and old.Hide then old:Hide() end
        end
    else
        if dot and dot.Hide then dot:Hide() end
        discLayer("_qrRing", 24, 0.031, 0.039, 0.059, 0.55, 2)
        discLayer("_qrA", 18, ar, ag, ab, 0.55, 3)
        discLayer("_qrB", 13, ar, ag, ab, 1, 4)
        discLayer("_qrC", 7, 1, 1, 1, 1, 5)
    end
    local yl = marker._qrYouLabel
    if not yl then
        yl = marker:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        yl:SetJustifyH("CENTER")
        if yl.SetDrawLayer then pcall(yl.SetDrawLayer, yl, "OVERLAY", 5) end
        marker._qrYouLabel = yl
    end
    U.paintText(yl, "YOU", "e6fbff", 9, "semibold", 1.0, false)
    local lw = math.floor(U.measure(yl, "YOU")) + 14
    -- .you-label sits at (65%, 77.5%) with translate(-50%,-100%) against the
    -- dot at (71.1%, 71.3%) of the 536x338 card: bottom-centre ~21px below
    -- the dot centre and ~33px to its left (16px pill -> top = dot + 5).
    local lx0 = 9 - 33 - lw / 2
    local ly0 = 14
    yl:SetWidth(lw)
    U.place(yl, "LEFT", marker, "TOPLEFT", lx0, -(ly0 + 8))
    local pill = marker._qrYouPill
    if not pill then
        pill = {}
        for i = 1, 9 do
            pill[i] = marker:CreateTexture(nil, "OVERLAY", nil, 2)
        end
        marker._qrYouPill = pill
    end
    if ns.Round and ns.Round.Rect then
        ns.Round.Rect(marker, function(i) return pill[i] end, lx0, ly0, lw, 16, 8,
            7 / 255, 9 / 255, 14 / 255, 0.78)
        local ring = marker._qrYouRing
        if not ring then
            ring = {}
            for i = 1, 9 do
                ring[i] = marker:CreateTexture(nil, "OVERLAY", nil, 3)
            end
            marker._qrYouRing = ring
        end
        if ns.Round.RectTex then
            ns.Round.RectTex(U.ringPath, marker, function(i) return ring[i] end,
                lx0, ly0, lw, 16, 8, ar, ag, ab, 0.45)
        end
    else
        local t = pill[1]
        if t.ClearAllPoints then t:ClearAllPoints() end
        t:SetPoint("TOPLEFT", marker, "TOPLEFT", lx0, ly0)
        t:SetSize(lw, 16)
        t:SetColorTexture(7 / 255, 9 / 255, 14 / 255, 0.78)
    end
    marker._qrArrow = nil
    marker._qrAim = nil
    mapPool[#mapPool + 1] = marker
    return marker
end

-- Mode icons for travel leg endpoints, using client atlas art where it exists
-- (taxinode_*, flightmasterferry);
-- hearthstone teleports wear the Hearthstone item icon itself. Atlas art is
-- checked with C_Texture.GetAtlasInfo before use, file art by SetTexture's
-- result; anything unavailable falls back to a small mode-coloured dot.
local MODE_DOT = {
    flight = { 0.85, 0.85, 0.90 }, boat = { 0.35, 0.70, 1.00 }, zeppelin = { 0.72, 0.72, 0.80 },
    lift = { 0.55, 0.90, 0.55 }, tram = { 1.00, 0.78, 0.30 },
    hearthstone = { 1.00, 0.80, 0.35 }, teleport = { 0.78, 0.62, 1.00 },
}
-- Per-mode line treatment on the world map: colour and stroke pattern so
-- every journey mode reads as itself. Walk stays the faint accent connector
-- and flight the solid accent arc; boats, zeppelins, trams and lifts are
-- dashed in their own colour; portals/passages/hearthstone are dotted violet.
-- Kept on U (not module locals) so render() stays inside Lua 5.1's 60-upvalue
-- budget.
U.ModeStyle = {
    walk = { thick = 2, alpha = 0.62, color = "accent" },
    flight = { thick = 4, alpha = 0.95, color = "accent" },
    boat = { thick = 3, alpha = 0.90, dash = 7, gap = 5, color = { 0.35, 0.70, 1.00 } },
    zeppelin = { thick = 3, alpha = 0.90, dash = 7, gap = 5, color = { 0.72, 0.72, 0.80 } },
    tram = { thick = 3, alpha = 0.95, dash = 9, gap = 4, color = { 1.00, 0.78, 0.30 } },
    lift = { thick = 3, alpha = 0.90, dash = 4, gap = 4, color = { 0.55, 0.90, 0.55 } },
    teleport = { thick = 3, alpha = 0.90, dash = 3, gap = 5, color = { 0.78, 0.62, 1.00 } },
}
-- Modes that carry the player across an interior map as one ride (the
-- Deeprun Tram on map 369, lifts, boats/zeppelins between docks).
U.TransitModes = { flight = true, boat = true, zeppelin = true, tram = true, lift = true }
local function travelIconKind(mode, text)
    if mode == "teleport" and type(text) == "string"
        and text:lower():find("hearthstone", 1, true) then
        return "hearthstone"
    end
    return mode
end
local function plotModeIcon(px, py, kind)
    local tex = overlayTex(mapCanvas, 4, "icon")
    tex:SetPoint("CENTER", mapCanvas, "TOPLEFT", px, -py)
    local function tryAtlas(name)
        if not tex.SetAtlas or not C_Texture or type(C_Texture.GetAtlasInfo) ~= "function" then
            return false
        end
        local ok, info = pcall(C_Texture.GetAtlasInfo, name)
        if not ok or type(info) ~= "table" or type(info.width) ~= "number"
            or type(info.height) ~= "number" or info.width <= 0 or info.height <= 0 then
            return false
        end
        tex:SetAtlas(name)
        local s = math.min(20 / info.width, 20 / info.height)
        tex:SetSize(info.width * s, info.height * s)
        return true
    end
    local function tryFile(path)
        if not tex.SetTexture then return false end
        tex:SetSize(20, 20)
        local ok, res = pcall(tex.SetTexture, tex, path)
        return ok and res ~= false
    end
    local drawn = false
    if kind == "flight" then
        local fac = UnitFactionGroup and UnitFactionGroup("player")
        local atlas = fac == "Horde" and "taxinode_horde" or "taxinode_alliance"
        drawn = tryAtlas(atlas) or tryAtlas("taxinode_neutral")
    elseif kind == "boat" then
        drawn = tryAtlas("flightmasterferry")
    elseif kind == "zeppelin" then
        drawn = false   -- no client atlas for zeppelins: mode dot fallback
    elseif kind == "lift" then
        drawn = tryAtlas("poi-door-arrow-up")
    elseif kind == "tram" then
        drawn = tryAtlas("poi-door-arrow-down")
    elseif kind == "hearthstone" then
        drawn = tryFile("Interface\\Icons\\INV_Misc_Rune_01")
            or tryAtlas("TaxiNode_Continent_Neutral")
    else
        drawn = tryAtlas("TaxiNode_Continent_Neutral")
    end
    if drawn then
        tex:Show()
        mapPool[#mapPool + 1] = tex
    else
        tex:Hide()
        local c = MODE_DOT[kind] or { 0.90, 0.90, 0.90 }
        U.plotDisc(px, py, 10, c[1], c[2], c[3], 1, 6)
    end
end

local function applySkinToFrame()
    -- Nightglass panel: self-styled, no EUI restyle pass needed.
end

local function render()
    if not frame then return end
    hidePool(listPool)
    hidePool(mapPool)
    if U.listFadeFrame and U.listFadeFrame.Hide then U.listFadeFrame:Hide() end
    listPool, mapPool = {}, {}
    U.renderUsed = {}
    if type(DungeonPreflightDB) == "table" and type(DungeonPreflightDB.ui) == "table"
        and DungeonPreflightDB.ui.round ~= nil then
        U.state.round = DungeonPreflightDB.ui.round ~= false
    end
    if ns.Round then ns.Round.enabled = U.state.round ~= false end
    U.stats = { chips = 0, chipKinds = {}, cards = 0, cardBars = 0, insetsAmber = 0,
        insetsSlate = 0, nowPills = 0, legend = 0, badges = 0, halos = 0,
        surfaceKind = nil, heroCrest = false }
    U.halos = {}

    local plan = Sunken.lastPlan
    local act = Sunken.lastActions
    local forecast = Sunken.lastForecast
    local stops = (plan and plan.stops) or (act and act.stops) or {}
    local counts = act and act.counts or nil
    local accR, accG, accB = accent()
    local accHex = accentHex()
    local dn = dungeonName()
    local hasDun = dn ~= nil
    -- Empty states (no dungeon / dungeon picked but no plan yet): no map
    -- panel, no bottom action bar, one centred hero block with a single CTA.
    local heroMode = (not U.state.minimized) and Sunken.pricing == nil
        and (not hasDun or (not act and not plan))

    -- Shell: rounded glass plates when the style is on, today's flat backdrop
    -- when DungeonPreflightDB.ui.round == false (the square switch).
    do
        local rounded = U.state.round ~= false
        if frame.SetBackdropColor then
            if rounded then
                frame:SetBackdropColor(0, 0, 0, 0)
                if frame.SetBackdropBorderColor then frame:SetBackdropBorderColor(0, 0, 0, 0) end
            else
                U.stats.surfaceKind = "flat"
                local pr, pg, pb = U.panelColor()
                frame:SetBackdropColor(pr, pg, pb, 0.90)
                if frame.SetBackdropBorderColor then frame:SetBackdropBorderColor(0, 0, 0, 1) end
            end
        end
        if rounded then
            -- One baked shell texture (df-shell.tga): rounded rect, CSS gradient,
            -- radial accent tint, inset ring, 2px accent top line.
            local sh = U.texture(frame, "BACKGROUND", -8, "shellfill")
            sh:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
            sh:SetSize(U.GEO.W, U.GEO.H)
            local okS, resS = false, false
            if sh.SetTexture then okS, resS = pcall(sh.SetTexture, sh, U.shellPath) end
            if okS and resS ~= false then
                if sh.SetVertexColor then pcall(sh.SetVertexColor, sh, 1, 1, 1, 1) end
                U.stats.surfaceKind = "round"
            else
                sh:SetColorTexture(0.075, 0.086, 0.11, 0.97)
                U.stats.surfaceKind = "flat"
            end
            mapPool[#mapPool + 1] = sh
        end
    end

    -- Borderless dark scrim behind a map label (title / caption) so it
    -- stays legible over bright map art.
    local function mapLabelScrim(fs, text, bottom)
        local w = 0
        if fs and fs.GetStringWidth then
            local okW, sw = pcall(fs.GetStringWidth, fs)
            if okW and type(sw) == "number" and sw > 0 then w = sw end
        end
        if w <= 0 then w = #tostring(text or "") * 6 + 20 end
        local tex = U.texture(mapCanvas, "ARTWORK", nil, "label-scrim")
        if tex.SetDrawLayer then pcall(tex.SetDrawLayer, tex, "ARTWORK", 3) end
        tex:SetSize(w + 16, 20)
        if bottom then
            tex:SetPoint("BOTTOMLEFT", mapCanvas, "BOTTOMLEFT", 2, 0)
        else
            tex:SetPoint("TOPLEFT", mapCanvas, "TOPLEFT", 2, 0)
        end
        tex:SetColorTexture(0.015, 0.02, 0.03, 0.62)
        mapPool[#mapPool + 1] = tex
        return tex
    end

    if U.brand then U.paintText(U.brand, "DUNGEON PREFLIGHT", accHex, 9.5, "semibold", 1.5, 0.4) end
    U.paintText(title, dn or "No dungeon selected", C.text, 21, "semibold", 0.2, 0.55)
    if not U.state.minimized then
        -- .logo-wrap: 36x36 radius 9 at (16,13), accent ring .35, glow 18px,
        -- gradient fill (accent .16 -> .04) blended over the shell.
        U.glow(frame, mapPool, "BACKGROUND", -7, "logoglow", 5, 2, 58, 58, accR, accG, accB, 0.22)
        U.ring(frame, mapPool, "BACKGROUND", -4, "logoting", 16, 13, 36, 36, 9,
            accR, accG, accB, 0.28)
        U.surface(frame, mapPool, "BACKGROUND", -6, "logodark", 17, 14, 34, 34, 8,
            0.045, 0.058, 0.082, 0.55)
        U.surfaceGrad(frame, mapPool, "BACKGROUND", -5, "logoinner", 17, 14, 34, 34, 8,
            accR, accG, accB, 0.16, accR, accG, accB, 0.04)
    end
    if U.minLabel then
        U.paintText(U.minLabel, "Dungeon Preflight - " .. (dn or U.EMPTY_TITLE), accHex, 11)
    end
    if U.actionButtons then
        local mini = U.state.minimized == true
        local busy = Sunken.pricing ~= nil
        for i, b in ipairs(U.actionButtons) do
            if hasDun and not mini and not heroMode then b:Show() else b:Hide() end
            -- while pricing, the three route actions are locked out;
            -- Cancel journey stays live.
            if i < 4 then U.setButtonEnabled(b, not busy) end
        end
    end

    local futureSteps = {}
    if forecast and forecast.steps then
        for _, step in ipairs(forecast.steps) do
            if step.future then futureSteps[#futureSteps + 1] = step end
        end
    end

    -- Current step of our active journey, read once per render from the
    -- routing API. Secret indices/titles are treated as unavailable; any
    -- error falls back to no current step.
    local currentIndex, currentStopTitle
    if type(ns.API) == "function" then
        local okApi, api = pcall(ns.API)
        if okApi and type(api) == "table" and type(api.CurrentStop) == "function" then
            local okStop, stop = pcall(api.CurrentStop, "DungeonPreflight")
            if okStop and type(stop) == "table" then
                local function readableNumber(value)
                    if type(value) ~= "number" then return nil end
                    if type(issecretvalue) == "function" then
                        local okS, secret = pcall(issecretvalue, value)
                        if okS and secret then return nil end
                    end
                    return value
                end
                currentIndex = readableNumber(stop.index)
                if currentIndex == nil or currentIndex < 1 then currentIndex = nil end
                if type(stop.title) == "string" and stop.title ~= "" then
                    local secret = false
                    if type(issecretvalue) == "function" then
                        local okS, isSecret = pcall(issecretvalue, stop.title)
                        if okS and isSecret then secret = true end
                    end
                    if not secret then currentStopTitle = stop.title end
                end
            end
        end
    end

    do
        -- .hair: 16..944 at y=73, accent .55 -> .12 at 60% -> 0; .35 while a
        -- journey is running (mockup s02); .3 in the empty-state hero
        -- (mockup s03/s04 inline opacity:.3).
        local op = currentIndex and 0.35 or 1
        if heroMode then op = 0.3 end
        if hairline then
            U.gradient(hairline, "HORIZONTAL", accR, accG, accB, 0.55 * op, accR, accG, accB, 0.12 * op)
        end
        if not U.state.minimized then
            local hb = U.gradTex(frame, "ARTWORK", 0, "hairb")
            hb:SetPoint("TOPLEFT", frame, "TOPLEFT", 572, -73)
            hb:SetSize(372, 1)
            U.gradient(hb, "HORIZONTAL", accR, accG, accB, 0.12 * op, accR, accG, accB, 0.0)
            mapPool[#mapPool + 1] = hb
        end
    end

    local statusParts = {}
    if hasDun then
        if currentIndex and #stops > 0 then
            local npc = stops[currentIndex] and stops[currentIndex].npc
            if (type(npc) ~= "string" or npc == "") then npc = currentStopTitle end
            if (type(npc) ~= "string" or npc == "") then npc = "stop" end
            statusParts[#statusParts + 1] = { text = "Current: Stop " .. currentIndex .. " \226\128\148 " .. npc, kind = "accent" }
        end
        if plan and type(plan.seconds) == "number" then
            statusParts[#statusParts + 1] = { text = "estimate " .. fmtTime(plan.seconds), kind = "accent" }
        end
        statusParts[#statusParts + 1] = { text = #stops .. (#stops == 1 and " stop" or " stops"), kind = "neutral" }
        if #futureSteps > 0 then
            statusParts[#statusParts + 1] = { text = #futureSteps .. " locked", kind = "neutral" }
        end
        if counts then
            local done = secureCount(counts.completed)
            if done > 0 then statusParts[#statusParts + 1] = { text = done .. " done", kind = "good" } end
            local unavail = secureCount(counts.unavailable)
            if unavail > 0 then statusParts[#statusParts + 1] = { text = unavail .. " unavailable", kind = "faint" } end
        end
        if Sunken.pricing ~= nil then
            statusParts[#statusParts + 1] = { text = "Planning\226\128\166", kind = "accent" }
        else
            local nav = ns.Nav
            local P
            if nav and type(nav.PathLab) == "function" then
                local okP, value = pcall(nav.PathLab)
                if okP then P = value end
            end
            if P and type(P.GetGoal) == "function" then
                local okG, goal = pcall(P.GetGoal)
                if okG and type(goal) == "table" and goal.owner == "DungeonPreflight" then
                    if goal.state == "planning" then
                        statusParts[#statusParts + 1] = { text = "ETA \226\128\166", kind = "accent" }
                    elseif goal.state == "arrived" then
                        statusParts[#statusParts + 1] = { text = "Arrived", kind = "accent" }
                    else
                        local seconds = secureCount(goal.seconds)
                        if seconds > 0.5 then
                            statusParts[#statusParts + 1] = { text = "ETA " .. fmtTime(seconds), kind = "accent" }
                        end
                    end
                end
            end
        end
    end

    -- Status chips replace the old dot-joined subtitle line. Hidden in hero
    -- mode and in map-only mode; stale pooled text is cleared so hidden chips
    -- never leak into the panel's text.
    local showChips = (not heroMode) and (not U.state.minimized) and #statusParts > 0
    local chipFsList = U.chipFs or {}
    local chipX = U.GEO.listX
    if showChips then
        -- Mockup .chip: height 22, padding 0 9 0 8, gap 6, radius 999,
        -- font 10.5/700 +.3; ring + colour wash per kind.
        local bR, bG, bB = U.shellTint(60)
        local gR, gG, gB = 140 / 255, 196 / 255, 122 / 255
        local chipStyles = {
            accent = { accR, accG, accB, 0.12, accR, accG, accB, 0.42, "e6fbff", "semibold" },
            neutral = { 1, 1, 1, 0.05, 1, 1, 1, 0.08, "d2d6e0", "semibold" },
            good = { gR, gG, gB, 0.12, gR, gG, gB, 0.34, "c4e8b6", "semibold" },
            faint = { 1, 1, 1, 0.03, 1, 1, 1, 0.05, "938da4", "medium" },
        }
        local chipDots = {
            accent = { accR, accG, accB, 1 },
            good = { gR, gG, gB, 1 },
        }
        for i, part in ipairs(statusParts) do
            local kind = part.kind or "neutral"
            local st = chipStyles[kind] or chipStyles.neutral
            local fs = chipFsList[i]
            if fs then
                local text = esc(part.text or "")
                U.paintText(fs, text, st[9], 10.5, st[10], 0.3, 0.3)
                local tw = U.measure(fs, text)
                local dotCol = nil
                if kind == "accent" or kind == "good" then
                    dotCol = chipDots[kind]
                elseif kind == "neutral" and string.find(text, "stop", 1, true) then
                    dotCol = chipDots.accent
                end
                local padL = dotCol and 19 or 8
                local cw = math.max(30, math.floor(tw + padL + 10))
                fs:SetWidth(cw - padL - 4)
                fs:SetJustifyH("LEFT")
                U.place(fs, "LEFT", frame, "TOPLEFT", chipX + padL, -60)
                fs:Show()
                U.ring(frame, mapPool, "BACKGROUND", 5, "chipring" .. i, chipX, 49, cw, 22, 11,
                    st[5], st[6], st[7], st[8])
                local fr = bR * (1 - st[4]) + st[1] * st[4]
                local fg = bG * (1 - st[4]) + st[2] * st[4]
                local fb = bB * (1 - st[4]) + st[3] * st[4]
                U.surface(frame, mapPool, "BACKGROUND", 3, "chip" .. i, chipX + 1, 50, cw - 2, 20, 10,
                    fr, fg, fb, 0.97)
                if dotCol then
                    U.glow(frame, mapPool, "BACKGROUND", 3, "chipdotglow" .. i,
                        chipX, 49, 22, 22, dotCol[1], dotCol[2], dotCol[3], 0.55)
                    U.disc(frame, mapPool, "BACKGROUND", 4, "chipdot" .. i, chipX + 11, 60, 6,
                        dotCol[1], dotCol[2], dotCol[3], dotCol[4])
                end
                chipX = chipX + cw + 6
                U.stats.chips = i
                U.stats.chipKinds[i] = kind
            end
        end
    end
    local usedChips = showChips and #statusParts or 0
    for i = 1, #chipFsList do
        local fs = chipFsList[i]
        if fs and i > usedChips then
            if fs.SetText then fs:SetText("") end
            if fs.Hide then fs:Hide() end
        end
    end
    if subtitle then subtitle:SetText("") end

    local pricing = Sunken.pricing
    loaderActive = pricing ~= nil
    if loaderFrame then
        if pricing and not U.state.minimized then
            loaderFrame:Show()
            loaderText:Show()
            local label = pricing.mode == "travel" and "Planning travel legs"
                or pricing.mode == "loading" and "Waiting for position"
                or "Pricing routes"
            loaderText:SetText(label .. "... " .. (pricing.done or 0) .. "/" .. (pricing.total or 0))
            skinFont(loaderText, 11)
        else
            loaderFrame:Hide()
            loaderText:Hide()
        end
    end
    if U.loaderBarBg then
        if pricing and not U.state.minimized then
            U.loaderBarBg:Show()
            U.loaderBarFill:Show()
            local total = pricing.total or 0
            local done = pricing.done or 0
            local frac = 0
            if type(total) == "number" and total > 0 and type(done) == "number" then
                frac = done / total
            end
            if frac < 0 then frac = 0 elseif frac > 1 then frac = 1 end
            U.loaderBarFill:SetSize(math.max(2, math.floor(928 * frac)), 2)
        else
            U.loaderBarBg:Hide()
            U.loaderBarFill:Hide()
        end
    end

    if heroMode then
        -- Single-column empty state: hide the list column, the map panel and
        -- the divider, and draw one centred hero block with one CTA.
        if U.listScroll then U.listScroll:Hide() end
        if U.mapScroll then U.mapScroll:Hide() end
        if U.mapHolder then U.mapHolder:Hide() end
        if U.dividerTex then U.dividerTex:Hide() end
        -- Crest: soft halo plate, accent-washed rounded tile, the addon logo.
        U.stats.heroCrest = true
        -- .hero svg.motif: 960x486 baked dashed route + nodes (opacity .5
        -- baked into df-motif-a / df-motif-b; a = no dungeon, b = no plan).
        local motif = U.texture(frame, "ARTWORK", 0, "heromotif")
        local okM, resM = false, false
        if motif.SetTexture then
            okM, resM = pcall(motif.SetTexture, motif, hasDun and U.motifBPath or U.motifAPath)
        end
        if okM and resM ~= false then
            if motif.ClearAllPoints then motif:ClearAllPoints() end
            motif:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -74)
            motif:SetSize(960, 486)
            if motif.SetVertexColor then pcall(motif.SetVertexColor, motif, accR, accG, accB, 1) end
            if motif.Show then motif:Show() end
        elseif motif.Hide then
            motif:Hide()
        end
        mapPool[#mapPool + 1] = motif
        -- .hero .crest: 64x64 radius 16 at centre, accent ring .40, glow 34px,
        -- 8px accent .05 outer ring, 48x48 logo at +8.
        U.glow(frame, mapPool, "ARTWORK", 0, "heroglow", 398, 144, 164, 164, accR, accG, accB, 0.34)
        U.surface(frame, mapPool, "ARTWORK", 1, "heromotif", 440, 188, 80, 80, 20,
            accR, accG, accB, 0.05)
        U.ring(frame, mapPool, "ARTWORK", 4, "herohalo", 448, 196, 64, 64, 16,
            accR, accG, accB, 0.40)
        U.surfaceGrad(frame, mapPool, "ARTWORK", 3, "herocrest", 450, 198, 60, 60, 14,
            accR, accG, accB, 0.20, accR, accG, accB, 0.05)
        local crestLogo = U.texture(frame, "ARTWORK", 4, "icon")
        crestLogo:SetSize(48, 48)
        crestLogo:SetPoint("TOPLEFT", frame, "TOPLEFT", 456, -204)
        if crestLogo.SetTexture then pcall(crestLogo.SetTexture, crestLogo, U.logoPath) end
        mapPool[#mapPool + 1] = crestLogo
        local function heroText(text, hex, size, top, width, weight, spacing, shadow)
            local fs = U.fontString(frame)
            fs:SetJustifyH("CENTER")
            fs:SetWidth(width)
            U.place(fs, "TOPLEFT", frame, "TOPLEFT", (960 - width) / 2, -top)
            U.paintText(fs, esc(text), hex, size, weight, spacing, shadow)
            mapPool[#mapPool + 1] = fs
            return fs
        end
        local heroTitle, heroBody, ctaLabel, ctaOnClick
        if not hasDun then
            heroTitle = "Pick a dungeon"
            heroBody = "Open the Dungeon Journal, choose a dungeon, then press the gold Dungeon Preflight button in its header to plan and preview its route here."
            ctaLabel = "Open Dungeon Journal"
            ctaOnClick = U.openJournal
        else
            heroTitle = "No plan yet"
            heroBody = "Press Plan pickups to route this dungeon's quests and price the travel order; full notes still print in chat."
            ctaLabel = "Plan pickups"
            ctaOnClick = function() Sunken.Begin("before", false) end
        end
        heroText("DUNGEON PREFLIGHT", accHex, 10, 277, 720, "semibold", 2.2, 0.4)
        heroText(heroTitle, C.text, 26, 300, 720, "semibold", 0.2, 0.55)
        -- Hero copy: line-height 1.62 (SetSpacing 0.44*size on top of the
        -- ~1.18 base) and 574px max-width: CSS says 520px, but Inter runs
        -- wider than the mockup's Liberation Sans; emulator widths are
        -- nodun 566.97 (L1) / 581.74 (+" in"), noplan 554.67 / 587.49 (+" print"),
        -- so 574 reproduces the mockup's exact line breaks.
        local heroBodyFs = heroText(heroBody, C.muted, 12.5, 342, 574, "regular", 0, 0.4)
        if heroBodyFs and heroBodyFs.SetSpacing then
            pcall(heroBodyFs.SetSpacing, heroBodyFs, 12.5 * 0.44)
        end
        local PLAY = "\226\150\182 "
        local mfs = U.fontString(frame)
        U.paintText(mfs, PLAY .. ctaLabel, C.text, 12.5, "semibold", 0.2)
        local ctaW = math.max(120, math.floor(U.measure(mfs, PLAY .. ctaLabel)) + 44)
        mapPool[#mapPool + 1] = mfs
        local cta = U.acquire(tostring(frame) .. ":hero:" .. ctaLabel, function()
            return U.flatButton(frame, PLAY .. ctaLabel, "TOPLEFT", "TOPLEFT", 480 - ctaW / 2, -401, ctaW, 36,
                ctaOnClick, nil, "primary", true)
        end)
        cta:SetPoint("TOPLEFT", frame, "TOPLEFT", 480 - ctaW / 2, -401)
        cta.qrText = "hero:" .. ctaLabel
        if cta.Show then cta:Show() end
        mapPool[#mapPool + 1] = cta
        return
    elseif not U.state.minimized then
        -- Normal two-column layout: restore the panes a previous empty
        -- state hid.
        if U.listScroll then U.listScroll:Show() end
        if U.mapScroll then U.mapScroll:Show() end
        if U.mapHolder then U.mapHolder:Show() end
        if U.listFadeFrame then
            U.listFadeFrame:Show()
            local fade = U.gradTex(U.listFadeFrame, "OVERLAY", 0, "listfade")
            if fade.ClearAllPoints then fade:ClearAllPoints() end
            fade:SetPoint("TOPLEFT", U.listFadeFrame, "TOPLEFT", 0, 0)
            fade:SetSize(U.GEO.listW, 60)
            U.gradient(fade, "VERTICAL", 10 / 255, 12 / 255, 18 / 255, 0.0,
                10 / 255, 12 / 255, 18 / 255, 0.92)
            mapPool[#mapPool + 1] = fade
        end
        -- .vdiv: 1px vertical divider between the list column and the map
        -- column (x=397, y 80..510) = accent .22 -> white .05 at 30% -> white
        -- .03. Drawn from the map pool on every render so it can never be
        -- lost to a stale frame-level texture.
        if not U.state.minimized then
            local dr, dg, db = accR, accG, accB
            local segTop = math.floor(U.GEO.divH * 0.30)
            local function vdiv(role, yoff, hh, r1, g1, b1, a1, r2, g2, b2, a2)
                local t = U.gradTex(frame, "ARTWORK", 0, role)
                if t.ClearAllPoints then t:ClearAllPoints() end
                t:SetPoint("TOPLEFT", frame, "TOPLEFT", U.GEO.divX, -(U.GEO.divY + yoff))
                t:SetSize(1, hh)
                U.gradient(t, "VERTICAL", r1, g1, b1, a1, r2, g2, b2, a2)
                mapPool[#mapPool + 1] = t
                return t
            end
            U.dividerTex = vdiv("vdivA", 0, segTop, dr, dg, db, 0.22, 1, 1, 1, 0.05)
            vdiv("vdivB", segTop, U.GEO.divH - segTop, 1, 1, 1, 0.05, 1, 1, 1, 0.03)
        else
            U.dividerTex = nil
        end
        -- Footer band (mockup .footer): full-width gradient rise with a
        -- 1px top hairline behind the action buttons.
        local dock = U.gradTex(frame, "BACKGROUND", 0, "dock")
        dock:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -U.GEO.footerY)
        dock:SetSize(U.GEO.W, U.GEO.footerH)
        U.gradient(dock, "VERTICAL", 0.031, 0.039, 0.055, 0.15, 0.020, 0.027, 0.039, 0.72)
        mapPool[#mapPool + 1] = dock
        local dockLine = U.texture(frame, "BACKGROUND", 1, "dockline")
        dockLine:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -U.GEO.footerY)
        dockLine:SetSize(U.GEO.W, 1)
        dockLine:SetColorTexture(1, 1, 1, 0.06)
        mapPool[#mapPool + 1] = dockLine
    end

    local hopHighlights = {}
    -- Mockup .rail: 2x330 accent-gradient connector behind the medallions
    -- at x=22, y=96 (list-local), drawn below every card ground.
    do
        local rail = U.gradTex(listHolder, "BACKGROUND", -4, "rail")
        rail:SetPoint("TOPLEFT", listHolder, "TOPLEFT", 22, -96)
        rail:SetSize(2, 330)
        U.gradient(rail, "VERTICAL", accR, accG, accB, 0.55, accR, accG, accB, 0.02)
        listPool[#listPool + 1] = rail
    end
    local y = 2
    local function line(text, hex, indent, fontSize, width, weight)
        local size = fontSize or 12
        local w = width or (U.GEO.listW - (indent or 0) - 12)
        local fs = U.fontString(listHolder)
        fs:SetJustifyH("LEFT")
        fs:SetWidth(w)
        U.place(fs, "TOPLEFT", listHolder, "TOPLEFT", indent or 0, -y)
        U.paintText(fs, esc(text), hex or C.text, size, weight or "regular", 0, 0.3)
        listPool[#listPool + 1] = fs
        local wraps = 1
        local measured = false
        if fs.GetStringWidth then
            local okW, sw = pcall(fs.GetStringWidth, fs)
            if okW and type(sw) == "number" and sw > 0 then
                wraps = math.ceil(sw / w)
                measured = true
            end
        end
        if not measured and #text > (indent and 48 or 56) then wraps = 2 end
        if wraps < 1 then wraps = 1 elseif wraps > 4 then wraps = 4 end
        local base = math.floor(size * 1.45 + 0.5)
        local h = wraps * base
        y = y + h
        return h
    end
    -- Section header: one FontString for the label and one for the counted
    -- suffix (" · N STOPS") — the exact-font assertions depend on that split.
    -- Nightglass restyle: label tinted per section tone, count wrapped in a
    -- rounded count pill, and a 1px rule that fades out to the right edge of
    -- the column (flat fallback when the client has no gradient on textures).
    local function heading(label, count, onToggle, toneHex, trail, icon)
        local tHex = toneHex or accHex
        local tr, tg, tb = U.hexRGB(tHex)
        local rowH = 16
        local x = 0
        if icon and icon ~= "" then
            if icon == "flame" then
                -- .sec .g hearthstone SVG: 11-12px outlined flame + baseline
                local fl = U.texture(listHolder, "ARTWORK", 2, "hiconflame")
                if fl.SetTexture then pcall(fl.SetTexture, fl, U.flamePath) end
                if fl.ClearAllPoints then fl:ClearAllPoints() end
                fl:SetPoint("TOPLEFT", listHolder, "TOPLEFT", 0, -(y + rowH / 2 - 5.5))
                fl:SetSize(11, 11)
                if fl.SetVertexColor then pcall(fl.SetVertexColor, fl, tr, tg, tb, 1) end
                listPool[#listPool + 1] = fl
            elseif icon == "dot" then
                -- drawn disc (Inter has no glyph for every section icon, and
                -- the client renderer drops a few of them)
                U.disc(listHolder, listPool, "ARTWORK", 2, "hicon" .. math.floor(y),
                    5.5, y + rowH / 2, 6, tr, tg, tb, 1)
            else
                local ifs = U.fontString(listHolder)
                ifs:SetJustifyH("CENTER")
                ifs:SetWidth(11)
                U.place(ifs, "LEFT", listHolder, "TOPLEFT", 5.5, -(y + rowH / 2))
                U.paintText(ifs, icon, tHex, 10, "semibold", 0, 0.3)
                listPool[#listPool + 1] = ifs
            end
            x = 18
        end
        local fs = U.fontString(listHolder)
        fs:SetJustifyH("LEFT")
        U.place(fs, "LEFT", listHolder, "TOPLEFT", x, -(y + rowH / 2))
        U.paintText(fs, esc(label), tHex, 10, "semibold", 1.35, 0.3)
        listPool[#listPool + 1] = fs
        local labelW = U.measure(fs, label)
        local ruleX = x + labelW + 8
        if count ~= nil then
            local cntText = tostring(count)
            local cnt = U.fontString(listHolder)
            cnt:SetJustifyH("CENTER")
            U.paintText(cnt, cntText, C.dim, 9.5, "semibold", 0.4, 0.2)
            listPool[#listPool + 1] = cnt
            local countW = math.floor(U.measure(cnt, cntText))
            local pw = countW + 16
            local px = x + labelW + 7
            U.surface(listHolder, listPool, "BACKGROUND", 1, "countpill",
                px, y, pw, 16, 8, 0.155, 0.162, 0.19, 0.97)
            U.ring(listHolder, listPool, "BACKGROUND", 2, "countring",
                px, y, pw, 16, 8, 1, 1, 1, 0.06)
            cnt:SetWidth(pw)
            U.place(cnt, "LEFT", listHolder, "TOPLEFT", px, -(y + rowH / 2))
            ruleX = px + pw + 8
        end
        local trailFs, trailW, trailIsPill
        if trail then
            -- .sec .save is an unstyled span in the mockup markup: plain bold
            -- light text right-aligned on the heading row (no pill, no ring).
            trailIsPill = string.find(trail, "SAVES", 1, true) ~= nil
            trailFs = U.fontString(listHolder)
            -- .sec .save has no CSS rule: it inherits body 16px regular, white
            -- (measured 10px glyph height, 106px wide for "SAVES 6m 55s").
            U.paintText(trailFs, trail, trailIsPill and "ffffff" or C.dim,
                trailIsPill and 15 or 11, trailIsPill and "regular" or "semibold",
                trailIsPill and 0.3 or 0, 0.3)
            listPool[#listPool + 1] = trailFs
            local tw = math.floor(U.measure(trailFs, trail))
            trailW = trailIsPill and tw or 12
            trailFs:SetJustifyH("RIGHT")
            trailFs:SetWidth(math.max(tw + 2, trailW))
            U.place(trailFs, "RIGHT", listHolder, "TOPLEFT", U.GEO.listW, -(y + rowH / 2))
        end
        local ruleEnd = U.GEO.listW - (trail and (trailW + 8) or 0)
        local ul = U.gradTex(listHolder, "ARTWORK", nil, "secrule")
        ul:SetPoint("TOPLEFT", listHolder, "TOPLEFT", ruleX, -(y + rowH / 2))
        ul:SetSize(math.max(10, ruleEnd - ruleX), 1)
        ul.qrSurface = "section-rule"
        U.gradient(ul, "HORIZONTAL", tr, tg, tb, 0.32, tr, tg, tb, 0.0)
        listPool[#listPool + 1] = ul
        if onToggle then
            local btn = U.button(listHolder, "heading")
            btn:SetSize(U.GEO.listW, 18)
            btn:SetPoint("TOPLEFT", listHolder, "TOPLEFT", 0, -y)
            btn.qrText = "DONE"
            if btn.SetScript then
                btn:SetScript("OnClick", onToggle)
            end
            listPool[#listPool + 1] = btn
        end
        y = y + rowH + 7
    end

    -- Card layout, adapted from Polestar's StepList proportions: soft ground
    -- and a 2px accent bar on the live card, an 18px route
    -- number chip before the title, 13px glyphs per goal line with the text
    -- column clear of them, measured line heights, tighter padding.
    -- Mockup .card: radius 8, padding 9 12 10 11, margin-bottom 8; med 24.
    local CARD_X, CARD_W, CARD_PADX, CARD_PADT, CARD_PADB, CARD_GAP = 0, U.GEO.listW, 11, 9, 10, 8
    local GLYPH = 9
    local CHIP = 24
    local function topLayer(tex)
        if tex.SetDrawLayer then pcall(tex.SetDrawLayer, tex, "OVERLAY", 3) end
    end
    local function applyMask(tex)
        if tex._qrCircleMasked then return true end
        if listHolder.CreateMaskTexture and tex.AddMaskTexture then
            local okM, mask = pcall(listHolder.CreateMaskTexture, listHolder)
            if okM and mask then
                if mask.SetAllPoints then pcall(mask.SetAllPoints, mask, tex) end
                if mask.SetTexture then
                    pcall(mask.SetTexture, mask,
                        "Interface\\CharacterFrame\\TempPortraitAlphaMask",
                        "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                end
                local okA = pcall(tex.AddMaskTexture, tex, mask)
                if okA == true then tex._qrCircleMasked = true; return true end
            end
        end
        if tex.SetMask then
            local okS = pcall(tex.SetMask, tex, "Interface\\CharacterFrame\\TempPortraitAlphaMask")
            if okS == true then tex._qrCircleMasked = true; return true end
        end
        return false
    end
    local function discStrips(cx, top, r, red, green, blue, alpha)
        for i = 0, r - 1 do
            local stripTop = i * 2
            local dy = stripTop + 1 - r
            local half = math.floor(math.sqrt(math.max(0, r * r - dy * dy)))
            if half >= 1 then
                local tex = U.texture(listHolder, "ARTWORK")
                topLayer(tex)
                tex:SetSize(half * 2, 2)
                tex:SetPoint("TOPLEFT", listHolder, "TOPLEFT", cx - half, -(top + stripTop))
                tex:SetColorTexture(red, green, blue, alpha)
                listPool[#listPool + 1] = tex
            end
        end
    end
    local function disc(cx, top, r, red, green, blue, alpha, plain)
        local tex = U.texture(listHolder, "ARTWORK", nil, plain and "plain-disc" or "disc")
        -- `plain` keeps the disc on ARTWORK (below the OVERLAY fontstrings)
        -- so a number drawn on top of it stays legible; every other disc is
        -- raised to OVERLAY so it reads above the card wash and glyphs.
        if not plain then topLayer(tex) end
        tex:SetSize(r * 2, r * 2)
        tex:SetPoint("TOPLEFT", listHolder, "TOPLEFT", cx - r, -top)
        local drawn = false
        if tex.SetTexture then
            local okT, resT = pcall(tex.SetTexture, tex, U.discPath)
            drawn = okT and resT ~= false
        end
        if drawn then
            if tex.SetVertexColor then pcall(tex.SetVertexColor, tex, red, green, blue, alpha) end
            listPool[#listPool + 1] = tex
        else
            tex:SetColorTexture(red, green, blue, alpha)
            local masked = applyMask(tex)
            if masked then
                tex:SetSize(r * 2, r * 2)
                listPool[#listPool + 1] = tex
            else
                tex:Hide()
                discStrips(cx, top, r, red, green, blue, alpha)
            end
        end
    end
    local function glyphTex(absX, centerY, kind, text)
        local tex = U.texture(listHolder, "ARTWORK", nil, "icon")
        tex:SetSize(GLYPH, GLYPH)
        tex:SetPoint("TOPLEFT", listHolder, "TOPLEFT", absX, -(centerY - GLYPH / 2))
        local function tryAtlas(name)
            if not tex.SetAtlas or not C_Texture or type(C_Texture.GetAtlasInfo) ~= "function" then
                return false
            end
            local ok, info = pcall(C_Texture.GetAtlasInfo, name)
            if not ok or type(info) ~= "table" or type(info.width) ~= "number"
                or type(info.height) ~= "number" or info.width <= 0 or info.height <= 0 then
                return false
            end
            tex:SetAtlas(name)
            local s = math.min(GLYPH / info.width, GLYPH / info.height)
            tex:SetSize(info.width * s, info.height * s)
            if tex.SetVertexColor then tex:SetVertexColor(1, 1, 1, 1) end
            return true
        end
        local function tryFile(p)
            if not tex.SetTexture then return false end
            local ok, res = pcall(tex.SetTexture, tex, p)
            return ok and res ~= false
        end
        local drawn = false
        if kind == "flight" then
            local fac = UnitFactionGroup and UnitFactionGroup("player")
            local atlas = fac == "Horde" and "taxinode_horde" or "taxinode_alliance"
            drawn = tryAtlas(atlas) or tryAtlas("taxinode_neutral")
        elseif kind == "boat" then
            drawn = tryAtlas("flightmasterferry")
        elseif kind == "zeppelin" then
            drawn = false   -- no client atlas for zeppelins: mode dot fallback
        elseif kind == "lift" then
            drawn = tryAtlas("poi-door-arrow-up")
        elseif kind == "tram" then
            drawn = tryAtlas("poi-door-arrow-down")
        elseif kind == "walk" then
            drawn = tryAtlas("poi-traveldirections-arrow")
        elseif kind == "hearthstone" then
            drawn = tryFile("Interface\\Icons\\INV_Misc_Rune_01")
                or tryAtlas("TaxiNode_Continent_Neutral")
        else
            drawn = tryAtlas("TaxiNode_Continent_Neutral")
        end
        if drawn then
            listPool[#listPool + 1] = tex
        else
            tex:Hide()
            disc(absX + GLYPH / 2, centerY - 4, 4, accR, accG, accB, 0.9)
        end
    end
    local function legGlyphKind(leg)
        if leg.mode == "teleport" and type(leg.text) == "string"
            and leg.text:lower():find("hearthstone", 1, true) then
            return "hearthstone"
        end
        return leg.mode
    end
    -- Route number chip: a clean masked disc drawn with the same helper as
    -- the leg dots. The Blizzard minimap backdrop is a dark texture, so a
    -- vertex-coloured accent disc came out black and its tracking ring left a
    -- stray arc. Stop 1 is a solid accent disc with a dark numeral; later
    -- stops a near-black disc with a white numeral. It sits in the title's
    -- left gutter (CARD_PADX + CHIP/2 from the card edge), vertically centred
    -- on the 22px title line.
    local TITLE_SIZE = 13.5
    local TITLE_LINE = 16
    local CHIP_DARK = "06222a"
    local function chip(titleFs, number, dimmed, cy)
        local cx = CARD_X + CARD_PADX + CHIP / 2
        cy = cy or (y + TITLE_LINE / 2)
        local top = cy - CHIP / 2
        if dimmed then
            -- .med: 24px #0b0e14 disc, inset white .16 ring, outer 3px dark ring
            disc(cx, top - 3, CHIP / 2 + 3, 0.039, 0.047, 0.063, 0.65, true)
            disc(cx, top, CHIP / 2, 0.16, 0.16, 0.18, 0.95, true)
            disc(cx, top + 1.5, CHIP / 2 - 1.5, 0.043, 0.055, 0.078, 1, true)
        else
            -- .card.cur .med: linear-gradient(180deg,#9cebf7,#5ccbde) inside the
            -- accent .16 outer 3px ring with a 16px accent glow.
            U.glow(listHolder, listPool, "ARTWORK", 0, "chipglow" .. (number or 0),
                cx - 20, cy - 20, 40, 40, accR, accG, accB, 0.55)
            disc(cx, top - 3, CHIP / 2 + 3, accR, accG, accB, 0.16, true)
            U.discGrad(listHolder, listPool, "ARTWORK", nil, "medgrad",
                cx, cy, CHIP,
                156 / 255, 235 / 255, 247 / 255, 1,
                92 / 255, 203 / 255, 222 / 255, 1)
        end
        local fs = U.fontString(listHolder)
        fs:SetWidth(CHIP)
        fs:SetJustifyH("CENTER")
        U.place(fs, "CENTER", listHolder, "TOPLEFT", cx, -cy)
        U.paintText(fs, tostring(number), dimmed and "e9e7f2" or CHIP_DARK, 11.5, "semibold", 0, false)
        listPool[#listPool + 1] = fs
        fs._qrChip = true
        return fs
    end
    -- Card title row: the step title in a larger white face with the route
    -- number chip beside it and the location on its own 10.5px meta line.
    local function titleRow(text, meta, number, isCurrent)
        local indent = CARD_PADX + CHIP + 9
        local width = CARD_W - indent - 12
        local fs = U.fontString(listHolder)
        fs:SetJustifyH("LEFT")
        fs:SetWidth(width)
        U.place(fs, "TOPLEFT", listHolder, "TOPLEFT", CARD_X + indent, -y)
        U.paintText(fs, esc(text), C.text, TITLE_SIZE, "semibold", 0.1, 0.4)
        listPool[#listPool + 1] = fs
        local wraps = 1
        local measured = false
        if fs.GetStringWidth then
            local okW, sw = pcall(fs.GetStringWidth, fs)
            if okW and type(sw) == "number" and sw > 0 then
                wraps = math.ceil(sw / width)
                measured = true
            end
        end
        if not measured and #text > 40 then wraps = 2 end
        if wraps < 1 then wraps = 1 elseif wraps > 4 then wraps = 4 end
        local titleH = wraps * TITLE_LINE
        local metaH = 0
        if type(meta) == "string" and meta ~= "" then
            metaH = 14
            local pinCx = CARD_X + indent + 4
            local pinCy = y + titleH + 2 + 7
            U.disc(listHolder, listPool, "ARTWORK", 1, "metapin" .. (number or 0),
                pinCx, pinCy, 8, 0.612, 0.588, 0.671, 0.85)
            U.disc(listHolder, listPool, "ARTWORK", 2, "metapinin" .. (number or 0),
                pinCx, pinCy, 5, 0.043, 0.052, 0.07, 1)
            local mfs = U.fontString(listHolder)
            mfs:SetJustifyH("LEFT")
            mfs:SetWidth(width - 13)
            U.place(mfs, "LEFT", listHolder, "TOPLEFT", CARD_X + indent + 13, -(y + titleH + 2 + 7))
            U.paintText(mfs, esc(meta), C.dim, 10.5, "regular", 0, 0.35)
            listPool[#listPool + 1] = mfs
        end
        local headH = titleH + (metaH > 0 and (2 + metaH) or 0)
        if number then chip(fs, number, (number or 1) > 1 and not isCurrent, y + headH / 2) end
        y = y + headH
        return titleH
    end
    -- One step card: rounded glass ground drawn once the height is known,
    -- 1px top highlight, an accent rail on the live card only, hover lifts
    -- the ground and shows this hop's map highlight (dest = route order index).
    local cardSeq = 0
    local function cardFrame(dest, muted, isCurrent)
        cardSeq = cardSeq + 1
        local card = U.button(listHolder, "card")
        card:SetSize(CARD_W, 1)
        card:SetPoint("TOPLEFT", listHolder, "TOPLEFT", CARD_X, -y)
        -- Mockup CSS linear-gradient(180deg, top, bottom):
        --   .card       rgba(36,41,56,.86)  -> rgba(20,23,32,.90)
        --   .card.cur   rgba(58,82,92,.66)  -> rgba(18,24,32,.93)
        --   .card.muted rgba(26,29,40,.62)  -> rgba(16,18,26,.70)
        local wash
        if muted then
            wash = { 26 / 255, 29 / 255, 40 / 255, 0.62, 16 / 255, 18 / 255, 26 / 255, 0.70 }
        elseif isCurrent then
            wash = { 58 / 255, 82 / 255, 92 / 255, 0.66, 18 / 255, 24 / 255, 32 / 255, 0.93 }
        else
            wash = { 36 / 255, 41 / 255, 56 / 255, 0.86, 20 / 255, 23 / 255, 32 / 255, 0.90 }
        end
        card._qrWash = wash
        card._qrMuted = muted
        card._qrCurrent = isCurrent
        card._qrDest = dest
        card._qrSeq = cardSeq
        listPool[#listPool + 1] = card
        U.stats.cards = U.stats.cards + 1
        return card
    end
    local function finishCard(card, topY)
        local h = y - topY + CARD_PADB
        card:SetSize(CARD_W, h)
        local wash = card._qrWash
        local seq = card._qrSeq
        local made = {}
        -- box-shadow 0 2px 9px rgba(0,0,0,.32) under every card; the live card
        -- swaps to the accent glow 0 3px 18px rgba(accent,.16).
        if not card._qrMuted and card._qrCurrent then
            U.glow(listHolder, listPool, "BACKGROUND", -3, "cardglow" .. seq,
                CARD_X - 16, topY - 14, CARD_W + 32, h + 28, accR, accG, accB, 0.18)
        elseif not card._qrMuted then
            U.glow(listHolder, listPool, "BACKGROUND", -3, "cardshadow" .. seq,
                CARD_X - 8, topY - 2, CARD_W + 16, h + 16, 0, 0, 0, 0.40)
        end
        -- 1px INSET ring (mockup box-shadow inset 0 0 0 1px): the ring plate
        -- fills the whole card rect and the gradient fill sits 1px inside it,
        -- so the border is never clipped by the list viewport. accent 45% live,
        -- white 6.5% normal, white 4% muted.
        local eg = card._qrMuted and { 1, 1, 1, 0.04 }
            or (card._qrCurrent and { accR, accG, accB, 0.45 } or { 1, 1, 1, 0.065 })
        U.ring(listHolder, listPool, "BACKGROUND", 0, "cardedge" .. seq,
            CARD_X, topY, CARD_W, h, 8, eg[1], eg[2], eg[3], eg[4])
        local kind = U.surfaceGrad(listHolder, listPool, "BACKGROUND", -1, "cardbg" .. seq,
            CARD_X + 1, topY + 1, CARD_W - 2, h - 2, 7,
            wash[1], wash[2], wash[3], wash[4], wash[5], wash[6], wash[7], wash[8], made)
        if not card._qrMuted then
            local hl = U.gradTex(listHolder, "ARTWORK", 0, "cardhl" .. seq)
            hl:SetPoint("TOPLEFT", listHolder, "TOPLEFT", CARD_X + 1, -(topY + 1))
            hl:SetSize(CARD_W - 2, 1)
            U.gradient(hl, "HORIZONTAL", 1, 1, 1, card._qrCurrent and 0.09 or 0.05, 1, 1, 1, 0.03)
            listPool[#listPool + 1] = hl
        end
        local bar
        if not card._qrMuted and card._qrCurrent then
            -- .card.cur::before glow (box-shadow 0 0 12px rgba(accent,.85))
            U.glow(listHolder, listPool, "ARTWORK", 0, "cardbarglow" .. seq,
                CARD_X - 16, topY + 7 - 12, 32, h - 14 + 24, accR, accG, accB, 0.60)
            bar = U.texture(listHolder, "ARTWORK", 0, "cardbar" .. seq)
            bar:SetPoint("TOPLEFT", listHolder, "TOPLEFT", CARD_X, -(topY + 7))
            bar:SetSize(3, h - 14)
            bar:SetColorTexture(accR, accG, accB, 0.95)
            listPool[#listPool + 1] = bar
            U.stats.cardBars = U.stats.cardBars + 1
        end
        local dest = card._qrDest
        local function tint(delta)
            local tr, tg, tb, ta = wash[1] + delta, wash[2] + delta, wash[3] + delta, wash[4]
            local br, bg, bb, ba = wash[5] + delta, wash[6] + delta, wash[7] + delta, wash[8]
            if kind == "round" then
                for i, t in ipairs(made) do
                    if t.SetVertexColor then
                        if i >= 4 and i <= 6 then
                            pcall(t.SetVertexColor, t, 1, 1, 1, 1)
                            U.gradient(t, "VERTICAL", tr, tg, tb, ta, br, bg, bb, ba)
                        elseif i <= 3 then
                            pcall(t.SetVertexColor, t, tr, tg, tb, ta)
                        else
                            pcall(t.SetVertexColor, t, br, bg, bb, ba)
                        end
                    end
                end
            else
                local t = made[1]
                if t then U.gradient(t, "VERTICAL", tr, tg, tb, ta, br, bg, bb, ba) end
            end
        end
        if dest then
            local highlights = hopHighlights
            card:SetScript("OnEnter", function()
                for _, tex in ipairs(highlights[dest] or {}) do tex:Show() end
                tint(0.045)
            end)
            card:SetScript("OnLeave", function()
                for _, tex in ipairs(highlights[dest] or {}) do tex:Hide() end
                tint(0)
            end)
        end
        card._qrBg = made[1]
        card._qrBgList = made
        card._qrBar = bar
        card._qrH = h
        card._qrW = CARD_W
        y = y + CARD_PADB + CARD_GAP
    end
    -- Secondary groups (in progress, inside, item steps, warnings) sit in the
    -- mockup .inset: radius 8, padding 8 11, rgba(6,8,12,.55) + ring white .045
    -- (amber gradient + warn ring for warnings).
    local INSET_PADX, INSET_PADT, INSET_PADB = 11, 8, 8
    local insetSeq = 0
    local function insetStart(amber)
        local top = y
        insetSeq = insetSeq + 1
        y = top + INSET_PADT
        return { top = top, amber = amber, seq = insetSeq }
    end
    local function insetEnd(group)
        if not group then return end
        local h = y - group.top + INSET_PADB
        local seq = group.seq
        if group.amber then
            local wr, wg, wb = U.hexRGB(C.warn)
            U.ring(listHolder, listPool, "BACKGROUND", 3, "insetRingA" .. seq,
                CARD_X, group.top, CARD_W, h, 8, wr, wg, wb, 0.22)
            -- .inset.warn linear-gradient(180deg, rgba(60,44,18,.32), rgba(24,18,10,.40))
            U.surfaceGrad(listHolder, listPool, "BACKGROUND", 2, "insetA" .. seq,
                CARD_X + 1, group.top + 1, CARD_W - 2, h - 2, 7,
                60 / 255, 44 / 255, 18 / 255, 0.32, 24 / 255, 18 / 255, 10 / 255, 0.40)
            U.stats.insetsAmber = U.stats.insetsAmber + 1
        else
            U.ring(listHolder, listPool, "BACKGROUND", 3, "insetRingS" .. seq,
                CARD_X, group.top, CARD_W, h, 8, 1, 1, 1, 0.045)
            -- .inset flat rgba(6,8,12,.55)
            U.surface(listHolder, listPool, "BACKGROUND", 2, "insetS" .. seq,
                CARD_X + 1, group.top + 1, CARD_W - 2, h - 2, 7, 6 / 255, 8 / 255, 12 / 255, 0.55)
            U.stats.insetsSlate = U.stats.insetsSlate + 1
        end
        y = group.top + h + 10
    end

    if pricing then
        line("Planning routes...", accHex, 0, 13)
        line("Steps appear here as soon as pricing finishes.", C.muted)
    elseif not hasDun then
        line("No dungeon selected.", accHex, 0, 13)
        line("Open the Dungeon Journal and choose a dungeon.", C.muted)
    elseif not act and not plan then
        line("No plan yet.", accHex)
        line("Press Plan pickups. The route, locked steps, in-progress quests and completed quests appear here; full notes still print in chat. Tip: open any dungeon in DungeonJournal and click the Dungeon Preflight logo button in its Quests panel to plan it here.", C.muted)
    else
        if Sunken.lastHearth and ns.HearthHint and ns.HearthHint.Lines then
            local hintLines = ns.HearthHint.Lines(Sunken.lastHearth)
            if #hintLines > 0 then
                local hh = Sunken.lastHearth
                local saves = nil
                if hh.action == "bind" and type(hh.saving) == "number" and hh.saving > 0 then
                    local mins = math.floor(hh.saving / 60)
                    local secs = math.floor(hh.saving - mins * 60 + 0.5)
                    if secs == 0 then
                        saves = "SAVES " .. mins .. "m"
                    else
                        saves = "SAVES " .. mins .. "m " .. string.format("%02d", secs) .. "s"
                    end
                end
                heading("HEARTHSTONE", nil, nil, nil, saves, "flame")
                local tipTop = y
                local textX = CARD_X + 12 + 26 + 10
                local textW = CARD_W - 12 - 26 - 10 - 12
                -- .tip padding 10 12: the first line starts 10px below the top.
                y = tipTop + 10
                for li, ln in ipairs(hintLines) do
                    if li == 2 then
                        y = y + 3          -- .t2 margin-top 3
                    elseif li == 3 then
                        y = y + 5          -- .t3 margin-top 5
                    elseif li > 3 then
                        y = y + 3
                    end
                    if li == 1 then
                        line(ln.text, C.text, textX, 12, textW, "semibold") -- .t1 12/700 white
                    elseif li == 2 then
                        line(ln.text, C.muted, textX, 11, textW, "regular") -- .t2 11 text-2
                    else
                        line(ln.text, C.dim, textX, 10, textW, "regular")   -- .t3 10 text-3
                    end
                end
                local tipH = y - tipTop + 10
                -- .tip: inset accent .24 ring (plate = tip rect) + gradient fill
                -- 1px inside: rgba(46,60,72,.62) -> rgba(18,24,32,.86)
                U.ring(listHolder, listPool, "BACKGROUND", 5, "hearthtipe", CARD_X, tipTop,
                    CARD_W, tipH, 8, accR, accG, accB, 0.24)
                U.surfaceGrad(listHolder, listPool, "BACKGROUND", 2, "hearthtip",
                    CARD_X + 1, tipTop + 1, CARD_W - 2, tipH - 2, 7,
                    46 / 255, 60 / 255, 72 / 255, 0.62, 18 / 255, 24 / 255, 32 / 255, 0.86)
                local tx, ty = CARD_X + 12, tipTop + 10
                -- .tip .hs background rgba(accent,.12) + inset accent .35 ring
                U.surface(listHolder, listPool, "BACKGROUND", 4, "hearstattile", tx, ty, 26, 26, 8,
                    accR, accG, accB, 0.12)
                U.ring(listHolder, listPool, "BACKGROUND", 5, "hearstri", tx, ty,
                    26, 26, 8, accR, accG, accB, 0.35)
                U.glow(listHolder, listPool, "ARTWORK", 1, "hearthtileglow", tx + 2, ty + 2,
                    22, 22, accR, accG, accB, 0.24)
                local fl = U.texture(listHolder, "ARTWORK", 3, "hearthflame")
                if fl.SetTexture then pcall(fl.SetTexture, fl, U.flamePath) end
                if fl.ClearAllPoints then fl:ClearAllPoints() end
                fl:SetPoint("TOPLEFT", listHolder, "TOPLEFT", tx + 6, -(ty + 6))
                fl:SetSize(14, 14)
                if fl.SetVertexColor then pcall(fl.SetVertexColor, fl, accR, accG, accB, 1) end
                listPool[#listPool + 1] = fl
                y = y + 10 + 12
            end
        end
        local completedList = (act and act.completed) or {}
        if #completedList > 0 then
            -- Collapsible DONE section, collapsed by default; the marker
            -- mirrors the state so the header reads as clickable.
            local collapsed = U.state.doneCollapsed ~= false
            heading("DONE", #completedList, function()
                U.state.doneCollapsed = not (U.state.doneCollapsed ~= false)
                local db = DungeonPreflightDB
                if type(db) == "table" then
                    db.ui = db.ui or {}
                    db.ui.doneCollapsed = U.state.doneCollapsed
                end
                render()
            end, C.done, collapsed and "\226\128\186" or "\226\140\132", "\226\156\147")
            if not collapsed then
                local doneR, doneG, doneB = U.hexRGB(C.done)
                local group = insetStart(false)
                for _, q in ipairs(completedList) do
                    local top = y
                    U.disc(listHolder, listPool, "ARTWORK", 3, "donedot" .. top,
                        CARD_X + 11 + 3, top + 8, 6, doneR, doneG, doneB, 1)
                    line(q.name, C.muted, CARD_X + 11 + 14, 11.5, CARD_W - 11 - 14 - 12)
                end
                insetEnd(group)
            end
        end

        if #stops > 0 then
            heading("NEXT", #stops .. (#stops == 1 and " stop" or " stops"), nil, nil, nil, "\226\134\146")
            for i, stop in ipairs(stops) do
                local cardTop = y
                local cardIsCurrent = (currentIndex ~= nil and i == currentIndex)
                    or (currentIndex == nil and i == 1)
                local card = cardFrame(i, false, cardIsCurrent)
                y = y + CARD_PADT
                local where = zoneName(stop.z)
                if type(stop.x) == "number" and type(stop.y) == "number" then
                    where = where .. " \194\183 " .. string.format("%.1f,%.1f", stop.x, stop.y)
                end
                titleRow(stop.npc or "stop", where, i, cardIsCurrent)
                if currentIndex ~= nil and i == currentIndex then
                    local nfs = U.fontString(listHolder)
                    U.paintText(nfs, "NOW", U.GLASS.ink, 9, "semibold", 1.0, false)
                    listPool[#listPool + 1] = nfs
                    local nowW = math.floor(U.measure(nfs, "NOW") + 14)
                    local nx = CARD_X + CARD_W - 12 - nowW
                    local ny = cardTop + CARD_PADT + 3
                    U.glow(listHolder, listPool, "ARTWORK", 1, "nowglow" .. i,
                        nx - 10, ny - 10, nowW + 20, 36, accR, accG, accB, 0.55)
                    U.surface(listHolder, listPool, "ARTWORK", 2, "nowpill" .. i,
                        nx, ny, nowW, 16, 8, accR, accG, accB, 0.95)
                    nfs:SetJustifyH("CENTER")
                    nfs:SetWidth(nowW)
                    U.place(nfs, "LEFT", listHolder, "TOPLEFT", nx, -(ny + 8))
                    U.stats.nowPills = U.stats.nowPills + 1
                end
                local legs = plan and plan.travel and plan.travel[i] or nil
                if legs then
                    y = y + 6
                    for li, leg in ipairs(legs) do
                        if li > 1 then y = y + 2 end
                        local lt = y
                        local modeX = CARD_X + CARD_PADX + CHIP + 9
                        -- .leg .mode: 16x16 radius 5 tile at the rows indent
                        U.surface(listHolder, listPool, "ARTWORK", 0, "legtile" .. cardSeq .. "_" .. li,
                            modeX, lt, 16, 16, 5, 1, 1, 1, 0.06)
                        -- Travel legs read muted so the quest objective
                        -- lines (white) are the loudest thing on the card.
                        line(leg.text, C.dim, modeX + 16 + 7, 11, CARD_W - (modeX + 16 + 7) - 12 - 40)
                        glyphTex(modeX + (16 - GLYPH) / 2, lt + 8, legGlyphKind(leg), leg.text)
                        if type(leg.seconds) == "number" and leg.seconds > 0 then
                            local dur = fmtTime(leg.seconds)
                            local dfs = U.fontString(listHolder)
                            U.paintText(dfs, dur, C.muted, 9.5, "semibold", 0, 0.25)
                            listPool[#listPool + 1] = dfs
                            local dw = math.floor(U.measure(dfs, dur) + 12)
                            U.surface(listHolder, listPool, "ARTWORK", 1, "durpill" .. cardSeq .. "_" .. li,
                                CARD_X + CARD_W - 12 - dw, lt + 1, dw, 14, 7, 0.165, 0.175, 0.21, 0.96)
                            dfs:SetJustifyH("CENTER")
                            dfs:SetWidth(dw)
                            U.place(dfs, "LEFT", listHolder, "TOPLEFT", CARD_X + CARD_W - 12 - dw, -(lt + 8))
                        end
                    end
                end
                local whats = stop.actions and table.concat(stop.actions, "; ") or ""
                if whats ~= "" then
                    whats = whats:gsub("^%l", string.upper)
                        :gsub("; %l", function(s) return "; " .. string.upper(s:sub(3, 3)) end)
                    y = y + 4
                    local lt = y
                    local objX = CARD_X + CARD_PADX + CHIP + 9
                    local objW = CARD_W - objX - 12 - 14
                    U.glow(listHolder, listPool, "ARTWORK", 1, "objglow" .. cardSeq,
                        objX - 3 - 4, lt + 5 - 4, 14, 14, accR, accG, accB, 0.55)
                    U.disc(listHolder, listPool, "ARTWORK", 2, "objdot" .. cardSeq,
                        objX + 3, lt + 8, 6, accR, accG, accB, 1)
                    line(whats, C.text, objX + 6 + 8, 12, objW)
                end
                -- Substeps of the current step (step 1) that already finished
                -- stay on the card, greyed out.
                if i == 1 and type(stop.doneSubsteps) == "table" then
                    for _, sub in ipairs(stop.doneSubsteps) do
                        local txt = type(sub.label) == "string" and sub.label or ""
                        if txt ~= "" then
                            txt = txt:gsub("^%l", string.upper)
                            y = y + 4
                            local lt = y
                            local objX = CARD_X + CARD_PADX + CHIP + 9
                            U.disc(listHolder, listPool, "ARTWORK", 2, "subdot" .. cardSeq,
                                objX + 3, lt + 8, 6, 1, 1, 1, 0.25)
                            line(txt, C.dim, objX + 6 + 8, 12, CARD_W - objX - 6 - 8 - 12)
                        end
                    end
                end
                finishCard(card, cardTop)
            end
        else
            heading("NEXT", nil, nil, nil, nil, "\226\134\146")
            line("No routeable stops right now. See notes in chat.", C.muted)
        end

        if #futureSteps > 0 then
            heading("LOCKED", #futureSteps, nil, C.dim, nil, "dot")
            for i, step in ipairs(futureSteps) do
                local loc = step.location or {}
                local tail = ""
                if loc.npc or loc.z then
                    tail = " - " .. (loc.npc or "quest giver") .. ", " .. zoneName(loc.z)
                    if type(loc.x) == "number" and type(loc.y) == "number" then
                        tail = tail .. " " .. string.format("%.1f,%.1f", loc.x, loc.y)
                    end
                end
                local cardTop = y
                local card = cardFrame(nil, true)
                y = y + CARD_PADT
                line((#stops + i) .. " \194\183 " .. step.name .. tail, C.dim, CARD_PADX, 12)
                local lockReason
                -- depth is chain depth (1 = root quest), not a stop number:
                -- deeper steps wait on prerequisite quests, root steps are
                -- simply not taken yet.
                if type(step.depth) == "number" and step.depth > 1 then
                    lockReason = "Unlocks after prerequisite quests"
                elseif step.kind == "take" then
                    lockReason = "Not taken yet"
                end
                if lockReason then
                    line(lockReason, C.dim, CARD_PADX + CHIP + 9, 11)
                end
                finishCard(card, cardTop)
            end
        end

        local stopQuests = {}
        for _, stop in ipairs(stops) do
            for _, id in ipairs(stop.questIDs or {}) do stopQuests[id] = true end
        end

        local inProgress = {}
        if act and act.inProgress then
            for _, q in ipairs(act.inProgress) do
                if not stopQuests[q.id] then inProgress[#inProgress + 1] = q end
            end
        end
        if #inProgress > 0 then
            heading("IN PROGRESS", #inProgress, nil, C.warn, nil, "dot")
            local group = insetStart(true)
            for _, q in ipairs(inProgress) do
                local why = q.code or "in progress"
                if q.code == "objective_unknown" or q.code == "objective_missing" then
                    why = "objective location unknown"
                elseif q.code == "objective_item" then
                    why = "objective is item-based"
                end
                line(q.name .. " - " .. why, C.warn, INSET_PADX)
            end
            insetEnd(group)
        end

        if act and act.inside and #act.inside > 0 then
            heading("INSIDE " .. string.upper((act.dungeonName or dungeonName()):gsub("|", "/")), #act.inside, nil, nil, nil, "dot")
            local group = insetStart(false)
            for _, q in ipairs(act.inside) do
                line(q.name .. " - inside (no outside stop)", C.muted, INSET_PADX)
            end
            insetEnd(group)
        end

        if act and act.itemSteps and #act.itemSteps > 0 then
            heading("ITEM STEPS", #act.itemSteps, nil, C.warn, nil, "dot")
            local group = insetStart(true)
            for _, s in ipairs(act.itemSteps) do
                local itemName = (s.item and s.item.name) or s.name or ("item " .. tostring(s.id))
                line("Acquire " .. itemName .. " for quest " .. tostring(s.forQuest)
                    .. (s.inside and " (inside)" or ""), C.warn, INSET_PADX)
            end
            insetEnd(group)
        end

        if act and act.snapshotWarnings and #act.snapshotWarnings > 0 then
            heading("WARNINGS", #act.snapshotWarnings, nil, C.warn, nil, "dot")
            local group = insetStart(true)
            for _, w in ipairs(act.snapshotWarnings) do
                line(w, C.warn, INSET_PADX)
            end
            insetEnd(group)
        end
    end

    local colH = math.max(10, y + 16)
    listHolder:SetHeight(colH)
    listScroll:SetVerticalScroll(0)

    -- Single world-map overview: the top-level map (world) holding the
    -- route, drawn from client map art, with every stop plotted through
    -- its zone rect on that map (directly, or composed via its continent
    -- rect). Stops under a different top map are listed under the map
    -- instead of being plotted at invented positions.
    local origin = plan and plan.origin or nil
    if not origin and ns.PlayerSpot then
        local ok, spot = pcall(ns.PlayerSpot)
        if ok then origin = spot end
    end
    if origin and type(issecretvalue) == "function"
        and (issecretvalue(origin.x) or issecretvalue(origin.y) or issecretvalue(origin.z)) then
        origin = nil
    end

    local topCount, topOrder = {}, {}
    local function noteTop(mapID)
        local top = topOf(mapID)
        if top ~= nil and topCount[top] == nil then
            topCount[top] = 0
            topOrder[#topOrder + 1] = top
        end
        return top
    end
    for _, stop in ipairs(stops) do
        local top = noteTop(stop.z)
        if top ~= nil then topCount[top] = topCount[top] + 1 end
    end
    for _, step in ipairs(futureSteps) do
        if step.location then noteTop(step.location.z) end
    end
    local bestTop, bestCount
    for _, top in ipairs(topOrder) do
        if not bestCount or topCount[top] > bestCount then
            bestTop, bestCount = top, topCount[top]
        end
    end

    local topInfo = bestTop and mapInfo(bestTop) or nil
    local topName = (topInfo and topInfo.name) or "World map"
    if hasDun then
        -- .map-pill: left 10 top 10, padding 5 9, radius 6, ring white .09,
        -- bg rgba(7,9,14,.72), 5px accent dot with glow, 9.5/700 +1.25 accent.
        local mapTitleText = string.upper(esc(topName)) .. " \194\183 ROUTE OVERVIEW"
        U.paintText(mapCanvasTitle, mapTitleText, accHex, 9.5, "semibold", 1.25, 0.35)
        local tw = math.floor(U.measure(mapCanvasTitle, mapTitleText) + 2)
        local pw = 9 + 5 + 6 + tw + 9
        U.surface(mapCanvas, mapPool, "ARTWORK", 3, "mappill", 10, 10, pw, 21, 6,
            7 / 255, 9 / 255, 14 / 255, 0.72)
        U.ring(mapCanvas, mapPool, "ARTWORK", 5, "mapringpill", 10, 10, pw, 21, 6, 1, 1, 1, 0.09)
        U.place(mapCanvasTitle, "LEFT", mapCanvas, "TOPLEFT", 30, -20.5)
        U.glow(mapCanvas, mapPool, "ARTWORK", 3, "mapdotglow", 13.5, 12.5, 16, 16, accR, accG, accB, 0.70)
        -- 5px dot drawn as the U+25CF glyph: a font vector stays a clean round
        -- anti-aliased circle at 5px where a texture quad samples blocky.
        local mdot = U.fontString(mapCanvas)
        mdot:SetJustifyH("CENTER")
        mdot:SetWidth(10)
        U.place(mdot, "LEFT", mapCanvas, "TOPLEFT", 16.5, -20.5)
        U.paintText(mdot, "\226\151\143", accHex, 6, "semibold", 0, 0.2)
        mapPool[#mapPool + 1] = mdot
    else
        U.paintText(mapCanvasTitle, "", accHex, 9.5)
    end

    local layer = bestTop and artLayer(bestTop) or nil
    local viewW = U.state.minimized and U.state.minW or CANVAS_W
    local plotW = viewW
    local plotH = U.GEO.mapH
    local showLegend = hasDun and #stops > 0
    local legendH = showLegend and 46 or 0
    local canvasH = plotH
    mapCanvas:SetSize(viewW, canvasH)
    curCanvasH = canvasH
    if not hasDun then
        local hint = U.fontString(mapCanvas)
        hint:SetJustifyH("CENTER")
        hint:SetWidth(plotW)
        U.place(hint, "TOPLEFT", mapCanvas, "TOPLEFT", PLOT_X,
            -(PLOT_Y + math.floor(plotH / 2) - 8))
        U.paintText(hint, "Route map appears once a dungeon is selected", C.dim, 12)
        mapPool[#mapPool + 1] = hint
    end
    curPlotW, curPlotH = plotW, plotH
    -- .mapcard box-shadow: 0 14px 34px rgba(0,0,0,.5), on the panel frame so
    -- it renders above the shell background and below the map scroll child.
    U.glow(frame, mapPool, "BACKGROUND", 0, "mapshadow", 398, 88, 560, 364, 0, 0, 0, 0.78)
    -- .mapcard::after: baked radial + top/bottom linear vignette (df-mapvig.tga)
    -- stretched over the 536x338 card.
    do
        local vig = U.texture(mapCanvas, "ARTWORK", 4, "mapvig")
        vig:SetPoint("TOPLEFT", mapCanvas, "TOPLEFT", PLOT_X, -PLOT_Y)
        vig:SetSize(plotW, plotH)
        local okV, resV = false, false
        if vig.SetTexture then okV, resV = pcall(vig.SetTexture, vig, U.mapVigPath) end
        if okV and resV ~= false then
            if vig.SetVertexColor then pcall(vig.SetVertexColor, vig, 1, 1, 1, 1) end
        else
            vig:SetColorTexture(0.016, 0.024, 0.039, 0.16)
        end
        mapPool[#mapPool + 1] = vig
    end
    do
        local cs = 20   -- 20/24 of the 24px df-corner (radius 12) = radius 10
        local corners = {
            { "mapc-tl", PLOT_X, PLOT_Y, 0, 1, 0, 1 },
            { "mapc-tr", PLOT_X + plotW - cs, PLOT_Y, 1, 0, 0, 1 },
            { "mapc-bl", PLOT_X, PLOT_Y + plotH - cs, 0, 1, 1, 0 },
            { "mapc-br", PLOT_X + plotW - cs, PLOT_Y + plotH - cs, 1, 0, 1, 0 },
        }
        for _, cc in ipairs(corners) do
            local t = U.texture(mapCanvas, "ARTWORK", 6, cc[1])
            t:SetPoint("TOPLEFT", mapCanvas, "TOPLEFT", cc[2], -cc[3])
            t:SetSize(cs, cs)
            local sr, sg, sb = U.shellTint(U.GEO.mapY + cc[3] + cs / 2)
            local okC, resC = false, false
            if t.SetTexture then okC, resC = pcall(t.SetTexture, t, U.cornerPath) end
            if okC and resC ~= false then
                if t.SetVertexColor then pcall(t.SetVertexColor, t, sr, sg, sb, 1) end
                if t.SetTexCoord then pcall(t.SetTexCoord, t, cc[4], cc[5], cc[6], cc[7]) end
            else
                t:SetColorTexture(sr, sg, sb, 1)
            end
            mapPool[#mapPool + 1] = t
        end
        local function ringLine(role, x, y, w, h)
            local t = U.texture(mapCanvas, "ARTWORK", 5, role)
            t:SetPoint("TOPLEFT", mapCanvas, "TOPLEFT", x, -y)
            t:SetSize(w, h)
            t:SetColorTexture(accR, accG, accB, 0.22)
            mapPool[#mapPool + 1] = t
        end
        ringLine("mapring-t", PLOT_X + 10, PLOT_Y, plotW - 20, 1)
        ringLine("mapring-b", PLOT_X + 10, PLOT_Y + plotH - 1, plotW - 20, 1)
        ringLine("mapring-l", PLOT_X, PLOT_Y + 10, 1, plotH - 20)
        ringLine("mapring-r", PLOT_X + plotW - 1, PLOT_Y + 10, 1, plotH - 20)
    end
    if U.state.minimized then
        -- Map-only window: a 24px drag strip + the map column, no list or
        -- action buttons. Ctrl+wheel on the map changes the width (minW).
        frame:SetSize(viewW + 16, 30 + canvasH + legendH + 8)
        mapScroll:SetSize(viewW, canvasH + legendH)
        if mapHolder then mapHolder:SetWidth(viewW) end
        -- Keep the drag strip clear of the Maximize button on the right.
        if minBar then minBar:SetSize(math.max(80, viewW - 92), 24) end
    end
    if dungeonName() ~= mapViewDungeon then
        mapViewDungeon = dungeonName()
        mapZoom, mapPanX, mapPanY = 1, 0.5, 0.5
    end
    clampMapPan()
    local art = layer and drawMapArt(bestTop, plotW, plotH, mapZoom, mapPanX, mapPanY) or nil
    if art then
        curArtW, curArtH = art.w, art.h
        if mapZoom and mapZoom > 0 then
            curBaseArtW, curBaseArtH = art.w / mapZoom, art.h / mapZoom
        else
            curBaseArtW, curBaseArtH = art.w, art.h
        end
    else
        curArtW, curArtH = 0, 0
        curBaseArtW, curBaseArtH = 0, 0
    end
    local schematic = false
    local function plotPoint(mapID, fx, fy)
        if bestTop == nil then return nil, "top" end
        if topOf(mapID) ~= bestTop then return nil, "top" end
        local fracX, fracY
        local minX, maxX, minY, maxY = rectOnContinent(mapID, bestTop)
        if minX then
            fracX = minX + (fx / 100) * (maxX - minX)
            fracY = minY + (fy / 100) * (maxY - minY)
        else
            local cont = continentOf(mapID)
            local zMinX, zMaxX, zMinY, zMaxY
            local cMinX, cMaxX, cMinY, cMaxY
            if cont then
                zMinX, zMaxX, zMinY, zMaxY = rectOnContinent(mapID, cont)
                cMinX, cMaxX, cMinY, cMaxY = rectOnContinent(cont, bestTop)
            end
            if zMinX and cMinX then
                local contFracX = zMinX + (fx / 100) * (zMaxX - zMinX)
                local contFracY = zMinY + (fy / 100) * (zMaxY - zMinY)
                fracX = cMinX + contFracX * (cMaxX - cMinX)
                fracY = cMinY + contFracY * (cMaxY - cMinY)
            else
                fracX, fracY = fx / 100, fy / 100
                schematic = true
            end
        end
        if fracX < -0.05 or fracX > 1.05 or fracY < -0.05 or fracY > 1.05 then return nil, "view" end
        local px, py
        if art then
            px, py = art.left + fracX * art.w, art.top + fracY * art.h
        else
            px, py = PLOT_X + fracX * plotW, PLOT_Y + fracY * plotH
        end
        if px < PLOT_X - 4 or px > PLOT_X + plotW + 4
            or py < PLOT_Y - 4 or py > PLOT_Y + plotH + 4 then
            return nil, "view"
        end
        return px, py
    end

    mapProjectFn = plotPoint
    local offMap, offOrder = {}, {}
    local function noteOffMap(mapID)
        local name = zoneName(mapID)
        if offMap[name] == nil then
            offMap[name] = 0
            offOrder[#offOrder + 1] = name
        end
        offMap[name] = offMap[name] + 1
    end

    local drawStops = pricing and {} or stops
    local plotted = {}
    for i, stop in ipairs(drawStops) do
        local px, py, why = plotPoint(stop.z, secureCount(stop.x), secureCount(stop.y))
        if px then plotted[i] = { x = px, y = py } elseif why == "top" then noteOffMap(stop.z) end
    end
    for i = 2, #drawStops do
        if plotted[i - 1] and plotted[i] and not (plan and plan.travel and plan.travel[i]) then
            U.connector(plotted[i - 1].x, plotted[i - 1].y, plotted[i].x, plotted[i].y,
                accR, accG, accB, 0.65)
        end
    end
    for _, step in ipairs(pricing and {} or futureSteps) do
        local loc = step.location
        if loc and type(loc.x) == "number" and type(loc.y) == "number" then
            local px, py, why = plotPoint(loc.z, loc.x, loc.y)
            if px then
                local fr, fg, fb = darken(accR, accG, accB, 0.55)
                U.plotDisc(px, py, 11, 0.02, 0.03, 0.05, 0.85, 4)
                U.plotDisc(px, py, 7, fr, fg, fb, 0.95, 5)
            elseif why == "top" then
                noteOffMap(loc.z)
            end
        end
    end
    -- Travel legs on the map: every journey mode draws in its own treatment
    -- (walk faint connector, flight solid accent arc, ship/zeppelin/tram/lift
    -- dashed in the mode colour, portal/hearthstone dotted violet) with mode
    -- icons at the leg ends. Legs whose places live on an interior map (the
    -- Deeprun Tram's map 369) are collapsed onto the surface places that
    -- enter and leave that interior, so the tram span draws between the
    -- Ironforge and Stormwind passages instead of vanishing. Stops with no
    -- leg endpoints keep the plain stop-to-stop connector above.
    do
        local iconSeen = {}
        local function iconAt(px, py, kind)
            -- Keep stop badges readable: when the icon lands on or right next
            -- to a plotted stop, push it out past the 15 px badge rim.
            for i = 1, #drawStops do
                local p = plotted[i]
                if p then
                    local dx, dy = px - p.x, py - p.y
                    local d = math.sqrt(dx * dx + dy * dy)
                    if d <= 20 then
                        if d < 0.5 then
                            px, py = p.x + 17, p.y - 15
                        else
                            px, py = p.x + dx * (22 / d), p.y + dy * (22 / d)
                        end
                        break
                    end
                end
            end
            local key = kind .. "@" .. math.floor(px + 0.5) .. "," .. math.floor(py + 0.5)
            if iconSeen[key] then return end
            iconSeen[key] = true
            plotModeIcon(px, py, kind)
        end
        local function addHighlight(dest, tex)
            if dest > #stops then return end
            hopHighlights[dest] = hopHighlights[dest] or {}
            hopHighlights[dest][#hopHighlights[dest] + 1] = tex
            tex:Hide()
            tex.qrHighlight = true
            mapPool[#mapPool + 1] = tex
        end
        local function hiSegment(dest, x1, y1, x2, y2)
            if dest > #stops then return end
            U.drawCurve(x1, y1, x2, y2, 4, 5, accR, accG, accB, 0.95,
                function(tex) addHighlight(dest, tex) end)
        end
        local function ring(dest, px, py)
            if dest > #stops then return end
            local half = 13
            local bars = {
                { px - half, py - half, half * 2, 2 }, { px - half, py + half - 2, half * 2, 2 },
                { px - half, py - half, 2, half * 2 }, { px + half - 2, py - half, 2, half * 2 },
            }
            for _, bar in ipairs(bars) do
                local tex = overlayTex(mapCanvas, 5)
                tex:SetSize(bar[3], bar[4])
                tex:SetPoint("TOPLEFT", mapCanvas, "TOPLEFT", bar[1], -bar[2])
                tex:SetColorTexture(accR, accG, accB, 0.95)
                addHighlight(dest, tex)
            end
        end
        local function placePt(place)
            if not place or type(place.x) ~= "number" or type(place.y) ~= "number" then return nil end
            local px, py = plotPoint(place.z, place.x, place.y)
            if px then return { x = px, y = py } end
            return nil
        end
        -- Visible line for one leg in its mode's colour and stroke; the
        -- hover highlight copy is registered on the destination hop.
        local function legLine(dest, x1, y1, x2, y2, mode)
            local style = U.ModeStyle[mode] or U.ModeStyle.walk
            local cr, cg, cb = accR, accG, accB
            if type(style.color) == "table" then
                cr, cg, cb = style.color[1], style.color[2], style.color[3]
            end
            -- Footpaths read as a soft accent line; rides and portals get the
            -- dark casing so dashes and bright strokes stay crisp on parchment.
            if mode ~= "walk" then
                U.drawCurve(x1, y1, x2, y2, style.thick + 4, 4, 0.012, 0.018, 0.03, 0.5,
                    function(tex) mapPool[#mapPool + 1] = tex end)
            end
            U.drawCurve(x1, y1, x2, y2, style.thick, 5, cr, cg, cb, style.alpha,
                function(tex) mapPool[#mapPool + 1] = tex end, style.dash, style.gap)
            hiSegment(dest, x1, y1, x2, y2)
        end
        local hopCount = #drawStops
        if not pricing and plan and plan.travel and plan.travel[#drawStops + 1] then hopCount = hopCount + 1 end
        for dest = 1, hopCount do
            local legs = plan and plan.travel and plan.travel[dest]
            if legs then
                local prevPt
                if dest == 1 then
                    prevPt = placePt(origin)
                else
                    prevPt = plotted[dest - 1]
                end
                -- Raw projections: a nil where the leg carries a place means
                -- that place is on a map this world view cannot plot (an
                -- interior such as the Deeprun Tram's map 369).
                local rawFrom, rawTo = {}, {}
                for i, leg in ipairs(legs) do
                    rawFrom[i] = placePt(leg.from)
                    rawTo[i] = placePt(leg.to)
                end
                local anchored = plotted[dest] ~= nil
                local run
                local function closeRun(exitPt)
                    if not (run and run.entry and exitPt) then run = nil return end
                    local mode = run.mode or "teleport"
                    local kind = run.mode and travelIconKind(run.mode, run.text) or "teleport"
                    legLine(dest, run.entry.x, run.entry.y, exitPt.x, exitPt.y, mode)
                    iconAt(run.entry.x, run.entry.y, kind)
                    iconAt(exitPt.x, exitPt.y, kind)
                    prevPt = exitPt
                    run = nil
                end
                for i, leg in ipairs(legs) do
                    local mode = leg.mode or "walk"
                    local fromPt, toPt = rawFrom[i], rawTo[i]
                    local missingFrom = leg.from ~= nil and fromPt == nil
                    local missingTo = leg.to ~= nil and toPt == nil
                    if anchored and (missingFrom or missingTo) then
                        -- Leg through an interior map: it belongs to one run
                        -- between the surface point that enters the interior
                        -- and the surface point that leaves it. The transit
                        -- leg inside names the mode drawn across the span.
                        if not run then
                            local entryPt = fromPt or prevPt
                            if entryPt then run = { entry = entryPt } end
                        end
                        if run then
                            if fromPt then
                                if prevPt and not run.entered then
                                    legLine(dest, prevPt.x, prevPt.y, fromPt.x, fromPt.y, "walk")
                                end
                                run.entry, run.entered = fromPt, true
                            end
                            if U.TransitModes[mode] then
                                run.mode, run.text = mode, leg.text
                            end
                            if toPt then
                                closeRun(toPt)
                            elseif missingFrom or missingTo then
                                prevPt = prevPt or run.entry
                            end
                        end
                    else
                        if prevPt and fromPt then
                            legLine(dest, prevPt.x, prevPt.y, fromPt.x, fromPt.y, "walk")
                        end
                        if fromPt and toPt then
                            legLine(dest, fromPt.x, fromPt.y, toPt.x, toPt.y, mode)
                        end
                        -- Mode icons at the leg's mapped ends: both ends for
                        -- rides and portals/passages, destination only for a
                        -- hearthstone.
                        local kind = travelIconKind(mode, leg.text)
                        if mode == "flight" or mode == "boat" or mode == "zeppelin"
                            or mode == "lift" or mode == "tram" then
                            if fromPt then iconAt(fromPt.x, fromPt.y, kind) end
                            if toPt then iconAt(toPt.x, toPt.y, kind) end
                        elseif mode == "teleport" then
                            if fromPt and kind ~= "hearthstone" then iconAt(fromPt.x, fromPt.y, kind) end
                            if toPt then iconAt(toPt.x, toPt.y, kind) end
                        end
                        prevPt = toPt or fromPt or prevPt
                    end
                end
                if run then
                    -- A run with no mapped exit leg closes on the destination
                    -- stop when that stop plots on this map.
                    if plotted[dest] then closeRun(plotted[dest]) else run = nil end
                end
                if plotted[dest] then ring(dest, plotted[dest].x, plotted[dest].y) end
            end
        end
    end
    for i, stop in ipairs(drawStops) do
        if plotted[i] then
            local badgeCurrent = (currentIndex ~= nil and i == currentIndex)
                or (currentIndex == nil and i == 1)
            U.plotBadge(plotted[i].x, plotted[i].y, i, accR, accG, accB, badgeCurrent)
            U.stats.badges = U.stats.badges + 1
            if badgeCurrent then U.stats.halos = U.stats.halos + 1 end
        end
    end
    local youSpot = (ns.PlayerSpot and ns.PlayerSpot()) or origin
    liveDot, liveLabel = nil, nil
    if youSpot and type(youSpot.x) == "number" and type(youSpot.y) == "number" then
        local px, py = plotPoint(youSpot.z, youSpot.x, youSpot.y)
        if px then
            liveDot = U.plotPlayerMarker(px, py)
        end
    end

    local caption
    if bestTop == nil then
        if hasDun then caption = "No routeable stops yet - press Plan pickups" end
    elseif not art then
        caption = "Map artwork unavailable - schematic positions"
    end
    if type(caption) == "string" and caption ~= "" then
        U.paintText(mapCanvasCaption, esc(caption), C.muted, 11)
        mapLabelScrim(mapCanvasCaption, caption, true)
    else
        U.paintText(mapCanvasCaption, "", C.muted, 11)
    end

    local mapY = curCanvasH + 11
    if showLegend then
        local swatches = {
            { label = "walk", kind = "walk" },
            { label = "flight", kind = "flight" },
            { label = "boat / tram", kind = "vehicle" },
            { label = "portal", kind = "portal" },
            { label = "locked", kind = "locked" },
        }
        local lx = 0
        for i, item in ipairs(swatches) do
            local function swTex(role, ox, w, h, r, g, b, a)
                local t = U.texture(mapHolder, "ARTWORK", 1, "lg" .. i .. role)
                t:SetPoint("TOPLEFT", mapHolder, "TOPLEFT", lx + ox, -(mapY + 5))
                t:SetSize(w, h)
                t:SetColorTexture(r, g, b, a)
                mapPool[#mapPool + 1] = t
            end
            if item.kind == "walk" then
                swTex("s", 0, 22, 1.5, accR, accG, accB, 0.55)
            elseif item.kind == "flight" then
                swTex("s", 0, 22, 3, accR, accG, accB, 1)
            elseif item.kind == "vehicle" then
                swTex("s1", 0, 5, 2.5, 1.0, 0.78, 0.30, 0.95)
                swTex("s2", 8, 5, 2.5, 1.0, 0.78, 0.30, 0.95)
                swTex("s3", 16, 5, 2.5, 1.0, 0.78, 0.30, 0.95)
            elseif item.kind == "portal" then
                for d = 0, 4 do swTex("s" .. d, d * 4.5, 2.5, 2.5, 0.78, 0.62, 1.0, 0.95) end
            else
                swTex("s", 0, 22, 2, 1, 1, 1, 0.28)
            end
            local lfs = U.fontString(mapHolder)
            lfs:SetJustifyH("LEFT")
            U.place(lfs, "LEFT", mapHolder, "TOPLEFT", lx + 28, -(mapY + 5))
            U.paintText(lfs, item.label, C.dim, 10.5, "regular", 0, 0.35)
            mapPool[#mapPool + 1] = lfs
            lx = lx + 28 + math.floor(U.measure(lfs, item.label) * 0.82) + 14
        end
        local hint = U.fontString(mapHolder)
        U.place(hint, "LEFT", mapHolder, "TOPLEFT", 0, -(mapY + 14 + 8 + 6))
        U.paintText(hint, "Wheel to zoom \194\183 drag to pan \194\183 double-click to reset", C.faint, 10.5, "regular", 0, 0.25)
        mapPool[#mapPool + 1] = hint
        mapY = mapY + 38
        U.stats.legend = #swatches
    end
    if U.zoomPct then
        U.zoomPct:SetText(string.format("%d%%", math.floor(mapZoom * 100 + 0.5)))
        U.stats.zoomButtons = (U.zoomButtons and #U.zoomButtons) or 0
    end
    for _, name in ipairs(offOrder) do
        local fs = U.fontString(mapHolder)
        U.place(fs, "TOPLEFT", mapHolder, "TOPLEFT", 6, -mapY)
        U.paintText(fs, "Off this map: " .. esc(name) .. " (" .. offMap[name] .. ")", C.muted, 11)
        mapPool[#mapPool + 1] = fs
        mapY = mapY + 17
    end
    mapHolder:SetHeight(math.max(10, mapY + 8))
    mapScroll:SetVerticalScroll(0)
    for _, updateThumb in ipairs(scrollThumbUpdaters) do updateThumb() end
end


-- Minimized ("map only") mode state lives on U (already a render upvalue,
-- so Lua 5.1's 60-upvalue budget for render() is untouched). minW is the
-- map width in pixels, changed with Ctrl+wheel in minimized mode.
U.state = { minimized = false, minW = 536, doneCollapsed = true }
local MIN_W_MIN, MIN_W_MAX = 320, 820

local function saveFramePos()
    if DungeonPreflightDB and frame and frame.GetPoint then
        local _, _, _, px, py = frame:GetPoint()
        if type(px) == "number" and type(py) == "number" then
            DungeonPreflightDB.ui = DungeonPreflightDB.ui or {}
            DungeonPreflightDB.ui.x, DungeonPreflightDB.ui.y = px, py
        end
    end
end

local function setMinimized(on)
    local mini = on and true or false
    U.state.minimized = mini
    if not frame then return end
    local function show(obj, v)
        if not obj then return end
        if v then obj:Show() else obj:Hide() end
    end
    show(title, not mini)
    show(U.brand, not mini)
    show(U.logo, not mini)
    show(subtitle, not mini)
    show(hairline, not mini)
    show(listScroll, not mini)
    show(mapScroll, true)
    if mapHolder then show(mapHolder, true) end
    show(U.dividerTex, not mini)
    show(closeButton, not mini)
    show(minimizeBtn, not mini)
    show(maximizeBtn, mini)
    show(minBar, mini)
    for _, b in ipairs(flatButtons) do show(b, not mini) end
    if mapScroll then
        if mapScroll.ClearAllPoints then mapScroll:ClearAllPoints() end
        if mini then
            mapScroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -30)
        else
            mapScroll:SetPoint("TOPLEFT", frame, "TOPLEFT", U.GEO.mapX, -U.GEO.mapY)
            mapScroll:SetSize(U.GEO.mapW, U.GEO.mapScrollH)
            if mapHolder then mapHolder:SetWidth(U.GEO.mapW) end
            frame:SetSize(U.GEO.W, U.GEO.H)
        end
    end
    render()
end

local lastPanRefresh = 0
local lastClickAt
local function refreshAfterMapMove()
    local lv, mv = 0, 0
    if listScroll and listScroll.GetVerticalScroll then
        local ok, v = pcall(listScroll.GetVerticalScroll, listScroll)
        if ok and type(v) == "number" then lv = v end
    end
    if mapScroll and mapScroll.GetVerticalScroll then
        local ok, v = pcall(mapScroll.GetVerticalScroll, mapScroll)
        if ok and type(v) == "number" then mv = v end
    end
    render()
    if listScroll then listScroll:SetVerticalScroll(lv) end
    if mapScroll then mapScroll:SetVerticalScroll(mv) end
end

-- Zoom helpers shared by the wheel handler and the on-map zoom toolbar.
U.zoomBy = function(factor)
    local nz = mapZoom * factor
    if nz < 1 then nz = 1 elseif nz > 8 then nz = 8 end
    if nz == mapZoom then return end
    mapZoom = nz
    clampMapPan()
    refreshAfterMapMove()
end
U.resetZoom = function()
    mapZoom, mapPanX, mapPanY = 1, 0.5, 0.5
    refreshAfterMapMove()
end

Sunken.MapView = function() return mapZoom, mapPanX, mapPanY end

function Sunken.Open()
    if not frame then
        frame = CreateFrame("Frame", "DungeonPreflightSunkenFrame", UIParent, "BackdropTemplate")
        frame:SetSize(U.GEO.W, U.GEO.H)
        frame:SetFrameStrata("DIALOG")
        if frame.SetClampedToScreen then frame:SetClampedToScreen(true) end
        -- Solid 90% panel fill with a thin 1px accent border by explicit
        -- backdrop (not the themed Shell border), in the live EUI panel
        -- colour/accent when skinning is available.
        do
            local r, g, b = panelColor()
            local ar, ag, ab = accent()
            frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
            frame:SetBackdropColor(r, g, b, 0.90)
            frame:SetBackdropBorderColor(0, 0, 0, 1)
        end
        frame:EnableMouse(true)
        frame:SetMovable(true)
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
        frame:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            if DungeonPreflightDB and frame.GetPoint then
                local _, _, _, px, py = frame:GetPoint()
                if type(px) == "number" and type(py) == "number" then
                    DungeonPreflightDB.ui = DungeonPreflightDB.ui or {}
                    DungeonPreflightDB.ui.x, DungeonPreflightDB.ui.y = px, py
                end
            end
        end)
        local savedX, savedY
        if type(DungeonPreflightDB) == "table" and type(DungeonPreflightDB.ui) == "table" then
            savedX, savedY = DungeonPreflightDB.ui.x, DungeonPreflightDB.ui.y
        end
        if type(savedX) == "number" and type(savedY) == "number" then
            frame:SetPoint("CENTER", UIParent, "CENTER", savedX, savedY)
        else
            frame:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
        end
        if type(DungeonPreflightDB) == "table" and type(DungeonPreflightDB.ui) == "table"
            and type(DungeonPreflightDB.ui.minW) == "number" then
            local mw = math.floor(DungeonPreflightDB.ui.minW)
            if mw < MIN_W_MIN then mw = MIN_W_MIN elseif mw > MIN_W_MAX then mw = MIN_W_MAX end
            U.state.minW = mw
        end

        subtitle = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        subtitle:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -42)
        subtitle:SetText("")
        subtitle:Hide()

        hairline = frame:CreateTexture(nil, "ARTWORK")
        hairline:SetSize(556, 1)
        hairline:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -73)
        local hr, hg, hb = accent()
        hairline:SetColorTexture(1, 1, 1, 1)

        -- Pricing progress: a 2px accent bar under the hairline, filled by
        -- done/total while the planner prices the route.
        U.loaderBarBg = frame:CreateTexture(nil, "ARTWORK")
        U.loaderBarBg:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -71)
        U.loaderBarBg:SetSize(928, 2)
        U.loaderBarBg:SetColorTexture(hr, hg, hb, 0.16)
        U.loaderBarBg:Hide()
        U.loaderBarFill = frame:CreateTexture(nil, "ARTWORK")
        U.loaderBarFill:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -71)
        U.loaderBarFill:SetSize(2, 2)
        U.loaderBarFill:SetColorTexture(hr, hg, hb, 0.92)
        U.loaderBarFill:Hide()

        loaderFrame = CreateFrame("Frame", nil, frame)
        loaderFrame:SetSize(12, 12)
        loaderFrame:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -40, -52)
        local lr, lg, lb = accent()
        local spinnerDots = {}
        for i = 1, 8 do
            local dot = loaderFrame:CreateTexture(nil, "ARTWORK")
            dot:SetSize(3, 3)
            local a = (i - 1) * 0.785398
            dot:SetPoint("TOPLEFT", loaderFrame, "TOPLEFT",
                4.5 + math.cos(a) * 5, -(4.5 - math.sin(a) * 5))
            dot:SetColorTexture(lr, lg, lb, 1)
            spinnerDots[i] = dot
        end
        loaderFrame:SetScript("OnUpdate", function(_, elapsed)
            if not loaderActive then return end
            loaderAngle = (loaderAngle + (type(elapsed) == "number" and elapsed or 0) * 3.5) % 6.2832
            for i, dot in ipairs(spinnerDots) do
                local a = loaderAngle + (i - 1) * 0.785398
                dot:SetPoint("TOPLEFT", loaderFrame, "TOPLEFT",
                    4.5 + math.cos(a) * 5, -(4.5 - math.sin(a) * 5))
                dot:SetColorTexture(lr, lg, lb, 0.30 + 0.70 * ((math.sin(a) + 1) / 2))
            end
        end)
        loaderFrame:Hide()
        loaderText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        loaderText:SetJustifyH("RIGHT")
        loaderText:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -58, -50)
        loaderText:SetText("")
        loaderText:Hide()

        -- Close button: 24px icon button (drawn X), same widget as
        -- minimize/maximize so the three window controls read as a set.
        closeButton = iconButton(frame, "close", "TOPRIGHT", "TOPRIGHT", -12, -12, function()
            isOpen = false
            frame:Hide()
        end)

        -- Addon logo (same artwork as the CurseForge avatar) in the header,
        -- left of the brand caption / dungeon title. Path is built from the
        -- addon folder name so any install folder works.
        U.logo = frame:CreateTexture(nil, "ARTWORK")
        U.logo:SetSize(28, 28)
        U.logo:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, -17)
        if U.logo.SetTexture then
            pcall(U.logo.SetTexture, U.logo, ADDON_TEXTURE_DIR .. "Logo")
        end

        -- Small accent brand caption over the dungeon title. Lives on U so
        -- render() can repaint it in the live accent without a new upvalue.
        U.brand = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        U.brand:SetPoint("TOPLEFT", frame, "TOPLEFT", 62, -10)
        U.paintText(U.brand, "DUNGEON PREFLIGHT", accentHex(), 9.5)

        title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", frame, "TOPLEFT", 62, -21)
        title:SetText("")

        -- Status chip text lives in a fixed pool so hidden chips can be
        -- cleared (no stale text, no aliasing with the pooled list strings).
        U.chipFs = {}
        for i = 1, 7 do
            local fs = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetText("")
            fs:Hide()
            U.chipFs[i] = fs
        end

        listScroll, listHolder = makeScroll(frame, U.GEO.listX, U.GEO.listY, U.GEO.listW, U.GEO.listH)
        -- .list-fade: 60px fade to the panel dark at the bottom of the list.
        -- .list-fade: 60px fade over the bottom of the list. It lives on its
        -- own frame ABOVE the scroll frame (a ScrollFrame's scroll child is a
        -- child frame and paints over the scroll frame's own textures, which
        -- kept the old fade invisible).
        local fadeFrame = CreateFrame("Frame", nil, frame)
        fadeFrame:SetPoint("TOPLEFT", frame, "TOPLEFT", U.GEO.listX,
            -(U.GEO.listY + U.GEO.listH - 60))
        fadeFrame:SetSize(U.GEO.listW, 60)
        local lvl = 1
        if listScroll.GetFrameLevel then
            local okL, lv = pcall(listScroll.GetFrameLevel, listScroll)
            if okL and type(lv) == "number" then lvl = lv end
        end
        if fadeFrame.SetFrameLevel then fadeFrame:SetFrameLevel(lvl + 5) end
        U.listFadeFrame = fadeFrame
        U.listScroll, U.mapHolder, U.mapScroll = listScroll, nil, nil
        mapScroll, mapHolder = makeScroll(frame, U.GEO.mapX, U.GEO.mapY, U.GEO.mapW, U.GEO.mapScrollH, false)
        U.mapScroll, U.mapHolder = mapScroll, mapHolder

        mapCanvas = CreateFrame("Frame", nil, mapHolder, "BackdropTemplate")
        mapCanvas:SetSize(U.GEO.mapW, U.GEO.mapH)
        mapCanvas:SetPoint("TOPLEFT", mapHolder, "TOPLEFT", 0, 0)
        -- No border or backdrop on the map canvas (player request), skinned or not:
        -- clearing the border colour alone left EUI Panel's framed backdrop visible.
        if mapCanvas.SetBackdrop then pcall(mapCanvas.SetBackdrop, mapCanvas, nil) end
        mapCanvas:EnableMouse(true)
        if mapCanvas.SetClipChildren then pcall(mapCanvas.SetClipChildren, mapCanvas, true) end
        mapCanvasTitle = mapCanvas:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        mapCanvasTitle:SetPoint("TOPLEFT", mapCanvas, "TOPLEFT", 14, -10)
        mapCanvasTitle:SetText("")
        mapCanvasCaption = mapCanvas:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        mapCanvasCaption:SetPoint("BOTTOMLEFT", mapCanvas, "BOTTOMLEFT", 10, 6)
        mapCanvasCaption:SetText("")

        -- Map view controls: wheel zooms around the view centre, left-drag
        -- pans (art follows the cursor), double-click resets. Wheel/drag
        -- refreshes preserve both scroll columns' positions.
        -- NOTE: plain Frames reject SetScript("OnDoubleClick") (buttons only),
        -- and that error once aborted panel creation mid-way. Double-click is
        -- detected manually in OnMouseDown, and every assignment is pcall-
        -- guarded so one unsupported handler can never kill the panel again.
        pcall(mapCanvas.SetScript, mapCanvas, "OnMouseWheel", function(self, delta)
            if type(delta) ~= "number" or delta == 0 then return end
            if U.state.minimized and IsControlKeyDown and IsControlKeyDown() then
                local nw = U.state.minW + (delta > 0 and 40 or -40)
                if nw < MIN_W_MIN then nw = MIN_W_MIN elseif nw > MIN_W_MAX then nw = MIN_W_MAX end
                if nw ~= U.state.minW then
                    U.state.minW = nw
                    if type(DungeonPreflightDB) == "table" then
                        DungeonPreflightDB.ui = DungeonPreflightDB.ui or {}
                        DungeonPreflightDB.ui.minW = nw
                    end
                    refreshAfterMapMove()
                end
                return
            end
            local nz = mapZoom * (delta > 0 and 1.25 or 0.8)
            if nz < 1 then nz = 1 elseif nz > 8 then nz = 8 end
            if nz == mapZoom then return end
            -- Zoom around the cursor: read the cursor in canvas pixels, turn
            -- it into a fraction of the art at the current view, then set the
            -- pan so the same fraction sits under the cursor at the new zoom.
            -- Without cursor/frame geometry (offline fake), zoom on centre.
            local bw, bh = curBaseArtW, curBaseArtH
            local fx, fy, px, py
            if bw and bw > 0 and bh and bh > 0 and GetCursorPosition
                and type(self.GetLeft) == "function" and type(self.GetTop) == "function" then
                local cx, cy = GetCursorPosition()
                local okL, left = pcall(self.GetLeft, self)
                local okT, top = pcall(self.GetTop, self)
                local scale = 1
                if type(self.GetEffectiveScale) == "function" then
                    local okS, sc = pcall(self.GetEffectiveScale, self)
                    if okS and type(sc) == "number" and sc ~= 0 then scale = sc end
                end
                if type(cx) == "number" and type(cy) == "number"
                    and okL and okT and type(left) == "number" and type(top) == "number" then
                    px, py = cx / scale - left, top - cy / scale
                    local aw, ah = bw * mapZoom, bh * mapZoom
                    local al = PLOT_X + curPlotW / 2 - mapPanX * aw
                    local at = PLOT_Y + curPlotH / 2 - mapPanY * ah
                    if aw > 0 and ah > 0 then
                        fx, fy = (px - al) / aw, (py - at) / ah
                    end
                end
            end
            mapZoom = nz
            if fx and fy then
                local w, h = bw * nz, bh * nz
                mapPanX = (PLOT_X + curPlotW / 2 - (px - fx * w)) / w
                mapPanY = (PLOT_Y + curPlotH / 2 - (py - fy * h)) / h
            end
            clampMapPan()
            refreshAfterMapMove()
        end)
        local panStartX, panStartY, panBaseX, panBaseY
        pcall(mapCanvas.SetScript, mapCanvas, "OnMouseDown", function(self, button)
            if button ~= "LeftButton" or not GetCursorPosition then return end
            local cx, cy = GetCursorPosition()
            if type(cx) ~= "number" or type(cy) ~= "number" then return end
            local now = GetTime and GetTime() or 0
            if type(now) == "number" and lastClickAt and now - lastClickAt < 0.35 then
                lastClickAt = nil
                mapZoom, mapPanX, mapPanY = 1, 0.5, 0.5
                refreshAfterMapMove()
                return
            end
            lastClickAt = now
            panStartX, panStartY, panBaseX, panBaseY = cx, cy, mapPanX, mapPanY
            self:SetScript("OnUpdate", function()
                if not panStartX or not curArtW or curArtW <= 0 or not curArtH or curArtH <= 0 then
                    return
                end
                local ncx, ncy = GetCursorPosition()
                if type(ncx) ~= "number" or type(ncy) ~= "number" then return end
                local sc = 1
                if self.GetEffectiveScale then
                    local ok, s = pcall(self.GetEffectiveScale, self)
                    if ok and type(s) == "number" and s ~= 0 then sc = s end
                end
                mapPanX = panBaseX - ((ncx - panStartX) / sc) / curArtW
                mapPanY = panBaseY - ((panStartY - ncy) / sc) / curArtH
                clampMapPan()
                local now = GetTime and GetTime() or 0
                if type(now) ~= "number" or now - lastPanRefresh >= 0.05 then
                    lastPanRefresh = now
                    refreshAfterMapMove()
                end
            end)
        end)
        pcall(mapCanvas.SetScript, mapCanvas, "OnMouseUp", function(self)
            panStartX, panStartY = nil, nil
            self:SetScript("OnUpdate", nil)
        end)
        pcall(mapCanvas.SetScript, mapCanvas, "OnEnter", function(self)
            if not GameTooltip then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Dungeon Preflight map")
            GameTooltip:AddLine("Wheel: zoom   Drag: pan   Double-click: reset", 0.8, 0.8, 0.8)
            if U.state and U.state.minimized then
                GameTooltip:AddLine("Ctrl + wheel: resize this window", 0.8, 0.8, 0.8)
            end
            GameTooltip:Show()
        end)
        pcall(mapCanvas.SetScript, mapCanvas, "OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)

        -- On-map zoom toolbar: [-] [reset] [+] and a percent readout, bottom
        -- right of the art. Clicking reuses the same zoom/reset functions the
        -- wheel and double-click drive.
        do
            -- Mockup .zoombar: right 10 bottom 10, radius 7, ring white .10,
            -- 26x24 buttons [^f][fit][+] with 1px gaps then "100%".
            local mfs = mapCanvas:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            U.paintText(mfs, "100%", C.muted, 9.5, "semibold", 0.3, 0.3)
            local pctW = math.floor(U.measure(mfs, "100%") + 1.5) + 14
            mfs:Hide()
            local barW = 76 + pctW
            local barFrame = CreateFrame("Frame", nil, mapCanvas)
            barFrame:SetSize(barW, 24)
            barFrame:SetPoint("BOTTOMRIGHT", mapCanvas, "BOTTOMRIGHT", -10, 10)
            local pct = barFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            local bOuter, bInner = {}, {}
            local function bGet(dest)
                return function(i)
                    local t = dest[i]
                    if not t then
                        t = barFrame:CreateTexture(nil, "BACKGROUND")
                        dest[i] = t
                    end
                    return t
                end
            end
            local outerGet, innerGet = bGet(bOuter), bGet(bInner)
            if ns.Round and ns.Round.Rect then
                ns.Round.Rect(barFrame, innerGet, 0, 0, barW, 24, 7,
                    7 / 255, 9 / 255, 14 / 255, 0.76)
                local ringed = nil
                if ns.Round.RectTex then
                    ringed = ns.Round.RectTex(U.ringPath, barFrame, outerGet,
                        0, 0, barW, 24, 7, 1, 1, 1, 0.10)
                end
                if ringed ~= "round" then
                    for _, t in ipairs(bOuter) do if t.Hide then t:Hide() end end
                end
            else
                local f = innerGet(1)
                f:SetAllPoints(barFrame)
                f:SetColorTexture(7 / 255, 9 / 255, 14 / 255, 0.76)
            end
            local function zoomButton(kindName, ox, onClick)
                local b = CreateFrame("Button", nil, barFrame)
                b:SetSize(26, 24)
                b:SetPoint("LEFT", barFrame, "LEFT", ox, 0)
                b.qrText = "zoom:" .. kindName
                b._qrZoom = kindName
                b._qrZoomBg = bInner[1]
                local function bar(w, h, dx, dy, col)
                    local t = b:CreateTexture(nil, "OVERLAY")
                    t:SetSize(w, h)
                    t:SetPoint("CENTER", b, "CENTER", dx or 0, dy or 0)
                    t:SetColorTexture(col and col[1] or 0.835, col and col[2] or 0.847,
                        col and col[3] or 0.886, 0.95)
                end
                local c = { 0.835, 0.847, 0.886 }
                if kindName == "in" then
                    bar(7, 1.5, 0, 0, c)
                    bar(1.5, 7, 0, 0, c)
                elseif kindName == "out" then
                    bar(7, 1.5, 0, 0, c)
                else
                    -- Four corner brackets = "fit to view" (reset zoom).
                    bar(3.6, 1, -3.2, 3.2, c)
                    bar(1, 3.6, -4.5, 1.9, c)
                    bar(3.6, 1, 3.2, 3.2, c)
                    bar(1, 3.6, 4.5, 1.9, c)
                    bar(3.6, 1, -3.2, -3.2, c)
                    bar(1, 3.6, -4.5, -1.9, c)
                    bar(3.6, 1, 3.2, -3.2, c)
                    bar(1, 3.6, 4.5, -1.9, c)
                end
                b:SetScript("OnClick", onClick)
                return b
            end
            U.zoomButtons = {
                zoomButton("out", 0, function() U.zoomBy(0.8) end),
                zoomButton("reset", 27, function() U.resetZoom() end),
                zoomButton("in", 54, function() U.zoomBy(1.25) end),
            }
            pct:SetJustifyH("CENTER")
            pct:SetWidth(pctW)
            pct:SetPoint("LEFT", barFrame, "LEFT", 80, 0)
            U.paintText(pct, "100%", C.muted, 9.5, "semibold", 0.3, 0.3)
            U.zoomPct = pct
        end

        U.dividerTex = nil

        -- Action bar: left cluster aligned with the list column (x=12) with
        -- the primary action accent-filled, secondary outlined and third
        -- quiet; Cancel sits alone at the far right in a danger tint. The
        -- no-dungeon state draws its own centered CTA inside the list.
        -- Mockup .btn sizes: height 30, padding 0 14, gap 8, bottom offset 5.
        local measureFs = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        local PLAY = "\226\150\182 "
        local function btnTextW(text)
            U.paintText(measureFs, text, C.text, 11.5, "semibold", 0.2)
            return math.floor(U.measure(measureFs, text))
        end
        local planW = btnTextW("Plan pickups") + 28
        local goW = btnTextW(PLAY .. "Go pickups") + 28
        local hiW = btnTextW("Go hand-ins") + 28
        local cancelW = btnTextW("Cancel journey") + 28
        measureFs:Hide()
        local bx1 = U.GEO.listX
        local bx2 = bx1 + planW + 8
        local bx3 = bx2 + goW + 8
        U.actionButtons = {
            flatButton(frame, "Plan pickups", "BOTTOMLEFT", "BOTTOMLEFT", bx1, 5, planW, 30,
                function() Sunken.Begin("before", false) end, nil, "outline"),
            flatButton(frame, PLAY .. "Go pickups", "BOTTOMLEFT", "BOTTOMLEFT", bx2, 5, goW, 30,
                Sunken.ReplanAndGo, nil, "primary"),
            flatButton(frame, "Go hand-ins", "BOTTOMLEFT", "BOTTOMLEFT", bx3, 5, hiW, 30,
                function() Sunken.Begin("after", true) end, nil, "quiet"),
            flatButton(frame, "Cancel journey", "BOTTOMRIGHT", "BOTTOMRIGHT", -16, 5, cancelW, 30,
                function() Sunken.Cancel(); if ns.Clear then ns.Clear() end end, nil, "danger"),
        }
        -- qrText stays the plain action name the probes/tests look up.
        if U.actionButtons[2] then U.actionButtons[2].qrText = "Go pickups" end

        -- Window chrome: minimize (full mode) and maximize (map-only),
        -- the same 24px icon widget as the close button.
        minimizeBtn = iconButton(frame, "minimize", "TOPRIGHT", "TOPRIGHT", -43, -12,
            function() setMinimized(true) end)
        minBar = CreateFrame("Frame", nil, frame)
        minBar:SetSize(U.GEO.mapW, 24)
        minBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -2)
        minBar:EnableMouse(true)
        minBar:SetMovable(true)
        minBar:RegisterForDrag("LeftButton")
        minBar:SetScript("OnDragStart", function() frame:StartMoving() end)
        minBar:SetScript("OnDragStop", function()
            frame:StopMovingOrSizing()
            saveFramePos()
        end)
        local minLabel = minBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        minLabel:SetPoint("LEFT", minBar, "LEFT", 4, 0)
        U.paintText(minLabel, "Dungeon Preflight - " .. (dungeonName() or U.EMPTY_TITLE), accentHex(), 11)
        U.minLabel = minLabel
        minBar:Hide()
        maximizeBtn = iconButton(frame, "maximize", "TOPRIGHT", "TOPRIGHT", -8, -4,
            function() setMinimized(false) end)
        -- Above the drag strip (both are children of frame at its default +1
        -- level; the strip is mouse-enabled and used to swallow the click).
        if maximizeBtn.SetFrameLevel and frame.GetFrameLevel then
            local okLvl, flvl = pcall(frame.GetFrameLevel, frame)
            if okLvl and type(flvl) == "number" then
                pcall(maximizeBtn.SetFrameLevel, maximizeBtn, flvl + 5)
            end
        end
        maximizeBtn:Hide()

        -- ESC closing comes from UISpecialFrames registration below; plain
        -- Frames reject OnEscapePressed on this client, so guard it and keep
        -- isOpen accurate via OnHide (supported) instead.
        pcall(frame.SetScript, frame, "OnEscapePressed", function()
            isOpen = false
            frame:Hide()
        end)
        pcall(frame.SetScript, frame, "OnHide", function()
            isOpen = false
        end)
        if UISpecialFrames then UISpecialFrames[#UISpecialFrames + 1] = "DungeonPreflightSunkenFrame" end
        applySkinToFrame()
    end
    if type(DungeonPreflightDB) == "table" and type(DungeonPreflightDB.ui) == "table"
        and DungeonPreflightDB.ui.doneCollapsed ~= nil then
        U.state.doneCollapsed = DungeonPreflightDB.ui.doneCollapsed and true or false
    end
    isOpen = true
    frame:Show()
    if tryInjectDJButton then tryInjectDJButton() end
    if not liveTicker and C_Timer and C_Timer.NewTicker then
        liveTicker = C_Timer.NewTicker(0.5, function()
            if not isOpen then return end
            -- Pulse the live-stop halo(s) (0.5 s ticker; 1.6 s period).
            local now = (type(GetTime) == "function" and GetTime()) or 0
            local pulse = 0.20 + 0.16 * (0.5 + 0.5 * math.sin(now * 3.927))
            if U.halos and #U.halos > 0 then
                local hr, hg, hb = accent()
                for _, h in ipairs(U.halos) do
                    if h and h._qrVertexColor and h.SetVertexColor then
                        pcall(h.SetVertexColor, h, hr, hg, hb, pulse)
                    elseif h and h.SetColorTexture then
                        pcall(h.SetColorTexture, h, hr, hg, hb, pulse)
                    end
                end
            end
            if not liveDot or not mapProjectFn then return end
            local spot = ns.PlayerSpot and ns.PlayerSpot()
            local px, py
            if spot then px, py = mapProjectFn(spot.z, spot.x, spot.y) end
            if px then
                liveDot:Show()
                liveDot:SetPoint("CENTER", mapCanvas, "TOPLEFT", px, -py)
                if liveDot._qrArrow and liveDot._qrAim then liveDot._qrAim(liveDot._qrArrow) end
            else
                liveDot:Hide()
            end
        end)
    end
    render()
end

ns.SunkenUI = {
    Refresh = function()
        -- Only redraw the panel while it is open: the HUD-only preview watch
        -- refreshes on every quest event with the panel closed, and render()
        -- allocates pooled frames each call.
        if frame and isOpen then render() end
        if ns.Hud and ns.Hud.Refresh then ns.Hud.Refresh() end
    end,
    Open = Sunken.Open,
    Toggle = function()
        if isOpen then
            isOpen = false
            if frame then frame:Hide() end
        else
            Sunken.Open()
        end
    end,
    MinimapButton = function() return minimapButton end,
    IsOpen = function() return isOpen end,
    Minimized = function() return U.state.minimized end,
    ToggleMinimized = function()
        if frame then setMinimized(not U.state.minimized) end
    end,
    Skin = function() return nil end,
    Stats = function() return U.stats end,
    ScrollThumb = function() return U.listThumb end,
    -- The world map with the numbered steps (minimized panel mode), toggled
    -- from the HUD: closed -> open map-only; full panel -> map-only; map-only
    -- -> closed. It never switches a different dungeon's stale plan in.
    MapOnlyOpen = function() return isOpen and U.state.minimized == true end,
    ToggleMapOnly = function()
        if isOpen and U.state.minimized then
            isOpen = false
            if frame then frame:Hide() end
            return
        end
        if not isOpen then Sunken.Open() end
        if frame and not U.state.minimized then setMinimized(true) end
    end,
}

-- DungeonJournal entry point. DJ 4.0.x ships its own route button
-- (questRouteButton, 29x29 arrow in the Quests panel at top-left 10,-27 with
-- a glow/sparkle tutorial). DungeonPreflight takes that slot over with its
-- own Nightglass logo tile and keeps DJ's frame shown-but-inert so DJ's
-- TRACK button stays anchored beside it. Older DJ builds without the route
-- button fall back to a matching tile beside TRACK / the header.
local DJ_ACC_R, DJ_ACC_G, DJ_ACC_B = 111 / 255, 220 / 255, 240 / 255
local djButtonSlot, djTutorialFrame, syncDJEntry
local djEntry = { adopted = false, hooked = false }

local function djNamespace()
    local fdj = _G.ForeverDungeonJournal_NS
    if type(fdj) == "table" then return fdj end
    return nil
end

local function journalSelectedDungeon(djFrame)
    local name
    local journal = djNamespace()
    if journal and journal.GetSelectedDungeon then
        local ok, selected = pcall(journal.GetSelectedDungeon)
        if ok then name = selected end
    end
    if type(name) ~= "string" or name == "" then
        local titleFs = djFrame and djFrame.dungeonTitle
        local txt = titleFs and titleFs.GetText and titleFs:GetText() or nil
        if type(txt) == "string" then
            name = txt:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
                :gsub("^%s+", ""):gsub("%s+$", "")
        end
    end
    return name
end

local function openJournalDungeon()
    local name = journalSelectedDungeon(_G.ForeverDungeonJournalFrame)
    if type(name) == "string" and name ~= "" and Sunken.SetDungeon then
        if Sunken.SetDungeon(name) then
            Sunken.Open()
        else
            ns.Print("Dungeon Preflight: could not select dungeon " .. name)
        end
    end
end

local function djTipSeen()
    local db = _G.DungeonPreflightDB
    return type(db) == "table" and db.djTipSeen == true
end

local function hideDJTutorial(markSeen)
    if markSeen then
        local db = _G.DungeonPreflightDB
        if type(db) == "table" then db.djTipSeen = true end
    end
    if djTutorialFrame and djTutorialFrame.Hide then djTutorialFrame:Hide() end
end

-- 29x29 Nightglass logo tile: dark rounded glass fill, accent 1px ring, soft
-- accent glow and the gold Dungeon Preflight logo, hover/press feedback.
local function buildDJIconButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b.qrText = "Dungeon Preflight"
    b:SetSize(29, 29)

    local glow = b:CreateTexture(nil, "BACKGROUND", nil, 0)
    if glow.SetTexture then pcall(glow.SetTexture, glow, U.glowPath) end
    glow:SetPoint("TOPLEFT", b, "TOPLEFT", -11, 11)
    glow:SetSize(51, 51)

    local fillPlates, ringPlates = {}, {}
    local function mkGet(dest, sub, layer)
        return function(i)
            local t = dest[i]
            if not t then
                t = b:CreateTexture(nil, layer or "BACKGROUND", nil, sub)
                dest[i] = t
            end
            return t
        end
    end
    local fillGet = mkGet(fillPlates, 1, "BACKGROUND")
    -- ring above the ARTWORK logo so the accent outline frames the full-tile mark
    local ringGet = mkGet(ringPlates, 2, "OVERLAY")

    local logo = b:CreateTexture(nil, "ARTWORK", nil, 2)
    local hasLogo = false
    if logo.SetTexture then
        local ok, res = pcall(logo.SetTexture, logo, U.logoPath)
        hasLogo = ok and res ~= false
    end
    if not hasLogo and logo.SetColorTexture then logo:SetColorTexture(1, 0.82, 0.27, 1) end
    -- Logo.tga is itself a rounded dark badge with the gold mark (128px,
    -- plate #1a2027, corner r~18%): draw it full-tile so the mark reads at
    -- ~21px instead of an 8px speck inside a second tile, and match the fill
    -- to the baked plate colour so hover/fallback never shows a seam.
    logo:SetSize(29, 29)
    logo:SetPoint("CENTER", b, "CENTER", 0, 0)

    local function showAll(list)
        for _, t in ipairs(list) do
            if t.Show then t:Show() end
        end
    end

    local function paint(hover)
        if glow.SetVertexColor then
            pcall(glow.SetVertexColor, glow, DJ_ACC_R, DJ_ACC_G, DJ_ACC_B, hover and 0.44 or 0.26)
        end
        local fr = hover and 0.125 or 0.102
        local fg = hover and 0.155 or 0.125
        local fb = hover and 0.190 or 0.153
        local fa = hover and 0.99 or 0.96
        local ra = hover and 0.98 or 0.58
        showAll(ringPlates)
        local ringMode = nil
        if ns.Round and ns.Round.RectTex then
            ringMode = ns.Round.RectTex(U.ringPath, b, ringGet, 0, 0, 29, 29, 7,
                DJ_ACC_R, DJ_ACC_G, DJ_ACC_B, ra)
        end
        if ringMode ~= "round" then
            for _, t in ipairs(ringPlates) do if t.Hide then t:Hide() end end
        end
        showAll(fillPlates)
        local fillMode = nil
        if ns.Round and ns.Round.Rect then
            fillMode = ns.Round.Rect(b, fillGet, 0, 0, 29, 29, 7, fr, fg, fb, fa)
        end
        if fillMode ~= "round" then
            for i = 2, #fillPlates do
                local t = fillPlates[i]
                if t.Hide then t:Hide() end
            end
            local t = fillGet(1)
            if t.ClearAllPoints then pcall(t.ClearAllPoints, t) end
            t:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
            t:SetSize(29, 29)
            if t.SetColorTexture then t:SetColorTexture(fr, fg, fb, fa) end
        end
        if logo.SetVertexColor then pcall(logo.SetVertexColor, logo, 1, 1, 1, hover and 1 or 0.92) end
    end
    b._qrPaint = paint
    paint(false)

    b:SetScript("OnEnter", function(self)
        paint(true)
        if GameTooltip and GameTooltip.SetOwner then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Dungeon Preflight")
            GameTooltip:AddLine("Plan this dungeon's quests, travel order and Hearthstone savings.", 0.88, 0.86, 0.92, true)
            GameTooltip:AddLine("Click to open Dungeon Preflight.", 0.88, 0.86, 0.92)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function()
        paint(false)
        if logo.SetPoint then
            if logo.ClearAllPoints then pcall(logo.ClearAllPoints, logo) end
            logo:SetPoint("CENTER", b, "CENTER", 0, 0)
        end
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    b:SetScript("OnMouseDown", function()
        if logo.SetPoint then
            if logo.ClearAllPoints then pcall(logo.ClearAllPoints, logo) end
            logo:SetPoint("CENTER", b, "CENTER", 1, -1)
        end
    end)
    b:SetScript("OnMouseUp", function()
        if logo.SetPoint then
            if logo.ClearAllPoints then pcall(logo.ClearAllPoints, logo) end
            logo:SetPoint("CENTER", b, "CENTER", 0, 0)
        end
    end)
    b:SetScript("OnClick", function()
        hideDJTutorial(true)
        openJournalDungeon()
    end)
    b:SetScript("OnShow", function() if syncDJEntry then pcall(syncDJEntry) end end)
    b:SetScript("OnHide", function() if syncDJEntry then pcall(syncDJEntry) end end)
    if b.Show then b:Show() end
    return b
end

-- One-time tutorial bubble anchored under our button ("new user" coachmark):
-- dark rounded card, accent ring, diamond pointer, title + copy and a small
-- x / click-anywhere dismiss persisted in DungeonPreflightDB.djTipSeen.
local function buildDJTutorial()
    local f = CreateFrame("Frame", "DungeonPreflightDJTutorial", UIParent)
    f:SetSize(288, 100)
    if f.SetFrameStrata then pcall(f.SetFrameStrata, f, "DIALOG") end
    if f.SetFrameLevel then pcall(f.SetFrameLevel, f, 90) end
    if f.EnableMouse then pcall(f.EnableMouse, f, true) end

    local fillPlates, ringPlates = {}, {}
    local function mkGet(dest, sub)
        return function(i)
            local t = dest[i]
            if not t then
                t = f:CreateTexture(nil, "BACKGROUND", nil, sub)
                dest[i] = t
            end
            return t
        end
    end
    local fillGet = mkGet(fillPlates, 1)
    local ringGet = mkGet(ringPlates, 2)
    local glow = f:CreateTexture(nil, "BACKGROUND", nil, 0)
    if glow.SetTexture then pcall(glow.SetTexture, glow, U.glowPath) end
    glow:SetPoint("TOPLEFT", f, "TOPLEFT", -26, 26)
    glow:SetSize(340, 152)
    if glow.SetVertexColor then pcall(glow.SetVertexColor, glow, DJ_ACC_R, DJ_ACC_G, DJ_ACC_B, 0.20) end
    local mode = nil
    if ns.Round and ns.Round.Rect then
        mode = ns.Round.Rect(f, fillGet, 0, 0, 288, 100, 10, 0.070, 0.086, 0.118, 0.97)
    end
    if mode ~= "round" then
        local t = fillGet(1)
        t:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
        t:SetSize(288, 100)
        if t.SetColorTexture then t:SetColorTexture(0.070, 0.086, 0.118, 0.97) end
    end
    if ns.Round and ns.Round.RectTex then
        ns.Round.RectTex(U.ringPath, f, ringGet, 0, 0, 288, 100, 10,
            DJ_ACC_R, DJ_ACC_G, DJ_ACC_B, 0.55)
    end

    local arrow = f:CreateTexture(nil, "ARTWORK", nil, 3)
    arrow:SetSize(11, 11)
    if arrow.SetColorTexture then arrow:SetColorTexture(0.070, 0.086, 0.118, 0.99) end
    arrow:SetPoint("TOPLEFT", f, "TOPLEFT", 23, 6)
    if arrow.SetRotation then pcall(arrow.SetRotation, arrow, math.pi / 4) end
    f._qrArrow = arrow

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -11)
    title:SetWidth(230)
    if title.SetJustifyH then pcall(title.SetJustifyH, title, "LEFT") end
    U.paintText(title, "Dungeon Preflight", "ffffff", 12.5, "semibold", 0.2)
    f._qrTitle = title

    local body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    body:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -31)
    body:SetWidth(242)
    if body.SetWordWrap then pcall(body.SetWordWrap, body, true) end
    if body.SetJustifyH then pcall(body.SetJustifyH, body, "LEFT") end
    U.paintText(body,
        "Plan this dungeon's quests, travel order and Hearthstone savings — click the logo to open Preflight.",
        "dcd9e6", 11, "regular", 0)
    f._qrBody = body

    local close = CreateFrame("Button", nil, f)
    close.qrText = "Dismiss tutorial"
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
    local x = close:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    x:SetPoint("CENTER", close, "CENTER", 0, 0)
    U.paintText(x, "\195\151", "9c96ab", 13, "semibold", 0)
    close:SetScript("OnClick", function() hideDJTutorial(true) end)
    close:SetScript("OnEnter", function() U.paintText(x, "\195\151", "6fdcf0", 13, "semibold", 0) end)
    close:SetScript("OnLeave", function() U.paintText(x, "\195\151", "9c96ab", 13, "semibold", 0) end)
    if close.Show then close:Show() end
    f:SetScript("OnMouseDown", function() hideDJTutorial(true) end)
    f:Hide()
    djTutorialFrame = f
    return f
end

local function anchorDJTutorial(btn)
    local f = djTutorialFrame
    if not f or not btn then return end
    if f.ClearAllPoints then pcall(f.ClearAllPoints, f) end
    f:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", -14, -9)
end

syncDJEntry = function()
    local djFrame = _G.ForeverDungeonJournalFrame
    local route = djFrame and djFrame.questRouteButton
    local slot = type(route) == "table" and route._qrDPButton or nil
    local btn = djButtonSlot or slot or djButton
    if djButtonSlot and djButtonSlot.IsShown then
        if djButtonSlot:IsShown() then btn = djButtonSlot else btn = nil end
    end
    local visible = btn and btn.IsShown and btn:IsShown() or false
    if djFrame and djFrame.IsShown and djFrame:IsShown() == false then visible = false end
    if visible and not djTipSeen() then
        local f = djTutorialFrame or buildDJTutorial()
        if f then
            anchorDJTutorial(btn)
            if f.Show then f:Show() end
        end
    elseif djTutorialFrame and djTutorialFrame.Hide then
        djTutorialFrame:Hide()
    end
end

-- Neutralise DJ's route button and overlay our tile in its slot. The DJ frame
-- stays shown (visuals/mouse stripped) because DJ anchors its TRACK button
-- relative to it and drives its visibility from UpdateRouteButton.
local function adoptRouteButton(route)
    if type(route) ~= "table" then return end
    if route.SetScript then
        for _, ev in ipairs({ "OnUpdate", "OnClick", "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp" }) do
            pcall(route.SetScript, route, ev, nil)
        end
    end
    if route.EnableMouse then pcall(route.EnableMouse, route, false) end
    if route.SetHighlightTexture then pcall(route.SetHighlightTexture, route, nil) end
    if route.icon and route.icon.Hide then route.icon:Hide() end
    if route.shine and route.shine.Hide then route.shine:Hide() end
    if type(route.sparkles) == "table" then
        for _, sp in ipairs(route.sparkles) do
            if type(sp) == "table" and sp.Hide then sp.Hide(sp) end
        end
    end
    if route.SetBackdropColor then pcall(route.SetBackdropColor, route, 0, 0, 0, 0) end
    if route.SetBackdropBorderColor then pcall(route.SetBackdropBorderColor, route, 0, 0, 0, 0) end
    local slot = route._qrDPButton
    if not slot then
        slot = buildDJIconButton(route)
        slot:SetPoint("TOPLEFT", route, "TOPLEFT", 0, 0)
        route._qrDPButton = slot
        if route.SetScript then
            pcall(route.SetScript, route, "OnShow", function() pcall(syncDJEntry) end)
        end
    end
    if route.IsShown then
        if route:IsShown() then
            if slot.Show then slot:Show() end
        else
            if slot.Hide then slot:Hide() end
        end
    else
        if slot.Show then slot:Show() end
    end
    if djButton and djButton.Hide then djButton:Hide() end
    djEntry.adopted = true
    djButtonSlot = slot
end

local function afterDJUpdate()
    local djFrame = _G.ForeverDungeonJournalFrame
    local route = djFrame and djFrame.questRouteButton
    if type(route) == "table" then adoptRouteButton(route) end
    pcall(syncDJEntry)
end

local function hookFDJ()
    local fdj = djNamespace()
    if not fdj or djEntry.hooked then return end
    djEntry.hooked = true
    local function post(key)
        local orig = fdj[key]
        if type(orig) ~= "function" then return end
        if type(hooksecurefunc) == "function" then
            pcall(hooksecurefunc, fdj, key, afterDJUpdate)
        else
            fdj[key] = function(...)
                local a, b, c = orig(...)
                afterDJUpdate()
                return a, b, c
            end
        end
    end
    post("UpdateRouteButton")
    post("UpdateQuestTrackButton")
    post("CreateQuestTrackButton")
end

local function tryInjectDJButtonInner()
    local djFrame = _G.ForeverDungeonJournalFrame
    if type(djFrame) ~= "table" then return false end
    local header = djFrame.headerPanel
    if type(header) ~= "table" then return false end
    hookFDJ()
    local track = djFrame.questTrackButton
    local route = djFrame.questRouteButton
    local trackParent = track and track.GetParent and track:GetParent() or nil
    if type(route) == "table" then
        adoptRouteButton(route)
    end
    if not djButton and not djEntry.adopted then
        local anchor = djFrame.dungeonRouteButton or djFrame.lfgButton or djFrame.dungeonLocationButton
        local parent = trackParent or header
        local b = buildDJIconButton(parent)
        if track then
            b:SetPoint("LEFT", track, "RIGHT", 6, 0)
        elseif anchor then
            b:SetPoint("LEFT", anchor, "RIGHT", 6, 0)
        else
            b:SetPoint("TOPRIGHT", header, "TOPRIGHT", -10, -16)
        end
        local lvlSrc = (parent.GetFrameLevel and parent) or header
        if lvlSrc.GetFrameLevel and b.SetFrameLevel then
            local ok, lvl = pcall(lvlSrc.GetFrameLevel, lvlSrc)
            if ok and type(lvl) == "number" then pcall(b.SetFrameLevel, b, lvl + 4) end
        end
        djButton = b
    elseif not djEntry.adopted and track then
        -- fallback tile follows the Tracking button once DJ builds it
        if djButton.GetParent then
            local okP, cur = pcall(djButton.GetParent, djButton)
            if okP and cur ~= trackParent then
                pcall(djButton.SetParent, djButton, trackParent or header)
                if djButton.ClearAllPoints then pcall(djButton.ClearAllPoints, djButton) end
                djButton:SetPoint("LEFT", track, "RIGHT", 6, 0)
            end
        end
    end
    if djEntry.adopted and djButton and djButton ~= djButtonSlot and djButton.Hide then
        djButton:Hide()
    end
    pcall(syncDJEntry)
    return true
end

tryInjectDJButton = function()
    local ok, res = pcall(tryInjectDJButtonInner)
    if ok then return res end
    return false
end

local djRetries = 0
local function scheduleDJRetry()
    if djEntry.adopted or not (C_Timer and C_Timer.After) or djRetries >= 20 then return end
    djRetries = djRetries + 1
    C_Timer.After(1, function()
        local ok = tryInjectDJButton()
        if ok and djEntry.adopted then return end
        scheduleDJRetry()
    end)
end

-- Minimap button: opens/closes the panel, draggable around the minimap rim
-- with its angle persisted in DungeonPreflightDB. No LibDBIcon dependency.
local function minimapAngle()
    local db = _G.DungeonPreflightDB
    local a = type(db) == "table" and tonumber(db.minimapAngle)
    return a or -2.3562
end
local function minimapRadius()
    local w = 160
    if Minimap and Minimap.GetWidth then
        local ok, mw = pcall(Minimap.GetWidth, Minimap)
        if ok and type(mw) == "number" and mw > 0 then w = mw end
    end
    return w / 2 + 4
end
local function placeMinimapButton()
    if not minimapButton or not Minimap then return end
    local a = minimapAngle()
    local r = minimapRadius()
    if minimapButton.ClearAllPoints then minimapButton:ClearAllPoints() end
    minimapButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end
local function createMinimapButton()
    if minimapButton or not Minimap then return end
    local b = CreateFrame("Button", "DungeonPreflightMinimapButton", Minimap)
    b:SetSize(31, 31)
    local tex = b:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints(b)
    local drawn = false
    if tex.SetTexture then
        local ok, res = pcall(tex.SetTexture, tex, ADDON_TEXTURE_DIR .. "LogoMinimap")
        drawn = ok and res ~= false
    end
    if not drawn and tex.SetColorTexture then tex:SetColorTexture(0.22, 0.85, 0.97, 1) end
    b:SetScript("OnClick", function()
        if ns.SunkenUI and ns.SunkenUI.Toggle then ns.SunkenUI.Toggle() end
    end)
    b:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText("Dungeon Preflight")
            GameTooltip:AddLine("Click to open or close the panel", 0.8, 0.8, 0.8)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    if b.RegisterForDrag then b:RegisterForDrag("LeftButton") end
    b:SetScript("OnDragStart", function(self) self._qrDrag = true end)
    b:SetScript("OnDragStop", function(self)
        self._qrDrag = nil
        placeMinimapButton()
    end)
    local atan2 = math.atan2 or math.atan
    b:SetScript("OnUpdate", function(self)
        if not self._qrDrag or not Minimap.GetCenter or not GetCursorPosition then return end
        local cx, cy = Minimap:GetCenter()
        local px, py = GetCursorPosition()
        if type(cx) ~= "number" or type(cy) ~= "number"
            or type(px) ~= "number" or type(py) ~= "number" then return end
        local a = atan2(py - cy, px - cx)
        local db = _G.DungeonPreflightDB
        if type(db) == "table" then db.minimapAngle = a end
        local r = minimapRadius()
        if b.ClearAllPoints then b:ClearAllPoints() end
        b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
    end)
    minimapButton = b
    if Minimap.GetFrameLevel and b.SetFrameLevel then
        local ok, lvl = pcall(Minimap.GetFrameLevel, Minimap)
        if ok and type(lvl) == "number" then pcall(b.SetFrameLevel, b, lvl + 2) end
    end
    placeMinimapButton()
end
createMinimapButton()

if type(CreateFrame) == "function" then
    local djEvents = CreateFrame("Frame")
    if djEvents and djEvents.RegisterEvent and djEvents.SetScript then
        djEvents:RegisterEvent("PLAYER_LOGIN")
        djEvents:RegisterEvent("PLAYER_ENTERING_WORLD")
        djEvents:SetScript("OnEvent", function(_, event)
            if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
                createMinimapButton()
                tryInjectDJButton()
                scheduleDJRetry()
            end
        end)
    end
end

-- The Nightglass panel is self-styled (Inter type, baked shell, own gradients
-- and buttons); it does not register with EllesmereUI's Skin API. Only the
-- HUD stays on the EUI quest-tracker palette.
