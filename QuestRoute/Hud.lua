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
local FALLBACK_PANEL = { 0.09, 0.095, 0.11, 0.90 }
local DIM_HEX = "a49db3"
local DIM_RGB = { 164 / 255, 157 / 255, 179 / 255 }
local HUD_W = 300
local HUD_PAD = 8
local HUD_MIN_H = 52
local EDIT_MODE_TEXT = "QuestRoute HUD"
local DEFAULT_ANCHOR = { "TOP", "TOP", 0, -100 }
local UNLOCK_KEY = "QuestRouteHud"

local frame, headFs, etaFs, titleFs, detailFs, mapBtn, mapBg, mapLabel, editEdge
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

local function panelColor()
    local skin = skinTable()
    if skin and type(skin.GetPanelColor) == "function" then
        local ok, r, g, b, a = pcall(skin.GetPanelColor)
        if ok and type(r) == "number" and type(g) == "number" and type(b) == "number" then
            return r, g, b, a or 0.90
        end
    end
    return FALLBACK_PANEL[1], FALLBACK_PANEL[2], FALLBACK_PANEL[3], FALLBACK_PANEL[4]
end

local function applyFont(fs, size)
    if not fs then return end
    if EllesmereUI and type(EllesmereUI.GetFontPath) == "function" then
        local ok, path = pcall(EllesmereUI.GetFontPath)
        if ok and type(path) == "string" and path ~= "" then
            pcall(fs.SetFont, fs, path, size, "")
        end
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

local function stepDetail(model)
    if not model or type(model.actions) ~= "table" or #model.actions == 0 then return "" end
    local text = table.concat(model.actions, "; ")
    if text == "" then return "" end
    text = text:gsub("^%l", string.upper)
        :gsub("; %l", function(s) return "; " .. string.upper(s:sub(3, 3)) end)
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
    local f = CreateFrame("Frame", "QuestRouteHudFrame", UIParent, "BackdropTemplate")
    f:SetSize(HUD_W, 70)
    pcall(f.SetFrameStrata, f, "MEDIUM")
    pcall(f.SetClampedToScreen, f, true)
    pcall(f.SetMovable, f, true)
    pcall(f.EnableMouse, f, true)
    pcall(f.SetBackdrop, f, { bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })

    headFs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    headFs:SetJustifyH("LEFT")
    applyFont(headFs, 11)

    etaFs = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    etaFs:SetJustifyH("RIGHT")
    applyFont(etaFs, 12)

    titleFs = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    titleFs:SetJustifyH("LEFT")
    applyFont(titleFs, 12)
    if titleFs.SetNonSpaceWrap then pcall(titleFs.SetNonSpaceWrap, titleFs, true) end

    detailFs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detailFs:SetJustifyH("LEFT")
    applyFont(detailFs, 11)
    if detailFs.SetNonSpaceWrap then pcall(detailFs.SetNonSpaceWrap, detailFs, true) end

    local btn = CreateFrame("Button", nil, f)
    btn:SetSize(40, 18)
    btn.qrText = "Map"
    mapBg = btn:CreateTexture(nil, "BACKGROUND")
    mapBg:SetAllPoints(btn)
    mapBg:SetColorTexture(0.13, 0.13, 0.16, 0.96)
    mapLabel = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    mapLabel:SetPoint("CENTER", btn, "CENTER", 0, 0)
    mapLabel:SetText("Map")
    applyFont(mapLabel, 11)
    pcall(btn.SetScript, btn, "OnEnter", function()
        local r, g, b = accent()
        if mapBg then mapBg:SetColorTexture(0.10 + r * 0.22, 0.10 + g * 0.22, 0.12 + b * 0.22, 0.98) end
    end)
    pcall(btn.SetScript, btn, "OnLeave", function()
        if mapBg then mapBg:SetColorTexture(0.13, 0.13, 0.16, 0.96) end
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

local function paintFs(fs, text, r, g, b)
    if not fs then return end
    pcall(fs.SetText, fs, text)
    pcall(fs.SetTextColor, fs, r, g, b, 1)
end

local function layout(header, etaText, etaLive, titleText, detailText)
    local accR, accG, accB = accent()
    local pr, pg, pb = panelColor()
    pcall(frame.SetBackdropColor, frame, pr, pg, pb, 0.90)
    pcall(frame.SetBackdropBorderColor, frame, accR, accG, accB, 0.90)

    local edit = interactive()
    if editEdge then
        if edit then editEdge:Show() else editEdge:Hide() end
    end

    pcall(headFs.ClearAllPoints, headFs)
    headFs:SetPoint("TOPLEFT", frame, "TOPLEFT", HUD_PAD, -HUD_PAD)
    paintFs(headFs, header, accR, accG, accB)

    if mapBtn then
        pcall(mapBtn.ClearAllPoints, mapBtn)
        mapBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -HUD_PAD, -HUD_PAD + 1)
        local ui = ns.SunkenUI
        local mapOpen = ui and type(ui.MapOnlyOpen) == "function" and ui.MapOnlyOpen()
        if mapBg then
            if mapOpen then
                mapBg:SetColorTexture(0.10 + accR * 0.22, 0.10 + accG * 0.22, 0.12 + accB * 0.22, 0.98)
            else
                mapBg:SetColorTexture(0.13, 0.13, 0.16, 0.96)
            end
        end
    end

    pcall(etaFs.ClearAllPoints, etaFs)
    etaFs:SetPoint("RIGHT", mapBtn, "LEFT", -6, 0)
    if etaLive then
        paintFs(etaFs, etaText, accR, accG, accB)
    else
        paintFs(etaFs, etaText, DIM_RGB[1], DIM_RGB[2], DIM_RGB[3])
    end

    local y = HUD_PAD + 20
    pcall(titleFs.ClearAllPoints, titleFs)
    titleFs:SetPoint("TOPLEFT", frame, "TOPLEFT", HUD_PAD, -y)
    local titleLines, titleOut = clampText(titleFs, esc(titleText), HUD_W - 2 * HUD_PAD, 12, 2)
    paintFs(titleFs, titleOut, 1, 1, 1)
    y = y + titleLines * 16

    if detailText ~= "" then
        pcall(detailFs.ClearAllPoints, detailFs)
        detailFs:SetPoint("TOPLEFT", frame, "TOPLEFT", HUD_PAD, -(y + 1))
        detailFs:Show()
        local detailLines, detailOut = clampText(detailFs, esc(detailText), HUD_W - 2 * HUD_PAD, 11, 2)
        paintFs(detailFs, detailOut, DIM_RGB[1], DIM_RGB[2], DIM_RGB[3])
        y = y + 1 + detailLines * 15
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
    local header, titleText, detailText, etaText, etaLive
    if model then
        if model.planning then
            header = "QUESTROUTE"
            titleText = "Planning route..."
            detailText = ""
        else
            if model.active then
                header = string.format("STEP %d/%d", model.index, model.total)
            else
                header = string.format("NEXT %d/%d", model.index, model.total)
            end
            titleText = stepTitle(model)
            detailText = stepDetail(model)
        end
        etaText, etaLive = pathlabEta(model)
    else
        header = "QUESTROUTE"
        titleText = EDIT_MODE_TEXT
        detailText = "Drag to place"
        etaText, etaLive = "", false
    end
    layout(header, etaText, etaLive, titleText, detailText)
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
