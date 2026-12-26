local addonName, ns = ...

local Sunken = ns.SunkenTemple
if not Sunken then return end

-- Dungeon Preflight HUD: a small movable readout of the current route step and
-- PathLab's ETA to its goal, with one button that toggles the route map
-- overview (the panel's world map with the numbered steps, map-only mode).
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
-- HUD into a drag handle. No secure calls, no combat interaction.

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
local accentRail, progressTrack, progressFill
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

local function readableNumber(v)
    if type(v) ~= "number" or v ~= v then return nil end
    if type(issecretvalue) == "function" and issecretvalue(v) then return nil end
    return v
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
        model.map = stop.z or stop.map
        model.x = readableNumber(stop.x)
        model.y = readableNumber(stop.y)
        if type(stop.actions) == "table" then model.actions = stop.actions end
    end
    if cur then
        if not model.npc and type(cur.title) == "string" then model.npc = cur.title end
        if model.map == nil then model.map = cur.map end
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

local function clampText(fs, text, width, size, maxLines)
    pcall(fs.SetWidth, fs, width)
    pcall(fs.SetText, fs, text)
    local lines = lineCount(fs, text, width, size)
    if lines < 1 then lines = 1 end
    if lines <= maxLines then return lines, text end
    local s = text
    while #s > 4 do
        s = s:sub(1, #s - 4)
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
    local spot = ns.PlayerSpot and ns.PlayerSpot() or nil
    if type(spot) == "table" and type(issecretvalue) == "function"
        and (issecretvalue(spot.x) or issecretvalue(spot.y) or issecretvalue(spot.z)) then
        spot = nil
    end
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

-- Star target marker (/tm) for the current step's quest NPC. The slash command
-- is localized, so read SLASH_TARGET_MARKER1 (fallback /tm). The button is a
-- SecureActionButtonTemplate macro button: /tm is not callable from Lua, and
-- the secure click works in combat too. Target resolution prefers the current
-- target / mouseover when they are the step's NPC, then any nameplate whose
-- unit name matches; otherwise it marks whatever the player has targeted.
local function targetMarkerCmd()
    local cmd = SLASH_TARGET_MARKER1
    if type(cmd) == "string" and cmd ~= "" then return cmd end
    return "/tm"
end

local function unitNameIs(unit, npc)
    if type(unit) ~= "string" or unit == "" or type(npc) ~= "string" or npc == "" then return false end
    if type(UnitExists) ~= "function" or type(UnitName) ~= "function" then return false end
    local okE, exists = pcall(UnitExists, unit)
    if not okE or not exists then return false end
    local okN, name = pcall(UnitName, unit)
    if not okN or type(name) ~= "string" then return false end
    if type(issecretvalue) == "function" and issecretvalue(name) then return false end
    return name == npc or name:lower() == npc:lower()
end

local function findQuestNpcUnit(npc)
    if unitNameIs("target", npc) then return "target" end
    if unitNameIs("mouseover", npc) then return "mouseover" end
    local NP = C_NamePlate
    if type(NP) == "table" and type(NP.GetNamePlates) == "function" then
        local ok, plates = pcall(NP.GetNamePlates)
        if ok and type(plates) == "table" then
            for _, plate in ipairs(plates) do
                local unit = type(plate) == "table" and (plate.namePlateUnitToken or plate.unit) or nil
                if unitNameIs(unit, npc) then return unit end
            end
        end
    end
    return nil
end

local function markButtonTarget(btn, npc)
    if not btn then return false end
    local unit = npc and findQuestNpcUnit(npc) or nil
    local cmd = targetMarkerCmd()
    local macro1, macro2
    if unit and unit ~= "target" then
        -- Nameplate first; if it has gone away (out of range), fall back to
        -- the player's current target in the same secure macro line.
        macro1 = cmd .. " [@" .. unit .. ",exists] !1 [@target,exists] !1"
        macro2 = cmd .. " [@" .. unit .. ",exists] 0 [@target,exists] 0"
    else
        macro1 = cmd .. " [@target,exists] !1"
        macro2 = cmd .. " [@target,exists] 0"
    end
    btn.tipText = unit and ("Tag " .. tostring(npc) .. " with a Star target marker (right-click clears)")
        or "Tag your target with a Star target marker (right-click clears)"
    local active = false
    if type(GetRaidTargetIndex) == "function" then
        local ok, idx = pcall(GetRaidTargetIndex, unit or "target")
        if ok and idx == 1 then active = true end
    end
    if btn.SetAttribute and (btn._qrMacro1 ~= macro1 or btn._qrMacro2 ~= macro2) then
        local blocked = false
        if type(InCombatLockdown) == "function" then
            local okC, combat = pcall(InCombatLockdown)
            blocked = okC and combat
        end
        if not blocked then
            btn._qrMacro1, btn._qrMacro2 = macro1, macro2
            pcall(btn.SetAttribute, btn, "macrotext1", macro1)
            pcall(btn.SetAttribute, btn, "macrotext2", macro2)
        end
    end
    return active
end

local function createMarkButton(parent)
    local btn = CreateFrame("Button", nil, parent, "SecureActionButtonTemplate")
    btn:SetSize(20, 20)
    btn.qrText = "Mark"
    if btn.RegisterForClicks then pcall(btn.RegisterForClicks, btn, "AnyDown") end
    if btn.SetAttribute then
        pcall(btn.SetAttribute, btn, "useOnKeyDown", true)
        pcall(btn.SetAttribute, btn, "type", "macro")
    end
    btn._qrMacro1 = targetMarkerCmd() .. " [@target,exists] !1"
    btn._qrMacro2 = targetMarkerCmd() .. " [@target,exists] 0"
    if btn.SetAttribute then
        pcall(btn.SetAttribute, btn, "macrotext1", btn._qrMacro1)
        pcall(btn.SetAttribute, btn, "macrotext2", btn._qrMacro2)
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
    -- the whole sheet.
    if icon.SetTexCoord then pcall(icon.SetTexCoord, icon, 0, 0.125, 0, 1) end
    btn.icon = icon
    attachPlate(btn, "iconPlate")
    btn.tipText = "Tag your target with a Star target marker (right-click clears)"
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
    local f = CreateFrame("Frame", "DungeonPreflightHudFrame", UIParent)
    f:SetSize(HUD_W, 70)
    pcall(f.SetFrameStrata, f, "MEDIUM")
    pcall(f.SetClampedToScreen, f, true)
    pcall(f.SetMovable, f, true)
    pcall(f.EnableMouse, f, true)

    -- Rounded 9px glass card (up to 9 pooled slices, resized on every refresh
    -- so they follow the frame height as the map expands), plus the 3px accent
    -- left rail. editEdge below keeps the blue unlock wash as before.
    glass.bg = {}
    glass.bgGet = sliceGetter(f, glass.bg, "BACKGROUND", nil, nil, "hudBg")
    accentRail = f:CreateTexture(nil, "ARTWORK")
    accentRail.qrSurface = "accentRail"
    accentRail:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    accentRail:SetWidth(3)
    accentRail:SetColorTexture(0.22, 0.85, 0.97, 0.95)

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
    -- with the zoomed route map; the second button opens the main panel.
    panelBtn = createIconButton(f, "Panel", ICON_PANEL, "Open the Dungeon Preflight panel", function()
        local st = ns.SunkenTemple
        if st and type(st.Open) == "function" then pcall(st.Open) end
    end)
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
        if interactive() then
            dragging = true
            self:StartMoving()
        end
    end)
    pcall(f.SetScript, f, "OnDragStop", function(self)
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

local function layout(header, etaText, etaLive, titleText, actions, model)
    local accR, accG, accB = accent()
    if headerLine then headerLine:SetColorTexture(accR, accG, accB, 1) end
    if accentRail then accentRail:SetColorTexture(accR, accG, accB, 0.95) end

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
        local npc = (model and not model.planning) and model.npc or nil
        local usable = type(npc) == "string" and npc ~= ""
        if usable then markBtn:Show() else markBtn:Hide() end
        if usable then marked = markButtonTarget(markBtn, npc) end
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

    local objWidth = HUD_W - 2 * HUD_PAD - OBJECTIVE_INDENT
    local firstText, firstLines, firstConsumed = buildFirstObjective(actions, objWidth, 2)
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
    paintRound(frame, glass.bgGet, glass.bg, 0, 0, HUD_W, h, 9,
        CARD_BG[1], CARD_BG[2], CARD_BG[3], CARD_BG[4])
    if accentRail then accentRail:SetHeight(h) end
end

refresh = function()
    local placeable = interactive()
    local model = currentModel()
    if not model and not placeable then
        stopTicker()
        if frame then pcall(frame.Hide, frame) end
        return
    end
    if not frame then
        local ok = pcall(ensureFrame)
        if not ok or not frame then return end
    end
    local header, titleText, actions, etaText, etaLive
    if model then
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
        etaText, etaLive = pathlabEta(model)
    else
        header = "DUNGEONPREFLIGHT"
        titleText = EDIT_MODE_TEXT
        actions = { "drag to place" }
        etaText, etaLive = "", false
    end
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
pcall(function()
    local events = CreateFrame("Frame", nil, UIParent)
    events:RegisterEvent("PLAYER_LOGIN")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:SetScript("OnEvent", function() Hud.Refresh() end)
end)
