#!/usr/bin/env python3
"""Pixel contract for the baked Nightglass panel shell (df-shell.tga).

Run from anywhere with the standard library only:

    python3 dev/tests/shell_texture.py

The shell is a 960x560 rounded rect (radius 12) baked as a 32-bit TGA.
Exterior pixels -- every pixel whose signed distance from the rounded rect is
>= 1.5 -- must be fully transparent (alpha 0), or the square backing leaks
out as opaque corner nubs. Interior pixels (sd <= -1.5) must be alpha 255, the
1.5px edge band must keep partial coverage so the arc stays anti-aliased, and
the committed TGA must equal make_textures.shell_tga_bytes() so the asset
stays reproducible from the generator.
"""
import math
import os
import struct
import sys

W, H = 960, 560
RADIUS = 12.0
AA_BAND = 1.5
CORNERS = ("top-left", "top-right", "bottom-left", "bottom-right")

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TGA_PATH = os.path.join(REPO, "DungeonPreflight", "Media", "df-shell.tga")


def signed_distance(x, y):
    cx = min(max(x, RADIUS), W - RADIUS)
    cy = min(max(y, RADIUS), H - RADIUS)
    return math.sqrt((x - cx) ** 2 + (y - cy) ** 2) - RADIUS


def corner_name(x, y):
    return ("top-" if y < H // 2 else "bottom-") + ("left" if x < W // 2 else "right")


def read_tga(path):
    with open(path, "rb") as fh:
        data = fh.read()
    if len(data) < 18:
        raise ValueError("%s: truncated TGA (%d bytes)" % (path, len(data)))
    (idlen, cmtype, imgtype, _cmfirst, _cmlen, _cmbits, _xo, _yo,
     w, h, depth, desc) = struct.unpack("<BBBHHBHHHHBB", data[:18])
    header = (idlen, cmtype, imgtype, w, h, depth, desc)
    want = (0, 0, 2, W, H, 32, 0x28)
    if header != want:
        raise ValueError("%s: unexpected TGA header %r (want %r)" % (path, header, want))
    if len(data) != 18 + W * H * 4:
        raise ValueError("%s: unexpected TGA size %d (want %d)"
                         % (path, len(data), 18 + W * H * 4))
    return data


def main():
    try:
        data = read_tga(TGA_PATH)
    except (OSError, ValueError) as exc:
        print("FAIL shell_texture: %s" % exc)
        return 1
    off = 18

    def alpha(x, y):
        return data[off + (y * W + x) * 4 + 3]

    failures = []
    exterior = dict((name, [0, 0, []]) for name in CORNERS)
    interior_total = 0
    interior_bad = 0
    interior_samples = []
    partial_aa = 0
    for y in range(H):
        for x in range(W):
            sd = signed_distance(x + 0.5, y + 0.5)
            a = alpha(x, y)
            if sd >= AA_BAND:
                cell = exterior[corner_name(x, y)]
                cell[0] += 1
                if a != 0:
                    cell[1] += 1
                    if len(cell[2]) < 5:
                        cell[2].append((x, y, a, round(sd, 2)))
            elif sd <= -AA_BAND:
                interior_total += 1
                if a != 255:
                    interior_bad += 1
                    if len(interior_samples) < 5:
                        interior_samples.append((x, y, a, round(sd, 2)))
            elif 0 < a < 255:
                partial_aa += 1

    for name in CORNERS:
        total, bad, samples = exterior[name]
        if total == 0:
            failures.append("%s: no exterior pixels (sd >= %.1f) found (test geometry wrong?)"
                            % (name, AA_BAND))
        elif bad:
            failures.append("%s: %d/%d exterior pixels (sd >= %.1f) have alpha != 0, e.g. %s"
                            % (name, bad, total, AA_BAND, samples))
    if interior_bad:
        failures.append("interior: %d/%d pixels (sd <= %.1f) have alpha != 255, e.g. %s"
                        % (interior_bad, interior_total, -AA_BAND, interior_samples))
    if partial_aa == 0:
        failures.append("edge band: no partial-alpha (0 < alpha < 255) anti-aliased pixels found")

    tools_dir = os.path.join(REPO, "dev", "tools")
    if tools_dir not in sys.path:
        sys.path.insert(0, tools_dir)
    try:
        sys.dont_write_bytecode = True  # importing the generator must not dirty the working tree
        import make_textures
        wanted = make_textures.shell_tga_bytes()
    except Exception as exc:  # noqa: BLE001 - report generator import/bake failures cleanly
        failures.append("could not run make_textures.shell_tga_bytes(): %s" % exc)
    else:
        if data != wanted:
            failures.append("asset differs from make_textures.py::shell_tga_bytes(); regenerate df-shell.tga")

    if failures:
        for line in failures:
            print("FAIL shell_texture: " + line)
        return 1
    ext_total = sum(exterior[name][0] for name in CORNERS)
    per_corner = ", ".join("%s %d" % (name, exterior[name][0]) for name in CORNERS)
    print("ok      df-shell.tga: %d exterior px (sd >= %.1f) alpha 0 (%s); "
          "%d interior px alpha 255; %d partial-AA px; matches make_textures.py"
          % (ext_total, AA_BAND, per_corner, interior_total, partial_aa))
    return 0


if __name__ == "__main__":
    sys.exit(main())
