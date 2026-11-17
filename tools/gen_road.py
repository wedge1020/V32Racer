#!/usr/bin/env python3
"""Generate the pre-sheared road texture: assets/v32racer_road.png (+ .zip).

Run from the project root:  python3 tools/gen_road.py

Layout (1024x1024 RGBA, transparent background).  For roadset s = 0..6 and
stripe parity p = 0..1, block b = s*2+p occupies rows Y0 = b*64 .. Y0+63:
  NEAR  448-texel cross-section, row r at x = r//2 .. r//2+447
  FAR   112-texel cross-section, row r at x = 496+r .. 496+r+111
  SWATCH 8x8 solid squares on rows Y0..Y0+7: rumble x688, asphalt x704, lane x720, outer rumble x1008
  FAR0  (parity-0 blocks only) the FAR tile WITHOUT lane dashes,
        row r at x = 736+r .. 736+r+111 (underlay of near-road runs, see below)
Near-road runs (Road.m2_flush) draw coarse bands UNDER clean dash rectangles, so on
parity 0 they need asphalt with no baked dashes:
  NEAR0 rows 896..1023: roadset s at X0 = (s%2)*512, Y0 = 896 + (s//2)*32, 32 rows,
        448-texel cross-section without dashes, row r at x = X0+r .. X0+r+447
Boost pads / EASY markers (Road.pgram): white parallelograms, transparent around,
in block 1 (rows 64..127), columns 736..1023:
  PADF  128 texels wide, row r at x = 736 + r//2 .. 736 + r//2 + 127 (64 rows)
  PADC   32 texels wide, row r at x = 896 + r    .. 896 + r + 31     (64 rows)
"""
import os, zipfile
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# Copied from tools/gen_sprites.py (d_roadstrip tables); keep in sync.
ROAD_ASPHALT = [(96, 88), (82, 74), (84, 74), (88, 78), ((46, 120, 144), (40, 108, 132)), ((44, 36, 92), (36, 30, 80)), ((104, 100, 102), (94, 90, 94))]
ROAD_RUM = {4: ((60, 224, 232), (240, 252, 255)), 5: ((255, 70, 200), (90, 240, 255)), 6: ((244, 190, 60), (252, 250, 242))}
# NEON SPIRE (roadset 2): a double shoulder, cyan inside and fuchsia outside (ROAD_RUM2 = the outer
# half; a little darker on parity 1 so the stripes still read as moving)
ROAD_RUM[2] = ((60, 224, 232), (40, 170, 190))
ROAD_RUM2 = {2: ((255, 70, 200), (205, 40, 160))}
ROAD_LANE = {4: (200, 250, 255), 5: (200, 180, 255)}

def colours(s, p):
    a = ROAD_ASPHALT[s][p]
    asp = a if isinstance(a, tuple) else (a, a, a + 6)
    rum = ROAD_RUM.get(s, ((206, 40, 44), (236, 236, 240)))[p]
    lane = ROAD_LANE.get(s, (232, 232, 232))
    return rum, asp, lane

def section(w, rumw, dashes, rum, asp, lane, rum2=None):
    """One row of cross-section as a list of RGBA tuples (rum2: the outer half of the rumble strip)."""
    row = []
    for x in range(w):
        c = asp
        if x < rumw or x >= w - rumw:
            c = rum
            if rum2 is not None:
                d = x if x < rumw else w - 1 - x      # 0 = outer edge of the rumble strip
                if d < rumw * 22 // 100: c = rum2
                elif d < rumw * 54 // 100: c = (30, 22, 70)   # the small gap between the two neon lines
        row.append(c + (255,))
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
            rum2 = ROAD_RUM2[s][p] if s in ROAD_RUM2 else None
            ndash = []
            fdash = []
            if p == 0:
                if s == 2:
                    # NEON SPIRE: a single centre line (still three lanes for the boost pads)
                    ndash += range(224 - 8, 224 + 8)
                    fdash = list(range(54, 58))
                else:
                    for c in (224 - 67, 224 + 67):
                        ndash += range(c - 8, c + 8)
                    fdash = list(range(37, 41)) + list(range(71, 75))
            near = section(448, 24, ndash, rum, asp, lane, rum2)
            far = section(112, 6, fdash, rum, asp, lane, rum2)
            for r in range(64):
                for i, c in enumerate(near): px[r // 2 + i, y0 + r] = c
                for i, c in enumerate(far): px[496 + r + i, y0 + r] = c
            if p == 0:
                near0 = section(448, 24, [], rum, asp, lane, rum2)
                far0 = section(112, 6, [], rum, asp, lane, rum2)
                X0, Y1 = (s % 2) * 512, 896 + (s // 2) * 32
                for r in range(64):
                    for i, c in enumerate(far0): px[736 + r + i, y0 + r] = c
                for r in range(32):
                    for i, c in enumerate(near0): px[X0 + r + i, Y1 + r] = c
            for (sx, col) in ((688, rum), (704, asp), (720, lane), (1008, rum2 if rum2 else rum)):
                for yy in range(8):
                    for xx in range(8): px[sx + xx, y0 + yy] = col + (255,)
    for r in range(64):
        for i in range(128): px[736 + r // 2 + i, 64 + r] = (255, 255, 255, 255)
        for i in range(32): px[896 + r + i, 64 + r] = (255, 255, 255, 255)
    png = os.path.join(ROOT, "assets", "v32racer_road.png")
    sheet.save(png)
    with zipfile.ZipFile(png + ".zip", "w", zipfile.ZIP_DEFLATED) as z:
        z.write(png, os.path.basename(png))
    print("wrote", png, "and .zip")

if __name__ == "__main__":
    main()
