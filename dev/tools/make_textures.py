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
"""
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
MEDIA = os.path.join(REPO, "DungeonPreflight", "Media")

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
        return 0
    bake_round()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
