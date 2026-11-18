#!/usr/bin/env python3
"""Exact-ish software model of the Vircon32 GPU rotozoom, for draw logs written by mock.lua.

usage: python3 -I tools/preview/raster.py LOG [--png out.png] [--metrics] [--diff out.png]
                  [--pos trunc|round|float] [--scale N] [--tex0 F] [--tex1 F] [--tex2 F]

Log lines (see tools/preview/mock.lua / seam.lua):
  C r g b                       clear
  R x1 y1 x2 y2 colour          rectfill (inclusive), colour 0xAABBGGRR
  D tex x y sx sy ang mul minX minY maxX maxY hotX hotY mode
  Q x1 y1 x2 y2 x3 y3 x4 y4 k   ideal road quad (metrics only)
A screen pixel (i,j) is painted if its centre maps back inside the region (nearest texel).
Local texel-corner coords are ((tx-hotX)*sx, (ty-hotY)*sy); angle rotates clockwise on screen.
Road mask: draws from texture 2, or texture 0 with a 448x8 region (the old road strips).
"""
import sys, math, argparse
import numpy as np
from PIL import Image, ImageDraw

W, H = 640, 360
TEXFILES = {0: "/tmp/w/V32Racer_sprites.png", 1: "/tmp/w/V32Racer_bg.png", 2: "/tmp/w/v32racer_road.png"}


def load_tex(files):
    tex = {}
    for t, f in files.items():
        try:
            tex[t] = np.asarray(Image.open(f).convert("RGBA"), dtype=np.uint8)
        except Exception as e:  # missing / unreadable -> opaque magenta
            print("warning: texture %d (%s) unavailable (%s); using magenta" % (t, f, e), file=sys.stderr)
            tex[t] = np.tile(np.array([255, 0, 255, 255], np.uint8), (1024, 1024, 1))
    return tex


def parse(path):
    ops, quads = [], []
    for l in open(path):
        p = l.split()
        if not p:
            continue
        c = p[0]
        if c == "C":
            ops.append(("C", tuple(int(v) for v in p[1:5]) if len(p) > 4 else tuple(int(v) for v in p[1:4]) + (255,)))
        elif c == "R":
            ops.append(("R", tuple(int(float(v)) for v in p[1:6])))
        elif c == "D" and len(p) >= 15:
            ops.append(("D", int(p[1]), tuple(float(v) for v in p[2:7]), int(p[7]),
                        tuple(int(v) for v in p[8:14]), p[14]))
        elif c == "Q":
            quads.append(([float(v) for v in p[1:9]], int(p[9]) if len(p) > 9 else 0))
    return ops, quads


def is_road(tex, b):
    return tex == 2 or (tex == 0 and b[2] - b[0] + 1 == 448 and b[3] - b[1] + 1 == 8)


def render(ops, tex, pos="trunc", prev=None):
    """prev: the previous frame's pixels, which a translucent clear (alpha < 255) blends over."""
    frame = np.zeros((H, W, 3), np.float32) if prev is None else prev.copy()
    road = np.zeros((H, W), bool)
    for op in ops:
        k = op[0]
        if k == "C":
            al = op[1][3] / 255.0
            frame[:] = np.array(op[1][:3], np.float32) * al + frame * (1 - al)
            road[:] = False
        elif k == "R":
            x1, y1, x2, y2, c = op[1]
            xa, xb = max(0, min(x1, x2)), min(W - 1, max(x1, x2))
            ya, yb = max(0, min(y1, y2)), min(H - 1, max(y1, y2))
            if xb < xa or yb < ya:
                continue
            r, g, b, al = c & 255, (c >> 8) & 255, (c >> 16) & 255, ((c >> 24) & 255) / 255.0
            sub = frame[ya:yb + 1, xa:xb + 1]
            sub[:] = np.array([r, g, b], np.float32) * al + sub * (1 - al)
        elif k == "D":
            _, t, (x, y, sx, sy, ang), mul, (mnx, mny, mxx, mxy, hx, hy), mode = op
            if pos == "trunc":
                x, y = float(math.trunc(x)), float(math.trunc(y))
            elif pos == "round":
                x, y = float(math.floor(x + 0.5)), float(math.floor(y + 0.5))
            if mode == "draw":
                sx = sy = 1.0
                ang = 0.0
            elif mode == "zoom":
                ang = 0.0
            elif mode == "rotate":
                sx = sy = 1.0
            if sx == 0 or sy == 0 or mxx < mnx or mxy < mny:
                continue
            img = tex.get(t)
            if img is None:
                continue
            ca, sa = math.cos(ang), math.sin(ang)
            xs_, ys_ = [], []
            for tx in (mnx, mxx + 1):
                for ty in (mny, mxy + 1):
                    lx, ly = (tx - hx) * sx, (ty - hy) * sy
                    xs_.append(x + lx * ca - ly * sa)
                    ys_.append(y + lx * sa + ly * ca)
            x0 = max(0, int(math.floor(min(xs_))) - 1)
            x1 = min(W - 1, int(math.ceil(max(xs_))) + 1)
            y0 = max(0, int(math.floor(min(ys_))) - 1)
            y1 = min(H - 1, int(math.ceil(max(ys_))) + 1)
            if x1 < x0 or y1 < y0:
                continue
            px = np.arange(x0, x1 + 1, dtype=np.float64) + 0.5 - x
            py = np.arange(y0, y1 + 1, dtype=np.float64) + 0.5 - y
            dx, dy = np.meshgrid(px, py)
            tx = (dx * ca + dy * sa) / sx + hx          # inverse rotation, then un-scale
            ty = (-dx * sa + dy * ca) / sy + hy
            inside = (tx >= mnx) & (tx < mxx + 1) & (ty >= mny) & (ty < mxy + 1)
            if not inside.any():
                continue
            jj, ii = np.nonzero(inside)
            texel = img[np.floor(ty[jj, ii]).astype(np.int64), np.floor(tx[jj, ii]).astype(np.int64)].astype(np.float32)
            mr, mg, mb, ma = mul & 255, (mul >> 8) & 255, (mul >> 16) & 255, (mul >> 24) & 255
            rgb = texel[:, :3] * np.array([mr, mg, mb], np.float32) / 255.0
            a = texel[:, 3] / 255.0 * (ma / 255.0)
            keep = a > 0
            jj, ii, rgb, a = jj[keep], ii[keep], rgb[keep], a[keep]
            ys, xs = jj + y0, ii + x0
            frame[ys, xs] = rgb * a[:, None] + frame[ys, xs] * (1.0 - a[:, None])
            if is_road(t, (mnx, mny, mxx, mxy)):
                road[ys, xs] = True
    return frame, road


def ideal_from_quads(quads):
    im = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(im)
    for q, _k in quads:  # pixel (i,j) is centred at (i+.5,j+.5); PIL polygons use pixel-index coordinates
        d.polygon([(q[i] - 0.5, q[i + 1] - 0.5) for i in range(0, 8, 2)], fill=255)
    return np.asarray(im) > 0


def morph(m, grow):
    """3x3 dilate (grow) or erode; screen border treated as 'same as the edge pixel'."""
    p = np.pad(m, 1, mode="edge") if not grow else np.pad(m, 1, constant_values=False)
    o = np.zeros_like(m) if grow else np.ones_like(m)
    for dy in (0, 1, 2):
        for dx in (0, 1, 2):
            s = p[dy:dy + H, dx:dx + W]
            o = (o | s) if grow else (o & s)
    return o


def roughness(mask):
    """mean |second difference| of the left and right silhouette x per row (rows with 3 consecutive hits)"""
    rows = mask.any(axis=1)
    left = np.where(rows, mask.argmax(axis=1), 0).astype(np.float64)
    right = np.where(rows, W - 1 - mask[:, ::-1].argmax(axis=1), 0).astype(np.float64)
    ok = rows[:-2] & rows[1:-1] & rows[2:]
    if not ok.any():
        return float("nan")
    return float(np.concatenate([np.abs(s[:-2] - 2 * s[1:-1] + s[2:])[ok] for s in (left, right)]).mean())


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("log")
    ap.add_argument("--png")
    ap.add_argument("--diff")
    ap.add_argument("--metrics", action="store_true")
    ap.add_argument("--pos", default="trunc", choices=["trunc", "round", "float"])
    ap.add_argument("--scale", type=int, default=1)
    for i in range(3):
        ap.add_argument("--tex%d" % i, default=TEXFILES[i])
    a = ap.parse_args()
    tex = load_tex({i: getattr(a, "tex%d" % i) for i in range(3)})
    ops, quads = parse(a.log)
    frame, road = render(ops, tex, a.pos)
    out = np.clip(frame + 0.5, 0, 255).astype(np.uint8)

    def save(arr, path):
        im = Image.fromarray(arr)
        if a.scale > 1:
            im = im.resize((W * a.scale, H * a.scale), Image.NEAREST)
        im.save(path)

    if a.png:
        save(out, a.png)
    if a.metrics or a.diff:
        ideal = ideal_from_quads(quads)
        holes = morph(ideal, False) & ~road
        spill = road & ~morph(ideal, True)
        if a.metrics:
            print("holes=%d spill=%d ideal=%d rough=%.3f rough_ideal=%.3f" %
                  (holes.sum(), spill.sum(), ideal.sum(), roughness(road), roughness(ideal)))
        if a.diff:
            d = (out * 0.35).astype(np.uint8)
            d[holes] = (255, 0, 0)
            d[spill] = (255, 255, 0)
            save(d, a.diff)


if __name__ == "__main__":
    main()
