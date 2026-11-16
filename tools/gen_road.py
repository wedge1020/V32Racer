#!/usr/bin/env python3
"""Generate the pre-sheared road texture: assets/v32racer_road.png (+ .zip).

Run from the project root:  python3 tools/gen_road.py

Layout (1024x1024 RGBA, transparent background).  For roadset s = 0..6 and
stripe parity p = 0..1, block b = s*2+p occupies rows Y0 = b*64 .. Y0+63:
  NEAR  448-texel cross-section, row r at x = r//2 .. r//2+447
  FAR   112-texel cross-section, row r at x = 496+r .. 496+r+111
  SWATCH 8x8 solid squares on rows Y0..Y0+7: rumble x688, asphalt x704, lane x720
"""
import os, zipfile
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# Copied from tools/gen_sprites.py (d_roadstrip tables); keep in sync.
ROAD_ASPHALT = [(96, 88), (82, 74), (84, 74), (88, 78), ((46, 120, 144), (40, 108, 132)), ((44, 36, 92), (36, 30, 80)), ((104, 100, 102), (94, 90, 94))]
ROAD_RUM = {4: ((60, 224, 232), (240, 252, 255)), 5: ((255, 70, 200), (90, 240, 255)), 6: ((244, 190, 60), (252, 250, 242))}
ROAD_LANE = {4: (200, 250, 255), 5: (200, 180, 255)}

def colours(s, p):
    a = ROAD_ASPHALT[s][p]
    asp = a if isinstance(a, tuple) else (a, a, a + 6)
    rum = ROAD_RUM.get(s, ((206, 40, 44), (236, 236, 240)))[p]
    lane = ROAD_LANE.get(s, (232, 232, 232))
    return rum, asp, lane

def section(w, rumw, dashes, rum, asp, lane):
    """One row of cross-section as a list of RGBA tuples."""
    row = []
    for x in range(w):
        row.append((rum if (x < rumw or x >= w - rumw) else asp) + (255,))
    for x in dashes:
        row[x] = lane + (255,)
    return row

def main():
    sheet = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    px = sheet.load()
    for s in range(7):
        for p in range(2):
            y0 = (s * 2 + p) * 64
            rum, asp, lane = colours(s, p)
            ndash = []
            fdash = []
            if p == 0:
                for c in (224 - 67, 224 + 67):
                    ndash += range(c - 8, c + 8)
                fdash = list(range(37, 41)) + list(range(71, 75))
            near = section(448, 24, ndash, rum, asp, lane)
            far = section(112, 6, fdash, rum, asp, lane)
            for r in range(64):
                for i, c in enumerate(near): px[r // 2 + i, y0 + r] = c
                for i, c in enumerate(far): px[496 + r + i, y0 + r] = c
            for (sx, col) in ((688, rum), (704, asp), (720, lane)):
                for yy in range(8):
                    for xx in range(8): px[sx + xx, y0 + yy] = col + (255,)
    png = os.path.join(ROOT, "assets", "v32racer_road.png")
    sheet.save(png)
    with zipfile.ZipFile(png + ".zip", "w", zipfile.ZIP_DEFLATED) as z:
        z.write(png, os.path.basename(png))
    print("wrote", png, "and .zip")

if __name__ == "__main__":
    main()
