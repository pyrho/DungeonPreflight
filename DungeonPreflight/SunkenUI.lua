local addonName, ns = ...

local Sunken = ns.SunkenTemple
if not Sunken then return end

-- Panel presentation only: the planner decides the route, this frame
-- renders the last computed plan. Normal actions stay buttons, not slash
-- commands. The panel is self-styled (Nightglass palette, shipped Inter
-- faces, baked Media glass textures) and does not register with
-- EllesmereUI's Skinning API, so its look is independent of EUI or any
-- third-party skinning setting.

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

-- Secret/tainted value guard, used before any comparison, arithmetic or
-- string operation. issecretvalue itself is treated as failing closed: a
-- guarded call never trusts pcall to catch a later string/number error.
local function isSecretValue(value)
    if type(issecretvalue) ~= "function" then return false end
    local ok, secret = pcall(issecretvalue, value)
    if not ok then return true end
    return secret == true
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
U.roundPath = ADDON_TEXTURE_DIR .. "df-round"
U.isSecret = isSecretValue
-- Loaded addon version, read from the real TOC metadata through the same
-- Forever-verified APIs as SunkenTemple.Probe (C_AddOns.GetAddOnMetadata,
-- then the legacy global). Reads at paint time so independent loaded builds
-- (and the tests) never depend on a hardcoded string. Secret/empty/missing
-- metadata fails honestly to "?" before any concatenation or comparison.
U.versionText = function()
    local cAddOns = _G.C_AddOns
    if type(cAddOns) == "table" and type(cAddOns.GetAddOnMetadata) == "function" then
        local ok, value = pcall(cAddOns.GetAddOnMetadata, addonName, "Version")
        if ok then
            if isSecretValue(value) then return "?" end
            if type(value) == "string" then
                local trimmed = value:match("^%s*(.-)%s*$")
                if trimmed ~= "" then return trimmed end
            end
        end
    end
    local getter = _G.GetAddOnMetadata
    if type(getter) == "function" then
        local ok, value = pcall(getter, addonName, "Version")
        if ok then
            if isSecretValue(value) then return "?" end
            if type(value) == "string" then
                local trimmed = value:match("^%s*(.-)%s*$")
                if trimmed ~= "" then return trimmed end
            end
        end
    end
    return "?"
end
-- Live player spot, read defensively: PlayerSpot may be absent or throw, and
-- z/x/y are secret on a protected client. A secret field is rejected before
-- the table reaches a comparison, projection or marker arithmetic.
U.playerSpot = function()
    local getter = ns.PlayerSpot
    if type(getter) ~= "function" then return nil end
    local ok, spot = pcall(getter)
    if not ok or type(spot) ~= "table" then return nil end
    local z, x, y = spot.z, spot.x, spot.y
    -- Secret checks come BEFORE any type/NaN comparison or arithmetic: a
    -- protected number must never be compared to another value.
    if isSecretValue(z) or isSecretValue(x) or isSecretValue(y) then return nil end
    if type(z) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then return nil end
    if z ~= z or x ~= x or y ~= y then return nil end
    return spot
end
-- Mockup geometry (CSS px == game UI px at the 960x560 shell).
-- Header breathing room: 90px tall (12px top pad, title at 25, chips at 59..81,
-- hairline at 89, body at 90). The list keeps its bottom at y=514 above the
-- 520 footer, so it is 424 tall instead of 440.
-- The 374px list column reserves a 16px scrollbar gutter on its right: card and
-- heading content is 358 wide, the 3px thumb stays at x=369..372 (11px clear of
-- the content edge and 2px inside the column).
U.GEO = {
    W = 960, H = 560, HDR = 90,
    listX = 16, listY = 90, listW = 374, listH = 424,
    listGutter = 16, listContentW = 358,
    divX = 397, divY = 96, divH = 414,
    mapX = 412, mapY = 92, mapW = 536, mapH = 338, mapScrollH = 422,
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

-- Fit a single-line string into a bounded header slot (long dungeon names must
-- never run under the window controls). Uses the painted FontString's real
-- measured width and drops whole UTF-8 codepoints until the ellipsis fits.
-- GetStringWidth measures the FontString's CURRENT text, so each candidate is
-- applied before measuring.
U.fitText = function(fs, text, maxW)
    if not fs or type(text) ~= "string" or type(maxW) ~= "number" then return text end
    if U.measure(fs, text) <= maxW then return text end
    local function fits(cand)
        if fs.SetText then fs:SetText(cand) end
        return U.measure(fs, cand) <= maxW
    end
    local ell = "\226\128\166"
    local out = text
    while #out > 0 do
        local i = #out
        while i > 1 do
            local b = string.byte(out, i)
            if b < 128 or b >= 192 then break end
            i = i - 1
        end
        out = string.sub(out, 1, i - 1)
        local cand = out .. ell
        if fits(cand) then return cand end
    end
    if fs.SetText then fs:SetText(ell) end
    return ell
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

-- Route timeline rail: a 2px accent-gradient connector for each hop between
-- consecutive NEXT stop cards, running from behind stop card i's numbered
-- medallion to behind stop card i+1's medallion (x=22..24, the medallion
-- axis). It crosses the lower part of card i, the inter-card gap and the upper
-- part of card i+1; each hop reaches a few px past the medallion rim (behind
-- the ARTWORK disc) so the join is seamless, but stops outside the numeral's
-- text box. It never enters the text column (x >= 44), a section heading or
-- the hearthstone tip. It sits on BACKGROUND sublevel 0: above the card ground
-- (-1) and card shadow (-3) so it stays visible through the translucent card,
-- and below the medallion discs (ARTWORK), the card highlight/bar (ARTWORK)
-- and every FontString (OVERLAY), so the chip art covers the join and text is
-- never crossed. Only consecutive NEXT cards get a segment; sections break the
-- chain.
U.railSegment = function(listHolder, listPool, accR, accG, accB, topY, bottomY, segIx, segCount)
    if type(topY) ~= "number" or type(bottomY) ~= "number" then return end
    local h = bottomY - topY
    if h < 2 then return end
    local tex = U.gradTex(listHolder, "BACKGROUND", 0, "rail")
    if tex.ClearAllPoints then pcall(tex.ClearAllPoints, tex) end
    tex:SetPoint("TOPLEFT", listHolder, "TOPLEFT", 22, -topY)
    tex:SetSize(2, h)
    -- Fade progressively along the whole route so hops read as one dynamic
    -- connector; adjacent hops meet at the same alpha on either side of a chip.
    local span = math.max(1, segCount or 1)
    local t0 = ((segIx or 1) - 1) / span
    local t1 = (segIx or 1) / span
    local function alpha(t) return 0.85 + (0.55 - 0.85) * t end
    U.gradient(tex, "VERTICAL", accR, accG, accB, alpha(t0), accR, accG, accB, alpha(t1))
    tex.qrRail = segIx or true
    listPool[#listPool + 1] = tex
    U.stats.railSegments = (U.stats.railSegments or 0) + 1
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
local function makeScroll(parent, x, y, width, height, showBar, overflowBar)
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
    if showBar ~= false or overflowBar then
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
    if showBar ~= false then
        U.listThumb = thumb
    else
        U.mapThumb = thumb
    end
    -- Numeric guards: secret checks come before type/compare/arithmetic, and
    -- NaN/inf never reach scroll geometry. Missing getters return nil.
    local function finiteOrInfinite(value)
        if isSecretValue(value) then return nil end
        if type(value) ~= "number" then return nil end
        if value ~= value then return nil end
        return value
    end
    local function finiteNumber(value)
        local n = finiteOrInfinite(value)
        if n == nil then return nil end
        if n == math.huge or n == -math.huge then return nil end
        return n
    end
    local function callNumber(obj, name)
        local fn = obj[name]
        if type(fn) ~= "function" then return nil end
        local ok, value = pcall(fn, obj)
        if not ok then return nil end
        return finiteNumber(value)
    end
    local function scrollRangeOf()
        local range = callNumber(scroll, "GetVerticalScrollRange")
        if range == nil or range < 0 then
            local legacy = callNumber(scroll, "GetScrollRange")
            if legacy ~= nil and legacy >= 0 then range = legacy end
        end
        if range == nil or range < 0 then return 0 end
        return range
    end
    local function clampScroll(value, range)
        local r = finiteNumber(range)
        if r == nil or r <= 0 then return 0 end
        local n = finiteOrInfinite(value)
        if n == nil then return 0 end
        if n <= 0 then return 0 end
        if n >= r then return r end
        return n
    end
    local function setVerticalScroll(value)
        local n = finiteNumber(value)
        if n == nil then return end
        local fn = scroll.SetVerticalScroll
        if type(fn) ~= "function" then return end
        pcall(fn, scroll, n)
    end
    local function thumbHeightFor(range)
        local r = finiteNumber(range)
        if r == nil or r <= 0 then return viewH end
        local num = finiteNumber(viewH * viewH)
        local den = finiteNumber(viewH + r)
        if num == nil or den == nil or den <= 0 then return 24 end
        local h = math.floor(num / den)
        if h ~= h then h = 24 end
        if h < 24 then h = 24 elseif h > 120 then h = 120 end
        return h
    end
    local function updateThumb()
        -- Map-only mode is preserved as-is while it awaits its retirement
        -- decision: no new overflow thumb there. Full panel overflow uses it.
        if overflowBar and U.state and U.state.minimized then
            thumb:Hide()
            return
        end
        local range = scrollRangeOf()
        local v = callNumber(scroll, "GetVerticalScroll")
        if v == nil then v = 0 end
        thumbH = thumbHeightFor(range)
        if range > 0 then
            thumb:Show()
        else
            thumbH = viewH
            thumb:Hide()
        end
        -- The thumb lives inside a 6px top inset; its travel is the same
        -- inset-adjusted distance the drag handler uses, so the bottom edge
        -- lands exactly on the list bottom (viewH) instead of past it.
        local travel = viewH - THUMB_INSET - thumbH
        if travel < 0 then travel = 0 end
        local off = 0
        if range > 0 and travel > 0 then
            -- Stale/out-of-range offsets from any caller clamp before drawing:
            -- the thumb can never leave the 6px inset viewport.
            local clamped = clampScroll(v, range)
            off = math.floor(clamped / range * travel)
            if off ~= off then off = 0 end
            if off < 0 then off = 0 elseif off > travel then off = travel end
        end
        thumbTopOff = THUMB_INSET + off
        thumb:SetSize(3, thumbH)
        if thumb.ClearAllPoints then thumb:ClearAllPoints() end
        local tw = type(width) == "number" and width or 374
        -- Right inset 2px inside the scroll column (x = width - 5); the list
        -- content stops at U.GEO.listContentW, leaving the thumb a dedicated
        -- gutter that never crosses card edges or right-aligned text.
        thumb:SetPoint("TOPLEFT", scroll, "TOPLEFT", tw - 5, -thumbTopOff)
    end
    local function thumbScale(self)
        if self and self.GetEffectiveScale then
            local okS, s = pcall(self.GetEffectiveScale, self)
            if okS then
                s = finiteNumber(s)
                if s and s > 0 then return s end
            end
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
            local okT, top = pcall(scroll.GetTop, scroll)
            local okC, _, cy = pcall(GetCursorPosition)
            top = okT and finiteNumber(top) or nil
            cy = okC and finiteNumber(cy) or nil
            if top and cy then
                self._qrDragPx = top - cy / thumbScale(self)
            end
        end
        self:SetScript("OnUpdate", function()
            if not (scroll.GetTop and scroll.GetBottom and GetCursorPosition) then return end
            local okT, top = pcall(scroll.GetTop, scroll)
            local okB, bottom = pcall(scroll.GetBottom, scroll)
            top = okT and finiteNumber(top) or nil
            bottom = okB and finiteNumber(bottom) or nil
            if not top or not bottom or top <= bottom then return end
            local okC, _, cy = pcall(GetCursorPosition)
            cy = okC and finiteNumber(cy) or nil
            if not cy then return end
            local px = top - cy / thumbScale(self)
            local startPx = self._qrDragPx or px
            self._qrDragPx = px
            local range = scrollRangeOf()
            if range <= 0 then return end
            -- Same inset-adjusted travel as updateThumb, computed from the
            -- live range so a future range shrink cannot use a stale thumbH.
            local liveH = thumbHeightFor(range)
            local travel = (top - bottom) - THUMB_INSET - liveH
            if travel <= 0 then return end
            local delta = px - startPx
            if delta == 0 then return end
            -- Apply the pointer delta to the CURRENT scroll offset, not a
            -- value cached at mouse-down: a render during the hold (e.g.
            -- pricing progress) resets the list to 0, and a cached base
            -- would jump the content back by the old offset on the next px.
            local curV = callNumber(scroll, "GetVerticalScroll")
            if curV == nil then curV = finiteNumber(self._qrDragV) or 0 end
            local vNew = clampScroll(clampScroll(curV, range) + (delta / travel) * range, range)
            self._qrDragV = vNew
            setVerticalScroll(vNew)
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
    -- Wheel scrolling: the list bar drives the list; the map overflow viewport
    -- drives its own off-map rows while full-panel. A wheel over the map canvas
    -- is owned by mapCanvas (zoom) and is ignored here if the client propagates
    -- it; map-only behaviour stays unchanged.
    scroll:SetScript("OnMouseWheel", function(self, delta)
        if overflowBar then
            if U.state and U.state.minimized then return end
            if type(U.cursorOverMapCanvas) == "function" and U.cursorOverMapCanvas() then
                return
            end
        end
        local d = finiteNumber(delta)
        if d == nil or d == 0 then return end
        local range = scrollRangeOf()
        if range <= 0 then
            if callNumber(scroll, "GetVerticalScroll") ~= 0 then
                setVerticalScroll(0)
            end
            updateThumb()
            return
        end
        local cur = callNumber(scroll, "GetVerticalScroll")
        if cur == nil then cur = 0 end
        cur = clampScroll(cur, range)
        local nextV = clampScroll(cur - d * 30, range)
        setVerticalScroll(nextV)
        updateThumb()
    end)
    end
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

-- Route curves are clipped in Bezier parameter space before tessellation.
-- Without this, an off-viewport endpoint at high zoom would be sampled into
-- ceil(distance/6) rotated textures even though SetClipChildren hides them.
-- The clipping is against the current map plot rect (not art tile bounds);
-- visible t-intervals keep the exact curve shape, and dash phase is seeded by
-- arc length from the true curve start so zoom/pan never restarts a dash.
local CURVE_CLIP_PAD = 4
local CURVE_GX = { 0.1834346424956498, 0.5255324099163290, 0.7966664774136267, 0.9602898564975363 }
local CURVE_GW = { 0.3626837833783620, 0.3137066458778873, 0.2223810344533745, 0.1012285362903763 }

local function curveFinite(n)
    -- Secret values are rejected BEFORE type/NaN/comparison work: a protected
    -- number reports type "number" and throws on any comparison or arithmetic.
    if isSecretValue(n) then return false end
    return type(n) == "number" and n == n and n > -math.huge and n < math.huge
end
U.isFinite = curveFinite

-- Scaled, cancellation-resistant quadratic roots in (0,1).
local function curveRoots(A, B, C, out)
    if not (curveFinite(A) and curveFinite(B) and curveFinite(C)) then return end
    local scale = math.max(math.abs(A), math.abs(B), math.abs(C))
    if not curveFinite(scale) or scale <= 0 then return end
    A, B, C = A / scale, B / scale, C / scale
    local eps = 1e-12
    if math.abs(A) <= eps then
        if math.abs(B) <= eps then return end
        local t = -C / B
        if curveFinite(t) and t > eps and t < 1 - eps then out[#out + 1] = t end
        return
    end
    local disc = B * B - 4 * A * C
    if disc < 0 then
        if disc > -1e-12 then disc = 0 else return end
    end
    local s = math.sqrt(disc)
    local q = -0.5 * (B + (B >= 0 and s or -s))
    local r1, r2
    if math.abs(q) > eps then
        r1, r2 = q / A, C / q
    else
        r1, r2 = -B / (2 * A), -B / (2 * A)
    end
    if curveFinite(r1) and r1 > eps and r1 < 1 - eps then out[#out + 1] = r1 end
    if curveFinite(r2) and r2 > eps and r2 < 1 - eps and math.abs(r2 - r1) > 1e-10 then
        out[#out + 1] = r2
    end
end

local function curvePoint(x1, y1, cx, cy, x2, y2, t)
    -- De Casteljau keeps huge off-view control points from overflowing when
    -- evaluating a small visible t-interval.
    local q0x, q0y = x1 + (cx - x1) * t, y1 + (cy - y1) * t
    local q1x, q1y = cx + (x2 - cx) * t, cy + (y2 - cy) * t
    return q0x + (q1x - q0x) * t, q0y + (q1y - q0y) * t
end

local function curveClipIntervals(x1, y1, cx, cy, x2, y2, rx0, rx1, ry0, ry1)
    local ts = { 0, 1 }
    local ax, bx = x1 - 2 * cx + x2, 2 * (cx - x1)
    local ay, by = y1 - 2 * cy + y2, 2 * (cy - y1)
    curveRoots(ax, bx, x1 - rx0, ts)
    curveRoots(ax, bx, x1 - rx1, ts)
    curveRoots(ay, by, y1 - ry0, ts)
    curveRoots(ay, by, y1 - ry1, ts)
    table.sort(ts)
    local uniq = {}
    for _, t in ipairs(ts) do
        if curveFinite(t) and t >= 0 and t <= 1
            and (#uniq == 0 or math.abs(t - uniq[#uniq]) > 1e-9) then
            uniq[#uniq + 1] = t
        end
    end
    local intervals = {}
    local eps = 1e-7
    for i = 2, #uniq do
        local ta, tb = uniq[i - 1], uniq[i]
        if tb - ta > 1e-12 then
            local tm = (ta + tb) / 2
            local px, py = curvePoint(x1, y1, cx, cy, x2, y2, tm)
            if curveFinite(px) and curveFinite(py)
                and px >= rx0 - eps and px <= rx1 + eps
                and py >= ry0 - eps and py <= ry1 + eps then
                local last = intervals[#intervals]
                if last and math.abs(last[2] - ta) < 1e-8 then
                    last[2] = tb
                else
                    intervals[#intervals + 1] = { ta, tb }
                end
            end
        end
    end
    return intervals
end

-- 8-point Gauss-Legendre arc length of the quadratic Bezier on [t0,t1],
-- matching the full-curve chord phase to <0.01px in the geometry prototype.
local function curveArcLen(x1, y1, cx, cy, x2, y2, t0, t1)
    if not (curveFinite(t0) and curveFinite(t1)) or t1 <= t0 then return 0 end
    local half, mid = (t1 - t0) / 2, (t0 + t1) / 2
    local d0x, d0y = cx - x1, cy - y1
    local d1x, d1y = x2 - cx, y2 - cy
    local sum = 0
    for i = 1, 4 do
        local off = half * CURVE_GX[i]
        for pass = 1, 2 do
            local t = mid + (pass == 1 and -off or off)
            local dx = 2 * ((1 - t) * d0x + t * d1x)
            local dy = 2 * ((1 - t) * d0y + t * d1y)
            local m = math.max(math.abs(dx), math.abs(dy))
            local len = 0
            if m > 0 then
                local nx, ny = dx / m, dy / m
                len = m * math.sqrt(nx * nx + ny * ny)
            end
            if not curveFinite(len) then return nil end
            sum = sum + CURVE_GW[i] * len
        end
    end
    local res = sum * half
    if not curveFinite(res) then return nil end
    return res
end

-- The bowed route curve: the same quadratic bezier shape as before
-- (control point pushed off the midpoint by 16% of the distance, at most
-- 48px), sampled into short rotated segments that share their endpoints, so
-- it reads as one continuous line instead of a dotted chain. Optional
-- dash/gap pixel lengths turn it into a dashed (vehicle) or dotted (portal)
-- stroke; pieces stay short so the curve still bends.
U.drawCurve = function(x1, y1, x2, y2, thickness, sublevel, r, g, b, a, register, dash, gap)
    if not (curveFinite(x1) and curveFinite(y1) and curveFinite(x2) and curveFinite(y2)) then
        return
    end
    local dx, dy = x2 - x1, y2 - y1
    local m = math.max(math.abs(dx), math.abs(dy))
    if m <= 0 then return end
    local ux, uy = dx / m, dy / m
    local norm = math.sqrt(ux * ux + uy * uy)
    if not curveFinite(norm) or norm <= 0 then return end
    local dist = m * norm
    if not curveFinite(dist) or dist < 2 then return end
    local nx, ny = -uy / norm, ux / norm
    local bend = math.min(48, dist * 0.16)
    local midx, midy = x1 / 2 + x2 / 2, y1 / 2 + y2 / 2
    local cx, cy = midx + nx * bend, midy + ny * bend
    if not (curveFinite(cx) and curveFinite(cy)) then return end
    local plotW = (curPlotW and curPlotW > 0) and curPlotW or CANVAS_W
    local plotH = (curPlotH and curPlotH > 0) and curPlotH or 338
    local rx0, rx1 = PLOT_X - CURVE_CLIP_PAD, PLOT_X + plotW + CURVE_CLIP_PAD
    local ry0, ry1 = PLOT_Y - CURVE_CLIP_PAD, PLOT_Y + plotH + CURVE_CLIP_PAD
    local intervals
    if x1 >= rx0 and x1 <= rx1 and y1 >= ry0 and y1 <= ry1
        and cx >= rx0 and cx <= rx1 and cy >= ry0 and cy <= ry1
        and x2 >= rx0 and x2 <= rx1 and y2 >= ry0 and y2 <= ry1 then
        intervals = nil   -- fully visible: preserve the original sampling path
    else
        intervals = curveClipIntervals(x1, y1, cx, cy, x2, y2, rx0, rx1, ry0, ry1)
        if #intervals == 0 then return end
        if #intervals == 1 and intervals[1][1] <= 1e-12 and intervals[1][2] >= 1 - 1e-12 then
            intervals = nil
        end
    end
    -- Guard the dash/gap pattern before any comparison or modulo: secret,
    -- non-finite or non-positive values fall back to a solid stroke, and an
    -- absurdly tiny dash or period (< 0.5px) is treated as solid instead of
    -- spinning through millions of sub-pixel pieces.
    local dashLen, gapLen
    if curveFinite(dash) and dash > 0 then
        gapLen = (curveFinite(gap) and gap >= 0) and gap or dash
        if dash >= 0.5 and dash + gapLen >= 0.5 then
            dashLen, gapLen = dash, gapLen
        end
    end
    local period = dashLen and (dashLen + gapLen) or nil
    local function paint(pts, travelled)
        if not period then
            for i = 2, #pts do
                solidSeg(pts[i - 1][1], pts[i - 1][2], pts[i][1], pts[i][2],
                    thickness, sublevel, r, g, b, a, register)
            end
            return
        end
        travelled = travelled or 0
        for i = 2, #pts do
            local ax, ay = pts[i - 1][1], pts[i - 1][2]
            local bx, by = pts[i][1], pts[i][2]
            local segLen = math.sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay))
            if segLen > 0.01 then
                local s, pieces = 0, 0
                while s < segLen - 0.01 do
                    pieces = pieces + 1
                    if pieces > 4096 then break end
                    local phase = (travelled + s) % period
                    if phase < dashLen then
                        local take = dashLen - phase
                        if take > segLen - s then take = segLen - s end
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
    if not intervals then
        local steps = math.max(2, math.ceil(dist / 6))
        local pts = {}
        for i = 0, steps do
            local t = i / steps
            local u = 1 - t
            pts[#pts + 1] = {
                u * u * x1 + 2 * u * t * cx + t * t * x2,
                u * u * y1 + 2 * u * t * cy + t * t * y2,
            }
        end
        paint(pts, 0)
        return
    end
    -- Accepted intervals are all inside the plot rect, so their arc length is
    -- bounded by the viewport (independent of how far the offscreen endpoint
    -- is). The cap is a final numeric guard against pathological inputs.
    local maxSteps = math.max(64, math.ceil((plotW + plotH) * 2 / 6))
    for _, iv in ipairs(intervals) do
        local t0, t1 = iv[1], iv[2]
        local len = curveArcLen(x1, y1, cx, cy, x2, y2, t0, t1)
        if len and len > 0 then
            local steps = math.max(2, math.ceil(len / 6))
            if steps > maxSteps then steps = maxSteps end
            local pts = {}
            local lastX, lastY
            for i = 0, steps do
                local t = t0 + (t1 - t0) * i / steps
                local px, py = curvePoint(x1, y1, cx, cy, x2, y2, t)
                if not (lastX and math.abs(px - lastX) < 1e-9 and math.abs(py - lastY) < 1e-9) then
                    pts[#pts + 1] = { px, py }
                    lastX, lastY = px, py
                end
            end
            local seed = 0
            if period and t0 > 1e-12 then
                seed = curveArcLen(x1, y1, cx, cy, x2, y2, 0, t0) or 0
            end
            paint(pts, seed)
        end
    end
end

U.connector = function(x1, y1, x2, y2, r, g, b, a)
    -- Light dark fringe so the accent line still reads over bright map art.
    -- Deliberately NOT the heavy 6px/.5 casing the player rejected: 4px at
    -- .22 adds edge definition on parchment and vanishes on dark art.
    U.drawCurve(x1, y1, x2, y2, 4, 4, 0.012, 0.018, 0.03, 0.22,
        function(tex) mapPool[#mapPool + 1] = tex end)
    U.drawCurve(x1, y1, x2, y2, 2, 5, r, g, b, a or 0.80,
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

U.plotDisc = function(px, py, size, r, g, b, a, sublevel, parent, pool)
    local host = parent or mapCanvas
    local tex = overlayTex(host, sublevel or 6, "disc")
    tex:SetSize(size, size)
    tex:SetPoint("CENTER", host, "TOPLEFT", px, -py)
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
        U.circleMask(host, tex)
    end
    local pl = pool or mapPool
    pl[#pl + 1] = tex
    return tex
end

-- The live badge's .halo: 1.5px accent ring (df-halo annulus) drawn 40px.
U.plotHalo = function(px, py, d, r, g, b, a, sub, parent, pool)
    local host = parent or mapCanvas
    local pl = pool or mapPool
    local tex = U.texture(host, "ARTWORK", sub or 5, "badgehalo")
    local ok, res = false, false
    if tex.SetTexture then ok, res = pcall(tex.SetTexture, tex, U.haloPath) end
    if not ok or res == false then
        if tex.Hide then tex:Hide() end
        pl[#pl + 1] = tex
        return nil
    end
    if tex.ClearAllPoints then tex:ClearAllPoints() end
    tex:SetPoint("CENTER", host, "TOPLEFT", px, -py)
    tex:SetSize(d, d)
    if tex.SetVertexColor then pcall(tex.SetVertexColor, tex, r, g, b, a or 1) end
    if tex.Show then tex:Show() end
    pl[#pl + 1] = tex
    return tex
end

-- A route stop (.pbadge): 26px disc — live: accent fill with accent-ink
-- numeral, 40px halo ring + white .5 ring; other: 24px #0b0e14 fill inside a
-- white .22 ring and a 3px dark outer ring, #f0eef7 numeral.
-- Badges normally live on the dedicated badge layer above the player marker
-- (parent = badgeLayer) so a marker standing on a stop never hides a number;
-- without a parent they fall back to the map canvas.
U.plotBadge = function(px, py, label, accR, accG, accB, isCurrent, parent, pool)
    local host = parent or mapCanvas
    local pl = pool or mapPool
    if isCurrent then
        -- .pbadge.cur: gradient disc + 1px white .5 ring + .halo (1.5px accent
        -- .55 ring at inset -7 with an 18px accent glow)
        local haloGlow = U.glow(host, pl, "ARTWORK", 4, "haloglow",
            px - 23, py - 23, 46, 46, accR, accG, accB, 0.55)
        U.halos = U.halos or {}
        U.halos[#U.halos + 1] = haloGlow
        U.plotHalo(px, py, 40, accR, accG, accB, 0.55, 5, host, pl)
        U.plotDisc(px, py, 28, 1, 1, 1, 0.50, 5, host, pl)
        local g = U.plotDisc(px, py, 26, 1, 1, 1, 1, 6, host, pl)
        if g then U.gradient(g, "VERTICAL", 156 / 255, 235 / 255, 247 / 255, 1,
            87 / 255, 199 / 255, 219 / 255, 1) end
    else
        -- .pbadge.dim: #0e1118 inside a 1px white .14 ring and a soft dark rim
        U.plotDisc(px, py, 32, 0, 0, 0, 0.50, 5, host, pl)
        U.plotDisc(px, py, 26, 1, 1, 1, 0.14, 5, host, pl)
        U.plotDisc(px, py, 24, 14 / 255, 17 / 255, 24 / 255, 1, 6, host, pl)
    end
    local fs = U.fontString(host)
    U.place(fs, "CENTER", mapCanvas, "TOPLEFT", px, -py)
    if fs.SetDrawLayer then pcall(fs.SetDrawLayer, fs, "OVERLAY", 8) end
    if isCurrent then
        U.paintText(fs, tostring(label), "06222a", 11, "semibold", 0, false)
    else
        U.paintText(fs, tostring(label), "f0eef7", 11, "semibold", 0, 0.35)
    end
    pl[#pl + 1] = fs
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

-- YOU label pill placement: deterministic candidate slots around the dot,
-- clamped inside the map card, clear of stop badges, mode icons, its own dot
-- and the map chrome (title pill / zoom bar). Returns side, dx, dy, the
-- clearance score of the chosen slot and whether the slot is truly free (score
-- >= 2 and no chrome collision); score < 2 means no free slot existed and the
-- best (least overlapping) slot was used as an honest fallback.
U.placeYouPill = function(px, py, lw, opts)
    opts = opts or {}
    local ph = 16
    local dotClear, pad = 13, 2
    local near = (opts.covered and opts.coverR) and (opts.coverR + 6) or nil
    -- Clear default candidates sit a full dotClear + pad from the marker
    -- centre on every near side (ll/up/lr/down), so the preferred lower-left
    -- slot is accepted instead of being rejected by the own-dot score.
    local nearX, nearY = near or (dotClear + pad), near or (dotClear + pad)
    local mapW = opts.plotW or U.GEO.mapW
    local mapH = opts.plotH or U.GEO.mapH
    local inset = 4
    local cands = {
        { "ll", -nearX - lw, 5 }, { "up", -lw / 2, -nearY - ph },
        { "lr", nearX, 5 }, { "down", -lw / 2, nearY },
        { "ul", -nearX - lw, -21 }, { "ur", nearX, -21 },
        { "below2", -lw / 2, nearY + 26 }, { "right2", nearX + 24, 5 },
        { "downright2", nearX + 24, nearY + 26 },
    }
    -- Wider deterministic rings when every near slot is blocked by a badge,
    -- icon, the player dot or map chrome (e.g. a zoomed/panned view where the
    -- dot sits right under the title pill and beside two badges): the label may
    -- slide further out but stays inside the card and clear of everything.
    local ringDirs = {}
    for i = 0, 15 do
        local a = i * math.pi / 8
        ringDirs[#ringDirs + 1] = { math.cos(a), math.sin(a) }
    end
    for _, dist in ipairs({ 32, 44, 56, 68, 80 }) do
        for i, dir in ipairs(ringDirs) do
            cands[#cands + 1] = { "ring" .. i .. "_" .. dist,
                dir[1] * dist - lw / 2, dir[2] * dist - ph / 2 }
        end
    end
    local function circleGap(rx, ry, cx, cy)
        local nx = cx < rx and rx or (cx > rx + lw and rx + lw or cx)
        local ny = cy < ry and ry or (cy > ry + ph and ry + ph or cy)
        local ddx, ddy = cx - nx, cy - ny
        return math.sqrt(ddx * ddx + ddy * ddy)
    end
    local function rectsKiss(ax, ay, aw, ah, bx, by, bw, bh)
        return ax < bx + bw + pad and bx < ax + aw + pad
            and ay < by + bh + pad and by < ay + ah + pad
    end
    local bestSide, bestDX, bestDY = "ll", -nearX - lw, 5
    local bestScore, bestChrome, firstFree, firstChrome = -math.huge, false, nil, nil
    for _, c in ipairs(cands) do
        local rx, ry = c[2], c[3]
        -- Clamp the ABSOLUTE pill rect inside the card (rx/ry are relative to
        -- the player dot, so they may legitimately be negative).
        local ax, ay = px + rx, py + ry
        if ax < inset then ax = inset end
        if ax + lw > mapW - inset then ax = mapW - inset - lw end
        if ay < inset then ay = inset end
        if ay + ph > mapH - inset then ay = mapH - inset - ph end
        rx, ry = ax - px, ay - py
        -- Bounds are a hard clamp above; score is the free room against the
        -- marker dot and every obstacle (>= pad means clear by the 2px pad).
        local score = 1e9
        local dgap = circleGap(rx, ry, 0, 0) - dotClear
        if dgap < score then score = dgap end
        for _, o in ipairs(opts.obstacles or {}) do
            local g = circleGap(rx, ry, o.x - px, o.y - py) - o.r - pad
            if g < score then score = g end
        end
        local chromeHit = false
        for _, rc in ipairs(opts.avoid or {}) do
            if rectsKiss(rx, ry, lw, ph, rc[1] - px, rc[2] - py, rc[3], rc[4]) then chromeHit = true end
        end
        if score >= pad then
            if not chromeHit and not firstFree then firstFree = { c[1], rx, ry, score, false }
            elseif chromeHit and not firstChrome then firstChrome = { c[1], rx, ry, score, true } end
        end
        if score > bestScore then
            bestScore, bestSide, bestDX, bestDY, bestChrome = score, c[1], rx, ry, chromeHit
        end
    end
    if firstFree then
        bestSide, bestDX, bestDY, bestScore, bestChrome =
            firstFree[1], firstFree[2], firstFree[3], firstFree[4], firstFree[5]
    elseif firstChrome then
        bestSide, bestDX, bestDY, bestScore, bestChrome =
            firstChrome[1], firstChrome[2], firstChrome[3], firstChrome[4], firstChrome[5]
    end
    return bestSide, bestDX, bestDY, bestScore, (bestScore >= pad and not bestChrome)
end

-- Draw the YOU pill slices + label at a marker-local offset (lx0, ly0 from
-- the marker's TOPLEFT). Pooled slices keep old anchors, so unused slices are
-- hidden and used slices re-shown on every call (render and live tick).
U.drawYouPill = function(marker, lx0, ly0, lw)
    local ar, ag, ab = U.accent()
    local ph = 16
    local yl = marker._qrYouLabel
    if yl then
        yl:SetWidth(lw)
        U.place(yl, "LEFT", marker, "TOPLEFT", lx0, -(ly0 + 8))
    end
    local pill = marker._qrYouPill
    if not pill then
        pill = {}
        for i = 1, 9 do
            pill[i] = marker:CreateTexture(nil, "OVERLAY", nil, 2)
        end
        marker._qrYouPill = pill
    end
    local ring = marker._qrYouRing
    if not ring then
        ring = {}
        for i = 1, 9 do
            ring[i] = marker:CreateTexture(nil, "OVERLAY", nil, 3)
        end
        marker._qrYouRing = ring
    end
    local corner = math.min(8, math.floor(math.min(lw, ph) / 2))
    local midW, midH = lw - 2 * corner > 0, ph - 2 * corner > 0
    local function usedSlice(i)
        if i == 1 or i == 3 or i == 7 or i == 9 then return true end
        if i == 2 or i == 8 then return midW end
        if i == 4 or i == 6 then return midH end
        return midW and midH
    end
    for i = 2, 9 do
        if pill[i] and pill[i].Hide then pill[i]:Hide() end
        if ring[i] and ring[i].Hide then ring[i]:Hide() end
    end
    if ns.Round and ns.Round.Rect then
        local mode = ns.Round.Rect(marker, function(i) return pill[i] end, lx0, ly0, lw, ph, corner,
            7 / 255, 9 / 255, 14 / 255, 0.78)
        if mode == "round" then
            for i = 2, 9 do
                if usedSlice(i) and pill[i] and pill[i].Show then pill[i]:Show() end
            end
        end
        if pill[1] and pill[1].Show then pill[1]:Show() end
        local ringed = nil
        if ns.Round.RectTex then
            ringed = ns.Round.RectTex(U.ringPath, marker, function(i) return ring[i] end,
                lx0, ly0, lw, ph, corner, ar, ag, ab, 0.45)
        end
        if ringed == "round" then
            for i = 1, 9 do
                if usedSlice(i) and ring[i] and ring[i].Show then ring[i]:Show() end
            end
        else
            for i = 1, 9 do if ring[i] and ring[i].Hide then ring[i]:Hide() end end
        end
    else
        for i = 1, 9 do if ring[i] and ring[i].Hide then ring[i]:Hide() end end
        local t = pill[1]
        if t.ClearAllPoints then t:ClearAllPoints() end
        t:SetPoint("TOPLEFT", marker, "TOPLEFT", lx0, ly0)
        t:SetSize(lw, ph)
        t:SetColorTexture(7 / 255, 9 / 255, 14 / 255, 0.78)
        if t.Show then t:Show() end
    end
end

-- Player marker cue (YOU pill slot + you-are-here ring) for one projected
-- point against the current map layout. Called from render() and from the
-- 0.5s live ticker; the ticker only moves pooled regions (no redraw, no
-- badge/icon churn, no timers).
U.applyPlayerCue = function(marker, px, py, layout, lw)
    if not marker or not layout then return end
    local obstacles = {}
    local coverR, coverX, coverY, atStop, coverCurrent = nil, nil, nil, nil, false
    for _, b in ipairs(layout.badges or {}) do
        obstacles[#obstacles + 1] = { x = b.dx or b.x, y = b.dy or b.y, r = b.current and 21 or 17 }
        local dx, dy = px - b.x, py - b.y
        if dx * dx + dy * dy <= 100 then
            -- Badges are stored in draw order (current last), so the last hit
            -- is the visible badge on top.
            atStop, coverX, coverY = b.label, b.x, b.y
            coverCurrent = b.current and true or false
            coverR = b.current and 20 or 16
        end
    end
    for _, ic in ipairs(layout.icons or {}) do
        obstacles[#obstacles + 1] = { x = ic.x, y = ic.y, r = 12 }
    end
    local side, dx, dy, score, free = U.placeYouPill(px, py, lw, {
        obstacles = obstacles, avoid = layout.chrome, plotW = layout.plotW, plotH = layout.plotH,
        covered = coverR ~= nil, coverR = coverR,
    })
    marker._qrPillSide = side
    marker._qrPill = { x = dx, y = dy, w = lw, h = 16 }
    marker._qrPillRect = { x = px + dx, y = py + dy, w = lw, h = 16 }
    U.drawYouPill(marker, 9 + dx, 9 + dy, lw)
    local ringVisible = coverR ~= nil and not coverCurrent
    local ring = layout.ring
    if ring then
        if ringVisible then
            if ring.ClearAllPoints then ring:ClearAllPoints() end
            ring:SetPoint("CENTER", mapCanvas, "TOPLEFT", coverX, -coverY)
            ring:SetSize(38, 38)
            if ring.Show then ring:Show() end
        elseif ring.Hide then
            ring:Hide()
        end
    end
    U.mapCue = { x = px, y = py, side = side, dx = dx, dy = dy, w = lw, h = 16,
        free = free and true or false, score = score, covered = coverR ~= nil, atStop = atStop,
        ring = ringVisible }
    if U.stats then
        U.stats.markerPill = { side = side, x = px + dx, y = py + dy, w = lw, h = 16 }
        U.stats.player = { x = px, y = py, covered = coverR ~= nil, atStop = atStop }
        U.stats.youRing = ringVisible
    end
end

-- Lightweight live-ticker update: move the existing marker frame and refresh
-- its pill slot + coverage ring against the cached layout from the last
-- render. No render, no new objects.
U.updatePlayerMarker = function(px, py)
    if not liveDot or not U.mapLayout then return end
    if liveDot.ClearAllPoints then liveDot:ClearAllPoints() end
    liveDot:SetPoint("CENTER", mapCanvas, "TOPLEFT", px, -py)
    if liveDot.Show then liveDot:Show() end
    U.applyPlayerCue(liveDot, px, py, U.mapLayout, liveDot._qrYouW or 34)
end

-- The player (.you): 18px dot — white core, accent ring, dark 2px ring and
-- accent glow — with the YOU pill floating beside it. The marker frame sits
-- one level above the map canvas and below the stop-badge layer, so a stop
-- badge always covers the dot when the player stands on it (the number stays
-- readable); the YOU pill is the label and slides to a free slot instead of
-- covering a badge, an icon, the title pill or the zoom bar. The dot itself
-- never moves: geographic truth is the projected position. Placement and the
-- coverage ring are refreshed by U.applyPlayerCue from render() and from the
-- live ticker (see U.updatePlayerMarker).
U.plotPlayerMarker = function(px, py, opts)
    opts = opts or {}
    local marker = U.acquire(tostring(mapCanvas) .. ":player-marker", function()
        return CreateFrame("Frame", nil, mapCanvas)
    end)
    if marker.SetFrameLevel then
        pcall(marker.SetFrameLevel, marker, mapCanvas:GetFrameLevel() + 1)
    end
    marker:SetSize(18, 18)
    local hasPoint = type(px) == "number" and type(py) == "number"
    if hasPoint then
        if marker.ClearAllPoints then marker:ClearAllPoints() end
        marker:SetPoint("CENTER", mapCanvas, "TOPLEFT", px, -py)
        if marker.Show then marker:Show() end
    else
        if marker.Hide then marker:Hide() end
    end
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
    marker._qrYouW = lw
    marker._qrOnMap = false
    if hasPoint and opts.layout then
        -- A marker built off-view is kept hidden (not nil) so the live ticker
        -- can reveal it the moment the player projects back onto the map.
        U.applyPlayerCue(marker, px, py, opts.layout, lw)
        marker._qrOnMap = true
    else
        -- Cold off-view marker: build the pooled YOU pill/ring slices now so
        -- the first live tick only re-anchors existing regions (no allocations
        -- on tick). Keep them hidden while the marker itself is hidden.
        U.drawYouPill(marker, 9, 9, lw)
        for i = 1, 9 do
            local p = marker._qrYouPill and marker._qrYouPill[i]
            if p and p.Hide then p:Hide() end
            local r = marker._qrYouRing and marker._qrYouRing[i]
            if r and r.Hide then r:Hide() end
        end
        marker._qrPillSide = nil
        marker._qrPill = nil
        marker._qrPillRect = nil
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
-- every journey mode reads as itself. Walk is a lighter accent stroke with a
-- light 1px-per-side dark fringe (4px at .22 alpha) instead of the heavy
-- casing the player rejected in 0.8.84: enough edge contrast on bright
-- parchment, invisible on dark art. Rides and portals keep the stronger
-- casing (thickness + 4, .5) so their dashes and bright strokes stay crisp.
-- Kept on U (not module locals) so render() stays inside Lua 5.1's 60-upvalue
-- budget.
U.ModeStyle = {
    walk = { thick = 2, alpha = 0.80, color = "accent", casing = 0.22, casingPad = 2 },
    flight = { thick = 4, alpha = 0.95, color = "accent", casing = 0.5, casingPad = 4 },
    boat = { thick = 3, alpha = 0.90, dash = 7, gap = 5, color = { 0.35, 0.70, 1.00 }, casing = 0.5, casingPad = 4 },
    zeppelin = { thick = 3, alpha = 0.90, dash = 7, gap = 5, color = { 0.72, 0.72, 0.80 }, casing = 0.5, casingPad = 4 },
    tram = { thick = 3, alpha = 0.95, dash = 9, gap = 4, color = { 1.00, 0.78, 0.30 }, casing = 0.5, casingPad = 4 },
    lift = { thick = 3, alpha = 0.90, dash = 4, gap = 4, color = { 0.55, 0.90, 0.55 }, casing = 0.5, casingPad = 4 },
    teleport = { thick = 3, alpha = 0.90, dash = 3, gap = 5, color = { 0.78, 0.62, 1.00 }, casing = 0.5, casingPad = 4 },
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

-- ---------------------------------------------------------------------------
-- World-map badge separation and per-badge hover tooltips.
-- All helpers live on U (and a fixed local config table) so render() borrows
-- no new upvalues: Lua 5.1 caps a function at 60 upvalues and render() is
-- already at 60.
--
-- Separation contract:
--  * mapBadges[i].x/.y (and layout.badges[i].x/.y) stay the true projected
--    point; dx/.dy are the deterministic display centre.
--  * the current badge keeps its true anchor when it is free; other badges
--    take the first free slot on deterministic widening rings (16/20px
--    footprints + 2px gap inside the canvas). When the point is too dense
--    for a free slot the least-overlapping bounded candidate is used and the
--    badge keeps its own tooltip payload; nothing claims false separation.
--  * a displaced badge draws a pooled anchor dot at the true point and a
--    pooled leader from the anchor to the badge.
--
-- Hover contract:
--  * mapCanvas OnEnter arms a cancellable 0.1s C_Timer ticker (never an
--    OnUpdate); OnLeave, every re-render and panel hide cancel it, and a
--    non-drag re-render re-arms it while the pointer is still held. Hide only
--    a tooltip owned by mapCanvas (other owners are never stolen/hidden).
--  * the ticker hit-tests visible layout badges (topmost first) then locked
--    future-step markers using the live canvas geometry and guards secret
--    cursor/scale/frame values before any arithmetic; map chrome (title pill,
--    zoom toolbar, caption) blocks hits and co-located locked markers aggregate.
-- ---------------------------------------------------------------------------
local MAPCFG = {
    gap = 2, edge = 2, maxShift = 120, ringStart = 18, ringStep = 6, ringDirs = 24,
    maxObjectives = 8, maxChars = 160, maxBytes = 200, hoverTick = 0.1,
    badgeR = 16, currentR = 20, lockedHitR = 8,
}
U.mapHoverState = { held = false, ticker = nil, key = nil, dragging = false }

local function mapSafeText(value)
    if isSecretValue(value) then return nil end
    if type(value) ~= "string" then return nil end
    local ok, text = pcall(function()
        return (value:gsub("|", "/"):gsub("^%s+", ""):gsub("%s+$", ""))
    end)
    if not ok or type(text) ~= "string" or text == "" then return nil end
    return text
end

-- UTF-8 codepoint-safe clip (never splits a multi-byte character). Enforces
-- both a codepoint ceiling and a byte ceiling so long multi-byte labels stay
-- bounded for the tooltip.
local function clipMapText(text, maxChars, maxBytes)
    if type(text) ~= "string" then return text end
    local count, i, n = 0, 1, #text
    while i <= n do
        local b = text:byte(i)
        local step = 1
        if b >= 240 then step = 4 elseif b >= 224 then step = 3
        elseif b >= 192 then step = 2 end
        if count >= maxChars or (maxBytes and i - 1 + step > maxBytes) then
            return text:sub(1, i - 1) .. "\226\128\166"
        end
        count = count + 1
        i = i + step
    end
    return text
end

local function mapSafeNumber(value)
    if isSecretValue(value) then return nil end
    if type(value) ~= "number" then return nil end
    if value ~= value or value == math.huge or value == -math.huge then return nil end
    return value
end

local function mapWhereText(z, x, y)
    local parts = {}
    local zk = mapSafeNumber(z)
    if zk then
        local ok, name = pcall(zoneName, zk)
        if ok and type(name) == "string" and name ~= "" and not isSecretValue(name) then
            parts[#parts + 1] = clipMapText(esc(name), 80, 120)
        end
    end
    local xk, yk = mapSafeNumber(x), mapSafeNumber(y)
    if xk and yk then
        parts[#parts + 1] = string.format("%.1f, %.1f", xk, yk)
    end
    if #parts == 0 then return nil end
    return table.concat(parts, " \194\183 ")
end

local function tipLine(text, r, g, b, wrap)
    return { text = text, r = r, g = g, b = b, wrap = wrap ~= false }
end

-- Objective lines come from the real stop data: substeps[].label first,
-- actions strings as the fallback, then the NPC as the last fallback. Secret
-- or non-string values are skipped before any string operation; long labels
-- are UTF-8-clipped and the list is capped with an overflow line.
U.buildStopTip = function(stop, label, total, current)
    local cfg = MAPCFG
    local tbl = type(stop) == "table"
    local name = tbl and mapSafeText(stop.npc) or nil
    if name then name = clipMapText(name, cfg.maxChars, cfg.maxBytes) end
    local objectives, seen = {}, {}
    local function addObj(value)
        local text = mapSafeText(value)
        if not text then return end
        text = clipMapText(text, cfg.maxChars, cfg.maxBytes)
        if not seen[text] then
            seen[text] = true
            objectives[#objectives + 1] = text
        end
    end
    if tbl and type(stop.substeps) == "table" then
        for _, sub in ipairs(stop.substeps) do
            if type(sub) == "table" then addObj(sub.label) end
        end
    end
    if #objectives == 0 and tbl and type(stop.actions) == "table" then
        for _, act in ipairs(stop.actions) do addObj(act) end
    end
    if #objectives == 0 and name then addObj(name) end
    local title = "Step " .. tostring(label)
    if type(total) == "number" and total > 0 then
        title = title .. " of " .. tostring(total)
    end
    local lines = {}
    lines[#lines + 1] = tipLine(name or "Quest stop", 1, 1, 1, true)
    if current then
        lines[#lines + 1] = tipLine("Current step", 0.44, 0.86, 0.94, true)
    else
        lines[#lines + 1] = tipLine("Upcoming step", 0.86, 0.84, 0.93, true)
    end
    local where = tbl and mapWhereText(stop.z, stop.x, stop.y) or nil
    if where then lines[#lines + 1] = tipLine(where, 0.72, 0.69, 0.80, true) end
    lines[#lines + 1] = tipLine("Objectives", 0.92, 0.90, 0.97, true)
    local shown = 0
    for i = 1, math.min(#objectives, cfg.maxObjectives) do
        shown = i
        lines[#lines + 1] = tipLine("\226\128\162 " .. objectives[i], 1, 1, 1, true)
    end
    if #objectives == 0 then
        lines[#lines + 1] = tipLine("No objectives listed", 0.72, 0.69, 0.80, true)
    elseif #objectives > shown then
        lines[#lines + 1] = tipLine("+" .. tostring(#objectives - shown) .. " more objectives",
            0.72, 0.69, 0.80, true)
    end
    return {
        key = "badge:" .. tostring(label),
        title = title,
        state = current and "current" or "upcoming",
        label = label,
        empty = #objectives == 0,
        lines = lines,
    }
end

U.buildLockedTip = function(step, index)
    local cfg = MAPCFG
    local tbl = type(step) == "table"
    local loc = tbl and type(step.location) == "table" and step.location or nil
    local name = tbl and mapSafeText(step.name) or nil
    if name then name = clipMapText(name, cfg.maxChars, cfg.maxBytes) end
    local npc = loc and mapSafeText(loc.npc) or nil
    if npc then npc = clipMapText(npc, cfg.maxChars, cfg.maxBytes) end
    local reason
    if tbl then
        local depth = mapSafeNumber(step.depth)
        if depth and depth > 1 then
            reason = "Unlocks after prerequisite quests"
        elseif step.kind == "take" then
            reason = "Not taken yet"
        end
    end
    local lines = {}
    lines[#lines + 1] = tipLine(name or "Locked quest", 1, 1, 1, true)
    local stateText = "Locked"
    if reason then stateText = "Locked \226\128\148 " .. reason end
    lines[#lines + 1] = tipLine(stateText, 0.91, 0.68, 0.36, true)
    local where = loc and mapWhereText(loc.z, loc.x, loc.y) or nil
    if where then lines[#lines + 1] = tipLine(where, 0.72, 0.69, 0.80, true) end
    if npc then lines[#lines + 1] = tipLine("Quest giver: " .. npc, 0.86, 0.84, 0.93, true) end
    return {
        key = "locked:" .. tostring(index),
        title = "Locked step",
        state = "locked",
        lines = lines,
    }
end

local function rectGapToPoint(px, py, rc)
    local nx = px < rc[1] and rc[1] or (px > rc[1] + rc[3] and rc[1] + rc[3] or px)
    local ny = py < rc[2] and rc[2] or (py > rc[2] + rc[4] and rc[2] + rc[4] or py)
    local dx, dy = px - nx, py - ny
    return math.sqrt(dx * dx + dy * dy)
end  -- kept for icon/chrome clearance helpers

-- Deterministic placement: current badges get the anchor first, then the
-- remaining plotted badges in route order; each takes the first candidate
-- (anchor, then widening staggered rings) that clears every placed badge
-- inside the canvas. When the cluster is too dense for any free slot the
-- least-overlapping candidate is used, so the search and the object count
-- stay bounded (an honest dense fallback; each badge keeps its own tooltip).
-- Returns slots in draw order (non-current ascending, current last).
U.layoutMapBadges = function(stops, pts, isCurrent, total, plotW, plotH, chrome, candidateCache)
    local cfg = MAPCFG
    local order, currentOrder, dims = {}, {}, {}
    for i = 1, total do
        if pts[i] then
            if isCurrent(i) then
                currentOrder[#currentOrder + 1] = i
            else
                order[#order + 1] = i
                dims[#dims + 1] = i
            end
        end
    end
    for _, i in ipairs(currentOrder) do order[#order + 1] = i end
    if not plotW or plotW <= 0 then plotW = CANVAS_W end
    if not plotH or plotH <= 0 then plotH = 338 end
    -- Static ring geometry (433 polar candidates) is built once and reused
    -- across renders; building it per refresh dominated dense clusters.
    local cands = candidateCache or U.mapBadgeCandidates
    if not cands then
        cands = { { 0, 0 } }
        for dist = cfg.ringStart, cfg.maxShift, cfg.ringStep do
            local ringIx = math.floor((dist - cfg.ringStart) / cfg.ringStep + 0.5)
            local phase = (ringIx % 2) * (math.pi / cfg.ringDirs)
            for k = 0, cfg.ringDirs - 1 do
                local a = phase + k * 2 * math.pi / cfg.ringDirs
                cands[#cands + 1] = { math.cos(a) * dist, math.sin(a) * dist }
            end
        end
        U.mapBadgeCandidates = cands
    end
    if U.stats then
        U.stats.badgeCandidates = cands
        U.stats.badgeCandidateCount = #cands
    end
    local chromeRects = chrome or {}
    local placed, byLabel = {}, {}
    local function placeOne(i)
        local p = pts[i]
        local cur = isCurrent(i) and true or false
        local r = cur and cfg.currentR or cfg.badgeR
        local minX, maxX = r + cfg.edge, plotW - r - cfg.edge
        local minY, maxY = r + cfg.edge, plotH - r - cfg.edge
        -- Chrome rects too far from this anchor to be reached by any candidate
        -- ring stay out of the inner hot loop (dense clusters at the map centre
        -- pay no per-candidate chrome distance cost).
        local nearChrome = {}
        for _, rc in ipairs(chromeRects) do
            if rectGapToPoint(p.x, p.y, rc) <= cfg.maxShift + r then
                nearChrome[#nearChrome + 1] = rc
            end
        end
        local bestX, bestY, bestClear = nil, nil, -math.huge
        local softX, softY, softChrome = nil, nil, -math.huge
        for _, off in ipairs(cands) do
            local x, y = p.x + off[1], p.y + off[2]
            if minX > maxX then x = plotW / 2
            elseif x < minX then x = minX elseif x > maxX then x = maxX end
            if minY > maxY then y = plotH / 2
            elseif y < minY then y = minY elseif y > maxY then y = maxY end
            local badgeClear = 1e9
            for _, q in ipairs(placed) do
                local dx, dy = x - q.dx, y - q.dy
                local c = math.sqrt(dx * dx + dy * dy) - (r + q.r + cfg.gap)
                if c < badgeClear then badgeClear = c end
            end
            local chromeClear = 1e9
            for _, rc in ipairs(nearChrome) do
                -- Any overlap with the title pill / zoom bar / caption scrim is
                -- rejected (or penalized in the bounded fallback); touching the
                -- edge without covering it does not move an otherwise clear badge.
                local c = rectGapToPoint(x, y, rc) - r
                if c < chromeClear then chromeClear = c end
            end
            local clear = badgeClear < chromeClear and badgeClear or chromeClear
            if clear > bestClear + 1e-9 then
                bestX, bestY, bestClear = x, y, clear
            end
            -- When density leaves no slot clear of both badges and chrome,
            -- keep badge separation rather than stacking numerals and pick the
            -- candidate with the most chrome clearance (honest penalized fallback).
            if badgeClear >= 0 and chromeClear > softChrome + 1e-9 then
                softX, softY, softChrome = x, y, chromeClear
            end
            if clear >= 0 then
                bestX, bestY, bestClear = x, y, clear
                break
            end
        end
        if bestClear < 0 and softX then
            bestX, bestY = softX, softY
        end
        local dx, dy = bestX - p.x, bestY - p.y
        local shift = math.sqrt(dx * dx + dy * dy)
        local slot = {
            label = i, x = p.x, y = p.y, dx = bestX, dy = bestY,
            current = cur, r = r, hoverR = r,
            displaced = shift > 0.5, shift = shift,
            key = "badge:" .. tostring(i),
            tip = U.buildStopTip(stops[i], i, total, cur),
        }
        placed[#placed + 1] = slot
        byLabel[i] = slot
    end
    for _, i in ipairs(currentOrder) do placeOne(i) end
    for _, i in ipairs(dims) do placeOne(i) end
    local out = {}
    for ix, i in ipairs(order) do out[ix] = byLabel[i] end
    return out
end

-- Pooled anchor dot at the true point + straight dark-cased leader to the
-- displaced display centre. Lives on mapCanvas OVERLAY (under the badge and
-- player-marker frame levels) and is added to mapPool so every render hides
-- and reuses it.
U.drawBadgeAnchor = function(slot, accR, accG, accB)
    local ax, ay, bx, by, r = slot.x, slot.y, slot.dx, slot.dy, slot.r or MAPCFG.badgeR
    if not (U.isFinite(ax) and U.isFinite(ay) and U.isFinite(bx) and U.isFinite(by)) then return end
    local vx, vy = bx - ax, by - ay
    local dist = math.sqrt(vx * vx + vy * vy)
    if dist <= 1 then return end
    local ux, uy = vx / dist, vy / dist
    local sx, sy = ax + ux * 4.5, ay + uy * 4.5
    local ex, ey = bx - ux * (r - 3), by - uy * (r - 3)
    if (ex - sx) * ux + (ey - sy) * uy > 1 then
        local register = function(tex) mapPool[#mapPool + 1] = tex end
        solidSeg(sx, sy, ex, ey, 3.5, 6, 0.012, 0.018, 0.03, 0.55, register)
        local lr, lg, lb = 0.95, 0.93, 0.97
        if slot.current then lr, lg, lb = accR, accG, accB end
        solidSeg(sx, sy, ex, ey, 1.5, 7, lr, lg, lb, 0.85, register)
        U.stats.mapLeaders = (U.stats.mapLeaders or 0) + 1
    end
    U.plotDisc(ax, ay, 11, 0.012, 0.018, 0.03, 0.72, 7, mapCanvas, mapPool)
    if slot.current then
        U.plotDisc(ax, ay, 5.5, accR, accG, accB, 1, 8, mapCanvas, mapPool)
    else
        U.plotDisc(ax, ay, 5, 0.95, 0.93, 0.97, 1, 8, mapCanvas, mapPool)
    end
    U.stats.mapAnchors = (U.stats.mapAnchors or 0) + 1
end

local function mapTooltipOwnerKnown()
    if type(GameTooltip) ~= "table" or type(GameTooltip.GetOwner) ~= "function" then
        return nil, false
    end
    local ok, owner = pcall(GameTooltip.GetOwner, GameTooltip)
    if not ok then return nil, false end
    return owner, true
end

U.mapTooltipOwned = function()
    if type(GameTooltip) ~= "table" then return false end
    local owner, known = mapTooltipOwnerKnown()
    if not known then return true end
    return owner == mapCanvas
end

U.hideMapTooltip = function()
    if type(GameTooltip) ~= "table" or type(GameTooltip.Hide) ~= "function" then return end
    if U.mapTooltipOwned() then pcall(GameTooltip.Hide, GameTooltip) end
end

local function mapOwnsOrFreeTooltip()
    if type(GameTooltip) ~= "table" or type(GameTooltip.SetOwner) ~= "function" then
        return false
    end
    local owner, known = mapTooltipOwnerKnown()
    if not known then return true end
    if owner == nil or owner == mapCanvas then return true end
    -- Real GameTooltip:Hide() keeps GetOwner(). A hidden stale owner is not a
    -- visible foreign tooltip, so map hover may take ownership; a visible
    -- foreign tooltip is never stolen (or hidden) by the map.
    if type(GameTooltip.IsShown) == "function" then
        local ok, shown = pcall(GameTooltip.IsShown, GameTooltip)
        if ok then return shown ~= true end
    end
    return false
end

local function mapTooltipShownByMap()
    if type(GameTooltip) ~= "table" then return false end
    local owner, known = mapTooltipOwnerKnown()
    if known and owner ~= mapCanvas then return false end
    if type(GameTooltip.IsShown) == "function" then
        local ok, shown = pcall(GameTooltip.IsShown, GameTooltip)
        if ok then return shown == true end
    end
    return true
end

local function showMapTooltip(tip)
    if not mapOwnsOrFreeTooltip() then return false end
    if type(GameTooltip.ClearLines) == "function" then
        pcall(GameTooltip.ClearLines, GameTooltip)
    end
    pcall(GameTooltip.SetOwner, GameTooltip, mapCanvas, "ANCHOR_CURSOR")
    if type(GameTooltip.SetText) == "function" then
        pcall(GameTooltip.SetText, GameTooltip, tip.title, 1, 1, 1)
    end
    if type(GameTooltip.AddLine) == "function" then
        for _, ln in ipairs(tip.lines or {}) do
            pcall(GameTooltip.AddLine, GameTooltip, ln.text,
                ln.r or 1, ln.g or 1, ln.b or 1, ln.wrap ~= false)
        end
    end
    if type(GameTooltip.Show) == "function" then pcall(GameTooltip.Show, GameTooltip) end
    return true
end

local function showMapHintTooltip()
    if not mapOwnsOrFreeTooltip() then return false end
    if type(GameTooltip.ClearLines) == "function" then
        pcall(GameTooltip.ClearLines, GameTooltip)
    end
    pcall(GameTooltip.SetOwner, GameTooltip, mapCanvas, "ANCHOR_RIGHT")
    if type(GameTooltip.SetText) == "function" then
        pcall(GameTooltip.SetText, GameTooltip, "Dungeon Preflight map", 1, 1, 1)
    end
    if type(GameTooltip.AddLine) == "function" then
        pcall(GameTooltip.AddLine, GameTooltip,
            "Wheel: zoom   Drag: pan   Double-click: reset", 0.8, 0.8, 0.8, true)
        if U.state and U.state.minimized then
            pcall(GameTooltip.AddLine, GameTooltip,
                "Ctrl + wheel: resize this window", 0.8, 0.8, 0.8, true)
        end
    end
    if type(GameTooltip.Show) == "function" then pcall(GameTooltip.Show, GameTooltip) end
    return true
end

-- Canvas-local cursor position in the same space as badge display coords.
-- Secret/NaN/infinite cursor, scale or frame-edge values fail closed before
-- any arithmetic or comparison.
local function mapCanvasCursor()
    if not mapCanvas or type(GetCursorPosition) ~= "function" then return nil end
    local ok, cx, cy = pcall(GetCursorPosition)
    if not ok then return nil end
    if U.isSecret(cx) or U.isSecret(cy) then return nil end
    if type(cx) ~= "number" or type(cy) ~= "number" then return nil end
    if not U.isFinite(cx) or not U.isFinite(cy) then return nil end
    local scale = 1
    if type(mapCanvas.GetEffectiveScale) == "function" then
        local okS, sc = pcall(mapCanvas.GetEffectiveScale, mapCanvas)
        if okS then
            if U.isSecret(sc) then return nil end
            if type(sc) == "number" then
                if not U.isFinite(sc) or sc <= 0 then return nil end
                scale = sc
            end
        end
    end
    if type(mapCanvas.GetLeft) ~= "function" or type(mapCanvas.GetTop) ~= "function" then
        return nil
    end
    local okL, left = pcall(mapCanvas.GetLeft, mapCanvas)
    local okT, top = pcall(mapCanvas.GetTop, mapCanvas)
    if not okL or not okT then return nil end
    if U.isSecret(left) or U.isSecret(top) then return nil end
    if type(left) ~= "number" or type(top) ~= "number" then return nil end
    if not U.isFinite(left) or not U.isFinite(top) then return nil end
    local px = cx / scale - left
    local py = top - cy / scale
    if not U.isFinite(px) or not U.isFinite(py) then return nil end
    return px, py
end

local function cancelMapHoverTicker()
    local h = U.mapHoverState
    local ticker = h.ticker
    h.ticker = nil
    if ticker and type(ticker.Cancel) == "function" then pcall(ticker.Cancel, ticker) end
end

-- One throttled hover probe. Never runs unless the map is actually hovered
-- (OnEnter..OnLeave) and the panel open; compares the cursor against the
-- current render's layout only, so zoom/pan/min-max hit-testing follows the
-- rebuilt coordinates and stale layouts are never consulted.
local function mapHoverTick()
    local h = U.mapHoverState
    if not h.held then
        cancelMapHoverTicker()
        h.key = nil
        U.hideMapTooltip()
        return
    end
    if not isOpen or not frame or type(frame.IsShown) ~= "function" or not frame:IsShown() then
        U.stopMapHover()
        return
    end
    local px, py = mapCanvasCursor()
    if not px then
        h.key = nil
        U.hideMapTooltip()
        return
    end
    local layout = U.mapLayout
    if layout and type(layout.plotW) == "number" and type(layout.plotH) == "number" then
        if px < 0 or px > layout.plotW or py < 0 or py > layout.plotH then
            h.key = nil
            U.hideMapTooltip()
            return
        end
        for _, rc in ipairs(layout.chrome or {}) do
            if px >= rc[1] and px <= rc[1] + rc[3]
                and py >= rc[2] and py <= rc[2] + rc[4] then
                h.key = nil
                U.hideMapTooltip()
                return
            end
        end
    end
    local target
    if layout then
        for i = #(layout.badges or {}), 1, -1 do
            local b = layout.badges[i]
            if b and type(b.dx) == "number" and type(b.dy) == "number"
                and type(b.x) == "number" and type(b.y) == "number" then
                local hr = b.hoverR or b.r or MAPCFG.badgeR
                local ddx, ddy = px - b.dx, py - b.dy
                if ddx * ddx + ddy * ddy <= hr * hr then target = b break end
            end
        end
        if not target then
            local lockedHits = {}
            for i = 1, #(layout.locked or {}) do
                local l = layout.locked[i]
                if l and type(l.x) == "number" and type(l.y) == "number" then
                    local hr = l.r or MAPCFG.lockedHitR
                    local ddx, ddy = px - l.x, py - l.y
                    if ddx * ddx + ddy * ddy <= hr * hr then
                        lockedHits[#lockedHits + 1] = l
                    end
                end
            end
            if #lockedHits == 1 then
                target = lockedHits[1]
            elseif #lockedHits > 1 then
                -- Co-located locked markers: aggregate every hit step instead
                -- of exposing only the last one, bounded and with stable order.
                local keys, lines = {}, {}
                local seen = 0
                local totalHits = #lockedHits
                for _, l in ipairs(lockedHits) do
                    if seen >= MAPCFG.maxObjectives then break end
                    keys[#keys + 1] = tostring(l.key or ("locked:" .. tostring(seen + 1)))
                    local tip = l.tip
                    if tip then
                        for _, ln in ipairs(tip.lines or {}) do
                            lines[#lines + 1] = ln
                        end
                    end
                    seen = seen + 1
                end
                if totalHits > seen then
                    lines[#lines + 1] = tipLine(
                        tostring(totalHits - seen) .. " more locked steps", 0.72, 0.69, 0.80, true)
                end
                local key = "locked-multi:" .. table.concat(keys, "|")
                target = {
                    key = key,
                    tip = {
                        key = key,
                        title = "Locked steps",
                        state = "locked",
                        lines = lines,
                    },
                }
            end
        end
    end
    if target and target.tip then
        local key = target.key or target.tip.key or "tip"
        if h.key == key and mapTooltipShownByMap() then return end
        if mapOwnsOrFreeTooltip() then
            if showMapTooltip(target.tip) then h.key = key else h.key = nil end
        else
            h.key = nil
        end
    else
        if h.key == "hint" and mapTooltipShownByMap() then return end
        if mapOwnsOrFreeTooltip() then
            if showMapHintTooltip() then h.key = "hint" else h.key = nil end
        else
            h.key = nil
        end
    end
end

-- Re-render cleanup: cancel the ticker, forget the hit target and hide only
-- our own tooltip; the held flag stays so an explicit wheel/pan/min-max
-- interaction can re-arm hover on the fresh layout.
U.resetMapHover = function()
    cancelMapHoverTicker()
    U.mapHoverState.key = nil
    U.hideMapTooltip()
end

U.stopMapHover = function()
    U.mapHoverState.held = false
    U.mapHoverState.dragging = false
    U.resetMapHover()
end

U.resumeMapHover = function()
    local h = U.mapHoverState
    if not h.held or h.dragging then return end
    if not isOpen or not frame or type(frame.IsShown) ~= "function" or not frame:IsShown() then return end
    if not U.mapLayout or not mapCanvas then return end
    if h.ticker then return end
    if type(C_Timer) ~= "table" or type(C_Timer.NewTicker) ~= "function" then
        mapHoverTick()
        return
    end
    local ticker
    local ok, created = pcall(C_Timer.NewTicker, MAPCFG.hoverTick, function()
        if U.mapHoverState.ticker ~= ticker then return end
        mapHoverTick()
    end)
    if ok and created then
        ticker = created
        h.ticker = ticker
    end
end

U.startMapHover = function()
    U.mapHoverState.held = true
    mapHoverTick()
    U.resumeMapHover()
end

U.suspendMapHoverDrag = function()
    local h = U.mapHoverState
    h.dragging = true
    cancelMapHoverTicker()
    h.key = nil
    U.hideMapTooltip()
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
        insetsSlate = 0, nowPills = 0, legend = 0, legendRows = 0, legendItems = {},
        legendW = 0, badges = 0, halos = 0, surfaceKind = nil, heroCrest = false,
        railSegments = 0, mapIcons = {}, mapBadges = {}, mapLocked = {},
        mapAnchors = 0, mapLeaders = 0,
        markerPill = nil, player = nil, youRing = false, tickUpdates = 0, tickSkips = 0 }
    U.halos = {}
    -- Drop live-map state at every render start: the ticker only moves the
    -- marker while a map layout is active (hero states return before the map
    -- section, so they leave no stale marker or cue behind). Hover polling
    -- stops and the owned tooltip hides on every re-render; explicit
    -- wheel/pan/min-max handlers re-arm it on the fresh layout.
    U.badgeSlots = nil
    U.resetMapHover()
    U.mapLayout = nil
    U.mapCue = nil
    U.liveTick = nil
    liveDot, liveLabel, mapProjectFn = nil, nil, nil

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
        if tex.Show then tex:Show() end
        mapPool[#mapPool + 1] = tex
        return tex, w + 16
    end

    if U.brand then U.paintText(U.brand, "DUNGEON PREFLIGHT", accHex, 9.5, "semibold", 1.5, 0.4) end
    local versionLabel = U.versionText()
    if U.version then
        if U.state.minimized then
            if U.version.Hide then U.version:Hide() end
        else
            U.paintText(U.version, versionLabel, C.dim, 9.5, "medium", 0.3, 0.3)
            local brandW = U.measure(U.brand, "DUNGEON PREFLIGHT")
            local vx = 62 + math.ceil(brandW) + 10
            local maxVW = math.max(24, 862 - vx)
            if U.measure(U.version, versionLabel) > maxVW then
                versionLabel = U.fitText(U.version, versionLabel, maxVW)
            end
            local vw = math.ceil(U.measure(U.version, versionLabel)) + 2
            if vx + vw > 862 then vx = math.max(62, 862 - vw) end
            U.place(U.version, "TOPLEFT", frame, "TOPLEFT", vx, -12)
            if U.version.SetWidth then U.version:SetWidth(vw) end
            if U.version.SetJustifyH then U.version:SetJustifyH("LEFT") end
            if U.version.Show then U.version:Show() end
        end
    end
    local titleText = dn or "No dungeon selected"
    U.paintText(title, titleText, C.text, 21, "semibold", 0.2, 0.55)
    -- Fixed 800px single-line slot (x=62..862) leaves the Close control clear;
    -- overlong dungeon names are ellipsis-fitted so they can never reach the
    -- window controls or wrap down over the status chips.
    if dn and title and title.SetText then
        local fitted = U.fitText(title, titleText, 800)
        if fitted ~= titleText then title:SetText(fitted) end
    end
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
        local minLabelText = "Dungeon Preflight - " .. (dn or U.EMPTY_TITLE)
        local minBarW = math.max(80, (U.state.minW or 536) - 92)
        local minVersionW = 0
        if U.minVersion then
            U.paintText(U.minVersion, versionLabel, C.dim, 9.5, "medium", 0.3, 0.3)
            local maxVW = math.max(16, minBarW - 12)
            if U.measure(U.minVersion, versionLabel) > maxVW then
                versionLabel = U.fitText(U.minVersion, versionLabel, maxVW)
            end
            minVersionW = math.ceil(U.measure(U.minVersion, versionLabel)) + 2
            if U.minVersion.SetWidth then U.minVersion:SetWidth(minVersionW) end
            if U.minVersion.SetJustifyH then U.minVersion:SetJustifyH("RIGHT") end
            U.place(U.minVersion, "RIGHT", minBar, "RIGHT", -4, 0)
            if U.state.minimized then
                if U.minVersion.Show then U.minVersion:Show() end
            else
                if U.minVersion.Hide then U.minVersion:Hide() end
            end
        end
        U.paintText(U.minLabel, minLabelText, accHex, 11)
        local maxLabelW = math.max(24, minBarW - 8 - minVersionW - 8)
        if U.measure(U.minLabel, minLabelText) > maxLabelW then
            U.fitText(U.minLabel, minLabelText, maxLabelW)
        end
        if U.minLabel.SetJustifyH then U.minLabel:SetJustifyH("LEFT") end
        local shownLabel = minLabelText
        if U.minLabel.GetText then
            local okT, current = pcall(U.minLabel.GetText, U.minLabel)
            if okT and type(current) == "string" then shownLabel = current end
        end
        if U.minLabel.SetWidth then
            U.minLabel:SetWidth(math.ceil(U.measure(U.minLabel, shownLabel)) + 2)
        end
        if U.state.minimized then
            if U.minLabel.Show then U.minLabel:Show() end
        else
            if U.minLabel.Hide then U.minLabel:Hide() end
        end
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
            hb:SetPoint("TOPLEFT", frame, "TOPLEFT", 572, -89)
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
                U.place(fs, "LEFT", frame, "TOPLEFT", chipX + padL, -70)
                fs:Show()
                U.ring(frame, mapPool, "BACKGROUND", 5, "chipring" .. i, chipX, 59, cw, 22, 11,
                    st[5], st[6], st[7], st[8])
                local fr = bR * (1 - st[4]) + st[1] * st[4]
                local fg = bG * (1 - st[4]) + st[2] * st[4]
                local fb = bB * (1 - st[4]) + st[3] * st[4]
                U.surface(frame, mapPool, "BACKGROUND", 3, "chip" .. i, chipX + 1, 60, cw - 2, 20, 10,
                    fr, fg, fb, 0.97)
                if dotCol then
                    U.glow(frame, mapPool, "BACKGROUND", 3, "chipdotglow" .. i,
                        chipX, 59, 22, 22, dotCol[1], dotCol[2], dotCol[3], 0.55)
                    U.disc(frame, mapPool, "BACKGROUND", 4, "chipdot" .. i, chipX + 11, 70, 6,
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
            motif:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -90)
            motif:SetSize(960, 470)
            if motif.SetVertexColor then pcall(motif.SetVertexColor, motif, accR, accG, accB, 1) end
            if motif.Show then motif:Show() end
        elseif motif.Hide then
            motif:Hide()
        end
        mapPool[#mapPool + 1] = motif
        -- .hero .crest: 64x64 radius 16 at centre, accent ring .40, glow 34px,
        -- 8px accent .05 outer ring, 48x48 logo at +8. The stack is shifted
        -- +12 below the taller 90px header so it stays optically centred.
        U.glow(frame, mapPool, "ARTWORK", 0, "heroglow", 398, 156, 164, 164, accR, accG, accB, 0.34)
        U.surface(frame, mapPool, "ARTWORK", 1, "heromotif", 440, 200, 80, 80, 20,
            accR, accG, accB, 0.05)
        U.ring(frame, mapPool, "ARTWORK", 4, "herohalo", 448, 208, 64, 64, 16,
            accR, accG, accB, 0.40)
        U.surfaceGrad(frame, mapPool, "ARTWORK", 3, "herocrest", 450, 210, 60, 60, 14,
            accR, accG, accB, 0.20, accR, accG, accB, 0.05)
        local crestLogo = U.texture(frame, "ARTWORK", 4, "icon")
        crestLogo:SetSize(48, 48)
        crestLogo:SetPoint("TOPLEFT", frame, "TOPLEFT", 456, -216)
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
            heroBody = "Open the Dungeon Journal, choose a dungeon, then click the Dungeon Preflight logo button. In Preflight, press Plan pickups to build a route."
            ctaLabel = "Open Dungeon Journal"
            ctaOnClick = U.openJournal
        else
            heroTitle = "No plan yet"
            heroBody = "Press Plan pickups to route this dungeon's quests and price the travel order; full notes still print in chat."
            ctaLabel = "Plan pickups"
            ctaOnClick = function() Sunken.Begin("before", false) end
        end
        heroText("DUNGEON PREFLIGHT", accHex, 10, 289, 720, "semibold", 2.2, 0.4)
        heroText(heroTitle, C.text, 26, 312, 720, "semibold", 0.2, 0.55)
        -- Hero copy: line-height 1.62 (SetSpacing 0.44*size on top of the
        -- ~1.18 base) and 574px max-width: CSS says 520px, but Inter runs
        -- wider than the mockup's Liberation Sans. Both bodies wrap to two
        -- lines in the emulator; keep the text clear of the CTA at y=413.
        local heroBodyFs = heroText(heroBody, C.muted, 12.5, 354, 574, "regular", 0, 0.4)
        if heroBodyFs and heroBodyFs.SetSpacing then
            pcall(heroBodyFs.SetSpacing, heroBodyFs, 12.5 * 0.44)
        end
        local PLAY = "\226\150\182 "
        local mfs = U.fontString(frame)
        U.paintText(mfs, PLAY .. ctaLabel, C.text, 12.5, "semibold", 0.2)
        local ctaW = math.max(120, math.floor(U.measure(mfs, PLAY .. ctaLabel)) + 44)
        mapPool[#mapPool + 1] = mfs
        local cta = U.acquire(tostring(frame) .. ":hero:" .. ctaLabel, function()
            return U.flatButton(frame, PLAY .. ctaLabel, "TOPLEFT", "TOPLEFT", 480 - ctaW / 2, -413, ctaW, 36,
                ctaOnClick, nil, "primary", true)
        end)
        cta:SetPoint("TOPLEFT", frame, "TOPLEFT", 480 - ctaW / 2, -413)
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
            -- Fade only the content width: the scrollbar gutter (and thumb)
            -- stays outside the 60px fade so the thumb never dims at the bottom.
            fade:SetSize(U.GEO.listContentW, 60)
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
    local y = 2
    local function line(text, hex, indent, fontSize, width, weight)
        local size = fontSize or 12
        local w = width or (U.GEO.listContentW - (indent or 0) - 12)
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
            -- Right-align to the content edge (not the scroll column edge):
            -- keeps the trail out of the scrollbar gutter.
            U.place(trailFs, "RIGHT", listHolder, "TOPLEFT", U.GEO.listContentW, -(y + rowH / 2))
        end
        local ruleEnd = U.GEO.listContentW - (trail and (trailW + 8) or 0)
        local ul = U.gradTex(listHolder, "ARTWORK", nil, "secrule")
        ul:SetPoint("TOPLEFT", listHolder, "TOPLEFT", ruleX, -(y + rowH / 2))
        ul:SetSize(math.max(10, ruleEnd - ruleX), 1)
        ul.qrSurface = "section-rule"
        U.gradient(ul, "HORIZONTAL", tr, tg, tb, 0.32, tr, tg, tb, 0.0)
        listPool[#listPool + 1] = ul
        if onToggle then
            local btn = U.button(listHolder, "heading")
            btn:SetSize(U.GEO.listContentW, 18)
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
    local CARD_X, CARD_W, CARD_PADX, CARD_PADT, CARD_PADB, CARD_GAP = 0, U.GEO.listContentW, 11, 9, 10, 8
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
    local lastChipCy = nil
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
        local medCy = y + headH / 2
        if number then
            chip(fs, number, (number or 1) > 1 and not isCurrent, medCy)
            lastChipCy = medCy
        end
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
            local railHops = {}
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
                local chipCy = lastChipCy
                lastChipCy = nil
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
                -- finishCard leaves y at the next card top (card bottom + GAP).
                if chipCy then
                    railHops[#railHops + 1] = {
                        top = cardTop, bottom = y - CARD_GAP, chipCy = chipCy,
                    }
                end
            end
            -- One rail segment per hop, from behind stop i's medallion to
            -- behind stop i+1's medallion: it visibly crosses the lower part of
            -- card i, the gap and the upper part of card i+1, tucking 3px past
            -- each disc rim so the ARTWORK chip covers the join, while never
            -- reaching chip numerals or any text (which starts at x >= 44). No
            -- segment exists above the first medallion or below the last, so
            -- section headings and the hearthstone tip are never underlaid.
            if #railHops > 1 then
                local hopCount = #railHops - 1
                local chipInset = CHIP / 2 - 3
                for i = 1, hopCount do
                    local a, b = railHops[i], railHops[i + 1]
                    U.railSegment(listHolder, listPool, accR, accG, accB,
                        a.chipCy + chipInset, b.chipCy - chipInset, i, hopCount)
                end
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
    if not origin then origin = U.playerSpot() end
    if origin and (U.isSecret(origin.x) or U.isSecret(origin.y) or U.isSecret(origin.z)) then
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
    local titlePillW = 0
    if hasDun then
        -- .map-pill: left 10 top 10, padding 5 9, radius 6, ring white .09,
        -- bg rgba(7,9,14,.72), 5px accent dot with glow, 9.5/700 +1.25 accent.
        local mapTitleText = string.upper(esc(topName)) .. " \194\183 ROUTE OVERVIEW"
        U.paintText(mapCanvasTitle, mapTitleText, accHex, 9.5, "semibold", 1.25, 0.35)
        local tw = math.floor(U.measure(mapCanvasTitle, mapTitleText) + 2)
        local pw = 9 + 5 + 6 + tw + 9
        titlePillW = pw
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
    local mapCornerShades = {}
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
            mapCornerShades[#mapCornerShades + 1] = {
                tex = t, yOff = cc[3] + cs / 2, useTex = (okC and resC ~= false),
            }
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
    local function projectRaw(mapID, fx, fy)
        if bestTop == nil then return nil, nil, "top" end
        -- Secret map id or coordinates fail closed before any comparison,
        -- topOf lookup or arithmetic (curveFinite also guards secrets).
        if U.isSecret(mapID) or U.isSecret(fx) or U.isSecret(fy) then
            return nil, nil, "bad"
        end
        if not U.isFinite(fx) or not U.isFinite(fy) then return nil, nil, "bad" end
        if topOf(mapID) ~= bestTop then return nil, nil, "top" end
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
        local px, py
        if art then
            px, py = art.left + fracX * art.w, art.top + fracY * art.h
        else
            px, py = PLOT_X + fracX * plotW, PLOT_Y + fracY * plotH
        end
        if not U.isFinite(px) or not U.isFinite(py) then return nil, nil, "bad" end
        return px, py, "ok"
    end
    -- View-bounded projection stays the marker/badge/layout contract: off-view
    -- player and stop markers must hide, not be clamped to the card edge.
    -- Route legs use projectRaw above so their clipped visible span survives.
    local function pointInPlot(px, py)
        return U.isFinite(px) and U.isFinite(py)
            and px >= PLOT_X - 4 and px <= PLOT_X + plotW + 4
            and py >= PLOT_Y - 4 and py <= PLOT_Y + plotH + 4
    end
    local function plotPoint(mapID, fx, fy)
        local px, py, why = projectRaw(mapID, fx, fy)
        if not px then return nil, nil, why end
        if not pointInPlot(px, py) then return nil, nil, "view" end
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
    local plotted, stopPts = {}, {}
    for i, stop in ipairs(drawStops) do
        local px, py, why = projectRaw(stop.z, secureCount(stop.x), secureCount(stop.y))
        if px then
            stopPts[i] = { x = px, y = py }
            if pointInPlot(px, py) then plotted[i] = { x = px, y = py } end
        elseif why == "top" then
            noteOffMap(stop.z)
        end
    end
    for i = 2, #drawStops do
        if stopPts[i - 1] and stopPts[i] and not (plan and plan.travel and plan.travel[i]) then
            U.connector(stopPts[i - 1].x, stopPts[i - 1].y, stopPts[i].x, stopPts[i].y,
                accR, accG, accB, 0.80)
        end
    end
    local lockedMarkers = {}
    for stepIx, step in ipairs(pricing and {} or futureSteps) do
        local loc = step.location
        if loc and type(loc.x) == "number" and type(loc.y) == "number" then
            local px, py, why = plotPoint(loc.z, loc.x, loc.y)
            if px then
                local fr, fg, fb = darken(accR, accG, accB, 0.55)
                U.plotDisc(px, py, 11, 0.02, 0.03, 0.05, 0.85, 4)
                U.plotDisc(px, py, 7, fr, fg, fb, 0.95, 5)
                lockedMarkers[#lockedMarkers + 1] = {
                    x = px, y = py, r = 8,
                    key = "locked:" .. tostring(stepIx),
                    tip = U.buildLockedTip(step, stepIx),
                }
            elseif why == "top" then
                noteOffMap(loc.z)
            end
        end
    end
    for _, lm in ipairs(lockedMarkers) do
        U.stats.mapLocked[#U.stats.mapLocked + 1] = lm
    end
    local function isCurrentBadge(i)
        return (currentIndex ~= nil and i == currentIndex) or (currentIndex == nil and i == 1)
    end
    -- Conditional map caption (bottom-left) is painted before the player cue
    -- so its scrim is measured once and included in the chrome rects below;
    -- the YOU pill and mode icons keep clear of it when it is actually shown.
    local caption
    if bestTop == nil then
        if hasDun then caption = "No routeable stops yet - press Plan pickups" end
    elseif not art then
        caption = "Map artwork unavailable - schematic positions"
    end
    local captionScrimW
    if type(caption) == "string" and caption ~= "" then
        U.paintText(mapCanvasCaption, esc(caption), C.muted, 11)
        if mapCanvasCaption.Show then mapCanvasCaption:Show() end
        local scrim
        scrim, captionScrimW = mapLabelScrim(mapCanvasCaption, caption, true)
    else
        U.paintText(mapCanvasCaption, "", C.muted, 11)
        if mapCanvasCaption.Hide then mapCanvasCaption:Hide() end
    end
    -- Map chrome the moving markers must not cover: the title pill, the zoom
    -- bar and the conditional caption scrim (rects in canvas coordinates, y
    -- down).
    local mapChrome = {}
    if hasDun and titlePillW > 0 then mapChrome[#mapChrome + 1] = { 10, 10, titlePillW, 21 } end
    if U.zoomBarW and U.zoomBarW > 0 then
        mapChrome[#mapChrome + 1] = { plotW - 10 - U.zoomBarW, plotH - 34, U.zoomBarW, 24 }
    end
    if type(caption) == "string" and caption ~= "" and captionScrimW and captionScrimW > 0 then
        mapChrome[#mapChrome + 1] = { 2, plotH - 20, captionScrimW, 20 }
    end
    U.stats.mapChrome = mapChrome
    -- Deterministic separated badge display slots (true points stay in .x/.y;
    -- .dx/.dy are the drawn centres with anchors/leaders when displaced). Built
    -- before icon blockers so mode icons keep clear of the drawn badge centres.
    U.badgeSlots = U.layoutMapBadges(drawStops, plotted, isCurrentBadge, #drawStops,
        plotW, plotH, mapChrome)
    -- The live player position, projected once. It feeds the icon and label
    -- placement below and the marker itself.
    local playerSpot = U.playerSpot()
    local youSpot = playerSpot or origin
    local youPt
    if youSpot and type(youSpot.x) == "number" and type(youSpot.y) == "number" then
        local px, py = plotPoint(youSpot.z, youSpot.x, youSpot.y)
        if px then youPt = { x = px, y = py } end
    end
    -- Everything an icon or label must keep clear of, with its true footprint:
    -- stop badges (current badge halo radius 20, dim outer rim radius 16) at
    -- their drawn display centres, the player marker's dot ring, and every icon
    -- already placed this render.
    local iconBlockers = {}
    for _, b in ipairs(U.badgeSlots or {}) do
        iconBlockers[#iconBlockers + 1] = { x = b.dx, y = b.dy, r = b.current and 21 or 17 }
    end
    if youPt then iconBlockers[#iconBlockers + 1] = { x = youPt.x, y = youPt.y, r = 12 } end
    local placedIcons = {}
    -- Travel legs on the map: every journey mode draws in its own treatment
    -- (walk faint connector, flight solid accent arc, ship/zeppelin/tram/lift
    -- dashed in the mode colour, portal/hearthstone dotted violet) with mode
    -- icons at the leg ends. Legs whose places live on an interior map (the
    -- Deeprun Tram's map 369) are collapsed onto the surface places that
    -- enter and leave that interior, so the tram span draws between the
    -- Ironforge and Stormwind passages instead of vanishing. Stops with no
    -- leg endpoints keep the plain stop-to-stop connector above.
    do
        local ICON_R, ICON_GAP, ICON_MAX_SHIFT = 10, 2, 42
        local boundsL, boundsT, boundsR, boundsB = 12, 12, plotW - 12, plotH - 12
        local iconSeen = {}
        local function clampIconX(x)
            if x < boundsL then return boundsL end
            if x > boundsR then return boundsR end
            return x
        end
        local function clampIconY(y)
            if y < boundsT then return boundsT end
            if y > boundsB then return boundsB end
            return y
        end
        local function rectGap(x, y, rc)
            local nx = x < rc[1] and rc[1] or (x > rc[1] + rc[3] and rc[1] + rc[3] or x)
            local ny = y < rc[2] and rc[2] or (y > rc[2] + rc[4] and rc[2] + rc[4] or y)
            local dx, dy = x - nx, y - ny
            return math.sqrt(dx * dx + dy * dy)
        end
        local function iconClearance(x, y)
            local best = math.min(x - boundsL, boundsR - x, y - boundsT, boundsB - y)
            for _, b in ipairs(iconBlockers) do
                local dx, dy = x - b.x, y - b.y
                local c = math.sqrt(dx * dx + dy * dy) - b.r - ICON_R
                if c < best then best = c end
            end
            for _, rc in ipairs(mapChrome) do
                local c = rectGap(x, y, rc) - ICON_R
                if c < best then best = c end
            end
            return best
        end
        local function iconAt(px, py, kind)
            -- A mode icon marks a leg endpoint. When that endpoint is clear it
            -- sits exactly on it; when a stop badge, the player marker, the
            -- map chrome, the card edge or another icon is in the way it moves
            -- to the first free slot on deterministic widening rings around the
            -- true endpoint (away direction first, then 45 degree steps, 9px
            -- wider rings out to ICON_MAX_SHIFT), never further than
            -- ICON_MAX_SHIFT. The leg line still ends at the true endpoint; the
            -- icon is only nudged enough to stay identifiable.
            local key = kind .. "@" .. math.floor(px + 0.5) .. "," .. math.floor(py + 0.5)
            if iconSeen[key] then return end
            iconSeen[key] = true
            local cx, cy = clampIconX(px), clampIconY(py)
            if iconClearance(cx, cy) < ICON_GAP then
                local bx, by, bestPen, r0 = nil, nil, 0, 0
                for _, b in ipairs(iconBlockers) do
                    local dx, dy = px - b.x, py - b.y
                    local d = math.sqrt(dx * dx + dy * dy)
                    local pen = b.r + ICON_R + ICON_GAP - d + 0.25
                    if pen > r0 then r0 = pen end
                    if pen > bestPen then bestPen, bx, by = pen, b.x, b.y end
                end
                local ux, uy = 0.7071, -0.7071
                if bx then
                    local dx, dy = px - bx, py - by
                    local d = math.sqrt(dx * dx + dy * dy)
                    if d > 0.5 then ux, uy = dx / d, dy / d end
                end
                if r0 < 14 then r0 = 14 end
                if r0 > ICON_MAX_SHIFT then r0 = ICON_MAX_SHIFT end
                local base = math.atan2(uy, ux)
                local steps = { 0, 0.7853981634, -0.7853981634, 1.5707963268, -1.5707963268,
                    2.3561944902, -2.3561944902, 3.1415926536 }
                local radii = {}
                local rr = r0
                while rr < ICON_MAX_SHIFT - 0.01 do
                    radii[#radii + 1] = rr
                    rr = rr + 9
                end
                radii[#radii + 1] = ICON_MAX_SHIFT
                local bestX, bestY, bestC, found = cx, cy, iconClearance(cx, cy), false
                for _, rr in ipairs(radii) do
                    for _, da in ipairs(steps) do
                        local tx = clampIconX(px + math.cos(base + da) * rr)
                        local ty = clampIconY(py + math.sin(base + da) * rr)
                        local c = iconClearance(tx, ty)
                        if c >= ICON_GAP then
                            bestX, bestY, bestC, found = tx, ty, c, true
                            break
                        end
                        if c > bestC then bestX, bestY, bestC = tx, ty, c end
                    end
                    if found then break end
                end
                cx, cy = bestX, bestY
            end
            local dx, dy = cx - px, cy - py
            iconBlockers[#iconBlockers + 1] = { x = cx, y = cy, r = 12 }
            placedIcons[#placedIcons + 1] = { x = cx, y = cy, kind = kind }
            U.stats.mapIcons[#U.stats.mapIcons + 1] = { kind = kind, x = cx, y = cy,
                ax = px, ay = py, shift = math.sqrt(dx * dx + dy * dy) }
            plotModeIcon(cx, cy, kind)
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
            if not place then return nil, "none" end
            if U.isSecret(place.x) or U.isSecret(place.y) or U.isSecret(place.z) then
                return nil, "bad"
            end
            if type(place.x) ~= "number" or type(place.y) ~= "number" then
                return nil, place.interior and "interior" or "none"
            end
            local px, py, why = projectRaw(place.z, place.x, place.y)
            if px then return { x = px, y = py }, "ok" end
            return nil, why
        end
        -- Visible line for one leg in its mode's colour and stroke; the
        -- hover highlight copy is registered on the destination hop.
        local function legLine(dest, x1, y1, x2, y2, mode)
            local style = U.ModeStyle[mode] or U.ModeStyle.walk
            local cr, cg, cb = accR, accG, accB
            if type(style.color) == "table" then
                cr, cg, cb = style.color[1], style.color[2], style.color[3]
            end
            -- Every mode carries its own casing weight (U.ModeStyle.casing):
            -- walk gets a light fringe, rides and portals the strong casing.
            if style.casing then
                U.drawCurve(x1, y1, x2, y2, style.thick + (style.casingPad or 4), 4,
                    0.012, 0.018, 0.03, style.casing,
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
                    prevPt = stopPts[dest - 1]
                end
                -- Raw projections: numeric endpoints stay plottable even when
                -- outside the zoomed viewport; only interior/no-coordinate
                -- places return nil ("interior"/"none"), while a different
                -- top map returns nil ("top") and must never collapse as a
                -- fabricated tram/transit run.
                local rawFrom, rawTo, fromWhy, toWhy = {}, {}, {}, {}
                for i, leg in ipairs(legs) do
                    rawFrom[i], fromWhy[i] = placePt(leg.from)
                    rawTo[i], toWhy[i] = placePt(leg.to)
                end
                local anchored = stopPts[dest] ~= nil
                local run
                local function closeRun(exitPt)
                    if not (run and run.entry and exitPt) then run = nil return end
                    local mode = run.mode or "teleport"
                    local kind = run.mode and travelIconKind(run.mode, run.text) or "teleport"
                    legLine(dest, run.entry.x, run.entry.y, exitPt.x, exitPt.y, mode)
                    if pointInPlot(run.entry.x, run.entry.y) then
                        iconAt(run.entry.x, run.entry.y, kind)
                    end
                    if pointInPlot(exitPt.x, exitPt.y) then
                        iconAt(exitPt.x, exitPt.y, kind)
                    end
                    prevPt = exitPt
                    run = nil
                end
                for i, leg in ipairs(legs) do
                    local mode = leg.mode or "walk"
                    local fromPt, toPt = rawFrom[i], rawTo[i]
                    -- Interior collapse applies ONLY to legs whose endpoint
                    -- genuinely has no map coordinates (the Deeprun Tram's
                    -- map 369). A top-map mismatch or non-finite point is
                    -- blocked instead, so it cannot fabricate a cross-world
                    -- walk/boat/tram span between unrelated stops.
                    local missingFrom = leg.from ~= nil and fromPt == nil
                        and (fromWhy[i] == "interior" or fromWhy[i] == "none")
                    local missingTo = leg.to ~= nil and toPt == nil
                        and (toWhy[i] == "interior" or toWhy[i] == "none")
                    local blocked = (leg.from ~= nil and fromPt == nil and not missingFrom)
                        or (leg.to ~= nil and toPt == nil and not missingTo)
                    if anchored and not blocked and (missingFrom or missingTo) then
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
                        if not blocked then
                            if prevPt and fromPt then
                                legLine(dest, prevPt.x, prevPt.y, fromPt.x, fromPt.y, "walk")
                            end
                            if fromPt and toPt then
                                legLine(dest, fromPt.x, fromPt.y, toPt.x, toPt.y, mode)
                            end
                            -- Mode icons at the leg's mapped ends: both ends for
                            -- rides and portals/passages, destination only for a
                            -- hearthstone. Off-view endpoints get no clamped
                            -- edge icon; the line itself is clipped instead.
                            local kind = travelIconKind(mode, leg.text)
                            if mode == "flight" or mode == "boat" or mode == "zeppelin"
                                or mode == "lift" or mode == "tram" then
                                if fromPt and pointInPlot(fromPt.x, fromPt.y) then
                                    iconAt(fromPt.x, fromPt.y, kind)
                                end
                                if toPt and pointInPlot(toPt.x, toPt.y) then
                                    iconAt(toPt.x, toPt.y, kind)
                                end
                            elseif mode == "teleport" then
                                if fromPt and kind ~= "hearthstone"
                                    and pointInPlot(fromPt.x, fromPt.y) then
                                    iconAt(fromPt.x, fromPt.y, kind)
                                end
                                if toPt and pointInPlot(toPt.x, toPt.y) then
                                    iconAt(toPt.x, toPt.y, kind)
                                end
                            end
                        end
                        prevPt = toPt or fromPt or prevPt
                    end
                end
                if run then
                    -- A run with no mapped exit leg closes on the destination
                    -- stop when that stop is plottable on this top map (it may
                    -- itself be outside the zoomed viewport; drawCurve clips).
                    if stopPts[dest] then closeRun(stopPts[dest]) else run = nil end
                end
                if plotted[dest] then ring(dest, plotted[dest].x, plotted[dest].y) end
            end
        end
    end
    -- Stop badges draw on their own layer above the player marker, so a
    -- player standing on a stop can never hide the stop's number. Order:
    -- non-current badges first (ascending route order), the current/live
    -- badge last and therefore on top when stops share a location.
    local badgeLayer = U.acquire(tostring(mapCanvas) .. ":badge-layer", function()
        return CreateFrame("Frame", nil, mapCanvas)
    end)
    if badgeLayer.SetAllPoints then pcall(badgeLayer.SetAllPoints, badgeLayer, mapCanvas) end
    if badgeLayer.SetFrameLevel then
        pcall(badgeLayer.SetFrameLevel, badgeLayer, mapCanvas:GetFrameLevel() + 2)
    end
    if badgeLayer.Show then badgeLayer:Show() end
    U.stats.badgeLayer = badgeLayer
    for _, slot in ipairs(U.badgeSlots or {}) do
        if slot.displaced then U.drawBadgeAnchor(slot, accR, accG, accB) end
        U.plotBadge(slot.dx, slot.dy, slot.label, accR, accG, accB, slot.current, badgeLayer)
        U.stats.badges = U.stats.badges + 1
        if slot.current then U.stats.halos = U.stats.halos + 1 end
        U.stats.mapBadges[#U.stats.mapBadges + 1] = {
            label = slot.label, x = slot.x, y = slot.y, dx = slot.dx, dy = slot.dy,
            current = slot.current, displaced = slot.displaced, shift = slot.shift,
            r = slot.r, key = slot.key,
        }
    end
    -- Layout snapshot for the live ticker and hover hit-test (no render on
    -- tick): badge display + true positions in draw order, locked markers,
    -- chrome rects and the card size, plus one pooled you-are-here ring on the
    -- badge layer. The ring is hidden at the start of every render by
    -- hidePool(mapPool) and shown/moved only by U.applyPlayerCue, so it can
    -- never outlive the map or linger at an old stop.
    local mapLayout = {
        plotW = plotW, plotH = plotH, chrome = mapChrome,
        badges = {}, icons = {}, locked = lockedMarkers,
    }
    for _, slot in ipairs(U.badgeSlots or {}) do
        mapLayout.badges[#mapLayout.badges + 1] = {
            label = slot.label, x = slot.x, y = slot.y, dx = slot.dx, dy = slot.dy,
            current = slot.current, r = slot.r, hoverR = slot.hoverR,
            displaced = slot.displaced, shift = slot.shift, key = slot.key, tip = slot.tip,
        }
    end
    for _, ic in ipairs(placedIcons) do
        mapLayout.icons[#mapLayout.icons + 1] = { x = ic.x, y = ic.y, kind = ic.kind }
    end
    local youRingTex = U.texture(badgeLayer, "ARTWORK", 4, "youatstop")
    mapPool[#mapPool + 1] = youRingTex
    local ringOk, ringRes = false, false
    if youRingTex.SetTexture then
        ringOk, ringRes = pcall(youRingTex.SetTexture, youRingTex, U.haloPath)
    end
    if ringOk and ringRes ~= false then
        if youRingTex.SetVertexColor then
            pcall(youRingTex.SetVertexColor, youRingTex, accR, accG, accB, 0.70)
        end
        if youRingTex.Hide then youRingTex:Hide() end
        mapLayout.ring = youRingTex
    elseif youRingTex.Hide then
        youRingTex:Hide()
    end
    U.mapLayout = mapLayout
    liveDot, liveLabel = nil, nil
    U.liveTick = nil
    if youPt then
        liveDot = U.plotPlayerMarker(youPt.x, youPt.y, { layout = mapLayout })
    else
        -- Keep a hidden marker (not nil) while the player is off-view, so the
        -- live ticker can reveal the same pooled frame when the player walks
        -- onto the map without waiting for a render.
        liveDot = U.plotPlayerMarker(nil, nil, { layout = mapLayout })
        if liveDot and liveDot.Hide then liveDot:Hide() end
    end
    U.stats.playerMarker = liveDot
    -- Seed the ticker's unchanged-position skip from this render. Only a real
    -- PlayerSpot() value seeds it: a plan-origin fallback (PlayerSpot nil) is
    -- not a live position, so the first tick must still reconcile/hide it.
    if playerSpot and type(playerSpot) == "table" then
        U.liveTick = {
            layout = mapLayout, proj = mapProjectFn, hasSpot = true,
            z = playerSpot.z, x = playerSpot.x, y = playerSpot.y,
            px = youPt and youPt.x or nil, py = youPt and youPt.y or nil,
            onMap = youPt ~= nil,
        }
    elseif not youPt then
        U.liveTick = { layout = mapLayout, proj = mapProjectFn, hasSpot = false, onMap = false }
    end

    local mapBaseY = curCanvasH + 11
    local legendLayout, legendHint, legendHintY
    local contentBottom
    if showLegend then
        local swatches = {
            { label = "walk", kind = "walk" },
            { label = "flight", kind = "flight" },
            { label = "boat / tram", kind = "vehicle" },
            { label = "portal", kind = "portal" },
            { label = "locked", kind = "locked" },
        }
        local lx = 0
        local legendRow = 1
        local rowH, itemGap, labelDx = 18, 14, 28
        -- Measure the real painted label width (never a guessed ratio) and
        -- keep a constant 14px gap between the end of a label and the next
        -- swatch. A row that would overshoot the map viewport wraps to the
        -- next legend row (minimized mode can be as narrow as 320px), and a
        -- single label wider than the row is ellipsis-fitted.
        local labelMax = math.max(24, viewW - labelDx)
        legendLayout = {}
        for i, item in ipairs(swatches) do
            local lfs = U.fontString(mapHolder)
            lfs:SetJustifyH("LEFT")
            U.paintText(lfs, item.label, C.dim, 10.5, "regular", 0, 0.35)
            mapPool[#mapPool + 1] = lfs
            local labelText = item.label
            if U.measure(lfs, labelText) > labelMax then
                labelText = U.fitText(lfs, labelText, labelMax)
            end
            local w = math.ceil(U.measure(lfs, labelText))
            local itemW = labelDx + w
            if lx > 0 and lx + itemW > viewW then
                legendRow, lx = legendRow + 1, 0
            end
            local rowY = 5 + (legendRow - 1) * rowH
            legendLayout[#legendLayout + 1] = {
                index = i, item = item, fs = lfs, labelText = labelText,
                w = w, itemW = itemW, row = legendRow, rowY = rowY,
                x = lx + labelDx, swatchX = lx,
            }
            lx = lx + itemW + itemGap
        end
        local hint = U.fontString(mapHolder)
        local hintY = 28 + (legendRow - 1) * rowH
        local hintText = "Wheel to zoom \194\183 drag to pan \194\183 double-click to reset"
        U.paintText(hint, hintText, C.faint, 10.5, "regular", 0, 0.25)
        -- Narrow map-only windows: ellipsize the hint so it stays in the
        -- viewport. The real client measures with GetStringWidth; the offline
        -- stub has no GetStringWidth, so use its conservative Inter estimate.
        local function hintTooWide(text)
            -- GetStringWidth measures the FontString's CURRENT text, so put
            -- the candidate on it before measuring.
            if hint.SetText then hint:SetText(text) end
            local w = U.measure(hint, text)
            if type(hint.GetStringWidth) ~= "function" then w = #text * 10.5 * 0.62 end
            return w > viewW
        end
        if hintTooWide(hintText) then
            local out = hintText
            local ell = "\226\128\166"
            local fitted = nil
            while #out > 0 do
                local i = #out
                while i > 1 do
                    local b = string.byte(out, i)
                    if b < 128 or b >= 192 then break end
                    i = i - 1
                end
                out = string.sub(out, 1, i - 1)
                local cand = out .. ell
                if not hintTooWide(cand) then fitted = cand break end
            end
            if not fitted then
                -- Even the ellipsis is wider than the viewport: paint just the
                -- ellipsis instead of leaving the overflowing full hint.
                fitted = ell
            end
            hintText = fitted
            U.paintText(hint, hintText, C.faint, 10.5, "regular", 0, 0.25)
        end
        mapPool[#mapPool + 1] = hint
        legendHint, legendHintY = hint, hintY
        legendH = 46 + (legendRow - 1) * rowH
        if U.state.minimized then
            -- Wrapped rows grow the map-only window and its viewport too.
            frame:SetSize(viewW + 16, 30 + canvasH + legendH + 8)
            mapScroll:SetSize(viewW, canvasH + legendH)
        end
        U.stats.legend = #swatches
        U.stats.legendRows = legendRow
        -- Use the rendered FontString height when the client gives one (Inter
        -- line box can differ from 1.2x size); the offline stub keeps 1.2x.
        local hintH = 10.5 * 1.2
        if hint.GetHeight then
            local okH, measuredH = pcall(hint.GetHeight, hint)
            if okH and type(measuredH) == "number" and measuredH > 0 and measuredH < 200 then
                hintH = measuredH
            end
        end
        local hintBottom = mapBaseY + hintY + hintH / 2
        if #offOrder > 0 then
            contentBottom = mapBaseY + legendH + (#offOrder - 1) * 17 + 11 * 1.2
        else
            contentBottom = hintBottom
        end
    elseif #offOrder > 0 then
        contentBottom = mapBaseY + (#offOrder - 1) * 17 + 11 * 1.2
    else
        contentBottom = curCanvasH
    end

    -- Center the whole visual group (card + legend + hint + off-map labels)
    -- in the visible map viewport, not in the potentially taller scroll
    -- content. Clamp to the top when it cannot fit; rounding to a whole pixel
    -- keeps the card edges crisp while top/bottom gaps stay balanced within 1px.
    local viewH = U.state.minimized and (canvasH + legendH) or U.GEO.mapScrollH
    local mapPad = 0
    if contentBottom < viewH then
        mapPad = math.floor((viewH - contentBottom) / 2 + 0.5)
        if mapPad < 0 then mapPad = 0 end
        if mapPad > viewH - contentBottom then mapPad = viewH - contentBottom end
    end
    local mapY = mapBaseY + mapPad
    U.place(mapCanvas, "TOPLEFT", mapHolder, "TOPLEFT", 0, -mapPad)
    -- Corner cut-out tints follow the card's actual shell y after centering.
    for _, shade in ipairs(mapCornerShades) do
        local sr, sg, sb = U.shellTint(U.GEO.mapY + mapPad + shade.yOff)
        if shade.useTex then
            if shade.tex.SetVertexColor then pcall(shade.tex.SetVertexColor, shade.tex, sr, sg, sb, 1) end
        else
            shade.tex:SetColorTexture(sr, sg, sb, 1)
        end
    end
    -- .mapcard box-shadow follows the centered card; full panel only (the
    -- smaller map-only window has no room for the glow padding).
    if not U.state.minimized then
        U.glow(frame, mapPool, "BACKGROUND", 0, "mapshadow",
            U.GEO.mapX - 14, U.GEO.mapY + mapPad + 12, U.GEO.mapW + 24,
            U.GEO.mapH + 26, 0, 0, 0, 0.78)
    end
    if showLegend then
        local legendItems, legendRight = {}, 0
        for _, lay in ipairs(legendLayout) do
            local i, item, rowY, lx = lay.index, lay.item, lay.rowY, lay.swatchX
            local swatchRects = {}
            local function swTex(role, ox, sw, sh, r, g, b, a)
                local t = U.texture(mapHolder, "ARTWORK", 1, "lg" .. i .. role)
                -- Center the swatch on the label's vertical midpoint (TOPLEFT
                -- is the swatch top, so lift it by half its height).
                t:SetPoint("TOPLEFT", mapHolder, "TOPLEFT", lx + ox,
                    -(mapY + rowY - sh / 2))
                t:SetSize(sw, sh)
                t:SetColorTexture(r, g, b, a)
                mapPool[#mapPool + 1] = t
                swatchRects[#swatchRects + 1] = { x = lx + ox, y = rowY - sh / 2, w = sw, h = sh }
            end
            if item.kind == "walk" then
                swTex("s", 0, 22, 2, accR, accG, accB, 0.80)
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
            U.place(lay.fs, "LEFT", mapHolder, "TOPLEFT", lay.x, -(mapY + rowY))
            legendItems[#legendItems + 1] = {
                label = lay.labelText, kind = item.kind, row = lay.row, rowY = rowY,
                x = lay.x, w = lay.w, swatchX = lx, swatches = swatchRects,
            }
            if lx + lay.itemW > legendRight then legendRight = lx + lay.itemW end
        end
        U.place(legendHint, "LEFT", mapHolder, "TOPLEFT", 0, -(mapY + legendHintY))
        U.stats.legendItems = legendItems
        U.stats.legendW = legendRight
    end
    if U.zoomPct then
        U.zoomPct:SetText(string.format("%d%%", math.floor(mapZoom * 100 + 0.5)))
        U.stats.zoomButtons = (U.zoomButtons and #U.zoomButtons) or 0
    end
    local offY = mapY + legendH
    for _, name in ipairs(offOrder) do
        local fs = U.fontString(mapHolder)
        U.place(fs, "TOPLEFT", mapHolder, "TOPLEFT", 6, -offY)
        U.paintText(fs, "Off this map: " .. esc(name) .. " (" .. offMap[name] .. ")", C.muted, 11)
        mapPool[#mapPool + 1] = fs
        offY = offY + 17
    end
    local contentEnd = mapPad + contentBottom
    local holderH = math.max(viewH, contentEnd)
    if contentBottom > viewH then holderH = contentEnd + 8 end
    if holderH < 10 then holderH = 10 end
    mapHolder:SetHeight(holderH)
    U.stats.mapPad = mapPad
    U.stats.mapContentH = contentBottom
    U.stats.mapViewH = viewH
    U.stats.mapGroupTop = mapPad
    U.stats.mapGroupBottom = contentEnd
    mapScroll:SetVerticalScroll(0)
    for _, updateThumb in ipairs(scrollThumbUpdaters) do updateThumb() end
    -- A render (e.g. SunkenUI.Refresh from an auto-refresh event) cancels the
    -- old hover ticker at the top of render(); re-arm it for the fresh layout
    -- while the pointer is still held on the map and no drag is in progress.
    if U.mapLayout then U.resumeMapHover() end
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
    show(U.version, not mini)
    show(U.minVersion, mini)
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
    U.resumeMapHover()
end

local lastPanRefresh = 0
local lastClickAt
local function refreshAfterMapMove(suppressHover)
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
    if mapScroll then
        local target = mv
        if mapScroll.GetVerticalScrollRange then
            local okR, r = pcall(mapScroll.GetVerticalScrollRange, mapScroll)
            if okR and type(r) == "number" and r == r and r >= 0 and target > r then
                target = r
            end
        end
        if target < 0 then target = 0 end
        mapScroll:SetVerticalScroll(target)
    end
    if not suppressHover then U.resumeMapHover() end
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
    -- Every normal open starts in the full panel. The internal map-only
    -- compatibility paths (ToggleMapOnly/ToggleMinimized) switch afterwards.
    if U.state.minimized then setMinimized(false) end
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
        hairline:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -89)
        local hr, hg, hb = accent()
        hairline:SetColorTexture(1, 1, 1, 1)

        -- Pricing progress: a 2px accent bar under the hairline, filled by
        -- done/total while the planner prices the route.
        U.loaderBarBg = frame:CreateTexture(nil, "ARTWORK")
        U.loaderBarBg:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -87)
        U.loaderBarBg:SetSize(928, 2)
        U.loaderBarBg:SetColorTexture(hr, hg, hb, 0.16)
        U.loaderBarBg:Hide()
        U.loaderBarFill = frame:CreateTexture(nil, "ARTWORK")
        U.loaderBarFill:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -87)
        U.loaderBarFill:SetSize(2, 2)
        U.loaderBarFill:SetColorTexture(hr, hg, hb, 0.92)
        U.loaderBarFill:Hide()

        loaderFrame = CreateFrame("Frame", nil, frame)
        loaderFrame:SetSize(12, 12)
        loaderFrame:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -40, -64)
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
        loaderText:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -58, -62)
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
        U.brand:SetPoint("TOPLEFT", frame, "TOPLEFT", 62, -12)
        U.paintText(U.brand, "DUNGEON PREFLIGHT", accentHex(), 9.5)
        -- Small loaded-addon version on the brand row, clear of the title row
        -- and the window controls; render() repaints it from TOC metadata.
        U.version = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        U.version:SetPoint("TOPLEFT", frame, "TOPLEFT", 62, -12)
        if U.version.SetJustifyH then U.version:SetJustifyH("LEFT") end
        U.paintText(U.version, U.versionText(), C.dim, 9.5, "medium", 0.3, 0.3)

        title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", frame, "TOPLEFT", 62, -25)
        -- 800px slot ends at x=862, 29px short of the Minimize button (891)
        -- and 60px short of Close (922). One line, never wrapping into chips.
        title:SetWidth(800)
        title:SetJustifyH("LEFT")
        if title.SetWordWrap then pcall(title.SetWordWrap, title, false) end
        if title.SetMaxLines then pcall(title.SetMaxLines, title, 1) end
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
        -- Content-width fade only: leaves the scrollbar gutter untouched.
        fadeFrame:SetSize(U.GEO.listContentW, 60)
        local lvl = 1
        if listScroll.GetFrameLevel then
            local okL, lv = pcall(listScroll.GetFrameLevel, listScroll)
            if okL and type(lv) == "number" then lvl = lv end
        end
        if fadeFrame.SetFrameLevel then fadeFrame:SetFrameLevel(lvl + 5) end
        U.listFadeFrame = fadeFrame
        U.listScroll, U.mapHolder, U.mapScroll = listScroll, nil, nil
        mapScroll, mapHolder = makeScroll(frame, U.GEO.mapX, U.GEO.mapY, U.GEO.mapW, U.GEO.mapScrollH, false, true)
        U.mapScroll, U.mapHolder = mapScroll, mapHolder
        -- Full-panel off-map overflow scrolls by wheel on the footer viewport
        -- (outside the map canvas); the canvas keeps its own zoom wheel.
        if mapScroll.EnableMouse then pcall(mapScroll.EnableMouse, mapScroll, true) end

        mapCanvas = CreateFrame("Frame", nil, mapHolder, "BackdropTemplate")
        mapCanvas:SetSize(U.GEO.mapW, U.GEO.mapH)
        mapCanvas:SetPoint("TOPLEFT", mapHolder, "TOPLEFT", 0, 0)
        -- Pointer-in-canvas probe for wheel arbitration: the map overflow
        -- scroll ignores wheel events whose pointer is over the canvas, so the
        -- canvas zoom handler is never shadowed by footer scrolling.
        U.cursorOverMapCanvas = function()
            if not mapCanvas or type(GetCursorPosition) ~= "function" then return false end
            local ok, cx, cy = pcall(GetCursorPosition)
            if not ok or U.isSecret(cx) or U.isSecret(cy) then return false end
            if type(cx) ~= "number" or type(cy) ~= "number"
                or not U.isFinite(cx) or not U.isFinite(cy) then return false end
            local scale = 1
            if type(mapCanvas.GetEffectiveScale) == "function" then
                local okS, sc = pcall(mapCanvas.GetEffectiveScale, mapCanvas)
                if okS and not U.isSecret(sc) and type(sc) == "number"
                    and U.isFinite(sc) and sc > 0 then
                    scale = sc
                end
            end
            if type(mapCanvas.GetLeft) ~= "function" or type(mapCanvas.GetTop) ~= "function"
                or type(mapCanvas.GetWidth) ~= "function" or type(mapCanvas.GetHeight) ~= "function" then
                return false
            end
            local okL, left = pcall(mapCanvas.GetLeft, mapCanvas)
            local okT, top = pcall(mapCanvas.GetTop, mapCanvas)
            local okW, w = pcall(mapCanvas.GetWidth, mapCanvas)
            local okH, h = pcall(mapCanvas.GetHeight, mapCanvas)
            if not (okL and okT and okW and okH) then return false end
            if U.isSecret(left) or U.isSecret(top) or U.isSecret(w) or U.isSecret(h) then return false end
            if type(left) ~= "number" or type(top) ~= "number"
                or type(w) ~= "number" or type(h) ~= "number" then return false end
            if not (U.isFinite(left) and U.isFinite(top) and U.isFinite(w) and U.isFinite(h)) then return false end
            local px, py = cx / scale, cy / scale
            return px >= left and px <= left + w and py <= top and py >= top - h
        end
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
        local panActive, panDirty, panTrackButton = false, false, false
        local function finishMapPan(self, finalRender, stopHover)
            local wasActive = panActive or panStartX ~= nil
            panStartX, panStartY, panBaseX, panBaseY = nil, nil, nil, nil
            panActive, panTrackButton = false, false
            if self and self.SetScript then pcall(self.SetScript, self, "OnUpdate", nil) end
            U.mapHoverState.dragging = false
            if wasActive and panDirty and finalRender then
                panDirty = false
                refreshAfterMapMove(true)
            else
                panDirty = false
            end
            if not stopHover then U.resumeMapHover() end
        end
        pcall(mapCanvas.SetScript, mapCanvas, "OnMouseDown", function(self, button)
            if button ~= "LeftButton" or not GetCursorPosition then return end
            local cx, cy = GetCursorPosition()
            if type(cx) ~= "number" or type(cy) ~= "number" then return end
            local now = GetTime and GetTime() or 0
            if type(now) == "number" and lastClickAt and now - lastClickAt < 0.35 then
                lastClickAt = nil
                finishMapPan(self, false, true)
                mapZoom, mapPanX, mapPanY = 1, 0.5, 0.5
                refreshAfterMapMove()
                return
            end
            lastClickAt = now
            -- Real clients report the held button while OnMouseDown runs. The
            -- emulator's IsMouseButtonDown is always false; only trust it for
            -- drag termination when it reported true at the press itself.
            local trackButton = false
            if type(IsMouseButtonDown) == "function" then
                local okB, down = pcall(IsMouseButtonDown, "LeftButton")
                trackButton = okB and down == true
            end
            if panActive then finishMapPan(self, false, true) end
            panTrackButton = trackButton
            panActive = true
            panDirty = false
            U.suspendMapHoverDrag()
            panStartX, panStartY, panBaseX, panBaseY = cx, cy, mapPanX, mapPanY
            self:SetScript("OnUpdate", function()
                if not panStartX or not curArtW or curArtW <= 0 or not curArtH or curArtH <= 0 then
                    return
                end
                if panTrackButton and type(IsMouseButtonDown) == "function" then
                    local okB, down = pcall(IsMouseButtonDown, "LeftButton")
                    if okB and down == false then
                        finishMapPan(self, true, false)
                        return
                    end
                end
                local ncx, ncy = GetCursorPosition()
                if type(ncx) ~= "number" or type(ncy) ~= "number" then return end
                local sc = 1
                if self.GetEffectiveScale then
                    local ok, s = pcall(self.GetEffectiveScale, self)
                    if ok and type(s) == "number" and s ~= 0 then sc = s end
                end
                local oldPanX, oldPanY = mapPanX, mapPanY
                mapPanX = panBaseX - ((ncx - panStartX) / sc) / curArtW
                mapPanY = panBaseY - ((panStartY - ncy) / sc) / curArtH
                clampMapPan()
                if mapPanX ~= oldPanX or mapPanY ~= oldPanY then
                    local now = GetTime and GetTime() or 0
                    if type(now) ~= "number" or now - lastPanRefresh >= 0.05 then
                        lastPanRefresh = now
                        panDirty = false
                        refreshAfterMapMove(true)
                    else
                        panDirty = true
                    end
                end
            end)
        end)
        pcall(mapCanvas.SetScript, mapCanvas, "OnMouseUp", function(self)
            finishMapPan(self, true, false)
        end)
        pcall(mapCanvas.SetScript, mapCanvas, "OnEnter", function()
            U.startMapHover()
        end)
        pcall(mapCanvas.SetScript, mapCanvas, "OnLeave", function()
            if panActive or panStartX ~= nil then
                U.stopMapHover()
                finishMapPan(mapCanvas, true, true)
            else
                U.stopMapHover()
            end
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
            U.zoomBarW = barW
            local barFrame = CreateFrame("Frame", nil, mapCanvas)
            -- Chrome stays above the badge layer (mapCanvas + 2) and the
            -- player marker (+ 1) so badges never paint over the zoom buttons.
            if barFrame.SetFrameLevel then
                pcall(barFrame.SetFrameLevel, barFrame, mapCanvas:GetFrameLevel() + 4)
            end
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

        -- Window chrome: the full panel exposes only Close; the minimize
        -- control is retired from the panel UI. The internal maximize widget
        -- and map-only state remain for HUD map expansion compatibility.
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
        local minVersion = minBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        minVersion:SetPoint("RIGHT", minBar, "RIGHT", -4, 0)
        if minVersion.SetJustifyH then minVersion:SetJustifyH("RIGHT") end
        U.paintText(minVersion, U.versionText(), C.dim, 9.5, "medium", 0.3, 0.3)
        minVersion:Hide()
        U.minVersion = minVersion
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
            U.stopMapHover()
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
            if not mapProjectFn or not U.mapLayout then return end
            local layout = U.mapLayout
            local spot = U.playerSpot()
            -- Skip the whole projection + YOU-placement candidate search when
            -- the ticker sees the same live position against the same layout
            -- (every render replaces the layout table, so a redraw or zoom
            -- always invalidates the cache). Compare values, not table identity:
            -- PlayerSpot() returns a fresh table on every call.
            local c = U.liveTick
            local same = false
            if c and c.layout == layout and c.proj == mapProjectFn then
                if spot == nil then
                    same = not c.hasSpot
                elseif c.hasSpot then
                    same = c.z == spot.z and c.x == spot.x and c.y == spot.y
                end
            end
            if same then
                if U.stats then U.stats.tickSkips = (U.stats.tickSkips or 0) + 1 end
                return
            end
            local px, py
            if spot then px, py = mapProjectFn(spot.z, spot.x, spot.y) end
            if px then
                -- Move the marker AND refresh its YOU pill slot + coverage
                -- ring against the cached layout (bounded: a few pooled
                -- regions, no render, no badge/icon/timer churn).
                local marker = liveDot
                if not marker then
                    -- Off-view render keeps a hidden marker; this lazy path is
                    -- only a safety net if no marker exists at all.
                    marker = U.plotPlayerMarker(px, py, { layout = layout })
                    liveDot = marker
                    if U.stats then U.stats.playerMarker = marker end
                else
                    U.updatePlayerMarker(px, py)
                end
                if marker and marker._qrArrow and marker._qrAim then marker._qrAim(marker._qrArrow) end
                if U.stats then U.stats.tickUpdates = (U.stats.tickUpdates or 0) + 1 end
                U.liveTick = {
                    layout = layout, proj = mapProjectFn, hasSpot = spot ~= nil,
                    z = spot and spot.z, x = spot and spot.x, y = spot and spot.y,
                    px = px, py = py, onMap = true,
                }
            else
                if liveDot and liveDot.Hide then liveDot:Hide() end
                local ring = layout.ring
                if ring and ring.Hide then ring:Hide() end
                U.mapCue = { x = nil, y = nil, covered = false, ring = false, free = false,
                    offMap = true }
                if U.stats then
                    U.stats.youRing = false
                    U.stats.player = nil
                    U.stats.markerPill = nil
                    U.stats.tickUpdates = (U.stats.tickUpdates or 0) + 1
                end
                U.liveTick = {
                    layout = layout, proj = mapProjectFn, hasSpot = spot ~= nil,
                    z = spot and spot.z, x = spot and spot.x, y = spot and spot.y,
                    onMap = false,
                }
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
    MapCue = function() return U.mapCue end,
    MapLayout = function() return U.mapLayout end,
    -- Test/QA hook: the same curve renderer route legs use (dash/gap guards).
    MapCurve = function(...) return U.drawCurve(...) end,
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

-- Visibility helpers tolerant of strict stubs: the client's IsVisible also
-- checks parents; the fallback walks the parent chain with IsShown.
local function frameIsShown(obj)
    if type(obj) ~= "table" or type(obj.IsShown) ~= "function" then return false end
    local ok, shown = pcall(obj.IsShown, obj)
    return ok and shown == true
end

local function frameIsVisible(obj)
    if type(obj) ~= "table" then return false end
    if type(obj.IsVisible) == "function" then
        local ok, visible = pcall(obj.IsVisible, obj)
        if ok then return visible == true end
    end
    local cur, steps = obj, 0
    while type(cur) == "table" and steps < 32 do
        if type(cur.IsShown) == "function" then
            local ok, shown = pcall(cur.IsShown, cur)
            if not ok or not shown then return false end
        end
        if type(cur.GetParent) ~= "function" then break end
        local okP, parent = pcall(cur.GetParent, cur)
        if not okP then return false end
        cur = parent
        steps = steps + 1
    end
    return true
end

-- Mirror the route button's own shown flag onto our slot without touching
-- the parent's visibility (the client hides the child with its parent; its
-- own flag must stay true so it returns automatically when the parent does).
local function syncRouteSlot(route, slot)
    if type(route) ~= "table" or type(slot) ~= "table" then return end
    local want = true
    if type(route.IsShown) == "function" then want = frameIsShown(route) end
    local shown = frameIsShown(slot)
    if want and not shown then
        if type(slot.Show) == "function" then pcall(slot.Show, slot) end
    elseif not want and shown then
        if type(slot.Hide) == "function" then pcall(slot.Hide, slot) end
    end
end

-- Append OnShow/OnHide handlers without replacing any script DJ already
-- installed; guarded so repeat adoption/post-hooks never stack handlers.
local function installPostShowHide(frame, onShow, onHide)
    if type(frame) ~= "table" or frame._qrDPVisibilityHooked then return end
    frame._qrDPVisibilityHooked = true
    local function hook(event, fn)
        if type(frame.HookScript) == "function" then
            local ok = pcall(frame.HookScript, frame, event, fn)
            if ok then return end
        end
        if type(frame.GetScript) == "function" and type(frame.SetScript) == "function" then
            local okGet, orig = pcall(frame.GetScript, frame, event)
            if okGet then
                local wrapped = function(...)
                    if type(orig) == "function" then pcall(orig, ...) end
                    fn(...)
                end
                local okSet = pcall(frame.SetScript, frame, event, wrapped)
                if okSet then return end
            end
        end
        if type(frame.SetScript) == "function" then
            pcall(frame.SetScript, frame, event, fn)
        end
    end
    hook("OnShow", onShow)
    hook("OnHide", onHide)
end

local function djNamespace()
    local fdj = _G.ForeverDungeonJournal_NS
    if type(fdj) == "table" then return fdj end
    return nil
end

-- Normalise a journal dungeon name: strip colour escapes and surrounding
-- whitespace; anything that is not a non-empty string becomes nil.
local function journalDungeonName(value)
    if type(value) ~= "string" then return nil end
    -- Secret strings are rejected before any gsub/strlen work: pcall around
    -- the getter does not make a secret string safe to operate on.
    if isSecretValue(value) then return nil end
    local name = value:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        :gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return nil end
    return name
end

local function journalSelectedDungeon(djFrame)
    local name
    local journal = djNamespace()
    if journal and journal.GetSelectedDungeon then
        local ok, selected = pcall(journal.GetSelectedDungeon)
        if ok then name = journalDungeonName(selected) end
    end
    if not name then
        local titleFs = djFrame and djFrame.dungeonTitle
        if titleFs and titleFs.GetText then
            local okTitle, txt = pcall(titleFs.GetText, titleFs)
            if okTitle then name = journalDungeonName(txt) end
        end
    end
    return name
end

-- Returns true only when a dungeon was selected AND the panel opened. A
-- missing/rejected selection or a failed Open() prints one actionable line
-- and returns false, so the caller leaves the tutorial bubble visible.
local function openJournalDungeon()
    local name = journalSelectedDungeon(_G.ForeverDungeonJournalFrame)
    if not name then
        ns.Print("Dungeon Preflight: no dungeon selected in the Dungeon Journal. Choose a dungeon there, then click the Dungeon Preflight logo button.")
        return false
    end
    if not (Sunken.SetDungeon and Sunken.SetDungeon(name)) then
        ns.Print("Dungeon Preflight: could not select dungeon %s. Choose it again in the Dungeon Journal, then click the Dungeon Preflight logo button.", name)
        return false
    end
    local ok, err = pcall(Sunken.Open)
    if not ok then
        ns.Print("Dungeon Preflight: could not open the panel: %s", tostring(err))
        return false
    end
    local opened = ns.SunkenUI and ns.SunkenUI.IsOpen and ns.SunkenUI.IsOpen()
    if not opened then
        ns.Print("Dungeon Preflight: could not open the panel. Try /dp to open it.")
        return false
    end
    return true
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
        -- Only a click that actually selects the journal's dungeon and opens
        -- the panel counts as the tutorial's dismissal; explicit ×/bubble
        -- dismissal still persists through hideDJTutorial(true).
        if openJournalDungeon() then
            hideDJTutorial(true)
        end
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
    local fillGet = mkGet(fillPlates, 2)
    local ringGet = mkGet(ringPlates, 3)
    local glow = f:CreateTexture(nil, "BACKGROUND", nil, 0)
    if glow.SetTexture then pcall(glow.SetTexture, glow, U.glowPath) end
    glow:SetPoint("TOPLEFT", f, "TOPLEFT", -26, 26)
    glow:SetSize(340, 152)
    if glow.SetVertexColor then pcall(glow.SetVertexColor, glow, DJ_ACC_R, DJ_ACC_G, DJ_ACC_B, 0.20) end

    -- Pointer: two diamonds rotated 45 degrees, both centered on the tile
    -- axis (x=28.5) and on the bubble's top border (y=0). The outer accent
    -- plate (14px) sits BELOW the bubble fill, so only its upward half is
    -- visible; the inner dark plate (11.5px) sits ABOVE the border, opening
    -- the pointer mouth. Rounded style uses the baked anti-aliased df-round
    -- texture (1.25px accent band, matching the bubble ring stroke); the
    -- flat style and missing df-round fall back to drawable solid-colour
    -- diamonds with the same geometry and border, never forcing round on.
    local function makePointer(size, layer, sub)
        local t = f:CreateTexture(nil, layer, nil, sub)
        t:SetSize(size, size)
        t:SetPoint("TOPLEFT", f, "TOPLEFT", 28.5 - size / 2, size / 2)
        if t.SetRotation then pcall(t.SetRotation, t, math.pi / 4) end
        return t
    end
    local arrow = makePointer(14, "BACKGROUND", 1)
    f._qrArrow = arrow
    local arrowFill = makePointer(11.5, "ARTWORK", 4)
    f._qrArrowFill = arrowFill

    local function hidePlates(list, from)
        for i = from or 1, #list do
            local t = list[i]
            if t and t.Hide then pcall(t.Hide, t) end
        end
    end
    local function whiteVertex(t)
        if t and t.SetVertexColor then pcall(t.SetVertexColor, t, 1, 1, 1, 1) end
    end
    local function paintSolid(t, r, g, b, a)
        if t.SetColorTexture then pcall(t.SetColorTexture, t, r, g, b, a) end
        whiteVertex(t)
        if t.Show then pcall(t.Show, t) end
    end
    local function paintStyle()
        local roundFill = false
        local mode = nil
        if ns.Round and ns.Round.Rect then
            mode = ns.Round.Rect(f, fillGet, 0, 0, 288, 100, 10,
                0.070, 0.086, 0.118, 0.97)
            roundFill = mode == "round"
        end
        if roundFill then
            for _, t in ipairs(fillPlates) do
                if t and t.Show then pcall(t.Show, t) end
            end
        else
            hidePlates(fillPlates, 2)
            local t = fillGet(1)
            if t.ClearAllPoints then pcall(t.ClearAllPoints, t) end
            t:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
            t:SetSize(288, 100)
            paintSolid(t, 0.070, 0.086, 0.118, 0.97)
        end
        local ringDrawn = false
        if roundFill and ns.Round and ns.Round.RectTex then
            local ok, res = pcall(ns.Round.RectTex, U.ringPath, f, ringGet,
                0, 0, 288, 100, 10, DJ_ACC_R, DJ_ACC_G, DJ_ACC_B, 0.55)
            ringDrawn = ok and res == "round"
        end
        if ringDrawn then
            for _, t in ipairs(ringPlates) do
                if t and t.Show then pcall(t.Show, t) end
            end
        else
            -- Hide every previous ring/fallback slice first: a failed 9-slice
            -- must not leave stale rounded slices or an untextured first
            -- slice visible around a flat card.
            hidePlates(ringPlates)
            local edges = {
                { 0, 0, 288, 1 }, { 0, 99, 288, 1 },
                { 0, 0, 1, 100 }, { 287, 0, 1, 100 },
            }
            for i, e in ipairs(edges) do
                local t = ringGet(i)
                if t.ClearAllPoints then pcall(t.ClearAllPoints, t) end
                t:SetPoint("TOPLEFT", f, "TOPLEFT", e[1], -e[2])
                t:SetSize(e[3], e[4])
                paintSolid(t, DJ_ACC_R, DJ_ACC_G, DJ_ACC_B, 0.55)
            end
        end
        local function paintPointer(t, r, g, b, a)
            local drawn = false
            if roundFill and t.SetTexture then
                local ok, res = pcall(t.SetTexture, t, U.roundPath)
                drawn = ok and res ~= false
            end
            if drawn then
                if t.SetVertexColor then pcall(t.SetVertexColor, t, r, g, b, a) end
                if t.Show then pcall(t.Show, t) end
            else
                paintSolid(t, r, g, b, a)
            end
        end
        paintPointer(arrow, DJ_ACC_R, DJ_ACC_G, DJ_ACC_B, 0.55)
        paintPointer(arrowFill, 0.070, 0.086, 0.118, 0.99)
    end
    paintStyle()
    f._qrPaintStyle = paintStyle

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
    if djButtonSlot then
        if frameIsVisible(djButtonSlot) then btn = djButtonSlot else btn = nil end
    end
    local visible = btn ~= nil and frameIsVisible(btn)
    if djFrame and not frameIsVisible(djFrame) then visible = false end
    if visible and not djTipSeen() then
        local f = djTutorialFrame or buildDJTutorial()
        if f then
            anchorDJTutorial(btn)
            if f._qrPaintStyle then pcall(f._qrPaintStyle) end
            if f.Show then f:Show() end
        end
    elseif djTutorialFrame and djTutorialFrame.Hide then
        djTutorialFrame:Hide()
    end
end

-- Keep the slot and tutorial in step with DJ's route button and its parent
-- panel: route Show/Hide can happen outside DJ's update function (a bare
-- questRouteButton:Show()/Hide()), and hiding the Quests panel changes the
-- effective visibility without touching the button's own shown flag.
local function hookRouteVisibility(route)
    if type(route) ~= "table" then return end
    local function refresh()
        if route._qrDPVisibilityBusy then return end
        route._qrDPVisibilityBusy = true
        local slot = route._qrDPButton
        if slot then syncRouteSlot(route, slot) end
        if syncDJEntry then pcall(syncDJEntry) end
        route._qrDPVisibilityBusy = nil
    end
    installPostShowHide(route, refresh, refresh)
    local parent
    if type(route.GetParent) == "function" then
        local ok, p = pcall(route.GetParent, route)
        if ok and type(p) == "table" then parent = p end
    end
    if parent then installPostShowHide(parent, refresh, refresh) end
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
    end
    hookRouteVisibility(route)
    syncRouteSlot(route, slot)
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
