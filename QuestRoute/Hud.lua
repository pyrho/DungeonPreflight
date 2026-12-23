local addonName, ns = ...

local Sunken = ns.SunkenTemple
if not Sunken then return end

-- QuestRoute HUD: a small movable readout of the current route step and
-- PathLab's ETA to its goal, with one button that toggles the route map
-- overview (the panel's world map with the numbered steps, map-only mode).
--
-- Display states (never invents data):
--   * active journey   -> STEP i/n (from the routing facade's CurrentStop),
--                         step title from the priced plan when it matches,
--                         ETA from PathlabAPI.GetGoal().seconds while the
--                         goal is QuestRoute's (state planning/route/arrived);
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

-- Styled after EllesmereUI's own quest tracker (EUI_CustomQuestTracker in
-- EllesmereUIQuestTracker_Custom.lua / _Skin.lua): flat near-black translucent
-- fill (bgR/G/B .035 at ~.6), no border, a 1px accent line under the header
-- row, accent header text + toggle sign (13px), dim white count (11px), golden
-- step title (titleR/G/B #FFE878, 13px) and white "- " objective lines
-- (OBJECTIVE_TRACKER_COLOR.Normal, 11px, indented 10px). Fonts come from EUI's
-- "questTracker" font key (outline flag + shadow) when available.
local TRACKER_BG = { 0.035, 0.035, 0.035, 0.60 }
local TITLE_RGB = { 1.0, 0.910, 0.471 } -- EUI tracker titleR/G/B (#FFE878)
local OBJ_RGB = { 0.8, 0.8, 0.8 }       -- OBJECTIVE_TRACKER_COLOR.Normal
local ETA_DIM_ALPHA = 0.5               -- tracker header.count alpha
local ETA_LIVE_ALPHA = 0.85
local HEADER_FONT = 13
local ETA_FONT = 11
local TITLE_FONT = 13
local OBJ_FONT = 11
local HEADER_H = 28      -- EUI tracker HEADER_H 24 + 4 (Below Header line)
local CONTENT_TOP = 30   -- HEADER_H + 2 list gap under the line
local OBJECTIVE_INDENT = 10
local HUD_W = 290
local HUD_PAD = 8
local HUD_MIN_H = 56
local EDIT_MODE_TEXT = "QuestRoute HUD"
local DEFAULT_ANCHOR = { "TOP", "TOP", 0, -100 }
local UNLOCK_KEY = "QuestRouteHud"

local frame, bgTex, headerLine, headFs, etaFs, titleFs, detailFs, mapBtn, mapLabel, editEdge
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

local function applyFont(fs, size)
    if not fs then return end
    local eui = EllesmereUI
    if type(eui) ~= "table" then return end
    if type(eui.GetFontPath) == "function" then
        -- EUI's quest-tracker font key first, then the global font.
        local ok, path = pcall(eui.GetFontPath, "questTracker")
        if not ok or type(path) ~= "string" or path == "" then
            ok, path = pcall(eui.GetFontPath)
        end
        if ok and type(path) == "string" and path ~= "" then
            local outline = ""
            if type(eui.GetFontOutlineFlag) == "function" then
                local okf, flag = pcall(eui.GetFontOutlineFlag, "questTracker")
                if okf and type(flag) == "string" then outline = flag end
            end
            pcall(fs.SetFont, fs, path, size, outline)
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
    local db = QuestRouteDB
    local a = type(db) == "table" and db.hudPos or nil
    if type(a) == "table" and type(a[1]) == "string" and type(a[2]) == "string"
        and type(a[3]) == "number" and type(a[4]) == "number" then
        return a
    end
    return nil
end

local function place()
    if not frame then return end
    local anchor = savedAnchor() or DEFAULT_ANCHOR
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
    if goal.owner ~= "QuestRoute" then return "ETA -", false end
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
        local ok, stop = pcall(api.CurrentStop, "QuestRoute")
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
-- Frame
-- ---------------------------------------------------------------------------

local function ensureFrame()
    if frame then return frame end
    local f = CreateFrame("Frame", "QuestRouteHudFrame", UIParent)
    f:SetSize(HUD_W, 70)
    pcall(f.SetFrameStrata, f, "MEDIUM")
    pcall(f.SetClampedToScreen, f, true)
    pcall(f.SetMovable, f, true)
    pcall(f.EnableMouse, f, true)

    -- Flat translucent tracker fill (no border); the 1px accent line under
    -- the header row is the tracker's "Below Header" header line.
    bgTex = f:CreateTexture(nil, "BACKGROUND")
    bgTex:SetAllPoints(f)
    bgTex:SetColorTexture(TRACKER_BG[1], TRACKER_BG[2], TRACKER_BG[3], TRACKER_BG[4])
    headerLine = f:CreateTexture(nil, "BORDER")
    headerLine:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(HEADER_H - 1))
    headerLine:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -(HEADER_H - 1))
    headerLine:SetHeight(1)

    headFs = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    headFs:SetJustifyH("LEFT")
    applyFont(headFs, HEADER_FONT)

    etaFs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    etaFs:SetJustifyH("RIGHT")
    applyFont(etaFs, ETA_FONT)

    titleFs = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    titleFs:SetJustifyH("LEFT")
    applyFont(titleFs, TITLE_FONT)
    if titleFs.SetNonSpaceWrap then pcall(titleFs.SetNonSpaceWrap, titleFs, true) end

    detailFs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detailFs:SetJustifyH("LEFT")
    applyFont(detailFs, OBJ_FONT)
    if detailFs.SetNonSpaceWrap then pcall(detailFs.SetNonSpaceWrap, detailFs, true) end

    -- Header toggle, drawn like the tracker's accent +/- sign: bare accent
    -- text, no box; hover brightens it to white.
    local btn = CreateFrame("Button", nil, f)
    btn:SetSize(38, 20)
    btn.qrText = "Map"
    mapLabel = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    mapLabel:SetPoint("RIGHT", btn, "RIGHT", 0, 0)
    mapLabel:SetText("Map")
    applyFont(mapLabel, HEADER_FONT)
    pcall(btn.SetScript, btn, "OnEnter", function()
        if mapLabel then pcall(mapLabel.SetTextColor, mapLabel, 1, 1, 1, 1) end
    end)
    pcall(btn.SetScript, btn, "OnLeave", function()
        if refresh then pcall(refresh) end
    end)
    pcall(btn.SetScript, btn, "OnClick", function()
        local ui = ns.SunkenUI
        if ui and type(ui.ToggleMapOnly) == "function" then pcall(ui.ToggleMapOnly) end
        if refresh then pcall(refresh) end
    end)
    mapBtn = btn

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
                local db = QuestRouteDB
                if type(db) == "table" then
                    db.hudPos = { "CENTER", "CENTER", cx - px, cy - py }
                end
            end
            place()
        end
    end)
    pcall(f.SetScript, f, "OnHide", function()
        dragging = false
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
local function buildDetail(actions, width, maxLines)
    if type(actions) ~= "table" or #actions == 0 then return "", 0 end
    local out, used = {}, 0
    for _, raw in ipairs(actions) do
        if type(raw) == "string" and raw ~= "" then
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

local function layout(header, etaText, etaLive, titleText, actions)
    local accR, accG, accB = accent()
    if bgTex then bgTex:SetColorTexture(TRACKER_BG[1], TRACKER_BG[2], TRACKER_BG[3], TRACKER_BG[4]) end
    if headerLine then headerLine:SetColorTexture(accR, accG, accB, 1) end

    local edit = interactive()
    if editEdge then
        if edit then editEdge:Show() else editEdge:Hide() end
    end

    pcall(headFs.ClearAllPoints, headFs)
    headFs:SetPoint("TOPLEFT", frame, "TOPLEFT", HUD_PAD, -6)
    paintFs(headFs, header, accR, accG, accB)

    if mapBtn then
        pcall(mapBtn.ClearAllPoints, mapBtn)
        mapBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -HUD_PAD + 2, -4)
    end
    if mapLabel then
        local ui = ns.SunkenUI
        local mapOpen = ui and type(ui.MapOnlyOpen) == "function" and ui.MapOnlyOpen()
        if mapOpen then
            pcall(mapLabel.SetTextColor, mapLabel, 1, 1, 1, 1)
        else
            pcall(mapLabel.SetTextColor, mapLabel, accR, accG, accB, 1)
        end
    end

    pcall(etaFs.ClearAllPoints, etaFs)
    etaFs:SetPoint("RIGHT", mapBtn, "LEFT", -4, -1)
    paintFs(etaFs, etaText, 1, 1, 1, etaLive and ETA_LIVE_ALPHA or ETA_DIM_ALPHA)

    local y = CONTENT_TOP
    pcall(titleFs.ClearAllPoints, titleFs)
    titleFs:SetPoint("TOPLEFT", frame, "TOPLEFT", HUD_PAD, -y)
    local titleLines, titleOut = clampText(titleFs, esc(titleText), HUD_W - 2 * HUD_PAD, TITLE_FONT, 2)
    paintFs(titleFs, titleOut, TITLE_RGB[1], TITLE_RGB[2], TITLE_RGB[3])
    y = y + titleLines * 17 + 1

    local detailText, detailLines = buildDetail(actions, HUD_W - 2 * HUD_PAD - OBJECTIVE_INDENT, 2)
    if detailLines > 0 then
        pcall(detailFs.ClearAllPoints, detailFs)
        detailFs:SetPoint("TOPLEFT", frame, "TOPLEFT", HUD_PAD + OBJECTIVE_INDENT, -y)
        detailFs:Show()
        paintFs(detailFs, detailText, OBJ_RGB[1], OBJ_RGB[2], OBJ_RGB[3], 1)
        y = y + detailLines * 15
    else
        detailFs:Hide()
    end

    frame:SetSize(HUD_W, math.max(HUD_MIN_H, y + HUD_PAD))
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
            header = "QUESTROUTE"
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
        header = "QUESTROUTE"
        titleText = EDIT_MODE_TEXT
        actions = { "drag to place" }
        etaText, etaLive = "", false
    end
    layout(header, etaText, etaLive, titleText, actions)
    if not frame:IsShown() then frame:Show() end
    if model and not model.planning and model.active then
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
            label = "QuestRoute HUD",
            group = "QuestRoute",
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
                local db = QuestRouteDB
                if type(db) ~= "table" then return end
                db.hudPos = { point, type(relPoint) == "string" and relPoint or point, x, y }
                if not unlockActive() then place() end
            end,
            loadPos = function()
                local a = savedAnchor()
                if a then return { point = a[1], relPoint = a[2], x = a[3], y = a[4] } end
                return nil
            end,
            clearPos = function()
                local db = QuestRouteDB
                if type(db) == "table" then db.hudPos = nil end
                if not unlockActive() then place() end
            end,
            applyPos = function() place() end,
        }) })
        if type(eui.RegisterUnlockModeListener) == "function" then
            eui:RegisterUnlockModeListener("QuestRouteHud", function(active, closeAction)
                if active then
                    local a = savedAnchor()
                    keptAtStart = a and { a[1], a[2], a[3], a[4] } or nil
                elseif closeAction == "discard" then
                    local db = QuestRouteDB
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
