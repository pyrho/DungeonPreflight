local addonName, ns = ...

-- Nightglass rounded surfaces: a 9-slice helper over one 64x64 white TGA.
--
-- Media/df-round.tga (16 px corner radius, straight alpha, baked by
-- dev/tools/make_textures.py) is white RGB + coverage alpha, so a rect is
-- tinted with SetVertexColor. R.Rect cuts the texture into 9 slices (4
-- corners at 1:1 scale + 4 stretched edges + a stretched centre), so any
-- w x h rectangle gets clean corners at any radius up to 16 px.
--
-- Pooling belongs to the caller: R.Rect never creates a texture. `get(i)`
-- must return a (pooled, already shown) Texture for slice i in the caller's
-- parent/layer/sublevel, or nil if it has none. Slices:
--   1 top-left   2 top     3 top-right
--   4 left       5 centre  6 right
--   7 bottom-left 8 bottom 9 bottom-right
-- The caller's acquire helper should key slots by role + slice so two rects
-- on the same parent never share a slot. `get` is only called for slices a
-- draw needs: 1 in flat mode, up to 9 when rounded. Reset your pool (hide
-- all slots) before a frame's draws so slices 2..9 left over from an earlier
-- rounded draw cannot stay visible when a later draw falls back to flat.
--
-- Flat fallback (today's square plates): one texture, anchored, sized and
-- SetColorTexture(r, g, b, a). It is used when
--   * R.enabled is false (the style switch), or
--   * DungeonPreflightDB.ui.round == false (the saved square switch), or
--   * Media/df-round cannot be loaded (SetTexture returns false / errors),
--     probed once and cached in R.available, or
--   * w or h is too small for a 2 px corner.
--
-- Usage:
--   local R = ns.Round
--   local function get(i)
--       return U.texture(holder, "BACKGROUND", -1, "round:card:" .. role .. ":" .. i)
--   end
--   local mode = R.Rect(holder, get, x, y, w, h, 8, r, g, b, a) -- "round"|"flat"|nil
--
-- Callers in SunkenUI.lua must reach this through U/ns tables, not new
-- module-level locals (render() sits at Lua 5.1's 60-upvalue ceiling).
local R = {}
ns.Round = R

R.tex = "Interface\\AddOns\\" .. tostring(addonName) .. "\\Media\\df-round"
R.enabled = true        -- style switch: rounded glass on, flat squares off
R.available = nil       -- nil = not probed yet, true = loaded, false = missing
R.DEFAULT_CORNER = 8    -- px; matches the card/inset radius token
R.MAX_CORNER = 16       -- px; the baked corner radius (16/64 = 0.25 crop)
local CROP = 0.25

-- Forget the texture probe (tests, or after a file is added at runtime).
function R.Reset()
    R.available = nil
    R.pathAvail = nil
end

-- Set the rounded/flat switch; returns the new state.
function R.SetEnabled(on)
    R.enabled = on ~= false
    return R.enabled
end

-- Saved square switch: DungeonPreflightDB.ui.round == false forces flat.
-- (SavedVariables are bound after file load, so this is read per draw, not
-- cached at file scope.)
local function dbSquare()
    local db = DungeonPreflightDB
    if type(db) == "table" then
        local ui = db.ui
        if type(ui) == "table" and ui.round == false then return true end
    end
    return false
end

-- Slice geometry in rect-local pixels from the rect's top-left corner:
-- { offsetX, offsetY, width, height, u0, u1, v0, v1 }.
local function sliceGeometry(w, h, c)
    local mw, mh = w - 2 * c, h - 2 * c
    return {
        { 0, 0, c, c, 0, CROP, 0, CROP },                     -- 1 top-left
        { c, 0, mw, c, CROP, 1 - CROP, 0, CROP },             -- 2 top
        { w - c, 0, c, c, 1 - CROP, 1, 0, CROP },             -- 3 top-right
        { 0, c, c, mh, 0, CROP, CROP, 1 - CROP },             -- 4 left
        { c, c, mw, mh, CROP, 1 - CROP, CROP, 1 - CROP },     -- 5 centre
        { w - c, c, c, mh, 1 - CROP, 1, CROP, 1 - CROP },     -- 6 right
        { 0, h - c, c, c, 0, CROP, 1 - CROP, 1 },             -- 7 bottom-left
        { c, h - c, mw, c, CROP, 1 - CROP, 1 - CROP, 1 },     -- 8 bottom
        { w - c, h - c, c, c, 1 - CROP, 1, 1 - CROP, 1 },     -- 9 bottom-right
    }
end

-- Anchor to the rect's top-left on `parent` (TOPLEFT x, -y). A nil/false
-- parent skips anchoring so the caller can place the slice itself.
local function place(parent, tex, x, y, w, h)
    if tex.ClearAllPoints then tex:ClearAllPoints() end
    if parent then tex:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y) end
    tex:SetSize(w, h)
end

local function paintFlat(parent, tex, x, y, w, h, r, g, b, a)
    place(parent, tex, x, y, w, h)
    tex:SetColorTexture(r, g, b, a)
end

-- R.Rect(parent, get, x, y, w, h, corner, r, g, b, a)
--   -> "round" | "flat" | nil (bad w/h or get)
-- x, y = the rect's top-left in parent's TOPLEFT coordinates (y grows down).
-- corner = radius in px (default 8, clamped to MAX_CORNER and min(w,h)/2).
function R.Rect(parent, get, x, y, w, h, corner, r, g, b, a)
    if type(get) ~= "function" then return nil end
    if type(w) ~= "number" or type(h) ~= "number" or w <= 0 or h <= 0 then return nil end
    r, g, b = r or 1, g or 1, b or 1
    a = a or 1
    local c = tonumber(corner) or R.DEFAULT_CORNER
    if c > R.MAX_CORNER then c = R.MAX_CORNER end
    local maxC = math.floor(math.min(w, h) / 2)
    if c > maxC then c = maxC end

    local first = get(1)
    if not first then return nil end

    -- Flat: style switch off, saved square switch, c < 2 px, or known-missing
    -- texture. No SetTexture is attempted in this mode.
    if not R.enabled or dbSquare() or R.available == false or c < 2 then
        paintFlat(parent, first, x, y, w, h, r, g, b, a)
        return "flat"
    end

    -- Probe the asset once on the first slice: a missing file makes
    -- SetTexture return false (or error on a stub) and the rect falls back
    -- to a flat plate from then on.
    local probed = false
    if R.available == nil then
        probed = true
        local ok, res = pcall(first.SetTexture, first, R.tex)
        if not ok or res == false then
            R.available = false
            paintFlat(parent, first, x, y, w, h, r, g, b, a)
            return "flat"
        end
        R.available = true
    end

    local geo = sliceGeometry(w, h, c)
    local drawn = 0
    for i = 1, 9 do
        local s = geo[i]
        local tex = first
        if i > 1 then tex = get(i) end
        if tex and s[3] > 0 and s[4] > 0 then
            place(parent, tex, x + s[1], y + s[2], s[3], s[4])
            if not (i == 1 and probed) and tex.SetTexture then pcall(tex.SetTexture, tex, R.tex) end
            if tex.SetVertexColor then pcall(tex.SetVertexColor, tex, r, g, b, a) end
            if tex.SetTexCoord then pcall(tex.SetTexCoord, tex, s[5], s[6], s[7], s[8]) end
            drawn = drawn + 1
        end
    end
    if drawn == 0 then return nil end
    return "round"
end

-- Generic 9-slice for any white-with-alpha texture (df-ring.tga): the same
-- slice geometry and crop as Rect, with the texture path passed per call and
-- an availability probe per path. Returns "round" when drawn, nil otherwise
-- (the caller hides its slices instead of drawing a solid plate).
R.pathAvail = nil
function R.RectTex(texPath, parent, get, x, y, w, h, corner, r, g, b, a)
    if type(get) ~= "function" or type(texPath) ~= "string" then return nil end
    if type(w) ~= "number" or type(h) ~= "number" or w <= 0 or h <= 0 then return nil end
    r, g, b = r or 1, g or 1, b or 1
    a = a or 1
    local c = tonumber(corner) or R.DEFAULT_CORNER
    if c > R.MAX_CORNER then c = R.MAX_CORNER end
    local maxC = math.floor(math.min(w, h) / 2)
    if c > maxC then c = maxC end
    local first = get(1)
    if not first then return nil end
    if not R.enabled or dbSquare() or c < 2 then return nil end
    if not R.pathAvail then R.pathAvail = {} end
    local avail = R.pathAvail[texPath]
    local probed = false
    if avail == nil then
        probed = true
        local ok, res = pcall(first.SetTexture, first, texPath)
        if not ok or res == false then
            R.pathAvail[texPath] = false
            return nil
        end
        R.pathAvail[texPath] = true
        avail = true
    end
    if avail == false then return nil end
    local geo = sliceGeometry(w, h, c)
    local drawn = 0
    for i = 1, 9 do
        local sl = geo[i]
        local tex = first
        if i > 1 then tex = get(i) end
        if tex and sl[3] > 0 and sl[4] > 0 then
            place(parent, tex, x + sl[1], y + sl[2], sl[3], sl[4])
            if not (i == 1 and probed) and tex.SetTexture then
                pcall(tex.SetTexture, tex, texPath)
            end
            if tex.SetVertexColor then pcall(tex.SetVertexColor, tex, r, g, b, a) end
            if tex.SetTexCoord then pcall(tex.SetTexCoord, tex, sl[5], sl[6], sl[7], sl[8]) end
            drawn = drawn + 1
        end
    end
    if drawn == 0 then return nil end
    return "round"
end
