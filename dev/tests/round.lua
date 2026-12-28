-- Round contract: ns.Round.Rect 9-slice geometry/tint over a caller-supplied
-- pooled-texture getter, the flat SetColorTexture fallback (switch off, saved
-- square switch, missing Media/df-round, rect too small), the baked
-- df-round.tga asset itself, and the toc load order (Round before
-- SunkenUI/Hud). Offline, no client.
local ROUND_FILE = "DungeonPreflight/Round.lua"
local TGA_FILE = "DungeonPreflight/Media/df-round.tga"
local TOC_FILE = "DungeonPreflight/DungeonPreflight.toc"

local ns = {}
assert(loadfile(ROUND_FILE))("DungeonPreflight", ns)
local R = assert(ns.Round, "Round module exposed as ns.Round")

local checks = 0
local function ok(cond, what)
    checks = checks + 1
    if not cond then error("FAIL: " .. tostring(what), 2) end
end
local function near(a, b)
    return type(a) == "number" and type(b) == "number" and math.abs(a - b) < 1e-9
end
local function sameList(got, want)
    if type(got) ~= "table" or #got ~= #want then return false end
    for i = 1, #want do
        if not near(got[i], want[i]) then return false end
    end
    return true
end

-- Fake pooled-texture getter: one Texture per slice index, created on first
-- ask, recording every geometry/texture call. opts.missingTexture makes
-- SetTexture return false (file absent); opts.throwTexture makes it error.
local function newPool(opts)
    opts = opts or {}
    local pool = { texs = {}, getCalls = 0, setTextureCalls = 0, created = 0, colorCalls = 0 }
    function pool.get(i)
        pool.getCalls = pool.getCalls + 1
        local t = pool.texs[i]
        if not t then
            pool.created = pool.created + 1
            t = { index = i, points = {} }
            function t:ClearAllPoints() self.points = {} end
            function t:SetPoint(point, rel, relPoint, x, y)
                self.points[#self.points + 1] = { point, rel, relPoint, x, y }
            end
            function t:SetSize(w, h) self.w, self.h = w, h end
            function t:SetTexture(path)
                pool.setTextureCalls = pool.setTextureCalls + 1
                if opts.throwTexture then error("texture failure") end
                if opts.missingTexture then return false end
                self.path = path
                self.rgba = nil
                return true
            end
            function t:SetColorTexture(r, g, b, a)
                pool.colorCalls = pool.colorCalls + 1
                self.rgba = { r, g, b, a }
                self.path = nil
            end
            function t:SetVertexColor(r, g, b, a) self.vcolor = { r, g, b, a } end
            function t:SetTexCoord(l, r, top, bottom) self.texcoord = { l, r, top, bottom } end
            pool.texs[i] = t
        end
        return t
    end
    return pool
end
local holder = { name = "holder" }

-- 1. Module surface.
ok(R.tex == "Interface\\AddOns\\DungeonPreflight\\Media\\df-round",
    "texture path resolves from the loaded folder name")
ok(R.enabled == true, "rounded style is on by default")
ok(R.available == nil, "texture probe starts unknown")
ok(R.DEFAULT_CORNER == 8 and R.MAX_CORNER == 16, "corner tokens: 8 px default, 16 px baked radius")

-- 2. Unusable arguments return nil without probing or creating textures.
ok(R.Rect(holder, nil, 0, 0, 10, 10) == nil, "non-function getter is refused")
do
    local p = newPool()
    ok(R.Rect(holder, p.get, 0, 0, 0, 10, 8, 1, 1, 1, 1) == nil, "zero width is refused")
    ok(R.Rect(holder, p.get, 0, 0, 10, -3, 8, 1, 1, 1, 1) == nil, "negative height is refused")
    ok(R.Rect(holder, p.get, 0, 0, 10, 10, 8, 1, 1, 1, 1) == "round", "sane rect draws")
    R.Reset()
    ok(R.Rect(holder, function() return nil end, 0, 0, 10, 10, 8, 1, 1, 1, 1) == nil,
        "getter returning no texture is refused")
end

-- 3. Rounded 9-slice: first draw probes the asset and cuts 9 slices.
do
    local p = newPool()
    local r, g, b, a = 0.12, 0.14, 0.165, 0.8
    local mode = R.Rect(holder, p.get, 10, 20, 200, 120, 8, r, g, b, a)
    ok(mode == "round", "available texture draws rounded")
    ok(R.available == true, "probe cached the texture as available")
    ok(p.getCalls == 9, "nine slices requested for a rounded rect")
    ok(p.created == 9, "nine pooled textures created on first draw")
    ok(p.setTextureCalls == 9, "probe sets the file once, then each other slice once")
    ok(p.colorCalls == 0, "rounded draw never calls SetColorTexture")
    local want = {
        -- { ox, oy, w, h, u0, u1, v0, v1 }
        { 10, -20, 8, 8, 0, 0.25, 0, 0.25 },
        { 18, -20, 184, 8, 0.25, 0.75, 0, 0.25 },
        { 202, -20, 8, 8, 0.75, 1, 0, 0.25 },
        { 10, -28, 8, 104, 0, 0.25, 0.25, 0.75 },
        { 18, -28, 184, 104, 0.25, 0.75, 0.25, 0.75 },
        { 202, -28, 8, 104, 0.75, 1, 0.25, 0.75 },
        { 10, -132, 8, 8, 0, 0.25, 0.75, 1 },
        { 18, -132, 184, 8, 0.25, 0.75, 0.75, 1 },
        { 202, -132, 8, 8, 0.75, 1, 0.75, 1 },
    }
    for i = 1, 9 do
        local t, w = p.texs[i], want[i]
        local pt = t.points[1]
        ok(pt and pt[1] == "TOPLEFT" and pt[2] == holder and pt[3] == "TOPLEFT",
            "slice " .. i .. " anchored to the parent's TOPLEFT")
        ok(pt and near(pt[4], w[1]) and near(pt[5], w[2]),
            "slice " .. i .. " offset " .. w[1] .. "," .. w[2])
        ok(near(t.w, w[3]) and near(t.h, w[4]),
            "slice " .. i .. " sized " .. w[3] .. "x" .. w[4])
        ok(t.path == R.tex, "slice " .. i .. " uses Media/df-round")
        ok(sameList(t.texcoord, { w[5], w[6], w[7], w[8] }),
            "slice " .. i .. " crops the right texcoord")
        ok(sameList(t.vcolor, { r, g, b, a }), "slice " .. i .. " carries the tint")
    end
end

-- 4. Pool reuse: same textures come back, geometry and texcoords are rewritten.
do
    local p = newPool()
    R.Rect(holder, p.get, 10, 20, 200, 120, 8, 1, 1, 1, 1)
    local first1 = p.texs[1]
    local mode = R.Rect(holder, p.get, 0, 0, 100, 50, 12, 0.5, 0.5, 0.5, 1)
    ok(mode == "round" and p.created == 9, "second draw reuses the pooled slices")
    ok(p.texs[1] == first1 and p.getCalls == 18, "same texture objects acquired again")
    ok(near(p.texs[1].w, 12) and near(p.texs[1].h, 12), "corner resized to the new radius")
    ok(sameList(p.texs[2].texcoord, { 0.25, 0.75, 0, 0.25 }), "texcoords re-applied on reuse")
    ok(near(p.texs[5].w, 76) and near(p.texs[5].h, 26), "centre stretched between the corners")
    local pt = p.texs[5].points[1]
    ok(pt and near(pt[4], 12) and near(pt[5], -12), "centre offset follows the new corner")
    ok(p.setTextureCalls == 18, "reused slices get SetTexture again (idempotent)")
end

-- 5. Radius clamps: at the baked 16 px maximum, and at half the short side.
do
    local p = newPool()
    R.Rect(holder, p.get, 0, 0, 300, 300, 40, 1, 1, 1, 1)
    ok(near(p.texs[1].w, 16) and near(p.texs[2].w, 268) and near(p.texs[2].h, 16),
        "corner clamped to the 16 px baked radius")
    local q = newPool()
    ok(R.Rect(holder, q.get, 0, 0, 10, 20, 8, 1, 1, 1, 1) == "round", "narrow rect still rounds")
    ok(near(q.texs[1].w, 5) and near(q.texs[4].h, 10), "corner clamped to half the short side")
    ok(q.texs[2].w == nil and q.texs[5].w == nil and q.texs[8].w == nil,
        "zero-width top/centre/bottom slices are skipped")
    ok(#q.texs[2].points == 0, "skipped slice is never anchored")
    local d = newPool()
    R.Rect(holder, d.get, 0, 0, 100, 100, nil, 1, 1, 1, 1)
    ok(near(d.texs[1].w, 8), "nil corner uses the 8 px default")
end

-- 6. Flat fallback: c < 2 px, style switch off, saved square switch.
do
    local p = newPool()
    local mode = R.Rect(holder, p.get, 5, 6, 3, 10, 8, 0.2, 0.3, 0.4, 0.55)
    ok(mode == "flat", "rect too small for a 2 px corner goes flat")
    ok(p.getCalls == 1 and p.created == 1, "flat path asks for exactly one texture")
    ok(p.setTextureCalls == 0, "flat path never touches SetTexture")
    ok(p.texs[1].path == nil and sameList(p.texs[1].rgba, { 0.2, 0.3, 0.4, 0.55 }),
        "flat plate is a SetColorTexture fill")
    ok(near(p.texs[1].w, 3) and near(p.texs[1].h, 10), "flat plate sized to the rect")
    local pt = p.texs[1].points[1]
    ok(pt and pt[1] == "TOPLEFT" and near(pt[4], 5) and near(pt[5], -6),
        "flat plate anchored at the rect's top-left")

    ok(R.SetEnabled(false) == false and R.enabled == false, "SetEnabled(false) is the square switch")
    local q = newPool()
    local modeOff = R.Rect(holder, q.get, 1, 2, 120, 40, 8, 0.1, 0.1, 0.12, 0.9)
    ok(modeOff == "flat", "disabled switch draws flat plates")
    ok(q.getCalls == 1 and q.setTextureCalls == 0 and q.colorCalls == 1,
        "disabled switch: one texture, colour fill only")
    ok(sameList(q.texs[1].rgba, { 0.1, 0.1, 0.12, 0.9 }), "flat tint matches the arguments")
    ok(R.SetEnabled(true) == true, "SetEnabled(true) restores rounded style")
    ok(R.Rect(holder, q.get, 1, 2, 120, 40, 8, 0.1, 0.1, 0.12, 0.9) == "round",
        "re-enabled switch draws rounded again")

    DungeonPreflightDB = { ui = { round = false } }
    local s = newPool()
    ok(R.Rect(holder, s.get, 0, 0, 100, 40, 8, 1, 1, 1, 1) == "flat",
        "DungeonPreflightDB.ui.round == false forces flat")
    ok(s.colorCalls == 1 and s.setTextureCalls == 0, "saved square switch: colour fill only")
    DungeonPreflightDB = { ui = { round = true } }
    ok(R.Rect(holder, s.get, 0, 0, 100, 40, 8, 1, 1, 1, 1) == "round",
        "saved round == true keeps rounded")
    DungeonPreflightDB = nil
    ok(R.Rect(holder, s.get, 0, 0, 100, 40, 8, 1, 1, 1, 1) == "round",
        "no saved DB keeps rounded")
end

-- 7. Missing texture: SetTexture returning false or throwing falls back to
-- flat, is remembered, and is re-probed only after R.Reset().
do
    R.Reset()
    ok(R.available == nil, "Reset() forgets the probe")
    local missing = newPool({ missingTexture = true })
    local mode = R.Rect(holder, missing.get, 3, 4, 150, 60, 9, 0.3, 0.3, 0.35, 0.7)
    ok(mode == "flat", "SetTexture returning false falls back to flat")
    ok(R.available == false, "missing asset is remembered")
    ok(missing.setTextureCalls == 1, "probe ran exactly once")
    ok(sameList(missing.texs[1].rgba, { 0.3, 0.3, 0.35, 0.7 }) and near(missing.texs[1].w, 150)
        and near(missing.texs[1].h, 60), "missing-texture fallback draws the full flat plate")
    ok(#missing.texs[1].points == 1 and near(missing.texs[1].points[1][4], 3)
        and near(missing.texs[1].points[1][5], -4), "missing-texture plate anchored at the rect")

    local later = newPool()
    ok(R.Rect(holder, later.get, 0, 0, 80, 30, 8, 1, 1, 1, 1) == "flat",
        "known-missing asset stays flat on later draws")
    ok(later.setTextureCalls == 0 and later.getCalls == 1,
        "later draws do not re-probe or request extra slices")
    ok(later.colorCalls == 1, "later draws still paint the flat plate")

    R.Reset()
    ok(R.Rect(holder, later.get, 0, 0, 80, 30, 8, 1, 1, 1, 1) == "round" and R.available == true,
        "Reset() lets a healthy pool draw rounded")

    R.Reset()
    local throwing = newPool({ throwTexture = true })
    ok(R.Rect(holder, throwing.get, 0, 0, 80, 30, 8, 1, 1, 1, 1) == "flat" and R.available == false,
        "SetTexture error is caught and falls back to flat")
    ok(throwing.colorCalls == 1, "throwing fallback still paints flat")
    R.Reset()
end

-- 8. Parent == false leaves anchoring to the caller (slices still sized and
-- textured). Default tint is opaque white.
do
    local p = newPool()
    ok(R.Rect(false, p.get, 0, 0, 64, 64, 8) == "round", "unparented rect still draws")
    ok(#p.texs[1].points == 0, "parent == false skips SetPoint")
    ok(near(p.texs[1].w, 8) and p.texs[1].path == R.tex, "unparented slice still sized and textured")
    ok(sameList(p.texs[1].vcolor, { 1, 1, 1, 1 }), "default tint is opaque white")
end

-- 9. The baked asset: 64x64 32-bit uncompressed TGA, top-left origin, white
-- RGB (straight alpha), rounded 16 px corners, no footer.
do
    local fh = assert(io.open(TGA_FILE, "rb"), "Media/df-round.tga is baked and committed")
    local data = fh:read("*a")
    fh:close()
    local function u8(i) return string.byte(data, i) end
    local function u16(i) return u8(i) + u8(i + 1) * 256 end
    ok(u8(1) == 0 and u8(2) == 0 and u8(3) == 2, "TGA: no id/cmap, image type 2 (uncompressed true-colour)")
    ok(u16(13) == 64 and u16(15) == 64, "TGA: 64x64 (power-of-two 9-slice atlas)")
    ok(u8(17) == 32, "TGA: 32 bits per pixel")
    ok(u8(18) == 0x28, "TGA: top-left origin with 8 alpha bits (matches Logo*.tga)")
    ok(#data == 18 + 64 * 64 * 4, "TGA: exact 18-byte header + pixel data, no footer")
    local function px(x, y)
        local o = 18 + (y * 64 + x) * 4
        return u8(o + 3), u8(o + 2), u8(o + 1), u8(o + 4) -- r, g, b, a
    end
    local function alphaAt(x, y)
        local _, _, _, a = px(x, y)
        return a
    end
    local cr, cg, cb, ca = px(0, 0)
    ok(ca == 0, "corner pixel is fully transparent")
    ok(cr == 255 and cg == 255 and cb == 255, "transparent pixel keeps white RGB (straight alpha)")
    ok(alphaAt(63, 0) == 0 and alphaAt(0, 63) == 0 and alphaAt(63, 63) == 0,
        "all four corners transparent")
    ok(alphaAt(32, 32) == 255 and px(32, 32) == 255, "centre is opaque white")
    ok(alphaAt(32, 0) == 255 and alphaAt(32, 63) == 255 and alphaAt(0, 32) == 255
        and alphaAt(63, 32) == 255, "edge middles (9-slice stretch zones) are opaque")
    local partial = 0
    for y = 0, 15 do
        for x = 0, 15 do
            local a = alphaAt(x, y)
            if a > 0 and a < 255 then partial = partial + 1 end
        end
    end
    ok(partial >= 8, "corner arc is anti-aliased (" .. partial .. " partial-alpha pixels)")
    for i = 0, 9 do
        ok(alphaAt(i, 0) == 0 and alphaAt(0, i) == 0,
            "corner carve clears the first 10 px of the top and left edge")
    end
    local asymmetric = 0
    for y = 0, 63 do
        for x = 0, 32 do
            local r1, g1, b1, a1 = px(x, y)
            local r2, g2, b2, a2 = px(63 - x, y)
            if a1 ~= a2 or r1 ~= r2 or g1 ~= g2 or b1 ~= b2 then asymmetric = asymmetric + 1 end
        end
    end
    ok(asymmetric == 0, "TGA is symmetric left-right (" .. asymmetric .. " mismatches)")
end

-- 10. TOC: Round.lua loads before SunkenUI.lua and Hud.lua.
do
    local fh = assert(io.open(TOC_FILE, "r"))
    local order, roundLine, sunkenLine, hudLine = 0, nil, nil, nil
    for line in fh:lines() do
        local name = line:match("^%s*(.-)%s*$")
        if name ~= "" and name:sub(1, 1) ~= "#" then
            order = order + 1
            name = name:gsub("\\", "/")
            if name == "Round.lua" then roundLine = order end
            if name == "SunkenUI.lua" then sunkenLine = order end
            if name == "Hud.lua" then hudLine = order end
        end
    end
    fh:close()
    ok(roundLine ~= nil, "toc lists Round.lua")
    ok(sunkenLine ~= nil and hudLine ~= nil and roundLine < sunkenLine and roundLine < hudLine,
        "Round.lua is loaded before SunkenUI.lua and Hud.lua")
end

-- 11. TOC: IconTexture is declared and points at a real, packaged file, so
-- the Blizzard AddOns list / AddonCompartment never falls back to the
-- generic "?" placeholder for a missing icon (player-reported, 0.8.94-dev).
do
    local fh = assert(io.open(TOC_FILE, "r"))
    local iconValue = nil
    for line in fh:lines() do
        local v = line:match("^##%s*IconTexture:%s*(.-)%s*$")
        if v then iconValue = v end
    end
    fh:close()
    ok(iconValue ~= nil and iconValue ~= "", "toc declares ## IconTexture:")
    if iconValue then
        local rel = iconValue:gsub("\\", "/"):gsub("^Interface/AddOns/DungeonPreflight/", "DungeonPreflight/")
        ok(rel:sub(1, #"DungeonPreflight/") == "DungeonPreflight/",
            "IconTexture points inside the addon's own folder: " .. iconValue)
        local f = io.open(rel .. ".tga", "rb")
        ok(f ~= nil, "IconTexture file exists on disk at " .. rel .. ".tga")
        if f then f:close() end
    end
end

print("ok   round: 9-slice geometry, flat fallback, df-round.tga, toc order and IconTexture (" .. checks .. " checks)")
