#!/usr/bin/env python3
"""Unit tests for raster.py:  python3 -I tools/preview/raster_test.py"""
import sys, os, math
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import raster

# synthetic 64x64 texture: each texel's R = x, G = y, B = 0, opaque
t = np.zeros((64, 64, 4), np.uint8)
t[..., 0] = np.arange(64)[None, :]; t[..., 1] = np.arange(64)[:, None]; t[..., 3] = 255
TEX = {0: t}
def run(op, pos="trunc"):
    f, _ = raster.render([("C", (0, 0, 0)), op], TEX, pos)
    return f
def D(x, y, sx, sy, ang, b, mode, tex=0):
    return ("D", tex, (x, y, sx, sy, ang), 0xFFFFFFFF, b, mode)
ok = True
def check(name, c):
    global ok; ok &= bool(c); print(("PASS " if c else "FAIL ") + name)

# 1. unrotated scale-1 draw at integer position covers exactly the region rect; texel mapping 1:1
b = (10, 20, 17, 25, 10, 20)                       # 8x6, hot = top-left
f2, road = raster.render([("C", (0, 0, 0)), D(100, 50, 1, 1, 0, b, "draw")], {0: np.dstack([t[..., :3], np.full((64, 64), 255, np.uint8)])})
sel = np.zeros((360, 640), bool); sel[50:56, 100:108] = True
check("draw covers exactly rect (R channel = tex x)", np.array_equal(f2[50:56, 100:108, 0], np.tile(np.arange(10, 18), (6, 1))) and (f2[~sel][:, 0] == 0).all() and (f2[~sel][:, 1] == 0).all())
check("draw G channel = tex y", np.array_equal(f2[50:56, 100:108, 1], np.tile(np.arange(20, 26)[:, None], (1, 8))))
# 2. truncation: x=10.9 -> 10 (trunc), 11 (round)
f = run(D(10.9, 5.9, 1, 1, 0, (0, 0, 3, 3, 0, 0), "draw"), "trunc")
check("trunc x=10.9,y=5.9 -> pixel (10,5) is first", f[5, 10, 0] == 0 and f[5, 11, 0] == 1 and f[5, 9].sum() == 0 and f[4, 10].sum() == 0)
f = run(D(10.9, 5.9, 1, 1, 0, (0, 0, 3, 3, 0, 0), "draw"), "round")
check("round x=10.9 -> pixel 11", f[6, 11, 0] == 0 and f[6, 12, 0] == 1 and f[6, 10].sum() == 0)
# negative trunc toward zero: -0.5 -> 0
f = run(D(-0.5, 0, 1, 1, 0, (0, 0, 3, 3, 0, 0), "draw"))
check("trunc -0.5 -> 0", f[0, 0, 0] == 0 and f[0, 1, 0] == 1)
# 3. 90 degrees clockwise: region 8x4, hot=(0,0), at (100,100); local (lx,ly) -> (x - ly, y + lx)
b = (0, 0, 7, 3, 0, 0)
f = run(D(100, 100, 1, 1, math.pi / 2, b, "rotate"))
# texel (tx,ty) centre local (tx+.5, ty+.5) -> screen (100-(ty+.5), 100+(tx+.5)) => pixel x = 99-ty, y = 100+tx
good = all(f[100 + tx, 99 - ty, 0] == tx and f[100 + tx, 99 - ty, 1] == ty for tx in range(8) for ty in range(4))
check("rotate 90deg clockwise maps texel (tx,ty)->pixel (99-ty,100+tx)", good)
check("rotate 90 covers only the rotated rect", ((f[..., 0] + f[..., 1]) > 0).sum() + 1 >= 8 * 4 - 1 and f[100, 100:].sum() == 0)
# 4. negative scaleX mirrors about the hotspot
b = (0, 0, 3, 3, 0, 0)
f = run(D(50, 50, -1, 1, 0, b, "zoom"))
check("scaleX=-1 mirrors (texel 0 at x=49, texel 3 at x=46)", f[50, 49, 0] == 0 and f[50, 46, 0] == 3 and f[50, 50].sum() == 0)
# 5. zoom x2 and mode ignoring
f = run(D(20, 20, 2, 2, 0.7, (0, 0, 3, 3, 0, 0), "zoom"))
check("zoom x2 covers 8x8, ignores angle", f[20, 20, 0] == 0 and f[20, 22, 0] == 1 and f[27, 27, 0] == 3 and f[28, 28].sum() == 0)
f = run(D(20, 20, 2, 2, 0, (0, 0, 3, 3, 0, 0), "rotate"))
check("rotate ignores scale", f[24, 24].sum() == 0 and f[23, 23, 0] == 3)
print("ALL OK" if ok else "FAILURES"); sys.exit(0 if ok else 1)
