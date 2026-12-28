#!/usr/bin/env python3
"""Bake Dungeon Preflight's UI textures into DungeonPreflight/Media/.

Run from anywhere:  python3 dev/tools/make_textures.py
Verify only:        python3 dev/tools/make_textures.py --check

Pure standard library on purpose (no Pillow) and deterministic: the same
inputs always produce the same bytes, so the committed TGA can be re-baked
and diffed in CI.

df-round.tga
    64x64, 32-bit uncompressed true-colour TGA (image type 2), top-left
    origin (descriptor 0x28, 8 alpha bits), 18-byte header, no footer -- the
    same layout as the shipped Logo.tga / LogoMinimap.tga.
    White RGB with straight (non-premultiplied) alpha: a rounded square with
    a 16 px corner radius, so the 9-slice corner crop is 16/64 = 0.25 of the
    texture (see DungeonPreflight/Round.lua). Coverage is exact geometric
    supersampling (8x8 samples per pixel), so the arc is anti-aliased and the
    centre/edges are fully opaque.

df-disc.tga
    64x64 32-bit uncompressed TGA, white circle (radius 30, 2 px margin) with
    8x8 supersampled anti-aliased alpha. Drawn scaled as a tinted vertex-colour
    disc so round badges/chips/dots have smooth edges instead of relying on the
    client's low-res portrait alpha mask.

df-glow.tga
    64x64 32-bit uncompressed TGA, white radial glow: alpha falls off squared
    from the centre to zero at the edge (8x8 supersampled). Tinted with
    SetVertexColor as the soft accent halo behind the hero crest, the live map
    badge, the live card and the primary button.

df-shell.tga
    960x560 32-bit uncompressed TGA, the Nightglass panel shell baked from the
    mockup CSS: rounded rect (radius 12, anti-aliased), vertical gradient
    #181c25 -> #11141c (46%) -> #0a0c12, radial accent tint (900x380 at 82% 8%,
    accent alpha .07 fading out at 60%), 1px inset white ring (.07), the 2px
    accent top line (accent .9 -> .55 at 22% -> 0 at 72%). Rendered as one
    texture so the shell matches the mockup pixel for pixel.

df-corner.tga
    24x24 32-bit uncompressed TGA, inverse rounded corner (alpha 1 outside the
    top-left arc of radius 12, 0 inside). Tinted with the panel colour and
    drawn at the four map corners (texcoord-flipped) so the map card reads with
    rounded corners like the mockup.

df-motif-a.tga / df-motif-b.tga
    960x486 32-bit uncompressed TGAs, the mockup empty-state `.hero svg.motif`
    decorations at their CSS opacity (.5): a 2px dashed route curve (dash 2,
    gap 9, round caps) and three node circles, baked per artboard (a = no
    dungeon selected, b = dungeon selected with no plan yet).

df-dot.tga
    32x32 32-bit uncompressed TGA, white filled disc (radius 42% of the box,
    4x4 supersampled). Used for the 5px map-pill dot: df-disc's near-full-box
    radius turned into a blocky plus at 5px, this one downsamples to a round
    anti-aliased dot.

df-flame.tga
    64x64 32-bit uncompressed TGA, white OUTLINE of the mockup hearthstone
    glyph: teardrop flame path (M7 2c1.8 2 3.2 3.6 3.2 5.6a3.2 3.2 0 0 1-6.4 0
    C3.8 5.6 5.2 4 7 2Z) + baseline (M2 12.4h9.2) in a 14x14 viewBox, stroke
    1.3, 3x3 supersampled. Drawn 12px (section heading) / 14px (tip tile) and
    tinted by vertex colour.

df-ring.tga
    64x64 32-bit uncompressed TGA, white rounded-rect OUTLINE (corner radius
    16, stroke 2px at 64px, 4x4 supersampled). 9-sliced like df-round: drawn
    with corner c the stroke is c/8 px on screen (c=8 -> a 1px ring), with a
    transparent centre so a translucent fill underneath is never tinted by the
    ring colour (the old "solid plate behind the fill" trick doubled every
    button and card's brightness).

df-halo.tga
    64x64 32-bit uncompressed TGA, white circle OUTLINE (outer radius 30,
    stroke 2.5px, 4x4 supersampled). Drawn 40px it is the 1.5px accent halo
    ring around the live map badge (mockup .pbadge.cur .halo).

df-mapvig.tga
    268x169 32-bit uncompressed TGA (stretched to 536x338), the mockup map
    card overlay: radial dark edge (ellipse 120% x 96% at 50% 46%, rgba(3,5,9,
    .58) from 52% out) plus the top/bottom linear darkening (rgba(4,6,10,.55)
    from the top to 20%, .60 at the bottom from 76%). Black-with-alpha.

df-you.tga
    64x64 32-bit uncompressed TGA of the mockup .you dot (drawn 18px):
    radial gradient circle at 50% 50%: #ffffff 0..34%, accent #6FDCF0 36..58%,
    accent at 25% alpha 60..100%. Anti-aliased outer edge.

dev/wowlua/stub/EllesmereUI/media/micromenu/menu-map.png, menu-quests.png
    Two 32x32 white glyphs (a map pin and an exclamation mark) for the
    wowlua EllesmereUI stub: Hud.lua draws its header buttons with EUI's
    micromenu icon paths, and the stub has no art, so the screenshot golden
    would show missing-texture placeholders. Minimal original art, no EUI
    files copied.
"""
import math
import os
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
MEDIA = os.path.join(REPO, "DungeonPreflight", "Media")
STUB_ICONS = os.path.join(REPO, "dev", "wowlua", "stub", "EllesmereUI", "media", "micromenu")

SIZE = 64
RADIUS = 16
SUPERSAMPLE = 8  # samples per axis per pixel (64 samples per pixel)


def round_alpha(size=SIZE, radius=RADIUS, ss=SUPERSAMPLE):
    """Return a size*size list of coverage bytes (row-major, top-left first)."""
    cx0, cy0 = radius, radius
    out = []
    total = ss * ss
    for y in range(size):
        for x in range(size):
            hits = 0
            for sy in range(ss):
                py = y + (sy + 0.5) / ss
                # Distance outside the straight-edge core of the rounded rect.
                dy = max(0.0, cy0 - py, py - (size - cy0))
                for sx in range(ss):
                    px = x + (sx + 0.5) / ss
                    dx = max(0.0, cx0 - px, px - (size - cx0))
                    if dx * dx + dy * dy <= radius * radius:
                        hits += 1
            out.append((hits * 255 + total // 2) // total)
    return out


def tga_bytes(size=SIZE):
    """size x size 32-bit uncompressed TGA, white RGB, straight alpha."""
    alphas = round_alpha(size, RADIUS, SUPERSAMPLE)
    header = struct.pack(
        "<BBBHHBHHHHBB",
        0,    # id length
        0,    # colour map type (none)
        2,    # image type: uncompressed true-colour
        0, 0, 0,  # colour map spec (unused)
        0, 0,     # x / y origin
        size, size,
        32,   # pixel depth
        0x28, # descriptor: top-left origin (0x20) + 8 alpha bits
    )
    assert len(header) == 18, len(header)
    body = bytearray(size * size * 4)
    i = 0
    for a in alphas:
        body[i] = 255      # B
        body[i + 1] = 255  # G
        body[i + 2] = 255  # R (white fill, straight alpha: RGB never scaled by a)
        body[i + 3] = a
        i += 4
    return header + bytes(body)


def bake_round(out="df-round.tga"):
    path = os.path.join(MEDIA, out)
    data = tga_bytes()
    with open(path, "wb") as fh:
        fh.write(data)
    print("wrote %s (%dx%d, %d bytes)" % (path, SIZE, SIZE, len(data)))
    return path, data


DISC_RADIUS = 30


def disc_alpha(size=SIZE, radius=DISC_RADIUS, ss=SUPERSAMPLE):
    """Coverage bytes for a centred circle (anti-aliased by supersampling)."""
    out = []
    total = ss * ss
    c = size / 2.0
    for y in range(size):
        for x in range(size):
            hits = 0
            for sy in range(ss):
                py = y + (sy + 0.5) / ss
                dy = py - c
                for sx in range(ss):
                    px = x + (sx + 0.5) / ss
                    dx = px - c
                    if dx * dx + dy * dy <= radius * radius:
                        hits += 1
            out.append((hits * 255 + total // 2) // total)
    return out


def glow_tga_bytes(size=SIZE, ss=SUPERSAMPLE):
    """White radial glow: alpha = (1 - d)^2, d = normalised distance from centre."""
    out = []
    total = ss * ss
    c = size / 2.0
    radius = size / 2.0
    for y in range(size):
        for x in range(size):
            acc = 0.0
            for sy in range(ss):
                py = y + (sy + 0.5) / ss - c
                for sx in range(ss):
                    px = x + (sx + 0.5) / ss - c
                    d = math.sqrt(px * px + py * py) / radius
                    if d < 1.0:
                        acc += (1.0 - d) ** 2
            out.append(int(round(acc / total * 255)))
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, size, size, 32, 0x28)
    body = bytearray(size * size * 4)
    i = 0
    for a in out:
        body[i] = body[i + 1] = body[i + 2] = 255
        body[i + 3] = a
        i += 4
    return header + bytes(body)


CORNER_SIZE = 24
CORNER_RADIUS = 12


def corner_tga_bytes(size=CORNER_SIZE, radius=CORNER_RADIUS, ss=SUPERSAMPLE):
    """Inverted rounded-corner mask: alpha 1 outside the arc, 0 inside."""
    out = []
    total = ss * ss
    for y in range(size):
        for x in range(size):
            hits = 0
            for sy in range(ss):
                py = y + (sy + 0.5) / ss
                for sx in range(ss):
                    px = x + (sx + 0.5) / ss
                    if px <= radius and py <= radius:
                        dx = radius - px
                        dy = radius - py
                        if dx * dx + dy * dy > radius * radius:
                            hits += 1
            out.append((hits * 255 + total // 2) // total)
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, size, size, 32, 0x28)
    body = bytearray(size * size * 4)
    i = 0
    for a in out:
        body[i] = body[i + 1] = body[i + 2] = 255
        body[i + 3] = a
        i += 4
    return header + bytes(body)


SHELL_W = 960
SHELL_H = 560
SHELL_ACCENT = (111, 220, 240)


def _hex(h):
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


def _lerp(a, b, t):
    return a + (b - a) * t


def _shell_base(y):
    # stops: #181c25 0%, #11141c 46%, #0a0c12 100%
    t = y / float(SHELL_H - 1)
    c0 = _hex("181c25")
    c1 = _hex("11141c")
    c2 = _hex("0a0c12")
    if t <= 0.46:
        u = t / 0.46
        return tuple(_lerp(c0[i], c1[i], u) for i in range(3))
    u = (t - 0.46) / 0.54
    return tuple(_lerp(c1[i], c2[i], u) for i in range(3))


def _in_round_rect(x, y, w, h, r):
    # signed distance for the inside test of a rounded rect; <= 0 inside
    cx = min(max(x, r), w - r)
    cy = min(max(y, r), h - r)
    dx = x - cx
    dy = y - cy
    return math.sqrt(dx * dx + dy * dy) - r


def shell_tga_bytes():
    W, H, AR, AG, AB = SHELL_W, SHELL_H, SHELL_ACCENT[0], SHELL_ACCENT[1], SHELL_ACCENT[2]
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, W, H, 32, 0x28)
    body = bytearray(W * H * 4)
    cx, cy = 0.82 * W, 0.08 * H
    i = 0
    for y in range(H):
        by = _shell_base(y)
        for x in range(W):
            r, g, b = by
            # radial accent tint: 900x380 at 82% 8%, alpha .07 -> 0 at 60%
            d = math.sqrt(((x - cx) / 900.0) ** 2 + ((y - cy) / 380.0) ** 2)
            if d < 0.6:
                a = 0.07 * (1.0 - d / 0.6)
                r = r * (1 - a) + AR * a
                g = g * (1 - a) + AG * a
                b = b * (1 - a) + AB * a
            # 2px accent top line
            if y < 2:
                t = x / float(W)
                if t <= 0.22:
                    a = 0.9 * (1.0 - (1.0 - 0.55) * (t / 0.22))
                elif t < 0.72:
                    a = 0.495 * (1.0 - (t - 0.22) / 0.50)
                else:
                    a = 0.0
                if a > 0:
                    r = r * (1 - a) + AR * a
                    g = g * (1 - a) + AG * a
                    b = b * (1 - a) + AB * a
            # 1px inset white ring (.07)
            sd = _in_round_rect(x + 0.5, y + 0.5, W, H, 12.0)
            inside = sd <= 0.0
            if inside and sd > -1.0:
                r = r * 0.93 + 255 * 0.07
                g = g * 0.93 + 255 * 0.07
                b = b * 0.93 + 255 * 0.07
            # anti-aliased outer edge (4x4 supersample of the rounded rect);
            # pixels fully outside the rounded rect (sd >= 1.5) are transparent
            if sd >= 1.5:
                alpha = 0
            elif sd > -1.5:
                hits = 0
                for sy in range(4):
                    for sx in range(4):
                        px = x + (sx + 0.5) / 4.0
                        py = y + (sy + 0.5) / 4.0
                        if _in_round_rect(px, py, W, H, 12.0) <= 0.0:
                            hits += 1
                alpha = int(round(hits * 255 / 16.0))
            else:
                alpha = 255
            # TGA stores true-colour pixels as B, G, R, A.
            body[i] = int(round(min(255, max(0, b))))
            body[i + 1] = int(round(min(255, max(0, g))))
            body[i + 2] = int(round(min(255, max(0, r))))
            body[i + 3] = alpha
            i += 4
    return header + bytes(body)


def disc_tga_bytes(size=SIZE):
    alphas = disc_alpha(size, DISC_RADIUS, SUPERSAMPLE)
    header = struct.pack(
        "<BBBHHBHHHHBB",
        0, 0, 2, 0, 0, 0, 0, 0, size, size, 32, 0x28,
    )
    body = bytearray(size * size * 4)
    i = 0
    for a in alphas:
        body[i] = 255
        body[i + 1] = 255
        body[i + 2] = 255
        body[i + 3] = a
        i += 4
    return header + bytes(body)


MAPVIG_W, MAPVIG_H = 268, 169


def mapvig_tga_bytes():
    """CSS .mapcard::after: radial dark edge + top/bottom linear darkening."""
    W, H = MAPVIG_W, MAPVIG_H
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, W, H, 32, 0x28)
    body = bytearray(W * H * 4)
    i = 0
    for y in range(H):
        ny = (y + 0.5) / H
        for x in range(W):
            nx = (x + 0.5) / W
            # radial-gradient(120% 96% at 50% 46%, transparent 52%, rgba(3,5,9,.58) 100%)
            dx = (nx - 0.5) / 1.20
            dy = (ny - 0.46) / 0.96
            d = math.sqrt(dx * dx + dy * dy)
            a_rad = 0.0
            if d > 0.52:
                t = min(1.0, (d - 0.52) / 0.48)
                a_rad = 0.58 * t
            # linear-gradient(180deg, rgba(4,6,10,.55), transparent 20%,
            #                transparent 76%, rgba(4,6,10,.60))
            a_lin = 0.0
            if ny < 0.20:
                a_lin = 0.55 * (1.0 - ny / 0.20)
            elif ny > 0.76:
                a_lin = 0.60 * ((ny - 0.76) / 0.24)
            a = 1.0 - (1.0 - a_rad) * (1.0 - a_lin)
            body[i] = 10   # B
            body[i + 1] = 6  # G
            body[i + 2] = 4  # R
            body[i + 3] = int(round(min(1.0, a) * 255))
            i += 4
    return header + bytes(body)


def you_tga_bytes(size=64, ss=8):
    """CSS .you: radial-gradient(circle, #fff 0 34%, accent 36% 58%, accent .25 60% 100%)."""
    AR, AG, AB = SHELL_ACCENT
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, size, size, 32, 0x28)
    body = bytearray(size * size * 4)
    half = size / 2.0
    i = 0
    for y in range(size):
        for x in range(size):
            r = 0.0
            g = 0.0
            b = 0.0
            a = 0.0
            # supersample for the outer edge and the ring transitions
            for sy in range(ss):
                for sx in range(ss):
                    px = x + (sx + 0.5) / ss
                    py = y + (sy + 0.5) / ss
                    d = math.sqrt((px - half) ** 2 + (py - half) ** 2) / half
                    if d > 1.0:
                        continue
                    if d <= 0.35:
                        rr, gg, bb, aa = 1.0, 1.0, 1.0, 1.0
                    elif d <= 0.59:
                        rr, gg, bb, aa = AR / 255.0, AG / 255.0, AB / 255.0, 1.0
                    else:
                        rr, gg, bb, aa = AR / 255.0, AG / 255.0, AB / 255.0, 0.25
                    r += rr * aa
                    g += gg * aa
                    b += bb * aa
                    a += aa
            n = ss * ss
            a /= n
            if a > 0:
                r /= (a * n)
                g /= (a * n)
                b /= (a * n)
            body[i] = int(round(min(1.0, b) * 255))
            body[i + 1] = int(round(min(1.0, g) * 255))
            body[i + 2] = int(round(min(1.0, r) * 255))
            body[i + 3] = int(round(min(1.0, a) * 255))
            i += 4
    return header + bytes(body)


def _flame_polylines():
    pts = []

    def cubic(p0, c1, c2, p1, n=22):
        for i in range(n + 1):
            t = i / n
            u = 1 - t
            pts.append((
                u * u * u * p0[0] + 3 * u * u * t * c1[0] + 3 * u * t * t * c2[0] + t * t * t * p1[0],
                u * u * u * p0[1] + 3 * u * u * t * c1[1] + 3 * u * t * t * c2[1] + t * t * t * p1[1]))

    cubic((7, 2), (8.8, 4), (10.2, 5.6), (10.2, 7.6))
    for i in range(1, 25):
        a = math.pi * i / 24
        pts.append((7 + 3.2 * math.cos(a), 7.6 + 3.2 * math.sin(a)))
    cubic((3.8, 7.6), (3.8, 5.6), (5.2, 4), (7, 2))
    # baseline: M2.4 12.4h9.2 (slightly trimmed so it sits inside the viewbox)
    return pts, ((2.4, 12.3), (11.6, 12.3))


def flame_tga_bytes(size=64, stroke=1.3, ss=3):
    """Mockup hearthstone SVG glyph as an alpha outline mask."""
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, size, size, 32, 0x28)
    body = bytearray(size * size * 4)
    sc = size / 14.0
    pts, base = _flame_polylines()
    segs = []
    for a, b in zip(pts, pts[1:]):
        segs.append((a[0] * sc, a[1] * sc, b[0] * sc, b[1] * sc))
    segs.append((base[0][0] * sc, base[0][1] * sc, base[1][0] * sc, base[1][1] * sc))
    r = stroke * sc / 2.0
    r2 = r * r
    i = 0
    n = ss * ss
    for y in range(size):
        for x in range(size):
            hits = 0
            for sy in range(ss):
                for sx in range(ss):
                    px = x + (sx + 0.5) / ss
                    py = y + (sy + 0.5) / ss
                    hit = False
                    for x0, y0, x1, y1 in segs:
                        dx = x1 - x0
                        dy = y1 - y0
                        dd = dx * dx + dy * dy
                        if dd > 0:
                            t = ((px - x0) * dx + (py - y0) * dy) / dd
                            if t < 0:
                                t = 0.0
                            elif t > 1:
                                t = 1.0
                            qx = x0 + t * dx
                            qy = y0 + t * dy
                        else:
                            qx, qy = x0, y0
                        ex = px - qx
                        ey = py - qy
                        if ex * ex + ey * ey <= r2:
                            hit = True
                            break
                    if hit:
                        hits += 1
            body[i] = 255
            body[i + 1] = 255
            body[i + 2] = 255
            body[i + 3] = int(round(hits * 255.0 / n))
            i += 4
    return header + bytes(body)


MOTIF_W, MOTIF_H = 960, 486


def _motif_cubic(p0, c1, c2, p1, n=180):
    pts = []
    for i in range(n + 1):
        t = i / n
        u = 1 - t
        pts.append((
            u * u * u * p0[0] + 3 * u * u * t * c1[0] + 3 * u * t * t * c2[0] + t * t * t * p1[0],
            u * u * u * p0[1] + 3 * u * u * t * c1[1] + 3 * u * t * t * c2[1] + t * t * t * p1[1]))
    return pts


def _stamp_disc(grid, gw, gh, ss, cx, cy, r):
    r2 = r * r
    x0 = max(0, int((cx - r - 1) * ss))
    x1 = min(gw - 1, int((cx + r + 1) * ss) + 1)
    y0 = max(0, int((cy - r - 1) * ss))
    y1 = min(gh - 1, int((cy + r + 1) * ss) + 1)
    for py in range(y0, y1 + 1):
        dy = (py + 0.5) / ss - cy
        dy2 = dy * dy
        row = py * gw
        for px in range(x0, x1 + 1):
            dx = (px + 0.5) / ss - cx
            if dx * dx + dy2 <= r2:
                grid[row + px] = 1


def _downsample(grid, w, h, ss):
    """2x2 (ss x ss) box filter -> per-pixel coverage 0..1 as float list."""
    out = [0.0] * (w * h)
    inv = 1.0 / (ss * ss)
    gw = w * ss
    i = 0
    for y in range(h):
        for x in range(w):
            acc = 0
            for sy in range(ss):
                row = (y * ss + sy) * gw + x * ss
                for sx in range(ss):
                    acc += grid[row + sx]
            out[i] = acc * inv
            i += 1
    return out


def _dash_path_coverage(width, height, pts_list, on=2.0, off=9.0, radius=1.0, ss=2):
    gw, gh = width * ss, height * ss
    grid = bytearray(gw * gh)
    period = on + off
    for pts in pts_list:
        acc = 0.0
        prev = pts[0]
        for cur in pts[1:]:
            seg = math.hypot(cur[0] - prev[0], cur[1] - prev[1])
            steps = max(1, int(seg / 0.25))
            for k in range(steps):
                t = (k + 0.5) / steps
                d = acc + seg * t
                if (d % period) <= on:
                    _stamp_disc(grid, gw, gh, ss,
                                prev[0] + (cur[0] - prev[0]) * t,
                                prev[1] + (cur[1] - prev[1]) * t, radius)
            acc += seg
            prev = cur
    return _downsample(grid, width, height, ss)


def _circle_coverage(width, height, cx, cy, r, ss=2):
    gw, gh = width * ss, height * ss
    grid = bytearray(gw * gh)
    _stamp_disc(grid, gw, gh, ss, cx, cy, r)
    return _downsample(grid, width, height, ss)


def _blend(a, b):
    return 1.0 - (1.0 - a) * (1.0 - b)


def motif_tga_bytes(kind):
    """Empty-state hero motif (dashed route + 3 nodes) with final CSS alpha."""
    W, H = MOTIF_W, MOTIF_H
    if kind == "a":
        paths = [_motif_cubic((40, 360), (240, 300), (300, 180), (500, 150))
                 + _motif_cubic((500, 150), (660, 128), (790, 190), (930, 120))[1:]]
        path_a = 0.14 * 0.5
        nodes = [(180, 331, 4, 0.16 * 0.5), (500, 150, 5, 0.22 * 0.5), (760, 164, 4, 0.16 * 0.5)]
    else:
        paths = [_motif_cubic((90, 120), (260, 180), (320, 300), (520, 340))
                 + _motif_cubic((520, 340), (660, 366), (800, 330), (900, 372))[1:]]
        path_a = 0.12 * 0.5
        nodes = [(300, 214, 4, 0.16 * 0.5), (520, 340, 5, 0.20 * 0.5), (760, 350, 4, 0.16 * 0.5)]
    cov = _dash_path_coverage(W, H, paths)
    alpha = [c * path_a for c in cov]
    for cx, cy, r, na in nodes:
        cc = _circle_coverage(W, H, cx, cy, r)
        for i in range(len(alpha)):
            if cc[i] > 0:
                alpha[i] = _blend(alpha[i], cc[i] * na)
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, W, H, 32, 0x28)
    body = bytearray(W * H * 4)
    i = 0
    for a in alpha:
        body[i] = 255
        body[i + 1] = 255
        body[i + 2] = 255
        body[i + 3] = int(round(min(1.0, a) * 255.0))
        i += 4
    return header + bytes(body)


def dot_tga_bytes(size=32, radius_frac=0.42, ss=4):
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, size, size, 32, 0x28)
    body = bytearray(size * size * 4)
    i = 0
    n = ss * ss
    c = size / 2.0
    r = size * radius_frac
    for y in range(size):
        for x in range(size):
            hits = 0
            for sy in range(ss):
                for sx in range(ss):
                    px = x + (sx + 0.5) / ss - c
                    py = y + (sy + 0.5) / ss - c
                    if px * px + py * py <= r * r:
                        hits += 1
            body[i] = 255
            body[i + 1] = 255
            body[i + 2] = 255
            body[i + 3] = int(round(hits * 255.0 / n))
            i += 4
    return header + bytes(body)


def ring_tga_bytes(size=64, radius=16.0, stroke=2.0, ss=4):
    """Rounded-rect outline: alpha 1 on the stroke band, 0 elsewhere."""
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, size, size, 32, 0x28)
    body = bytearray(size * size * 4)
    i = 0
    n = ss * ss
    for y in range(size):
        for x in range(size):
            hits = 0
            for sy in range(ss):
                for sx in range(ss):
                    px = x + (sx + 0.5) / ss
                    py = y + (sy + 0.5) / ss
                    sd = _in_round_rect(px, py, size, size, radius)
                    if -stroke <= sd <= 0.0:
                        hits += 1
            body[i] = 255
            body[i + 1] = 255
            body[i + 2] = 255
            body[i + 3] = int(round(hits * 255.0 / n))
            i += 4
    return header + bytes(body)


def halo_tga_bytes(size=64, radius=31.5, stroke=2.5, ss=4):
    """Circle outline (annulus): alpha 1 between radius-stroke and radius.
    Radius 31.5 fills the 64px footprint so a 40px draw is the mockup's 40px
    halo ring."""
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, size, size, 32, 0x28)
    body = bytearray(size * size * 4)
    i = 0
    n = ss * ss
    c = size / 2.0
    for y in range(size):
        for x in range(size):
            hits = 0
            for sy in range(ss):
                for sx in range(ss):
                    px = x + (sx + 0.5) / ss
                    py = y + (sy + 0.5) / ss
                    d = math.sqrt((px - c) ** 2 + (py - c) ** 2)
                    if radius - stroke <= d <= radius:
                        hits += 1
            body[i] = 255
            body[i + 1] = 255
            body[i + 2] = 255
            body[i + 3] = int(round(hits * 255.0 / n))
            i += 4
    return header + bytes(body)


ICON_SIZE = 32


def _icon_alpha(kind, size=ICON_SIZE, ss=6):
    """Coverage bytes for a 32x32 glyph: 'map' (pin) or 'quest' (bang)."""
    out = []
    total = ss * ss
    for y in range(size):
        for x in range(size):
            hits = 0
            for sy in range(ss):
                py = y + (sy + 0.5) / ss
                for sx in range(ss):
                    px = x + (sx + 0.5) / ss
                    if kind == "map":
                        # Round pin head + tapering stem.
                        dx, dy = px - 16.0, py - 12.0
                        inside = (dx * dx + dy * dy) <= 6.5 * 6.5
                        if not inside and 12.0 <= py <= 29.0:
                            half = 6.0 * (29.0 - py) / 17.0
                            inside = abs(px - 16.0) <= half
                    else:
                        # Exclamation mark: rounded bar + dot.
                        bar = abs(px - 16.0) <= 2.7 and 4.0 <= py <= 19.5
                        dot = (px - 16.0) ** 2 + (py - 26.0) ** 2 <= 2.9 * 2.9
                        inside = bar or dot
                    if inside:
                        hits += 1
            out.append((hits * 255 + total // 2) // total)
    return out


def png_bytes(kind, size=ICON_SIZE):
    alphas = _icon_alpha(kind, size)
    raw = bytearray()
    for y in range(size):
        raw.append(0)  # filter type 0 (None)
        for x in range(size):
            raw.append(255)  # R
            raw.append(255)  # G
            raw.append(255)  # B
            raw.append(alphas[y * size + x])

    def chunk(tag, body):
        return (struct.pack(">I", len(body)) + tag + body
                + struct.pack(">I", zlib.crc32(tag + body) & 0xffffffff))

    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes(raw), 9))
            + chunk(b"IEND", b""))


STUB_FILES = (("menu-map.png", "map"), ("menu-quests.png", "quest"))


def main(argv):
    os.makedirs(MEDIA, exist_ok=True)
    check = "--check" in argv[1:]
    path = os.path.join(MEDIA, "df-round.tga")
    data = tga_bytes()
    if check:
        try:
            with open(path, "rb") as fh:
                on_disk = fh.read()
        except OSError as exc:
            print("MISSING %s (%s)" % (path, exc))
            return 1
        if on_disk != data:
            print("STALE   %s differs from make_textures.py output" % path)
            return 1
        print("ok      %s matches make_textures.py (%d bytes)" % (path, len(data)))
        disc_path = os.path.join(MEDIA, "df-disc.tga")
        disc_data = disc_tga_bytes()
        try:
            with open(disc_path, "rb") as fh:
                on_disk = fh.read()
        except OSError as exc:
            print("MISSING %s (%s)" % (disc_path, exc))
            return 1
        if on_disk != disc_data:
            print("STALE   %s differs from make_textures.py output" % disc_path)
            return 1
        print("ok      %s matches make_textures.py (%d bytes)" % (disc_path, len(disc_data)))
        glow_path = os.path.join(MEDIA, "df-glow.tga")
        glow_data = glow_tga_bytes()
        try:
            with open(glow_path, "rb") as fh:
                on_disk = fh.read()
        except OSError as exc:
            print("MISSING %s (%s)" % (glow_path, exc))
            return 1
        if on_disk != glow_data:
            print("STALE   %s differs from make_textures.py output" % glow_path)
            return 1
        print("ok      %s matches make_textures.py (%d bytes)" % (glow_path, len(glow_data)))
        corner_path = os.path.join(MEDIA, "df-corner.tga")
        corner_data = corner_tga_bytes()
        try:
            with open(corner_path, "rb") as fh:
                on_disk = fh.read()
        except OSError as exc:
            print("MISSING %s (%s)" % (corner_path, exc))
            return 1
        if on_disk != corner_data:
            print("STALE   %s differs from make_textures.py output" % corner_path)
            return 1
        print("ok      %s matches make_textures.py (%d bytes)" % (corner_path, len(corner_data)))
        shell_path = os.path.join(MEDIA, "df-shell.tga")
        shell_data = shell_tga_bytes()
        try:
            with open(shell_path, "rb") as fh:
                on_disk = fh.read()
        except OSError as exc:
            print("MISSING %s (%s)" % (shell_path, exc))
            return 1
        if on_disk != shell_data:
            print("STALE   %s differs from make_textures.py output" % shell_path)
            return 1
        print("ok      %s matches make_textures.py (%d bytes)" % (shell_path, len(shell_data)))
        for fname, data in (("df-mapvig.tga", mapvig_tga_bytes()), ("df-you.tga", you_tga_bytes()),
                            ("df-ring.tga", ring_tga_bytes()), ("df-halo.tga", halo_tga_bytes()),
                            ("df-flame.tga", flame_tga_bytes()),
                            ("df-dot.tga", dot_tga_bytes()),
                            ("df-motif-a.tga", motif_tga_bytes("a")),
                            ("df-motif-b.tga", motif_tga_bytes("b"))):
            fpath = os.path.join(MEDIA, fname)
            try:
                with open(fpath, "rb") as fh:
                    on_disk = fh.read()
            except OSError as exc:
                print("MISSING %s (%s)" % (fpath, exc))
                return 1
            if on_disk != data:
                print("STALE   %s differs from make_textures.py output" % fpath)
                return 1
            print("ok      %s matches make_textures.py (%d bytes)" % (fpath, len(data)))
        for name, kind in STUB_FILES:
            ipath = os.path.join(STUB_ICONS, name)
            want = png_bytes(kind)
            try:
                with open(ipath, "rb") as fh:
                    got = fh.read()
            except OSError as exc:
                print("MISSING %s (%s)" % (ipath, exc))
                return 1
            if got != want:
                print("STALE   %s differs from make_textures.py output" % ipath)
                return 1
            print("ok      %s matches make_textures.py (%d bytes)" % (ipath, len(want)))
        return 0
    bake_round()
    for name, data in (("df-disc.tga", disc_tga_bytes()), ("df-glow.tga", glow_tga_bytes()),
                       ("df-corner.tga", corner_tga_bytes()), ("df-shell.tga", shell_tga_bytes()),
                       ("df-mapvig.tga", mapvig_tga_bytes()), ("df-you.tga", you_tga_bytes()),
                       ("df-ring.tga", ring_tga_bytes()), ("df-halo.tga", halo_tga_bytes()),
                       ("df-flame.tga", flame_tga_bytes()),
                       ("df-dot.tga", dot_tga_bytes()),
                       ("df-motif-a.tga", motif_tga_bytes("a")),
                       ("df-motif-b.tga", motif_tga_bytes("b"))):
        apath = os.path.join(MEDIA, name)
        with open(apath, "wb") as fh:
            fh.write(data)
        print("wrote %s (%dx%d, %d bytes)" % (apath, SIZE, SIZE, len(data)))
    os.makedirs(STUB_ICONS, exist_ok=True)
    for name, kind in STUB_FILES:
        ipath = os.path.join(STUB_ICONS, name)
        data = png_bytes(kind)
        with open(ipath, "wb") as fh:
            fh.write(data)
        print("wrote %s (%dx%d, %d bytes)" % (ipath, ICON_SIZE, ICON_SIZE, len(data)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
