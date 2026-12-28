local addonName, ns = ...

local Sunken = ns.SunkenTemple
if not Sunken then return end

-- Dungeon Preflight HUD: a small movable readout of the current route step and
-- PathLab's ETA to its goal, with one button that toggles the route map
-- overview (the panel's world map with the numbered steps, map-only mode)
-- and one button that toggles the main Dungeon Preflight panel.
--
-- Display states (never invents data):
--   * active journey   -> STEP i/n (from the routing facade's CurrentStop),
--                         step title from the priced plan when it matches,
--                         ETA from PathlabAPI.GetGoal().seconds while the
--                         goal is DungeonPreflight's (state planning/route/arrived);
--   * preview plan     -> NEXT 1/n from SunkenTemple.lastPlan.stops[1],
--                         ETA shown only when PathLab already has our goal;
--   * pricing/empty    -> "Planning route..." while pricing, hidden otherwise
--                         (unless being placed in an unlock/edit mode).
--
-- Placement: EllesmereUI Unlock Mode when EUI exposes its unlock API
-- (RegisterUnlockElements + MakeUnlockElement + RegisterUnlockModeListener);
-- otherwise Blizzard's Edit Mode (EditMode.Enter / EditMode.Exit) turns the
-- HUD into a drag handle. The Mark button is the only secure element: a
-- SecureActionButtonTemplate macro button whose attributes are only changed
-- out of combat and reapplied on PLAYER_REGEN_ENABLED.

local Hud = {}
ns.Hud = Hud

local FALLBACK_ACCENT = { 220 / 255, 167 / 255, 127 / 255 } -- EUI default on Forever: #DCA77F

-- Nightglass styling over EllesmereUI's quest-tracker palette: a rounded 9px
-- translucent glass card (0.055, 0.06, 0.078 at 0.90) with a 3px accent rail,
-- 1px accent header line + 2px step progress track, 12px accent header,
-- golden step title (titleR/G/B #FFE878, 13px) and white "- " objective lines
-- (OBJECTIVE_TRACKER_COLOR.Normal, 11px, indented 10px). Fonts come from EUI's
-- "questTracker" font key (outline flag + shadow) when available.
local CARD_BG = { 0.055, 0.06, 0.078, 0.90 }
local TITLE_RGB = { 1.0, 0.910, 0.471 } -- EUI tracker titleR/G/B (#FFE878)
local OBJ_RGB = { 0.8, 0.8, 0.8 }       -- OBJECTIVE_TRACKER_COLOR.Normal
local FIRST_RGB = { 1.0, 1.0, 1.0 }     -- first objective reads louder (white)
local ETA_DIM_ALPHA = 0.5               -- tracker header.count alpha
local ETA_LIVE_ALPHA = 0.85
local HEADER_FONT = 12
local ETA_FONT = 11
local TITLE_FONT = 13
local OBJ_FONT = 11
local HEADER_H = 28      -- EUI tracker HEADER_H 24 + 4 (Below Header line)
local CONTENT_TOP = 33   -- HEADER_H + 3px gap below the 2px progress track
local OBJECTIVE_INDENT = 10
local HUD_W = 290
local HUD_PAD = 8
local HUD_MIN_H = 56
local HUD_CORNER = 9     -- rounded card radius; the accent rail clips to it
local RAIL_W = 3
local EDIT_MODE_TEXT = "Dungeon Preflight HUD"
local DEFAULT_ANCHOR = { "TOP", "TOP", 0, -100 }
local UNLOCK_KEY = "DungeonPreflightHud"

-- Expanded map view (the HUD itself grows): world map art zoomed so the
-- player's current position and the next goal are both in view.
local MAP_W = HUD_W - 2 * HUD_PAD
local MAP_H = 170
local MAP_MAX_ZOOM = 6
local MAP_MIN_SPAN = 0.18   -- never zoom closer than this fraction of the map
local MAP_MARGIN = 0.70     -- how much of the view the two points may span
local MAP_DEFAULT_ZOOM = 2.4 -- single-point (goal only) zoom
-- EUI Quickdraw's own micromenu icons (same art EUI draws at 0.05/0.65 plate
-- with an accent hover plate + border).
local ICON_MAP = "Interface\\AddOns\\EllesmereUI\\media\\micromenu\\menu-map.png"
local ICON_PANEL = "Interface\\AddOns\\EllesmereUI\\media\\micromenu\\menu-quests.png"
local MARKER_ICON_SHEET = "Interface\\TargetingFrame\\UI-RaidTargetingIcons"

local frame, headerLine, headFs, etaFs, titleFs, firstFs, detailFs, editEdge
local progressTrack, progressFill
local mapBtn, panelBtn, markBtn
local hoverBtn
local mapArea, mapBg, mapTilePool
local goalOuter, goalInner, playerOuter, playerInner
local glass = {} -- pooled 9-slice textures + dynamic Nightglass regions
local mapExpanded = false
local pulseOn = false
local mapView = { key = nil, stale = true, top = nil, zoom = 1, panX = 0.5, panY = 0.5,
    layer = nil, textures = nil, cols = 0, rows = 0, art = nil }
local dragging = false
local editModeOpen = false
local registered = false
local keptAtStart
local unsubscribe
local subscribedApi
local ticker
local refresh
local registerEUI
-- Existing text geometry from the last out-of-combat layout: combat text
-- updates fit into these line budgets without resizing/moving anything.
local layoutCaps = { title = 0, first = 0, detail = 0 }

-- Secret/tainted value guard, checked before any comparison, arithmetic or
-- string operation. issecretvalue itself fails closed: a throwing or missing
-- probe never lets an unverified value reach a later compare/number error.
local function isSecretValue(value)
    if type(issecretvalue) ~= "function" then return false end
    local ok, secret = pcall(issecretvalue, value)
    if not ok then return true end
    return secret == true
end

local function readableNumber(v)
    if isSecretValue(v) then return nil end
    if type(v) ~= "number" or v ~= v then return nil end
    return v
end

-- Combat lockdown guard. The HUD owns a SecureActionButtonTemplate (Mark), so
-- the HUD frame itself is protected too: every widget mutation (SetSize,
-- SetPoint, Show/Hide, text/texture updates, child creation) is refused in
-- combat. All mutating paths check this and queue a full refresh/place for
-- PLAYER_REGEN_ENABLED instead of calling protected methods (even via pcall).
local pendingRefresh = false
local pendingPlace = false
local function combatLocked()
    if type(InCombatLockdown) ~= "function" then return false end
    local ok, locked = pcall(InCombatLockdown)
    if not ok then return true end -- fail closed if the probe throws
    return locked == true
end

-- Live player spot, read defensively: ns.PlayerSpot may be absent or throw,
-- and z/x/y are secret on a protected client. Secret fields are rejected
-- before any type/NaN comparison or arithmetic; a throwing issecretvalue
-- fails closed; NaN/invalid coordinates make the whole spot nil so the map
-- still draws its goal marker and layout.
local function safePlayerSpot()
    local getter = ns.PlayerSpot
    if type(getter) ~= "function" then return nil end
    local ok, spot = pcall(function()
        local s = getter()
        if isSecretValue(s) then return nil end
        if type(s) ~= "table" then return nil end
        local z, x, y = s.z, s.x, s.y
        -- Secret checks FIRST: a protected value must never be compared.
        if isSecretValue(z) or isSecretValue(x) or isSecretValue(y) then return nil end
        if type(z) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then return nil end
        if z ~= z or x ~= x or y ~= y then return nil end
        return { z = z, x = x, y = y }
    end)
    if not ok then return nil end
    return spot
end

local function skinTable()
    local ui = ns.SunkenUI
    if type(ui) == "table" and type(ui.Skin) == "function" then
        local ok, skin = pcall(ui.Skin)
        if ok and type(skin) == "table" then return skin end
    end
    return nil
end

-- Pooled 9-slice getter for ns.Round.Rect: creates texture i on demand in the
-- parent/layer. Optional keepKey tags each plate for EUI's skin keep list, and
-- role tags it for tests (see Round.lua's qrSurface convention).
local function sliceGetter(parent, list, layer, sublevel, keepKey, role)
    local function get(i)
        local tex = list[i]
        if not tex then
            tex = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel)
            if keepKey then tex[keepKey] = true end
            if role then tex.qrSurface = role end
            list[i] = tex
        end
        return tex
    end
    return get
end

-- Rounded glass when the TGA is available and ns.Round.enabled; otherwise
-- Round.Rect paints one flat plate, so hide unused slices 2..9.
local function paintRound(parent, get, list, x, y, w, h, corner, r, g, b, a)
    if not (ns.Round and type(ns.Round.Rect) == "function") then return nil end
    local mode = ns.Round.Rect(parent, get, x, y, w, h, corner, r, g, b, a)
    for i = 2, 9 do
        local tex = list[i]
        if tex then
            if mode == "round" then tex:Show() else tex:Hide() end
        end
    end
    if list[1] then list[1]:Show() end
    return mode
end

-- Left accent rail clipped to the rounded card: the top and bottom 3 x corner
-- pieces sample df-round's left corner column (u 0..0.25 * 3/corner) so both
-- ends follow the card's arc exactly; the middle is a flat strip. The flat
-- (square) fallback keeps one full-height square plate and follows the card
-- mode paintRound returned, so square cards get a square rail and missing/
-- disabled Round textures never leave a half-rounded rail behind.
local function paintAccentRail(mode, h, corner, r, g, b, a)
    local get = glass.railGet
    if not get then return end
    local list = glass.rail
    local function placeSlice(tex, x, y, w, hh)
        if tex.ClearAllPoints then tex:ClearAllPoints() end
        tex:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -y)
        tex:SetSize(w, hh)
    end
    local function flat()
        local tex = get(1)
        placeSlice(tex, 0, 0, RAIL_W, h)
        tex:SetColorTexture(r, g, b, a)
        -- The rounded top slice carried a vertex colour; a flat solid texture
        -- must not keep multiplying by it when the style switches at runtime.
        if tex.SetVertexColor then tex:SetVertexColor(1, 1, 1, 1) end
        tex:Show()
        for i = 2, #list do
            if list[i] then list[i]:Hide() end
        end
    end
    local c = tonumber(corner) or HUD_CORNER
    if c > HUD_CORNER then c = HUD_CORNER end
    local roundTex = ns.Round and ns.Round.tex
    if mode ~= "round" or type(roundTex) ~= "string" or c < RAIL_W or h < 2 * c then
        flat()
        return
    end
    local crop = 0.25 -- df-round 16 px corner in the 64 px texture
    local u1 = crop * RAIL_W / c
    local top = get(1)
    placeSlice(top, 0, 0, RAIL_W, c)
    top:SetTexture(roundTex)
    top:SetVertexColor(r, g, b, a)
    top:SetTexCoord(0, u1, 0, crop)
    top:Show()
    local mid = get(2)
    placeSlice(mid, 0, c, RAIL_W, h - 2 * c)
    mid:SetColorTexture(r, g, b, a)
    mid:Show()
    local bot = get(3)
    placeSlice(bot, 0, h - c, RAIL_W, c)
    bot:SetTexture(roundTex)
    bot:SetVertexColor(r, g, b, a)
    bot:SetTexCoord(0, u1, 1 - crop, 1)
    bot:Show()
    for i = 4, #list do
        if list[i] then list[i]:Hide() end
    end
end

-- The HUD keeps EUI's live quest-tracker accent. EllesmereUI publishes
-- EllesmereUI.GetAccentColor() globally (EllesmereUI_UICore.lua, returning the
-- player's active ELLESMERE_GREEN accent); ns.SunkenUI.Skin() is nil for the
-- self-styled panel, so that global is the live client path. Do not hardcode
-- the mockup cyan here: the HUD must follow the player's own EUI accent.
local function accent()
    local skin = skinTable()
    if skin and type(skin.GetAccentColor) == "function" then
        local ok, r, g, b = pcall(skin.GetAccentColor)
        if ok and type(r) == "number" and type(g) == "number" and type(b) == "number" then
            return r, g, b
        end
    end
    if EllesmereUI and type(EllesmereUI.GetAccentColor) == "function" then
        local ok, r, g, b = pcall(EllesmereUI.GetAccentColor)
        if ok and type(r) == "number" and type(g) == "number" and type(b) == "number" then
            return r, g, b
        end
    end
    return FALLBACK_ACCENT[1], FALLBACK_ACCENT[2], FALLBACK_ACCENT[3]
end

-- Inter (OFL, shipped in Media/Fonts) is the HUD face, matching the panel and
-- the Nightglass mockup; EUI's font path stays as the fallback.
local HUD_FONTS = {
    regular = "Interface\\AddOns\\DungeonPreflight\\Media\\Fonts\\Inter-Regular.ttf",
    medium = "Interface\\AddOns\\DungeonPreflight\\Media\\Fonts\\Inter-Medium.ttf",
    semibold = "Interface\\AddOns\\DungeonPreflight\\Media\\Fonts\\Inter-SemiBold.ttf",
}

local function applyFont(fs, size, bold, weight, spacing)
    if not fs then return end
    local path = HUD_FONTS[weight or (bold and "semibold" or "regular")]
    local applied = false
    if fs.SetFont then
        local okF, resF = pcall(fs.SetFont, fs, path, size, "")
        applied = okF and resF ~= false
    end
    if fs.SetSpacing then pcall(fs.SetSpacing, fs, spacing or 0) end
    if fs.SetShadowOffset then
        pcall(fs.SetShadowOffset, fs, 1, -1)
        pcall(fs.SetShadowColor, fs, 0, 0, 0, 0.55)
    end
    if applied then return end
    local eui = EllesmereUI
    if type(eui) ~= "table" then return end
    if type(eui.GetFontPath) == "function" then
        -- EUI's quest-tracker font key first, then the global font.
        local ok, path = pcall(eui.GetFontPath, bold and "questTrackerBold" or "questTracker")
        if bold and (not ok or type(path) ~= "string" or path == "") then
            ok, path = pcall(eui.GetFontPath, "questTracker")
        end
        if not ok or type(path) ~= "string" or path == "" then
            ok, path = pcall(eui.GetFontPath)
        end
        if ok and type(path) == "string" and path ~= "" then
            local outline = ""
            if type(eui.GetFontOutlineFlag) == "function" then
                local okf, flag = pcall(eui.GetFontOutlineFlag, "questTracker")
                if okf and type(flag) == "string" then outline = flag end
            end
            local flags = outline
            if bold then flags = flags ~= "" and (flags .. "BOLD") or "BOLD" end
            pcall(fs.SetFont, fs, path, size, flags)
        end
    end
    if type(eui.PrimeFontShadow) == "function" then
        local useShadow = false
        if type(eui.GetFontUseShadow) == "function" then
            local okS, s = pcall(eui.GetFontUseShadow, "questTracker")
            if okS then useShadow = s and true or false end
        end
        pcall(eui.PrimeFontShadow, fs, useShadow)
    end
end

local function esc(text)
    return tostring(text or ""):gsub("|", "/")
end

local function fmtEta(seconds)
    local whole = math.ceil(seconds)
    if whole < 0 then whole = 0 end
    local hours, minutes = math.floor(whole / 3600), math.floor(whole % 3600 / 60)
    if hours > 0 then return string.format("ETA %dh %dm", hours, minutes) end
    if minutes > 0 then return string.format("ETA %dm %ds", minutes, whole % 60) end
    return string.format("ETA %ds", whole)
end

local function unlockActive()
    local eui = EllesmereUI
    if type(eui) ~= "table" then return false end
    if type(eui.IsUnlockModeActive) == "function" then
        local ok, active = pcall(eui.IsUnlockModeActive, eui)
        if ok then return active == true end
    end
    return eui._unlockActive == true
end

local function interactive()
    return editModeOpen or unlockActive()
end

local function savedAnchor()
    local db = DungeonPreflightDB
    local a = type(db) == "table" and db.hudPos or nil
    if type(a) == "table" and type(a[1]) == "string" and type(a[2]) == "string"
        and type(a[3]) == "number" and type(a[4]) == "number" then
        return a
    end
    return nil
end

local function frameSize()
    if not frame then return 0, 0 end
    if type(frame.GetSize) == "function" then
        local ok, w, h = pcall(frame.GetSize, frame)
        if ok and type(h) == "number" then return w or 0, h end
    end
    return 0, 0
end

-- The HUD is anchored by its TOP edge so height changes (the map toggle)
-- always grow downwards. EUI Unlock Mode hands savePos CENTER/CENTER
-- coordinates; Edit Mode drag reads the live centre: both convert here from
-- the frame's current height.
--
-- Geometry: GetCenter() is in screen coordinates, and a "TOP" point of a frame
-- is its top-centre: frameTop = cy + h/2, UIParentTop = uy + UH/2. A TOP/TOP
-- SetPoint offset is measured against UIParent's TOP, so y = frameTop -
-- UIParentTop = (cy - uy) + h/2 - UH/2 (same for the legacy CENTER anchor,
-- whose offsets were relative to UIParent's centre). Horizontal needs no term
-- because both TOP points are centred. Missing the -UH/2 put every saved anchor
-- half a screen too high; SetClampedToScreen then pinned the HUD to the top
-- edge after every /reload.
local function parentHalfHeight()
    if UIParent and type(UIParent.GetHeight) == "function" then
        local ok, uh = pcall(UIParent.GetHeight, UIParent)
        if ok and type(uh) == "number" then return uh / 2 end
    end
    return 0
end

local function topAnchorFromCenter(x, y)
    local _, h = frameSize()
    return { "TOP", "TOP", x, y + h / 2 - parentHalfHeight() }
end

local function frameTopFromLive()
    if not frame or type(frame.GetCenter) ~= "function" then return nil end
    local ok, cx, cy = pcall(frame.GetCenter, frame)
    if not ok or type(cx) ~= "number" or type(cy) ~= "number" then return nil end
    local okU, ux, uy = pcall(UIParent.GetCenter, UIParent)
    if not okU or type(ux) ~= "number" or type(uy) ~= "number" then return nil end
    local _, h = frameSize()
    return { "TOP", "TOP", cx - ux, (cy - uy) + h / 2 - parentHalfHeight() }
end

local function place()
    if not frame then return end
    if combatLocked() then
        pendingPlace = true
        return
    end
    local stored = savedAnchor()
    local anchor = stored or DEFAULT_ANCHOR
    -- One-time migration of an older saved CENTER/CENTER spot: convert to a
    -- TOP anchor (and persist it) so the HUD grows downwards from there.
    if stored and stored[1] == "CENTER" and stored[2] == "CENTER" then
        anchor = topAnchorFromCenter(stored[3], stored[4])
        local db = DungeonPreflightDB
        if type(db) == "table" then db.hudPos = anchor end
    elseif stored and stored[1] == "TOP" and stored[2] == "TOP" and stored[4] > 0 then
        -- Builds 0.8.58-0.8.81 stored the TOP offset half a screen too high
        -- (no -UH/2 term), so SetClampedToScreen pinned the HUD to the top edge
        -- on every reload. Any saved TOP/TOP offset above UIParent's top is
        -- that corruption: repair it once (and persist) to the real spot.
        local fixed = { "TOP", "TOP", stored[3], stored[4] - parentHalfHeight() }
        if fixed[4] > 0 then fixed[4] = 0 end
        anchor = fixed
        local db = DungeonPreflightDB
        if type(db) == "table" then db.hudPos = fixed end
    end
    pcall(frame.ClearAllPoints, frame)
    pcall(frame.SetPoint, frame, anchor[1], UIParent, anchor[2], anchor[3], anchor[4])
end

-- ---------------------------------------------------------------------------
-- Data: current step + PathLab ETA
-- ---------------------------------------------------------------------------

-- PathLab's ETA for our own goal (GetGoal().seconds; Way.lua exposes
-- Pathlab.eta() there). A goal owned by someone else, or a plain player
-- pathlab goal (owner nil), is not this step's ETA.
local function pathlabEta(model)
    if not model or model.planning then return "ETA -", false end
    local nav = ns.Nav
    local P = nav and type(nav.PathLab) == "function" and nav.PathLab() or nil
    if not (P and type(P.GetGoal) == "function") then return "ETA -", false end
    local ok, goal = pcall(P.GetGoal)
    if not ok or type(goal) ~= "table" then return "ETA -", false end
    if goal.owner ~= "DungeonPreflight" then return "ETA -", false end
    local state = goal.state
    if state == "planning" then return "ETA ...", true end
    if state == "noway" then return "no route", true end
    if state == "arrived" then return "arrived", true end
    local seconds = readableNumber(goal.seconds)
    if not seconds then
        if model.active then return "ETA ...", true end
        return "ETA -", false
    end
    if seconds <= 0.5 then return "arrived", true end
    return fmtEta(seconds), true
end

local function currentModel()
    local plan = Sunken.lastPlan
    local stops = plan and type(plan.stops) == "table" and plan.stops or nil
    local api = ns.API and ns.API() or nil
    local active, index, total, cur
    if api and type(api.CurrentStop) == "function" then
        local ok, stop = pcall(api.CurrentStop, "DungeonPreflight")
        if ok and type(stop) == "table" then
            active = true
            cur = stop
            index = readableNumber(stop.index) or 1
            total = readableNumber(stop.total) or index
        end
    end
    if not active then
        if stops and #stops > 0 then
            index, total = 1, #stops
        elseif Sunken.pricing then
            return { planning = true }
        else
            return nil
        end
    end
    local stop = stops and stops[index] or nil
    local model = { active = active, index = index, total = total }
    if stop then
        model.npc = stop.npc
        -- Only a plan stop's npc string is a trusted targeting source. The
        -- active-journey cur.title fallback below can be a generic quest title
        -- or placeholder (e.g. "Quest stop"), so it is display-only.
        if type(stop.npc) == "string" and stop.npc ~= "" then model.markNpc = stop.npc end
        model.map = readableNumber(stop.z) or readableNumber(stop.map)
        model.x = readableNumber(stop.x)
        model.y = readableNumber(stop.y)
        if type(stop.actions) == "table" then model.actions = stop.actions end
    end
    if cur then
        if not model.npc and type(cur.title) == "string" then model.npc = cur.title end
        if model.map == nil then model.map = readableNumber(cur.map) end
        if model.x == nil then
            local cx = readableNumber(cur.x)
            if cx then model.x = cx * 100 end
        end
        if model.y == nil then
            local cy = readableNumber(cur.y)
            if cy then model.y = cy * 100 end
        end
    end
    if model.npc == nil and model.map == nil then return nil end
    return model
end

local function stepTitle(model)
    local who = (type(model.npc) == "string" and model.npc ~= "" and model.npc) or "stop"
    local where = ""
    if model.map ~= nil and ns.ZoneName then
        local ok, name = pcall(ns.ZoneName, model.map)
        if ok and type(name) == "string" and name ~= "" then where = name end
    end
    local text = where ~= "" and (who .. " - " .. where) or who
    if model.x and model.y then
        text = text .. string.format(" %.1f,%.1f", model.x, model.y)
    end
    return text
end

-- ---------------------------------------------------------------------------
-- Layout helpers
-- ---------------------------------------------------------------------------

local function lineCount(fs, text, width, size)
    if text == "" then return 0 end
    if type(fs.GetStringWidth) == "function" then
        local ok, w = pcall(fs.GetStringWidth, fs)
        if ok and type(w) == "number" and w > 0 then
            return math.ceil(w / width)
        end
    end
    local cpl = math.max(8, math.floor(width / (size * 0.52)))
    return math.ceil(#text / cpl)
end

-- Longest UTF-8 prefix of s within maxBytes, never cutting a multi-byte
-- character in half (so "..." truncation never produces invalid UTF-8).
local function utf8Prefix(s, maxBytes)
    if type(s) ~= "string" or maxBytes <= 0 then return "" end
    if #s <= maxBytes then return s end
    local n = maxBytes
    while n > 0 do
        local nextByte = s:byte(n + 1)
        if not nextByte or nextByte < 0x80 or nextByte >= 0xC0 then break end
        n = n - 1
    end
    return s:sub(1, n)
end

local function clampText(fs, text, width, size, maxLines)
    pcall(fs.SetWidth, fs, width)
    pcall(fs.SetText, fs, text)
    local lines = lineCount(fs, text, width, size)
    if lines < 1 then lines = 1 end
    if lines <= maxLines then return lines, text end
    local s = text
    while #s > 4 do
        s = utf8Prefix(s, #s - 4)
        local cut = s .. "..."
        pcall(fs.SetText, fs, cut)
        lines = lineCount(fs, cut, width, size)
        if lines < 1 then lines = 1 end
        if lines <= maxLines then return lines, cut end
    end
    pcall(fs.SetText, fs, "...")
    return 1, "..."
end

-- ---------------------------------------------------------------------------
-- Expanded map: world-map art zoomed around the player and the current goal
-- (same C_Map projection contract as SunkenUI's map overview).
-- ---------------------------------------------------------------------------

local function cmap()
    local m = _G.C_Map
    if type(m) == "table" then return m end
end

local function mapInfo(mapID)
    local m = cmap()
    if not m or type(m.GetMapInfo) ~= "function" or type(mapID) ~= "number" then return nil end
    local ok, info = pcall(m.GetMapInfo, mapID)
    if ok and type(info) == "table" then return info end
end

local function mapAncestors(mapID)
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
    local chain = mapAncestors(mapID)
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
    if worldType == nil and #chain >= 3 then return chain[#chain - 1] end
    return found or chain[1]
end

local function topOf(mapID)
    local chain = mapAncestors(mapID)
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

-- Zone 0-100 percent -> top-level map 0-1 fraction (direct rect, else composed
-- through the zone's continent rect).
local function projectOnTop(mapID, xPct, yPct, top)
    if top == nil or mapID == nil or type(xPct) ~= "number" or type(yPct) ~= "number" then
        return nil
    end
    if topOf(mapID) ~= top then return nil end
    local fx, fy = xPct / 100, yPct / 100
    local minX, maxX, minY, maxY = rectOnContinent(mapID, top)
    if minX then return minX + fx * (maxX - minX), minY + fy * (maxY - minY) end
    local cont = continentOf(mapID)
    local zMinX, zMaxX, zMinY, zMaxY, cMinX, cMaxX, cMinY, cMaxY
    if cont then
        zMinX, zMaxX, zMinY, zMaxY = rectOnContinent(mapID, cont)
        cMinX, cMaxX, cMinY, cMaxY = rectOnContinent(cont, top)
    end
    if zMinX and cMinX then
        local cfx = zMinX + fx * (zMaxX - zMinX)
        local cfy = zMinY + fy * (zMaxY - zMinY)
        return cMinX + cfx * (cMaxX - cMinX), cMinY + cfy * (cMaxY - cMinY)
    end
    return fx, fy
end

local function circleMask(parent, tex)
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
            if okA == true then return true end
        end
    end
    if tex.SetMask then
        local okS = pcall(tex.SetMask, tex, "Interface\\CharacterFrame\\TempPortraitAlphaMask")
        if okS == true then return true end
    end
    return false
end

local function ensureMapArea()
    if mapArea then return mapArea end
    -- Rounded inset behind the map art: an accent hairline plate (sublevel 0)
    -- under a dark 7px rounded glass plate (sublevel 1).
    if not glass.inset then
        local inset = CreateFrame("Frame", nil, frame)
        inset:SetSize(MAP_W + 6, MAP_H + 6)
        glass.inset = inset
        glass.insetSlices, glass.insetBorderSlices = {}, {}
        glass.insetGet = sliceGetter(inset, glass.insetSlices, "BACKGROUND", 1, nil, "mapInset")
        glass.borderGet = sliceGetter(inset, glass.insetBorderSlices, "BACKGROUND", 0, nil, "mapBorder")
        inset:Hide()
    end
    local m = CreateFrame("Frame", nil, frame)
    m:SetSize(MAP_W, MAP_H)
    mapBg = m:CreateTexture(nil, "BACKGROUND")
    mapBg:SetAllPoints(m)
    mapBg:SetColorTexture(0.02, 0.02, 0.025, 0.55)
    mapTilePool = {}
    local function dot(size, sublevel)
        local tex = m:CreateTexture(nil, "OVERLAY", nil, sublevel)
        tex:SetSize(size, size)
        tex:SetColorTexture(0.02, 0.03, 0.05, 0.95)
        circleMask(m, tex)
        tex:Hide()
        return tex
    end
    -- Soft glow discs sit below the crisp dots (sublevel 1 vs 2..5).
    glass.playerGlow = dot(22, 1)
    glass.playerGlow:SetColorTexture(1, 1, 1, 0.14)
    glass.goalHalo = dot(26, 1)
    glass.goalHalo:SetColorTexture(0.22, 0.85, 0.97, 0.30)
    goalOuter = dot(15, 2)
    goalInner = dot(11, 3)
    playerOuter = dot(13, 4)
    playerInner = dot(9, 5)
    mapArea = m
    return mapArea
end

-- Draw the art layer tiles clipped to the view (texcoord crop, no clipping
-- frame needed) and return the plotted art rect { left, top, w, h }.
local function renderTiles(top, zoom, panX, panY)
    local layer, textures, cols, rows = mapView.layer, mapView.textures, mapView.cols, mapView.rows
    local used = 0
    local art = nil
    if layer then
        local lw, lh, tw, th = layer.layerWidth, layer.layerHeight, layer.tileWidth, layer.tileHeight
        local scale = math.min(MAP_W / lw, MAP_H / lh) * zoom
        local artW, artH = lw * scale, lh * scale
        local left = MAP_W / 2 - panX * artW
        local topPx = MAP_H / 2 - panY * artH
        art = { left = left, top = topPx, w = artW, h = artH }
        for row = 1, rows do
            for col = 1, cols do
                local i = (row - 1) * cols + col
                local x = (col - 1) * tw
                local y = (row - 1) * th
                local w = math.min(tw, lw - x)
                local h = math.min(th, lh - y)
                local tileLeft, tileTop = left + x * scale, topPx + y * scale
                local cl = math.max(0, tileLeft)
                local ct = math.max(0, tileTop)
                local cr = math.min(MAP_W, tileLeft + w * scale)
                local cb = math.min(MAP_H, tileTop + h * scale)
                if cr > cl and cb > ct then
                    used = used + 1
                    local tex = mapTilePool[used]
                    if not tex then
                        tex = mapArea:CreateTexture(nil, "ARTWORK")
                        mapTilePool[used] = tex
                    end
                    pcall(tex.ClearAllPoints, tex)
                    pcall(tex.SetPoint, tex, "TOPLEFT", mapArea, "TOPLEFT", cl, -ct)
                    pcall(tex.SetSize, tex, cr - cl, cb - ct)
                    if tex.SetTexCoord then
                        pcall(tex.SetTexCoord, tex, (cl - tileLeft) / (scale * tw), (cr - tileLeft) / (scale * tw),
                            (ct - tileTop) / (scale * th), (cb - tileTop) / (scale * th))
                    end
                    local okSet, res = pcall(tex.SetTexture, tex, textures[i])
                    if not okSet or res == false then tex:Hide() else tex:Show() end
                end
            end
        end
    end
    for i = used + 1, #mapTilePool do
        local tex = mapTilePool[i]
        if tex and tex.Hide then tex:Hide() end
    end
    return art
end

local function placeDot(outer, inner, fx, fy, r, g, b, glow)
    if not (outer and inner) then return end
    if not fx or not fy then
        outer:Hide()
        inner:Hide()
        if glow then glow:Hide() end
        return
    end
    local ax, ay
    if mapView.art then
        ax = mapView.art.left + fx * mapView.art.w
        ay = mapView.art.top + fy * mapView.art.h
    else
        ax, ay = fx * MAP_W, fy * MAP_H
    end
    if ax < -10 or ax > MAP_W + 10 or ay < -10 or ay > MAP_H + 10 then
        outer:Hide()
        inner:Hide()
        if glow then glow:Hide() end
        return
    end
    if glow then
        glow:SetPoint("CENTER", mapArea, "TOPLEFT", ax, -ay)
        glow:Show()
    end
    outer:SetPoint("CENTER", mapArea, "TOPLEFT", ax, -ay)
    outer:Show()
    inner:SetPoint("CENTER", mapArea, "TOPLEFT", ax, -ay)
    inner:SetColorTexture(r, g, b, 1)
    inner:Show()
end

-- Fit the view to the player and the goal (same top-level map), then place
-- both dots. The view is recomputed only when the goal changes or the player
-- leaves the inner view, so the map does not pan every tick.
local function drawHudMap(model, accR, accG, accB)
    ensureMapArea()
    local goalMap, gxPct, gyPct = model.map, model.x, model.y
    local spot = safePlayerSpot()
    local top = goalMap and topOf(goalMap) or nil
    if not top and spot then top = topOf(spot.z) end
    local gx, gy = projectOnTop(goalMap, gxPct, gyPct, top)
    local px, py
    if spot then px, py = projectOnTop(spot.z, spot.x, spot.y, top) end

    local key = tostring(top) .. ":" .. tostring(goalMap) .. ":" .. string.format("%.4f:%.4f",
        type(gxPct) == "number" and gxPct or 0, type(gyPct) == "number" and gyPct or 0)
    if mapView.key ~= key then
        mapView.key = key
        mapView.stale = true
    end
    if not mapView.stale and mapView.art and px and py then
        local mx = mapView.art.left + px * mapView.art.w
        local my = mapView.art.top + py * mapView.art.h
        if mx < 14 or mx > MAP_W - 14 or my < 14 or my > MAP_H - 14 then
            mapView.stale = true
        end
    end
    if mapView.stale then
        mapView.top = top
        mapView.layer, mapView.textures, mapView.cols, mapView.rows = artLayer(top)
        mapView.cols, mapView.rows = mapView.cols or 0, mapView.rows or 0
        local lw = mapView.layer and mapView.layer.layerWidth or MAP_W
        local lh = mapView.layer and mapView.layer.layerHeight or MAP_H
        local scale0 = mapView.layer and math.min(MAP_W / lw, MAP_H / lh) or 1
        local baseW, baseH = lw * scale0, lh * scale0
        local zoom, panX, panY = 1, 0.5, 0.5
        if gx and gy and px and py then
            local spanX = math.max(math.abs(gx - px), MAP_MIN_SPAN)
            local spanY = math.max(math.abs(gy - py), MAP_MIN_SPAN)
            zoom = math.min((MAP_W * MAP_MARGIN) / (baseW * spanX), (MAP_H * MAP_MARGIN) / (baseH * spanY))
            if zoom < 1 then zoom = 1 elseif zoom > MAP_MAX_ZOOM then zoom = MAP_MAX_ZOOM end
            panX, panY = (gx + px) / 2, (gy + py) / 2
        elseif gx and gy then
            zoom, panX, panY = MAP_DEFAULT_ZOOM, gx, gy
        else
            zoom, panX, panY = 1, 0.5, 0.5
        end
        local aw, ah = baseW * zoom, baseH * zoom
        if aw > MAP_W then
            local hx = (MAP_W / 2) / aw
            if panX < hx then panX = hx elseif panX > 1 - hx then panX = 1 - hx end
        else
            panX = 0.5
        end
        if ah > MAP_H then
            local hy = (MAP_H / 2) / ah
            if panY < hy then panY = hy elseif panY > 1 - hy then panY = 1 - hy end
        else
            panY = 0.5
        end
        mapView.zoom, mapView.panX, mapView.panY = zoom, panX, panY
        mapView.art = renderTiles(top, zoom, panX, panY)
        mapView.stale = false
    end
    if glass.goalHalo then
        glass.goalHalo:SetColorTexture(accR, accG, accB, pulseOn and 0.62 or 0.28)
    end
    if glass.playerGlow then glass.playerGlow:SetColorTexture(1, 1, 1, 0.14) end
    placeDot(goalOuter, goalInner, gx, gy, accR, accG, accB, glass.goalHalo)
    placeDot(playerOuter, playerInner, px, py, 1, 1, 1, glass.playerGlow)
end

-- ---------------------------------------------------------------------------
-- Frame
-- ---------------------------------------------------------------------------

local function showHudTip(btn, text)
    if not GameTooltip then return end
    pcall(function()
        GameTooltip:SetOwner(btn, "ANCHOR_TOP")
        GameTooltip:SetText(text, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
end

-- EUI keep key for our custom rounded plate textures: EUI's Restrip fades
-- direct textures on skinned buttons it was not told to keep.
local function attachPlate(btn, role)
    btn._qrPlateSlices = {}
    local get = sliceGetter(btn, btn._qrPlateSlices, "BACKGROUND", 2, "qrPlate", role or "iconPlate")
    btn.qrPlate = get(1)
    btn._qrPlate = btn.qrPlate
    btn._qrPlateGet = get
    local skin = skinTable()
    if skin and type(skin.Button) == "function" then
        pcall(skin.Button, skin, btn, { "qrPlate" })
    end
    return get
end

-- Panel button click: resolve the panel facade at click time (SunkenUI is
-- loaded after the HUD in the TOC, and tests/lazy builds may install it late).
-- SunkenUI.Toggle is the real open/close state machine; when a partial build
-- lacks it, use IsOpen/Close/Open and never reopen an already-open panel.
-- Missing APIs are a silent no-op, matching the old guarded click.
local function togglePanel()
    local ui = ns.SunkenUI
    if type(ui) == "table" then
        if type(ui.Toggle) == "function" then
            pcall(ui.Toggle)
            return
        end
        local open, knowsOpen
        if type(ui.IsOpen) == "function" then
            local ok, value = pcall(ui.IsOpen)
            if ok then
                open, knowsOpen = value == true, true
            end
        end
        if knowsOpen and open then
            if type(ui.Close) == "function" then pcall(ui.Close) end
            return
        end
        if type(ui.Open) == "function" then
            pcall(ui.Open)
            return
        end
    end
    local st = ns.SunkenTemple
    if type(st) == "table" and type(st.Open) == "function" then pcall(st.Open) end
end

-- Small icon button in Nightglass style: 20px rounded glass tile (corner 6,
-- white 0.055 idle, accent-tinted on hover/active) with a white EUI
-- micromenu icon at 14px.
local function createIconButton(parent, qr, texPath, tip, onClick)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(20, 20)
    btn.qrText = qr
    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(14, 14)
    icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
    local ok, res
    if icon.SetTexture then ok, res = pcall(icon.SetTexture, icon, texPath) end
    if ok and res ~= false then
        btn.icon = icon
    else
        -- EUI icon files absent: short text fallback instead of a blank box.
        icon:Hide()
        local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("CENTER", btn, "CENTER", 0, 0)
        fs:SetText(qr)
        btn.fallbackText = fs
    end
    attachPlate(btn, "iconPlate")
    pcall(btn.SetScript, btn, "OnEnter", function()
        hoverBtn = btn
        showHudTip(btn, tip)
        if refresh then pcall(refresh) end
    end)
    pcall(btn.SetScript, btn, "OnLeave", function()
        if hoverBtn == btn then hoverBtn = nil end
        if GameTooltip and type(GameTooltip.IsOwned) == "function" then
            local owned = false
            pcall(function() owned = GameTooltip:IsOwned(btn) end)
            if owned then pcall(GameTooltip.Hide, GameTooltip) end
        end
        if refresh then pcall(refresh) end
    end)
    pcall(btn.SetScript, btn, "OnClick", onClick)
    return btn
end

local function paintIconButton(btn, active, r, g, b)
    if not btn then return end
    if btn._qrPlateGet then
        if active or hoverBtn == btn then
            paintRound(btn, btn._qrPlateGet, btn._qrPlateSlices, 0, 0, 20, 20, 6,
                0.055 + r * 0.22, 0.055 + g * 0.22, 0.06 + b * 0.22, 0.80)
        else
            paintRound(btn, btn._qrPlateGet, btn._qrPlateSlices, 0, 0, 20, 20, 6,
                1, 1, 1, 0.055)
        end
    end
    if btn.icon then
        pcall(btn.icon.SetVertexColor, btn.icon, 1, 1, 1, 1)
    elseif btn.fallbackText then
        pcall(btn.fallbackText.SetTextColor, btn.fallbackText, r, g, b, 1)
    end
end

-- ---------------------------------------------------------------------------
-- Secure quest-NPC marker (/tm)
-- ---------------------------------------------------------------------------
-- /tm is a secure slash command, so the Mark button is a
-- SecureActionButtonTemplate macro button. It is designed to find an
-- UNSELECTED quest NPC without ever marking an unrelated unit (exact-name
-- targeting in the live 1.60.1.71619 client is NOT yet verified; see the
-- live-limitation note below):
--
--   <cleartarget> [nocombat]
--   <target exact> [nocombat] <exact target name>
--   <tm> [@target,exists,nocombat] !1
--
-- Slash commands come ONLY from Blizzard's localized globals
-- (SLASH_CLEARTARGET1, SLASH_TARGET_EXACT1, SLASH_TARGET_MARKER1; verified
-- names in the cached FrameXML strings). If any is missing or not a valid
-- slash token the button hides instead of falling back to an unverified
-- English command.
--
-- /cleartarget first guarantees that a failed /targetexact leaves no target
-- for /tm to mark; a no-match click therefore clears the player's target and
-- marks nothing (disclosed in the tooltip). There is no @target fallback and
-- no nameplate token snapshotted earlier: a nameplate token can be reused
-- between refresh and click, so it cannot prove which unit gets marked.
-- Clicking changes the player's target, and /targetexact cannot distinguish
-- units sharing the same exact name (the game picks one; the tooltip does not
-- claim which). The [nocombat] guards make a click in combat a no-op because
-- targeting in combat and conditional support there are not safe to assume.
-- Secure state and the protected HUD frame are never mutated in combat: all
-- layout is skipped and queued for PLAYER_REGEN_ENABLED.
--
-- The NPC name is dynamic plan data. It is secret-guarded first, trimmed, and
-- parsed safely: a single trailing " <Title>" suffix is display-only and the
-- macro targets the base unit name (e.g. "Thrall <Warchief>" -> "Thrall");
-- malformed angle brackets or any other unsupported character are rejected.
-- The target name is validated byte by byte against a strict allowlist (ASCII
-- letters/digits, spaces and ' . - , ( ), plus UTF-8 bytes), capped at
-- NPC_TARGET_MAX bytes; the whole macro must fit MACRO_MAX. Rejected,
-- placeholder ("Quest stop" etc.), secret or untrusted names hide the button
-- and clear macrotext instead of injecting untrusted text.
--
-- Live limitation (not verified by unit tests or wowlua): exact-name targeting
-- via C_Macro.RunMacroText / /targetexact in the actual 1.60.1.71619 client
-- must be checked by a player in game.
local NPC_TARGET_MAX = 128
local NPC_DISPLAY_MAX = 160
local SLASH_TOKEN_MAX = 64
local MACRO_MAX = 255 -- conservative Classic macro length cap

-- Validates a localized slash alias: "/" then ASCII word chars or valid UTF-8
-- bytes only. Rejects whitespace, newlines, brackets, macro metacharacters
-- and malformed UTF-8 sequences.
local function slashCommand(value)
    if isSecretValue(value) then return nil end
    if type(value) ~= "string" then return nil end
    local n = #value
    if n < 2 or n > SLASH_TOKEN_MAX or value:sub(1, 1) ~= "/" then return nil end
    local i = 2
    while i <= n do
        local b = value:byte(i)
        if (b >= 48 and b <= 57) or (b >= 65 and b <= 90) or (b >= 97 and b <= 122)
            or b == 95 then
            i = i + 1
        elseif b >= 0xC2 and b <= 0xDF then
            local b2 = value:byte(i + 1)
            if not b2 or b2 < 0x80 or b2 > 0xBF then return nil end
            i = i + 2
        elseif b >= 0xE0 and b <= 0xEF then
            local b2, b3 = value:byte(i + 1), value:byte(i + 2)
            if not b2 or not b3 or b3 < 0x80 or b3 > 0xBF then return nil end
            if b == 0xE0 then
                if b2 < 0xA0 or b2 > 0xBF then return nil end
            elseif b == 0xED then
                if b2 < 0x80 or b2 > 0x9F then return nil end
            elseif b2 < 0x80 or b2 > 0xBF then
                return nil
            end
            i = i + 3
        elseif b >= 0xF0 and b <= 0xF4 then
            local b2, b3, b4 =
                value:byte(i + 1), value:byte(i + 2), value:byte(i + 3)
            if not b2 or not b3 or not b4 or b3 < 0x80 or b3 > 0xBF
                or b4 < 0x80 or b4 > 0xBF then return nil end
            if b == 0xF0 then
                if b2 < 0x90 or b2 > 0xBF then return nil end
            elseif b == 0xF4 then
                if b2 < 0x80 or b2 > 0x8F then return nil end
            elseif b2 < 0x80 or b2 > 0xBF then
                return nil
            end
            i = i + 4
        else
            return nil
        end
    end
    return value
end

local function targetMarkerCmd()
    return slashCommand(SLASH_TARGET_MARKER1)
end

local function clearTargetCmd()
    return slashCommand(SLASH_CLEARTARGET1)
end

local function targetExactCmd()
    return slashCommand(SLASH_TARGET_EXACT1)
end

local PLACEHOLDER_NPC_NAMES = {
    ["stop"] = true,
    ["quest stop"] = true,
    ["quest giver"] = true,
    ["questgiver"] = true,
    ["unknown"] = true,
}

local function allowedNameByte(b)
    return (b >= 48 and b <= 57)   -- 0-9
        or (b >= 65 and b <= 90)  -- A-Z
        or (b >= 97 and b <= 122) -- a-z
        or b == 32                -- space
        or b == 39                -- '
        or b == 45                -- -
        or b == 46                -- .
        or b == 44                -- ,
        or b == 40 or b == 41     -- ( )
        or b >= 128               -- UTF-8 bytes
end

-- Validates the exact unit name that goes into macrotext.
local function sanitizeTargetName(name)
    if #name == 0 or #name > NPC_TARGET_MAX then return nil end
    if name:find("  ", 1, true) then return nil end
    for i = 1, #name do
        if not allowedNameByte(name:byte(i)) then return nil end
    end
    if PLACEHOLDER_NPC_NAMES[name:lower()] then return nil end
    return name
end

-- Parses plan-supplied NPC text into (display name, target unit name).
-- display keeps the original "Name <Title>" text for UI; target strips ONE
-- well-formed trailing <title> suffix. Anything malformed returns nil.
local function parseNpcMarkerName(raw)
    if isSecretValue(raw) then return nil end
    if type(raw) ~= "string" then return nil end
    local display = raw:gsub("^ +", "")
    display = display:gsub(" +$", "")
    if #display == 0 or #display > NPC_DISPLAY_MAX then return nil end
    if display:find("  ", 1, true) then return nil end
    for i = 1, #display do
        local b = display:byte(i)
        if b < 32 or b == 127 then return nil end
    end
    local target = display
    if display:find("[<>]") then
        local base, angle = display:match("^([^<>]-) +(<[^<>]+>)$")
        if not base or base == "" or base:find("  ", 1, true) then return nil end
        local inner = angle:sub(2, -2)
        if inner == "" or inner:find("^ +") or inner:find(" +$") then return nil end
        target = base
    end
    target = sanitizeTargetName(target)
    if not target then return nil end
    return display, target
end

local function buildMarkMacros(name)
    local clear = clearTargetCmd()
    local exact = targetExactCmd()
    local tm = targetMarkerCmd()
    if not (clear and exact and tm) then return nil, nil, "slash" end
    local prefix = clear .. " [nocombat]\n" .. exact .. " [nocombat] " .. name .. "\n"
    local macro1 = prefix .. tm .. " [@target,exists,nocombat] !1"
    local macro2 = prefix .. tm .. " [@target,exists,nocombat] 0"
    if #macro1 > MACRO_MAX or #macro2 > MACRO_MAX then return nil, nil, "length" end
    return macro1, macro2
end

local function markTip(display, target)
    local shown = esc(display)
    local targetText = esc(target)
    local selectText = display ~= target
        and (targetText .. " (base name; the <title> suffix is not targeted)")
        or targetText
    return "Locate and Star-tag " .. shown
        .. "\nLeft-click selects " .. selectText
        .. " (this changes your target), then marks it with a Star."
        .. "\nRight-click selects it and clears its Star."
        .. "\nIf no unit has that exact name, your target is cleared and nothing is marked."
        .. "\nIf several units share the exact name, the addon cannot tell them apart;"
        .. " the game selects one."
        .. "\nUnavailable in combat (a click does nothing)."
end

local function unitNameIs(unit, npc)
    if type(unit) ~= "string" or unit == "" or type(npc) ~= "string" or npc == "" then return false end
    if isSecretValue(unit) then return false end
    if type(UnitExists) ~= "function" or type(UnitName) ~= "function" then return false end
    local okE, exists = pcall(UnitExists, unit)
    if not okE or not exists then return false end
    local okN, name = pcall(UnitName, unit)
    if not okN or type(name) ~= "string" then return false end
    if isSecretValue(name) then return false end
    return name == npc or name:lower() == npc:lower()
end

local function nameplateUnit(plate)
    if type(plate) ~= "table" then return nil end
    local keys = { "unitToken", "namePlateUnitToken", "unit" }
    for i = 1, #keys do
        local unit = plate[keys[i]]
        if type(unit) == "string" and unit ~= "" and not isSecretValue(unit) then return unit end
    end
    if type(plate.GetUnit) == "function" then
        local ok, unit = pcall(plate.GetUnit, plate)
        if ok and type(unit) == "string" and unit ~= "" and not isSecretValue(unit) then
            return unit
        end
    end
    return nil
end

-- Read-only highlight lookup: used only to paint the button's active state,
-- never to build macrotext (nameplate tokens can be reused between refresh
-- and click, so they are not safe as a marking target).
local function npcHasStar(npc)
    if type(npc) ~= "string" or npc == "" then return false end
    if type(GetRaidTargetIndex) ~= "function" then return false end
    local function starred(unit)
        if not unitNameIs(unit, npc) then return false end
        local ok, idx = pcall(GetRaidTargetIndex, unit)
        if not ok then return false end
        return readableNumber(idx) == 1
    end
    if starred("target") or starred("mouseover") then return true end
    local NP = C_NamePlate
    if type(NP) == "table" and type(NP.GetNamePlates) == "function" then
        local ok, plates = pcall(NP.GetNamePlates)
        if ok and type(plates) == "table" then
            for _, plate in ipairs(plates) do
                if starred(nameplateUnit(plate)) then return true end
            end
        end
    end
    return false
end

local function applyMarkButton(btn)
    if not btn then return false end
    if combatLocked() then
        btn._qrPending = true
        return false
    end
    local usable = btn._qrUsable == true
    local want1 = usable and btn._qrWantMacro1 or ""
    local want2 = usable and btn._qrWantMacro2 or ""
    if type(btn.SetAttribute) == "function" then
        if btn._qrTypeApplied ~= true then
            local okT = pcall(btn.SetAttribute, btn, "type", "macro")
            pcall(btn.SetAttribute, btn, "useOnKeyDown", true)
            if okT then btn._qrTypeApplied = true end
        end
        if btn._qrMacro1 ~= want1 then
            if pcall(btn.SetAttribute, btn, "macrotext1", want1) then btn._qrMacro1 = want1 end
        end
        if btn._qrMacro2 ~= want2 then
            if pcall(btn.SetAttribute, btn, "macrotext2", want2) then btn._qrMacro2 = want2 end
        end
    end
    if usable then
        if type(btn.Show) == "function" then btn:Show() end
    elseif type(btn.Hide) == "function" then
        btn:Hide()
    end
    btn._qrPending = false
    return true
end

-- Computes the wanted Mark state (plain Lua fields + tooltip only). Safe to
-- call in combat: applyMarkButton is what guards widget/protected mutations.
local function updateMarkWant(btn, npc)
    if not btn then return nil end
    local display, name = parseNpcMarkerName(npc)
    local macro1, macro2, reason
    if name then macro1, macro2, reason = buildMarkMacros(name) end
    if name and macro1 then
        btn._qrUsable = true
        btn._qrWantName = name
        btn._qrWantDisplay = display
        btn._qrWantMacro1, btn._qrWantMacro2 = macro1, macro2
        btn._qrWantTip = markTip(display, name)
    else
        btn._qrUsable = false
        btn._qrWantName = nil
        btn._qrWantDisplay = nil
        btn._qrWantMacro1, btn._qrWantMacro2 = "", ""
        if name and reason == "slash" then
            btn._qrWantTip = "Mark unavailable: required slash command missing or invalid"
        elseif name and reason == "length" then
            btn._qrWantTip = "Mark unavailable: macro length limit exceeded"
        else
            btn._qrWantTip = "No valid quest NPC name to mark"
        end
    end
    btn.tipText = btn._qrWantTip -- plain string: safe to update in combat
    return name
end

local function markButtonTarget(btn, npc)
    local name = updateMarkWant(btn, npc)
    applyMarkButton(btn)
    if btn and btn._qrUsable and name then return npcHasStar(name) end
    return false
end

local function createMarkButton(parent)
    local btn = CreateFrame("Button", nil, parent, "SecureActionButtonTemplate")
    btn:SetSize(20, 20)
    btn.qrText = "Mark"
    if btn.RegisterForClicks then pcall(btn.RegisterForClicks, btn, "AnyDown") end
    btn._qrMacro1, btn._qrMacro2 = "", ""
    btn._qrWantMacro1, btn._qrWantMacro2 = "", ""
    btn._qrUsable = false
    btn._qrTypeApplied = false
    if btn.SetAttribute and not combatLocked() then
        pcall(btn.SetAttribute, btn, "useOnKeyDown", true)
        pcall(btn.SetAttribute, btn, "type", "macro")
        pcall(btn.SetAttribute, btn, "macrotext1", "")
        pcall(btn.SetAttribute, btn, "macrotext2", "")
        btn._qrTypeApplied = true
    else
        btn._qrPending = true
    end
    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(14, 14)
    icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
    -- Always assign the sheet first: SetRaidTargetIconTexture only picks the
    -- symbol's texcoord cell, it does not assign the texture (calling it on an
    -- untextured region left the button blank in game).
    pcall(icon.SetTexture, icon, MARKER_ICON_SHEET)
    if type(SetRaidTargetIconTexture) == "function" then
        pcall(SetRaidTargetIconTexture, icon, 1)
    end
    -- Explicit Star cell: the API index has SetRaidTargetIconTexture but the
    -- emulator stub only records the index, so without this the golden showed
    -- the whole sheet. The Forever client's sheet is a 4 x 4 grid (4 columns x
    -- 4 rows): Blizzard's TargetFrame.lua calls SetSpriteSheetCell(index, 4, 4)
    -- and EllesmereUI/EUI_MacroFactory.lua uses cell (0.25 x 0.25) with Star
    -- at {0, 0.25, 0, 0.25}. (0, 0.125, 0, 1) showed a vertically padded strip.
    if icon.SetTexCoord then pcall(icon.SetTexCoord, icon, 0, 0.25, 0, 0.25) end
    btn.icon = icon
    attachPlate(btn, "iconPlate")
    btn.tipText = "No valid quest NPC name to mark"
    pcall(btn.SetScript, btn, "OnEnter", function()
        hoverBtn = btn
        showHudTip(btn, btn.tipText)
        if refresh then pcall(refresh) end
    end)
    pcall(btn.SetScript, btn, "OnLeave", function()
        if hoverBtn == btn then hoverBtn = nil end
        if GameTooltip and type(GameTooltip.IsOwned) == "function" then
            local owned = false
            pcall(function() owned = GameTooltip:IsOwned(btn) end)
            if owned then pcall(GameTooltip.Hide, GameTooltip) end
        end
        if refresh then pcall(refresh) end
    end)
    return btn
end

local function ensureFrame()
    if frame then return frame end
    if combatLocked() then
        -- Frame creation is protected while combat lockdown is active; build
        -- it on PLAYER_REGEN_ENABLED instead.
        pendingRefresh = true
        return nil
    end
    local f = CreateFrame("Frame", "DungeonPreflightHudFrame", UIParent)
    f:SetSize(HUD_W, 70)
    pcall(f.SetFrameStrata, f, "MEDIUM")
    pcall(f.SetClampedToScreen, f, true)
    pcall(f.SetMovable, f, true)
    pcall(f.EnableMouse, f, true)

    -- Rounded 9px glass card (up to 9 pooled slices, resized on every refresh
    -- so they follow the frame height as the map expands), plus the 3px accent
    -- left rail clipped to the same rounded corners (3 pooled slices: top
    -- corner, middle strip, bottom corner). editEdge below keeps the blue
    -- unlock wash as before.
    glass.bg = {}
    glass.bgGet = sliceGetter(f, glass.bg, "BACKGROUND", nil, nil, "hudBg")
    glass.rail = {}
    glass.railGet = sliceGetter(f, glass.rail, "ARTWORK", nil, nil, "accentRail")

    -- 1px accent header line (EUI tracker "Below Header") plus the 2px step
    -- progress track directly beneath it.
    headerLine = f:CreateTexture(nil, "BORDER")
    headerLine:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(HEADER_H - 1))
    headerLine:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -(HEADER_H - 1))
    headerLine:SetHeight(1)
    progressTrack = f:CreateTexture(nil, "BORDER")
    progressTrack.qrSurface = "progressTrack"
    progressTrack:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -HEADER_H)
    progressTrack:SetWidth(HUD_W)
    progressTrack:SetHeight(2)
    progressTrack:SetColorTexture(1, 1, 1, 0.055)
    progressFill = f:CreateTexture(nil, "BORDER")
    progressFill.qrSurface = "progressFill"
    progressFill:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -HEADER_H)
    progressFill:SetHeight(2)
    progressFill:Hide()

    headFs = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    headFs:SetJustifyH("LEFT")
    applyFont(headFs, HEADER_FONT, true, "semibold", 0.7)

    -- ETA chip: a small rounded 9px dark glass pill behind the ETA string.
    glass.chip = CreateFrame("Frame", nil, f)
    glass.chip:SetSize(60, 18)
    glass.chip:Hide()
    glass.etaChip = {}
    glass.chipGet = sliceGetter(glass.chip, glass.etaChip, "BACKGROUND", nil, nil, "etaChip")

    etaFs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    etaFs:SetJustifyH("CENTER")
    applyFont(etaFs, ETA_FONT, false, "semibold", 0.2)

    titleFs = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    titleFs:SetJustifyH("LEFT")
    applyFont(titleFs, TITLE_FONT, true, "semibold", 0)
    if titleFs.SetNonSpaceWrap then pcall(titleFs.SetNonSpaceWrap, titleFs, true) end

    firstFs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    firstFs:SetJustifyH("LEFT")
    applyFont(firstFs, OBJ_FONT, false, "regular", 0)
    if firstFs.SetNonSpaceWrap then pcall(firstFs.SetNonSpaceWrap, firstFs, true) end

    detailFs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detailFs:SetJustifyH("LEFT")
    applyFont(detailFs, OBJ_FONT, false, "regular", 0)
    if detailFs.SetNonSpaceWrap then pcall(detailFs.SetNonSpaceWrap, detailFs, true) end

    -- Header buttons (EUI micromenu icons): the map toggle expands the HUD
    -- with the zoomed route map; the second button toggles the main panel.
    panelBtn = createIconButton(f, "Panel", ICON_PANEL, "Toggle the Dungeon Preflight panel", togglePanel)
    mapBtn = createIconButton(f, "Map", ICON_MAP, "Toggle the route map", function()
        mapExpanded = not mapExpanded
        if refresh then pcall(refresh) end
    end)
    markBtn = createMarkButton(f)
    markBtn:Hide()

    -- Blue wash shown only while the HUD can be dragged (Edit Mode or EUI
    -- Unlock Mode), drawn under the OVERLAY text.
    editEdge = f:CreateTexture(nil, "ARTWORK")
    editEdge:SetAllPoints(f)
    editEdge:SetColorTexture(0.2, 0.6, 1, 0.30)
    editEdge:Hide()

    pcall(f.RegisterForDrag, f, "LeftButton")
    pcall(f.SetScript, f, "OnDragStart", function(self)
        if combatLocked() then return end
        if interactive() then
            dragging = true
            self:StartMoving()
        end
    end)
    pcall(f.SetScript, f, "OnDragStop", function(self)
        if combatLocked() then return end
        self:StopMovingOrSizing()
        if dragging then
            dragging = false
            local cx, cy = self:GetCenter()
            local px, py = UIParent:GetCenter()
            if type(cx) == "number" and type(cy) == "number"
                and type(px) == "number" and type(py) == "number" then
                local db = DungeonPreflightDB
                if type(db) == "table" then
                    local _, h = frameSize()
                    db.hudPos = { "TOP", "TOP", cx - px, (cy - py) + h / 2 - parentHalfHeight() }
                end
            end
            place()
        end
    end)
    pcall(f.SetScript, f, "OnHide", function()
        dragging = false
        mapView.key = nil
        mapView.stale = true
        if ticker then
            pcall(ticker.Cancel, ticker)
            ticker = nil
        end
    end)

    frame = f
    place()
    if not registered then pcall(registerEUI) end
    return frame
end

local function stopTicker()
    if ticker then
        pcall(ticker.Cancel, ticker)
        ticker = nil
    end
end

local function startTicker()
    if ticker then return end
    if not (C_Timer and type(C_Timer.NewTicker) == "function") then return end
    local ok, t = pcall(C_Timer.NewTicker, 1, function()
        if combatLocked() then
            -- Keep ETA/step text refreshing in combat, but do not pulse the
            -- protected goal halo texture (text-only combat path in refresh).
            pendingRefresh = true
            if refresh then pcall(refresh) end
            return
        end
        if frame and type(frame.IsShown) == "function" and frame:IsShown() then
            pulseOn = not pulseOn
            if glass.goalHalo and glass.goalHalo:IsShown() then
                local r, g, b = accent()
                glass.goalHalo:SetColorTexture(r, g, b, pulseOn and 0.62 or 0.28)
            end
            if refresh then pcall(refresh) end
        else
            stopTicker()
        end
    end)
    if ok and t then ticker = t end
end

local function paintFs(fs, text, r, g, b, a)
    if not fs then return end
    pcall(fs.SetText, fs, text)
    pcall(fs.SetTextColor, fs, r, g, b, a or 1)
end

-- Objective lines in the tracker's idiom: each action on its own "- " line,
-- indented OBJECTIVE_INDENT, white, capped at maxLines display lines.
-- skip = number of leading entries already consumed by the first line.
local function buildDetail(actions, width, maxLines, skip)
    if type(actions) ~= "table" or #actions == 0 then return "", 0 end
    local out, used = {}, 0
    for i, raw in ipairs(actions) do
        if (not skip or i > skip) and type(raw) == "string" and raw ~= "" then
            local room = maxLines - used
            if room <= 0 then break end
            local text = "- " .. raw:gsub("^%l", string.upper)
            local lines, cut = clampText(detailFs, esc(text), width, OBJ_FONT, room)
            out[#out + 1] = cut
            used = used + lines
        end
    end
    if #out == 0 then return "", 0 end
    return table.concat(out, "\n"), used
end

-- The first objective gets its own brighter FontString (firstFs): when the
-- panel is closed the HUD alone must say what to do next. Returns its text,
-- display line count and the ipairs index of the action consumed (0 if none).
local function buildFirstObjective(actions, width, maxLines)
    if type(actions) ~= "table" then return "", 0, 0 end
    for i, raw in ipairs(actions) do
        if type(raw) == "string" and raw ~= "" then
            local text = "- " .. raw:gsub("^%l", string.upper)
            local lines, cut = clampText(firstFs, esc(text), width, OBJ_FONT, maxLines)
            return cut, lines, i
        end
    end
    return "", 0, 0
end

-- Shared view model text for normal layout and the combat text-only refresh.
-- Returns header, etaText, etaLive, titleText, actions.
local function viewFor(model, placeable)
    if model then
        local header, titleText, actions
        if model.planning then
            header = "DUNGEONPREFLIGHT"
            titleText = "Planning route..."
            actions = nil
        else
            if model.active then
                header = string.format("STEP %d/%d", model.index, model.total)
            else
                header = string.format("NEXT %d/%d", model.index, model.total)
            end
            titleText = stepTitle(model)
            actions = model.actions
        end
        local etaText, etaLive = pathlabEta(model)
        return header, etaText, etaLive, titleText, actions
    end
    if placeable then
        return "DUNGEONPREFLIGHT", "", false, EDIT_MODE_TEXT, { "drag to place" }
    end
    return "", "", false, "", nil
end

-- layout mutates protected geometry/visibility; skipped in combat (text is
-- refreshed separately by the FontString-only combat path).
local function layout(header, etaText, etaLive, titleText, actions, model)
    if combatLocked() then
        -- Defensive: protected frame geometry/visibility is frozen in combat.
        pendingRefresh = true
        return
    end
    local accR, accG, accB = accent()
    if headerLine then headerLine:SetColorTexture(accR, accG, accB, 1) end

    -- Progress: index/total for an armed journey, 0 for planning/empty,
    -- 1/n for an unarmed preview ("NEXT 1/n"), clamped 0..1.
    local frac = 0
    if model and not model.planning then
        local total = readableNumber(model.total) or 0
        if total > 0 then
            local idx = model.active and (readableNumber(model.index) or 1) or 1
            frac = idx / total
        end
    end
    if frac < 0 then frac = 0 elseif frac > 1 then frac = 1 end
    if progressFill then
        progressFill:SetWidth(HUD_W * frac)
        progressFill:SetColorTexture(accR, accG, accB, 1)
        if frac > 0 then progressFill:Show() else progressFill:Hide() end
    end

    local edit = interactive()
    if editEdge then
        if edit then editEdge:Show() else editEdge:Hide() end
    end

    pcall(headFs.ClearAllPoints, headFs)
    headFs:SetPoint("TOPLEFT", frame, "TOPLEFT", HUD_PAD, -6)
    paintFs(headFs, header, accR, accG, accB)

    if panelBtn then
        pcall(panelBtn.ClearAllPoints, panelBtn)
        panelBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -HUD_PAD + 2, -4)
    end
    if mapBtn then
        pcall(mapBtn.ClearAllPoints, mapBtn)
        if panelBtn then
            mapBtn:SetPoint("RIGHT", panelBtn, "LEFT", -4, 0)
        else
            mapBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -HUD_PAD + 2, -4)
        end
    end
    local marked = false
    if markBtn then
        pcall(markBtn.ClearAllPoints, markBtn)
        if mapBtn then
            markBtn:SetPoint("RIGHT", mapBtn, "LEFT", -4, 0)
        elseif panelBtn then
            markBtn:SetPoint("RIGHT", panelBtn, "LEFT", -4, 0)
        else
            markBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -HUD_PAD + 2, -4)
        end
        local npc = (model and not model.planning) and model.markNpc or nil
        marked = markButtonTarget(markBtn, npc)
    end
    paintIconButton(mapBtn, mapExpanded, accR, accG, accB)
    paintIconButton(panelBtn, false, accR, accG, accB)
    paintIconButton(markBtn, marked, accR, accG, accB)

    paintFs(etaFs, etaText, 1, 1, 1, etaLive and ETA_LIVE_ALPHA or ETA_DIM_ALPHA)
    if etaText and etaText ~= "" then
        local textW
        if etaFs.GetStringWidth then
            local okW, sw = pcall(etaFs.GetStringWidth, etaFs)
            if okW and type(sw) == "number" and sw > 0 then textW = sw end
        end
        local chipW = (textW or (#etaText * ETA_FONT * 0.55)) + 12
        local chipH = 18
        glass.chip:SetSize(chipW, chipH)
        pcall(glass.chip.ClearAllPoints, glass.chip)
        if markBtn and markBtn:IsShown() then
            glass.chip:SetPoint("RIGHT", markBtn, "LEFT", -4, -1)
        elseif mapBtn then
            glass.chip:SetPoint("RIGHT", mapBtn, "LEFT", -4, -1)
        else
            glass.chip:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -HUD_PAD - 6, -5)
        end
        paintRound(glass.chip, glass.chipGet, glass.etaChip, 0, 0, chipW, chipH, 9, 1, 1, 1, 0.10)
        glass.chip:Show()
        pcall(etaFs.ClearAllPoints, etaFs)
        etaFs:SetPoint("CENTER", glass.chip, "CENTER", 0, 0)
    else
        glass.chip:Hide()
        pcall(etaFs.ClearAllPoints, etaFs)
        etaFs:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -HUD_PAD - 6, -9)
    end

    local y = CONTENT_TOP
    pcall(titleFs.ClearAllPoints, titleFs)
    titleFs:SetPoint("TOPLEFT", frame, "TOPLEFT", HUD_PAD, -y)
    local titleLines, titleOut = clampText(titleFs, esc(titleText), HUD_W - 2 * HUD_PAD, TITLE_FONT, 2)
    paintFs(titleFs, titleOut, TITLE_RGB[1], TITLE_RGB[2], TITLE_RGB[3])
    y = y + titleLines * 17 + 1
    layoutCaps.title = titleLines

    local objWidth = HUD_W - 2 * HUD_PAD - OBJECTIVE_INDENT
    local firstText, firstLines, firstConsumed = buildFirstObjective(actions, objWidth, 2)
    layoutCaps.first = firstLines
    if firstLines > 0 then
        pcall(firstFs.ClearAllPoints, firstFs)
        firstFs:SetPoint("TOPLEFT", frame, "TOPLEFT", HUD_PAD + OBJECTIVE_INDENT, -y)
        firstFs:Show()
        paintFs(firstFs, firstText, FIRST_RGB[1], FIRST_RGB[2], FIRST_RGB[3], 1)
        y = y + firstLines * 15
    elseif firstFs then
        pcall(firstFs.SetText, firstFs, "")
        firstFs:Hide()
    end
    local detailText, detailLines = "", 0
    local restRoom = 2 - firstLines
    if restRoom > 0 then
        detailText, detailLines = buildDetail(actions, objWidth, restRoom, firstConsumed)
    end
    layoutCaps.detail = detailLines
    if detailLines > 0 then
        pcall(detailFs.ClearAllPoints, detailFs)
        detailFs:SetPoint("TOPLEFT", frame, "TOPLEFT", HUD_PAD + OBJECTIVE_INDENT, -y)
        detailFs:Show()
        paintFs(detailFs, detailText, OBJ_RGB[1], OBJ_RGB[2], OBJ_RGB[3], 1)
        y = y + detailLines * 15
    else
        pcall(detailFs.SetText, detailFs, "")
        detailFs:Hide()
    end

    -- Expanded map: the HUD itself grows with the zoomed world map (player
    -- dot + accent goal dot both in view).
    local showMap = mapExpanded and model and not model.planning and model.map ~= nil
        and type(model.x) == "number" and type(model.y) == "number"
    if showMap then
        local area = ensureMapArea()
        pcall(area.ClearAllPoints, area)
        area:SetPoint("TOPLEFT", frame, "TOPLEFT", HUD_PAD, -(y + 4))
        area:Show()
        pcall(glass.inset.ClearAllPoints, glass.inset)
        glass.inset:SetPoint("TOPLEFT", frame, "TOPLEFT", HUD_PAD - 3, -(y + 1))
        glass.inset:SetSize(MAP_W + 6, MAP_H + 6)
        paintRound(glass.inset, glass.borderGet, glass.insetBorderSlices,
            0, 0, MAP_W + 6, MAP_H + 6, 8, accR, accG, accB, 0.18)
        paintRound(glass.inset, glass.insetGet, glass.insetSlices,
            1, 1, MAP_W + 4, MAP_H + 4, 7, 0.02, 0.025, 0.035, 0.90)
        glass.inset:Show()
        drawHudMap(model, accR, accG, accB)
        y = y + 4 + MAP_H
    elseif mapArea then
        mapArea:Hide()
        if glass.inset then glass.inset:Hide() end
    end

    local h = math.max(HUD_MIN_H, y + HUD_PAD)
    frame:SetSize(HUD_W, h)
    -- Follow the frame height on every refresh (the HUD grows when the map expands).
    local bgMode = paintRound(frame, glass.bgGet, glass.bg, 0, 0, HUD_W, h, HUD_CORNER,
        CARD_BG[1], CARD_BG[2], CARD_BG[3], CARD_BG[4])
    paintAccentRail(bgMode, h, HUD_CORNER, accR, accG, accB, 0.95)
end

-- ---------------------------------------------------------------------------
-- Combat text-only refresh
-- ---------------------------------------------------------------------------
-- wowlua / the live client protect the HUD frame (it owns a secure child),
-- but plain FontStrings are NOT protected: SetText/SetTextColor on existing
-- fontstrings are allowed in combat, while frame/region geometry/visibility
-- methods (SetSize, SetPoint, Show/Hide, SetAttribute, ...) are refused.
-- Keep the live step/objective/ETA text current inside the EXISTING geometry
-- (widths from the fixed HUD layout; line budgets captured by the last
-- out-of-combat layout) and queue all geometry for PLAYER_REGEN_ENABLED.
local function fsShown(fs)
    if not fs then return false end
    if type(fs.IsShown) == "function" then return fs:IsShown() == true end
    return true
end

local function fitCombatText(fs, text, width, size, maxLines)
    if not fs or type(fs.SetText) ~= "function" then return "", 0 end
    if type(text) ~= "string" then text = tostring(text or "") end
    if type(width) ~= "number" or width <= 0 then return "", 0 end
    maxLines = tonumber(maxLines) or 0
    local function apply(str)
        fs:SetText(str)
        if str == "" then return 1 end
        local lines = lineCount(fs, str, width, size)
        if lines < 1 then lines = 1 end
        return lines
    end
    if maxLines <= 0 then
        apply("")
        return "", 0
    end
    local lines = apply(text)
    if lines <= maxLines then return text, lines end
    local lo, hi = 0, #text
    local best, bestLines = "...", 1
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        local candidate = utf8Prefix(text, mid) .. "..."
        local candLines = apply(candidate)
        if candLines <= maxLines then
            best, bestLines = candidate, candLines
            lo = mid + 1
        else
            hi = mid - 1
        end
    end
    bestLines = apply(best)
    return best, bestLines
end

local function combatBuildFirst(actions, width, maxLines, fs)
    if type(actions) ~= "table" or maxLines <= 0 then
        fitCombatText(fs, "", width, OBJ_FONT, 0)
        return "", 0, 0
    end
    for i, raw in ipairs(actions) do
        if type(raw) == "string" and raw ~= "" then
            local text = "- " .. raw:gsub("^%l", string.upper)
            local cut, lines = fitCombatText(fs, esc(text), width, OBJ_FONT, maxLines)
            return cut, lines, i
        end
    end
    fitCombatText(fs, "", width, OBJ_FONT, maxLines)
    return "", 0, 0
end

local function combatBuildDetail(actions, width, maxLines, skip, fs)
    if type(actions) ~= "table" or #actions == 0 or maxLines <= 0 then
        fitCombatText(fs, "", width, OBJ_FONT, 0)
        return "", 0
    end
    local out, used = {}, 0
    for i, raw in ipairs(actions) do
        if (not skip or i > skip) and type(raw) == "string" and raw ~= "" then
            local room = maxLines - used
            if room <= 0 then break end
            local text = "- " .. raw:gsub("^%l", string.upper)
            local cut, lines = fitCombatText(fs, esc(text), width, OBJ_FONT, room)
            out[#out + 1] = cut
            used = used + lines
        end
    end
    if #out == 0 then
        fitCombatText(fs, "", width, OBJ_FONT, maxLines)
        return "", 0
    end
    local combined, lines = fitCombatText(fs, table.concat(out, "\n"), width, OBJ_FONT, maxLines)
    return combined, lines
end

local function widgetWidth(widget)
    if not widget then return nil end
    if type(widget.GetWidth) == "function" then
        local ok, w = pcall(widget.GetWidth, widget)
        if ok and type(w) == "number" and w > 0 then return w end
    end
    if type(widget.GetSize) == "function" then
        local ok, w = pcall(widget.GetSize, widget)
        if ok and type(w) == "number" and w > 0 then return w end
    end
    return nil
end

local function updateCombatText(model, placeable)
    if not frame then return end
    if type(frame.IsShown) == "function" and not frame:IsShown() then return end

    -- No live model/placeable: normal layout would hide the HUD. Hiding is
    -- protected in combat, so clear every visible FontString instead of
    -- leaving a stale step/action/ETA; geometry is hidden on regen.
    if not model and not placeable then
        local function clear(fs)
            if fsShown(fs) and type(fs.SetText) == "function" then fs:SetText("") end
        end
        clear(headFs)
        clear(etaFs)
        clear(titleFs)
        clear(firstFs)
        clear(detailFs)
        return
    end

    local accR, accG, accB = accent()
    local header, etaText, etaLive, titleText, actions = viewFor(model, placeable)

    if fsShown(headFs) and type(headFs.SetText) == "function" then
        headFs:SetText(header or "")
        if type(headFs.SetTextColor) == "function" then
            headFs:SetTextColor(accR, accG, accB, 1)
        end
    end

    if fsShown(etaFs) and type(etaFs.SetText) == "function" then
        local etaWidth
        if glass.chip and type(glass.chip.IsShown) == "function" and glass.chip:IsShown() then
            local chipW = widgetWidth(glass.chip)
            if chipW and chipW > 12 then etaWidth = chipW - 12 end
        end
        if etaWidth and etaText and etaText ~= "" then
            fitCombatText(etaFs, etaText, etaWidth, ETA_FONT, 1)
        else
            etaFs:SetText(etaText or "")
        end
        if type(etaFs.SetTextColor) == "function" then
            etaFs:SetTextColor(1, 1, 1, etaLive and ETA_LIVE_ALPHA or ETA_DIM_ALPHA)
        end
    end

    if fsShown(titleFs) and type(titleFs.SetText) == "function" then
        local titleMax = layoutCaps.title or 1
        if titleMax < 1 then titleMax = 1 end
        fitCombatText(titleFs, esc(titleText or ""), HUD_W - 2 * HUD_PAD, TITLE_FONT, titleMax)
        if type(titleFs.SetTextColor) == "function" then
            titleFs:SetTextColor(TITLE_RGB[1], TITLE_RGB[2], TITLE_RGB[3], 1)
        end
    end

    local objWidth = HUD_W - 2 * HUD_PAD - OBJECTIVE_INDENT
    local firstConsumed = 0
    if fsShown(firstFs) and type(firstFs.SetText) == "function" then
        local _, _, consumed = combatBuildFirst(actions, objWidth, layoutCaps.first or 0, firstFs)
        firstConsumed = consumed or 0
        if type(firstFs.SetTextColor) == "function" then
            firstFs:SetTextColor(FIRST_RGB[1], FIRST_RGB[2], FIRST_RGB[3], 1)
        end
    end
    if fsShown(detailFs) and type(detailFs.SetText) == "function" then
        combatBuildDetail(actions, objWidth, layoutCaps.detail or 0, firstConsumed, detailFs)
        if type(detailFs.SetTextColor) == "function" then
            detailFs:SetTextColor(OBJ_RGB[1], OBJ_RGB[2], OBJ_RGB[3], 1)
        end
    end
end

refresh = function()
    local placeable = interactive()
    local model = currentModel()
    if combatLocked() then
        -- The HUD frame/Mark button are protected in combat, but existing
        -- FontString SetText/SetTextColor are not: refresh only text within
        -- existing geometry and queue frame/geometry/marker state for regen.
        pendingRefresh = true
        if markBtn then
            local npc = (model and not model.planning) and model.markNpc or nil
            updateMarkWant(markBtn, npc)
        end
        updateCombatText(model, placeable)
        return
    end
    pendingRefresh = false
    if pendingPlace then
        pendingPlace = false
        place()
    end
    if not model and not placeable then
        stopTicker()
        -- Out of combat now: drop any queued Mark state and clear the secure
        -- attributes before hiding the frame.
        if markBtn then
            updateMarkWant(markBtn, nil)
            applyMarkButton(markBtn)
        end
        if frame then frame:Hide() end
        return
    end
    if not frame then
        local ok = pcall(ensureFrame)
        if not ok or not frame then return end
    end
    local header, etaText, etaLive, titleText, actions = viewFor(model, placeable)
    layout(header, etaText, etaLive, titleText, actions, model)
    if not frame:IsShown() then frame:Show() end
    if model and not model.planning and (model.active or mapExpanded) then
        startTicker()
    else
        stopTicker()
    end
end

local function ensureSubscribed()
    local api = ns.API and ns.API() or nil
    if api == subscribedApi then return end
    subscribedApi = api
    if unsubscribe then
        pcall(unsubscribe)
        unsubscribe = nil
    end
    if api and type(api.Subscribe) == "function" then
        local ok, unsub = pcall(api.Subscribe, function()
            if refresh then pcall(refresh) end
        end)
        if ok and type(unsub) == "function" then unsubscribe = unsub end
    end
end

function Hud.Refresh()
    pcall(ensureSubscribed)
    pcall(refresh)
end

function Hud.IsShown()
    return frame ~= nil and type(frame.IsShown) == "function" and frame:IsShown() == true
end

-- ---------------------------------------------------------------------------
-- EllesmereUI Unlock Mode registration (same element contract PathLab uses)
-- ---------------------------------------------------------------------------

registerEUI = function()
    if registered then return end
    local eui = EllesmereUI
    if not (type(eui) == "table" and type(eui.RegisterUnlockElements) == "function"
        and type(eui.MakeUnlockElement) == "function") then return end
    registered = true
    local ok = pcall(function()
        eui:RegisterUnlockElements({ eui.MakeUnlockElement({
            key = UNLOCK_KEY,
            label = "Dungeon Preflight HUD",
            group = "DungeonPreflight",
            order = 902,
            ownsPosition = true,
            noSpecLayout = true,
            noResize = true,
            getFrame = function()
                if not frame then pcall(ensureFrame) end
                return frame
            end,
            getSize = function()
                if frame and type(frame.GetSize) == "function" then
                    local w, h = frame:GetSize()
                    if type(w) == "number" and type(h) == "number" then return w, h end
                end
                return HUD_W, 70
            end,
            isHidden = function() return false end,
            savePos = function(_, point, relPoint, x, y)
                if type(point) ~= "string" or type(x) ~= "number" or type(y) ~= "number" then return end
                local db = DungeonPreflightDB
                if type(db) ~= "table" then return end
                -- EUI passes CENTER/CENTER; store a TOP anchor so the HUD
                -- grows downwards when the map expands.
                if point == "CENTER" and (relPoint == nil or relPoint == "CENTER") then
                    db.hudPos = frameTopFromLive() or topAnchorFromCenter(x, y)
                else
                    db.hudPos = frameTopFromLive()
                        or { point, type(relPoint) == "string" and relPoint or point, x, y }
                end
                if not unlockActive() then place() end
            end,
            loadPos = function()
                local a = savedAnchor()
                if a then return { point = a[1], relPoint = a[2], x = a[3], y = a[4] } end
                return nil
            end,
            clearPos = function()
                local db = DungeonPreflightDB
                if type(db) == "table" then db.hudPos = nil end
                if not unlockActive() then place() end
            end,
            applyPos = function() place() end,
        }) })
        if type(eui.RegisterUnlockModeListener) == "function" then
            eui:RegisterUnlockModeListener("DungeonPreflightHud", function(active, closeAction)
                if active then
                    local a = savedAnchor()
                    keptAtStart = a and { a[1], a[2], a[3], a[4] } or nil
                elseif closeAction == "discard" then
                    local db = DungeonPreflightDB
                    if type(db) == "table" then db.hudPos = keptAtStart end
                end
                if not active then keptAtStart = nil end
                if refresh then pcall(refresh) end
            end)
        end
    end)
    if not ok then registered = false end
end

-- ---------------------------------------------------------------------------
-- Default Edit Mode fallback (no EUI unlock mode): the HUD becomes a drag
-- handle while Blizzard's Edit Mode is open.
-- ---------------------------------------------------------------------------

local function watchEditMode()
    pcall(function()
        if EventRegistry and type(EventRegistry.RegisterCallback) == "function" then
            EventRegistry:RegisterCallback("EditMode.Enter", function()
                editModeOpen = true
                Hud.Refresh()
            end, Hud)
            EventRegistry:RegisterCallback("EditMode.Exit", function()
                editModeOpen = false
                Hud.Refresh()
            end, Hud)
        end
        if EditModeManagerFrame and type(EditModeManagerFrame.IsShown) == "function"
            and EditModeManagerFrame:IsShown() then
            editModeOpen = true
        end
    end)
end

pcall(registerEUI)
watchEditMode()

-- A restored plan is loaded in ADDON_LOADED (before login): refresh once the
-- world is up so a saved plan appears on the HUD without opening the panel.
-- PLAYER_REGEN_ENABLED reapplies the Mark button's queued macro/visibility
-- after combat lockdown ends (secure state never changes during combat).
pcall(function()
    local events = CreateFrame("Frame", nil, UIParent)
    events:RegisterEvent("PLAYER_LOGIN")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:RegisterEvent("PLAYER_REGEN_ENABLED")
    events:SetScript("OnEvent", function() Hud.Refresh() end)
end)
