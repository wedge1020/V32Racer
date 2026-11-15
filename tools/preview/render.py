#!/usr/bin/env python3
"""Rasterise a draw log from `texlua tools/preview/cost.lua COURSE FRAMES out.txt`.
usage: render.py out.txt sheet.png out.png   (angles: clockwise-positive * ROT_SIGN=1)"""
import sys, math
from PIL import Image
log, sheet, out = sys.argv[1:4]
tex = Image.open(sheet).convert("RGBA")
_sheet2 = sheet.replace("rimrunner_sprites", "rimrunner_bg")
tex2 = Image.open(_sheet2).convert("RGBA")
W, H = 640, 360
img = Image.new("RGBA", (W, H), (0, 0, 0, 255))
reg = {}
lines = open(log).read().split("\n")
for l in lines:
    p = l.split()
    if p and p[0] == "G":
        reg[int(p[1])] = tuple(map(int, p[2:8]))
def tint(im, m):
    a = (m >> 24) & 255; b = (m >> 16) & 255; g = (m >> 8) & 255; r = m & 255
    r_, g_, b_, a_ = im.split()
    r_ = r_.point(lambda v: v * r // 255); g_ = g_.point(lambda v: v * g // 255)
    b_ = b_.point(lambda v: v * b // 255); a_ = a_.point(lambda v: v * a // 255)
    return Image.merge("RGBA", (r_, g_, b_, a_))
for l in lines:
    p = l.split()
    if not p: continue
    if p[0] == "C":
        img = Image.new("RGBA", (W, H), (int(p[1]), int(p[2]), int(p[3]), 255))
    elif p[0] == "R":
        x1, y1, x2, y2, c = map(int, p[1:6])
        t = tint(Image.new("RGBA", (abs(x2-x1)+1, abs(y2-y1)+1), (255, 255, 255, 255)), c)
        img.alpha_composite(t, (min(x1, x2), min(y1, y2))) if min(x1,x2)>=0 and min(y1,y2)>=0 else None
    elif p[0] == "D":
        r = int(p[1]); x, y, sx, sy, ang = map(float, p[2:7]); mul = int(p[7])
        if r == 60:
            mnx, mny, mxx, mxy, hx, hy = map(int, p[8:14])
        else:
            if r not in reg: continue
            mnx, mny, mxx, mxy, hx, hy = reg[r]
        cut = (tex2 if (r >= 100 or r == 60) else tex).crop((mnx, mny, mxx + 1, mxy + 1))
        w, h = cut.size
        nw, nh = max(1, int(round(w * abs(sx)))), max(1, int(round(h * abs(sy))))
        if nw > 4000 or nh > 4000: continue
        cut = tint(cut.resize((nw, nh), Image.NEAREST), mul)
        # hotspot in scaled coords, rotate about it
        hxs, hys = (hx - mnx) * nw / w, (hy - mny) * nh / h
        R = int(math.hypot(nw, nh)) + 2
        canvas = Image.new("RGBA", (2 * R, 2 * R), (0, 0, 0, 0))
        canvas.alpha_composite(cut, (int(R - hxs), int(R - hys))) if True else None
        canvas = canvas.rotate(-math.degrees(ang), resample=Image.NEAREST, center=(R, R))
        ox, oy = int(round(x - R)), int(round(y - R))
        # clip
        cx0, cy0 = max(0, ox), max(0, oy)
        cx1, cy1 = min(W, ox + 2 * R), min(H, oy + 2 * R)
        if cx1 <= cx0 or cy1 <= cy0: continue
        piece = canvas.crop((cx0 - ox, cy0 - oy, cx1 - ox, cy1 - oy))
        img.alpha_composite(piece, (cx0, cy0))
img.convert("RGB").save(out)
