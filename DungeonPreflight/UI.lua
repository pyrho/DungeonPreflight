local addonName, ns = ...

-- Dungeon Preflight panel: the same plan the chat prints, laid out once, with two buttons.
-- Self-contained: it does not read or write any other addon's settings. If EllesmereUI is
-- installed and exposes its frame colour, the panel borrows it; otherwise it uses its own.

local C = {
    bg     = { 0.086, 0.094, 0.118, 0.96 },
    border = { 0.32, 0.29, 0.42, 1 },
    accent = "b58ce0",
    muted  = "9c98ad",
}

local function theme()
    if EllesmereUI and EllesmereUI.GetThemeColor then
        local ok, col = pcall(EllesmereUI.GetThemeColor, EllesmereUI, "frame")
        if ok and type(col) == "table" then
            return { col[1], col[2], col[3], 0.96 },
                   { col[1] * 1.5, col[2] * 1.5, col[3] * 1.6, 1 }
        end
    end
    return C.bg, C.border
end

local UI = {}
ns.UI = UI

local frame, title, status, holder, scroll
local rowCount = 0
ns.UI.rowCount = 0

local function font(parent, y, height, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, y - height)
    return fs
end

local function render()
    if not frame then return end
    rowCount = 0

    local P = ns.PLAN
    if not P or not P.dun then
        ns.UI.rowCount = 0
        return
    end

    -- wipe the previous text
    for i = holder:GetNumChildren(), 1, -1 do
        local c = holder:GetChild(i)
        if c and c.Hide then c:Hide() end
        if c and c.SetText then c:SetText("") end
    end

    local y = 0
    local function line(text, colour)
        rowCount = rowCount + 1
        local fs = font(holder, y, 16)
        if colour then fs:SetTextColor(colour) end
        fs:SetText(text)
        y = y + 18
    end
    local function heading(text)
        rowCount = rowCount + 1
        local fs = font(holder, y, 16)
        fs:SetTextColor(C.accent)
        fs:SetText(text)
        y = y + 20
    end

    title:SetText(string.format("%s   |cff%slevel %d-%d|r", P.dun.n, C.muted, P.dun.lvl[1], P.dun.lvl[2]))

    if #P.orderBefore == 0 then
        line("|cff" .. C.muted .. "No pickups for your level and side.|r")
    else
        heading("BEFORE THE DOOR")
        for _, idx in ipairs(P.orderBefore) do
            local st = P.before[idx]
            local where = st.npc or "Dungeon entrance"
            local what = table.concat(st.take, ", ")
            if #st.hand > 0 and not st.handAtSame then what = "hand in " .. table.concat(st.hand, ", ") end
            if st.entrance then what = "entrance" end
            line(string.format("%d.|r %s  |cff%s%s|r", rowCount, where, C.muted, what))
        end
    end

    if #P.orderAfter > 0 then
        heading("AFTER THE RUN")
        for _, idx in ipairs(P.orderAfter) do
            local st = P.after[idx]
            line(string.format("%d.|r %s  |cff%s%s|r", rowCount,
                st.npc or "Hand in", C.muted, "hand in " .. table.concat(st.hand, ", ")))
        end
    end

    if #P.out > 0 then
        local bits = {}
        for _, o in ipairs(P.out) do bits[#bits + 1] = o.n .. " (" .. o.why .. ")" end
        line("|cff7f7f7fNot shown: " .. table.concat(bits, ", ") .. "|r")
    end

    holder:SetHeight(y + 20)
    if scroll then scroll:SetVerticalScroll(math.max(0, y + 20 - 240)) end
    status:SetText("|cff" .. C.muted .. "/dp go   /dp back   Esc closes|r")
    ns.UI.rowCount = rowCount
end

local function button(parent, label, x, fn, width)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width or 110, 22)
    b:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", x, 10)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(b)
    bg:SetColorTexture(0.16, 0.15, 0.22, 1)
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetText(label)
    fs:SetPoint("CENTER")
    b.bg, b.fs = bg, fs
    b:SetScript("OnClick", fn)
    b:SetScript("OnEnter", function() bg:SetColorTexture(0.26, 0.23, 0.34, 1) end)
    b:SetScript("OnLeave", function() bg:SetColorTexture(0.16, 0.15, 0.22, 1) end)
    return b
end

local function ensureFrame()
    if frame then return end
    local bg, border = theme()
    frame = CreateFrame("Frame", "DungeonPreflightFrame", UIParent)
    frame:SetSize(440, 330)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    frame:SetFrameStrata("MEDIUM")
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function() frame:StartMoving() end)
    frame:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        local _, _, _, x, y = frame:GetPoint()
        DungeonPreflightDB.ui = DungeonPreflightDB.ui or {}
        DungeonPreflightDB.ui.x, DungeonPreflightDB.ui.y = x, y
    end)
    frame:SetBackdrop({})
    frame:SetBackdropColor(bg[1], bg[2], bg[3], bg[4])
    frame:SetBackdropBorderColor(border[1], border[2], border[3], border[4])

    title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetNonSpaceWrap(true)
    title:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -10)

    scroll = CreateFrame("ScrollFrame", nil, frame)
    scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -34)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, 44)
    local inner = CreateFrame("Frame", nil, scroll)
    inner:SetWidth(390)
    inner:SetHeight(10)
    scroll:SetScrollChild(inner)
    holder = inner

    button(frame, "Go pickups", 12, function()
        if ns.Go() then render() end
    end)
    button(frame, "Go hand-ins", 134, ns.Back)
    local close = button(frame, "Close", 256, function() frame:Hide() end, 70)
    close.fs:SetTextColor("e8e4f0")

    status = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    status:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, 14)

    frame:SetScript("OnEscapePressed", function() frame:Hide() end)
    frame:Hide()
end

ns.UI.Render = render

ns.UI.Open = function(dun)
    ensureFrame()
    if dun then ns.Plan(dun) end
    if ns.PLAN and ns.PLAN.dun then
        render()
        frame:Show()
    end
end