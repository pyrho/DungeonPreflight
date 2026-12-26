#!/usr/bin/env python3
"""Crop the rendered artboards into the before/after sheet pieces.

Run after render.sh (screens/01-panel-plan.png and screens/05-hud.png must exist).
Needs Pillow: run with a python that has PIL (system /usr/bin/python3 here does not
when PYTHONPATH points at a 3.14 venv; use the venv python or unset PYTHONPATH).
"""
import os
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))


def crop(rel_src, rel_dst, box):
    src = os.path.join(HERE, rel_src)
    dst = os.path.join(HERE, rel_dst)
    im = Image.open(src)
    out = im.crop(box)
    out.save(dst)
    print("crop", rel_dst, out.size)


# old live screenshot (0.8.82-dev) -> the panel itself
crop("img/old-main-panel.png", "img/ba-old-panel.png", (13, 8, 1291, 753))
# new mockup panel (2x render: page pad 22, caption 26, panel 960x560)
crop("screens/01-panel-plan.png", "screens/ba-new-panel.png", (44, 96, 1964, 1216))
# new HUD widgets from the 2x artboard 05 (gamebg pad 34 at 22,26)
crop("screens/05-hud.png", "screens/ba-new-hud-preview.png", (108, 162, 692, 356))
crop("screens/05-hud.png", "screens/ba-new-hud-journey.png", (108, 444, 692, 640))
crop("screens/05-hud.png", "screens/ba-new-hud-map.png", (756, 160, 1340, 706))
