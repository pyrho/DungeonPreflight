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

df-corner.tga
    24x24 32-bit uncompressed TGA, inverse rounded corner (alpha 1 outside the
    top-left arc of radius 12, 0 inside). Tinted with the panel colour and
    drawn at the four map corners (texcoord-flipped) so the map card reads with
    rounded corners like the mockup.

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
                       ("df-corner.tga", corner_tga_bytes())):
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
