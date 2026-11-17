#!/usr/bin/env python3
"""
gen_sprites.py -- draws every sprite V32RACER uses and packs them into one
texture, then writes the region table the game includes.

    python3 tools/gen_sprites.py        (from the project root; needs Pillow)

Writes
    assets/V32Racer_sprites.png      the sprite sheet (1024x1024 max)
    assets/V32Racer_sprites.png.zip  (the Makefile restores a missing PNG from it)
    src/regions_gen.lua               REGION_* ids, Regions.define_all(), PROP_* tables

Everything is drawn procedurally (4x supersampled, then reduced), so the art
can be tweaked here and rebuilt: nothing is hand-placed on the sheet.  Regions
are packed by a simple shelf packer; every game-side coordinate comes out of
regions_gen.lua, so adding a sprite is: write a draw function, add it to ITEMS.
"""
import math, os, zipfile
from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageOps

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SHEET_W, SHEET_H = 1024, 1024
SS = 4                      # supersampling factor
PAD = 2                     # gap between packed regions (texels never bleed)

def font(size, bold=True, oblique=True):
    name = "DejaVuSans" + ("-Bold" if bold else "") + ("Oblique" if oblique else "")
    if not bold and oblique: name = "DejaVuSans-Oblique"
    return ImageFont.truetype("/usr/share/fonts/truetype/dejavu/%s.ttf" % name, size)

class Canvas:
    """RGBA canvas drawn at SS x, coordinates given in final pixels."""
    def __init__(self, w, h):
        self.w, self.h = w, h
        self.im = Image.new("RGBA", (w * SS, h * SS), (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.im)
    def _p(self, pts): return [(x * SS, y * SS) for x, y in pts]
    def poly(self, pts, fill, outline=None):
        self.d.polygon(self._p(pts), fill=fill, outline=outline)
    def rect(self, x0, y0, x1, y1, fill, r=0):
        b = [x0 * SS, y0 * SS, x1 * SS, y1 * SS]
        if r: self.d.rounded_rectangle(b, radius=r * SS, fill=fill)
        else: self.d.rectangle(b, fill=fill)
    def ell(self, x0, y0, x1, y1, fill):
        self.d.ellipse([x0 * SS, y0 * SS, x1 * SS, y1 * SS], fill=fill)
    def line(self, pts, fill, w=1):
        self.d.line(self._p(pts), fill=fill, width=max(1, int(w * SS)), joint="curve")
    def finish(self):
        return self.im.resize((self.w, self.h), Image.LANCZOS)

def shade(c, f):
    return tuple(max(0, min(255, int(v * f))) for v in c[:3]) + (c[3] if len(c) > 3 else 255,)

# ----------------------------------------------------------------------------
# Draw functions: each returns a PIL RGBA image of the item's size
# ----------------------------------------------------------------------------

# ----------------------------------------------------------------------------
# Anime ("cel") look: flat posterised colour, hard alpha edge, dark ink outline.
# ----------------------------------------------------------------------------
INK = (36, 22, 52)
def toon(im, th=2, poster=5, ink=INK, hard=True):
    r, g, b, a = im.split()
    if poster:
        rgb = ImageOps.posterize(Image.merge("RGB", (r, g, b)), poster)
        r, g, b = rgb.split()
    if hard:
        a = a.point(lambda v: 255 if v > 110 else 0)
    base = Image.merge("RGBA", (r, g, b, a))
    big = a.filter(ImageFilter.MaxFilter(2 * th + 1))
    ol = Image.new("RGBA", im.size, ink + (255,))
    ol.putalpha(big)
    return Image.alpha_composite(ol, base)

def anime(fn, th=2, poster=5):
    return lambda w, h: toon(fn(w, h), th, poster)

def d_solid(w, h):
    return Image.new("RGBA", (w, h), (255, 255, 255, 255))

def d_shadow(w, h):
    c = Canvas(w, h)
    for i in range(8):
        f = i / 7.0
        a = int(20 + 22 * f)
        c.ell(2 + i * 3, 2 + i * 0.9, w - 2 - i * 3, h - 2 - i * 0.9, (0, 0, 0, a))
    return c.finish().filter(ImageFilter.GaussianBlur(1.2))

def d_flame(phase):
    def f(w, h):
        c = Canvas(w, h)
        cx = w / 2.0
        L = h * (0.85 if phase == 0 else 0.62)
        c.poly([(cx - 8, 2), (cx + 8, 2), (cx + 3, L), (cx - 3, L)], (255, 140, 30, 150))
        c.poly([(cx - 5, 2), (cx + 5, 2), (cx + 2, L * 0.7), (cx - 2, L * 0.7)], (255, 220, 120, 200))
        c.poly([(cx - 2.5, 2), (cx + 2.5, 2), (cx + 1, L * 0.4), (cx - 1, L * 0.4)], (255, 255, 235, 235))
        return c.finish()
    return f

def d_car(body, accent, canopy=(40, 60, 90), wing=None):
    wing = wing or accent
    def f(w, h):
        c = Canvas(w, h)
        dark = shade(body, 0.55)
        # soft underside shadow
        c.rect(8, h - 14, w - 8, h - 6, (0, 0, 0, 110), 4)
        # side pods
        for sx in (0, 1):
            x0 = 2 if sx == 0 else w - 20
            c.rect(x0, 26, x0 + 18, h - 8, dark, 5)
            c.rect(x0 + 2, 28, x0 + 16, 33, shade(body, 0.9), 3)
        # rear wing with supports
        c.rect(14, 6, w - 14, 13, wing, 3)
        c.rect(16, 7, w - 16, 9, shade(wing, 1.25), 2)
        c.rect(22, 13, 27, 26, dark); c.rect(w - 27, 13, w - 22, 26, dark)
        for ex in (10, w - 14):
            c.rect(ex - 1, 3, ex + 5, 15, accent, 2)
        # main hull
        c.poly([(10, 44), (14, 24), (30, 18), (w - 30, 18), (w - 14, 24), (w - 10, 44),
                (w - 16, h - 10), (16, h - 10)], body)
        c.poly([(14, 24), (30, 18), (w - 30, 18), (w - 14, 24), (w - 20, 28), (20, 28)],
               shade(body, 1.25))
        # canopy
        c.poly([(30, 19), (w - 30, 19), (w - 24, 31), (24, 31)], canopy)
        c.poly([(34, 21), (w / 2 - 2, 21), (w / 2 - 6, 29), (30, 29)], shade(canopy, 1.9))
        # accent stripe + tail lights
        c.rect(22, 34, w - 22, 38, accent, 1)
        c.rect(14, 41, 28, 46, (255, 40, 40), 2); c.rect(w - 28, 41, w - 14, 46, (255, 40, 40), 2)
        c.rect(15, 42, 22, 44, (255, 160, 150), 1); c.rect(w - 22, 42, w - 15, 44, (255, 160, 150), 1)
        # thrusters
        for tx in (26, w - 26):
            c.ell(tx - 9, h - 26, tx + 9, h - 8, (25, 25, 32))
            c.ell(tx - 6, h - 23, tx + 6, h - 11, (255, 120, 40))
            c.ell(tx - 3, h - 20, tx + 3, h - 14, (255, 235, 170))
        # centre intake
        c.rect(w / 2 - 12, 47, w / 2 + 12, h - 10, dark, 3)
        for i in range(3):
            c.rect(w / 2 - 9, 49 + i * 3, w / 2 + 9, 50.5 + i * 3, shade(body, 0.3))
        return c.finish()
    return f

def d_pine(w, h):
    c = Canvas(w, h)
    c.rect(w / 2 - 4, h - 22, w / 2 + 4, h, (96, 62, 34))
    for i, (top, wid) in enumerate([(h * 0.42, 0.50), (h * 0.22, 0.42), (2, 0.31)]):
        bot = top + h * 0.40
        g = (24 + i * 8, 92 + i * 14, 44 + i * 6)
        c.poly([(w / 2, top), (w / 2 + w * wid, bot), (w / 2 - w * wid, bot)], g)
        c.poly([(w / 2, top), (w / 2 + w * wid * 0.45, bot), (w / 2, bot)], shade(g, 1.3))
    return c.finish()

def d_bush_tree(w, h):
    c = Canvas(w, h)
    c.rect(w / 2 - 5, h * 0.55, w / 2 + 5, h, (104, 70, 40))
    for (cx, cy, r, f) in [(0.30, 0.50, 0.28, 0.8), (0.70, 0.50, 0.28, 0.8), (0.50, 0.36, 0.34, 1.0),
                           (0.38, 0.30, 0.22, 1.2), (0.62, 0.28, 0.2, 1.25)]:
        c.ell(w * (cx - r), h * (cy - r * 0.8), w * (cx + r), h * (cy + r * 0.8), shade((52, 140, 56), f))
    return c.finish()

def d_palm(w, h):
    c = Canvas(w, h)
    pts = [(w * 0.5 + 5 * math.sin(i / 7.0 * 2.2), h - i * (h * 0.78 / 10.0)) for i in range(11)]
    c.line(pts, (128, 92, 56), 7)
    tx, ty = pts[-1]
    for ang in (-2.6, -2.1, -1.6, -1.05, -0.5, 0.0, 0.5):
        ex = tx + math.cos(ang + 0.3) * w * 0.48
        ey = ty + math.sin(ang * 0.8 + 0.5) * h * 0.22 + h * 0.08
        mx, my = (tx + ex) / 2, min(ty, ey) - h * 0.1
        c.line([(tx, ty), (mx, my), (ex, ey)], (46, 150, 70), 5)
    c.ell(tx - 5, ty - 4, tx + 5, ty + 6, (90, 60, 30))
    return c.finish()

def d_cactus(w, h):
    c = Canvas(w, h)
    g = (60, 140, 80)
    c.rect(w * 0.38, 4, w * 0.62, h, g, 8)
    c.rect(w * 0.44, 6, w * 0.50, h - 4, shade(g, 1.3), 3)
    c.rect(w * 0.08, h * 0.42, w * 0.38, h * 0.52, g, 5); c.rect(w * 0.08, h * 0.22, w * 0.20, h * 0.52, g, 6)
    c.rect(w * 0.62, h * 0.30, w * 0.92, h * 0.40, g, 5); c.rect(w * 0.80, h * 0.12, w * 0.92, h * 0.40, g, 6)
    return c.finish()

def d_rock(w, h):
    c = Canvas(w, h)
    c.poly([(2, h), (w * 0.10, h * 0.45), (w * 0.35, h * 0.12), (w * 0.62, h * 0.08), (w * 0.88, h * 0.40), (w - 2, h)],
           (128, 110, 100))
    c.poly([(w * 0.35, h * 0.12), (w * 0.62, h * 0.08), (w * 0.88, h * 0.40), (w * 0.55, h * 0.5)], (170, 150, 135))
    c.poly([(2, h), (w * 0.10, h * 0.45), (w * 0.3, h * 0.6), (w * 0.3, h)], (96, 82, 76))
    return c.finish()

def d_mesa(w, h):
    c = Canvas(w, h)
    c.poly([(w * 0.12, h), (w * 0.2, h * 0.18), (w * 0.28, h * 0.06), (w * 0.72, h * 0.06), (w * 0.8, h * 0.18), (w * 0.9, h)],
           (190, 100, 56))
    for i in range(6):
        y = h * (0.14 + i * 0.14)
        c.rect(w * 0.16, y, w * 0.86, y + h * 0.035, (150, 70, 44))
    c.poly([(w * 0.12, h), (w * 0.2, h * 0.18), (w * 0.3, h * 0.12), (w * 0.3, h)], (150, 72, 42))
    return c.finish()

def d_pylon(w, h):
    c = Canvas(w, h)
    c.poly([(w / 2 - 3, h), (w / 2 - 1.5, 14), (w / 2 + 1.5, 14), (w / 2 + 3, h)], (70, 70, 96))
    c.rect(w / 2 - 12, 10, w / 2 + 12, 16, (90, 90, 120), 2)
    c.ell(w / 2 - 8, 0, w / 2 + 8, 16, (255, 70, 200, 90)); c.ell(w / 2 - 4, 3, w / 2 + 4, 11, (255, 150, 235))
    for i in range(6):
        c.line([(w / 2 - 3, h - i * h * 0.15), (w / 2 + 3, h - (i + 1) * h * 0.15)], (110, 110, 150), 1)
    return c.finish()

def d_tower(w, h):
    c = Canvas(w, h)
    c.rect(2, 8, w - 2, h, (26, 24, 52))
    c.rect(2, 8, 8, h, (40, 36, 80))
    import random
    r = random.Random(7)
    for yy in range(16, h - 6, 12):
        for xx in range(10, w - 8, 12):
            if r.random() < 0.55:
                c.rect(xx, yy, xx + 6, yy + 7, r.choice([(255, 220, 120), (120, 220, 255), (255, 120, 220)]))
    c.rect(w / 2 - 2, 0, w / 2 + 2, 10, (80, 80, 110))
    c.ell(w / 2 - 3, 0, w / 2 + 3, 6, (255, 60, 60))
    return c.finish()

def d_lamp(w, h):
    c = Canvas(w, h)
    c.rect(w / 2 - 2, 14, w / 2 + 2, h, (90, 90, 110))
    c.rect(w / 2 - 2, 10, w / 2 + 14, 16, (90, 90, 110), 2)
    c.ell(w / 2 + 6, 12, w / 2 + 18, 22, (255, 240, 170, 130)); c.ell(w / 2 + 9, 14, w / 2 + 15, 20, (255, 255, 230))
    return c.finish()

def d_crystal(w, h):
    c = Canvas(w, h)
    for (cx, bw, ht, f) in [(0.30, 0.22, 0.62, 0.8), (0.70, 0.22, 0.56, 0.8), (0.50, 0.28, 1.0, 1.0)]:
        x = w * cx; top = h * (1 - ht)
        c.poly([(x, top), (x + w * bw * 0.5, h * 0.35 + top * 0.5), (x + w * bw * 0.5, h), (x - w * bw * 0.5, h),
                (x - w * bw * 0.5, h * 0.35 + top * 0.5)], shade((90, 220, 255, 215), f))
        c.poly([(x, top), (x + w * bw * 0.5, h * 0.35 + top * 0.5), (x + w * bw * 0.5, h), (x, h)], shade((170, 250, 255, 200), f))
    return c.finish()

def d_float_rock(w, h):
    c = Canvas(w, h)
    c.ell(w * 0.1, h * 0.68, w * 0.9, h * 0.98, (90, 60, 255, 60))
    c.poly([(w * 0.05, h * 0.3), (w * 0.2, h * 0.15), (w * 0.8, h * 0.15), (w * 0.95, h * 0.3), (w * 0.75, h * 0.62),
            (w * 0.5, h * 0.95), (w * 0.28, h * 0.62)], (90, 80, 120))
    c.poly([(w * 0.05, h * 0.3), (w * 0.2, h * 0.15), (w * 0.8, h * 0.15), (w * 0.95, h * 0.3), (w * 0.5, h * 0.38)],
           (140, 130, 190))
    return c.finish()

def d_chevron(direction):
    def f(w, h):
        c = Canvas(w, h)
        c.rect(w / 2 - 3, h * 0.5, w / 2 + 3, h, (80, 80, 90))
        c.rect(3, 2, w - 3, h * 0.56, (250, 200, 30), 5)
        c.rect(6, 5, w - 6, h * 0.52, (30, 30, 36), 3)
        for i in range(2):
            ox = 14 + i * 18
            pts = [(ox, 10), (ox + 14, h * 0.27), (ox, h * 0.45)]
            if direction < 0: pts = [(w - x, y) for x, y in pts]
            c.line(pts, (250, 200, 30), 5)
        return c.finish()
    return f

def d_billboard(w, h):
    c = Canvas(w, h)
    c.rect(w * 0.3, h * 0.6, w * 0.34, h, (80, 80, 90)); c.rect(w * 0.66, h * 0.6, w * 0.7, h, (80, 80, 90))
    c.rect(2, 2, w - 2, h * 0.64, (30, 34, 60), 4)
    c.rect(6, 6, w - 6, h * 0.60, (255, 90, 60), 3)
    c.rect(14, 14, w * 0.55, 24, (255, 235, 200)); c.rect(14, 30, w * 0.4, 38, (255, 235, 200))
    c.ell(w * 0.64, 12, w - 14, h * 0.56, (255, 200, 60))
    return c.finish()

def d_banner(w, h):          # start / finish gantry: two posts and a chequered banner
    c = Canvas(w, h)
    c.rect(2, 8, 12, h, (210, 210, 220)); c.rect(w - 12, 8, w - 2, h, (210, 210, 220))
    c.rect(2, 2, w - 2, 34, (30, 30, 40), 3)
    cw = (w - 16) / 24.0
    for i in range(24):
        for j in range(3):
            if (i + j) % 2 == 0:
                c.rect(8 + i * cw, 5 + j * 8.6, 8 + (i + 1) * cw, 5 + (j + 1) * 8.6, (245, 245, 245))
    return c.finish()

def d_sun(w, h):
    c = Canvas(w, h)
    for r, col in ((0.50, (255, 214, 190, 90)), (0.40, (255, 190, 170, 130))):
        c.ell(w / 2 * (1 - r * 2), h / 2 * (1 - r * 2), w / 2 * (1 + r * 2), h / 2 * (1 + r * 2), col)
    c.ell(w * 0.26, h * 0.26, w * 0.74, h * 0.74, INK + (255,))
    c.ell(w * 0.285, h * 0.285, w * 0.715, h * 0.715, (255, 120, 110))
    c.ell(w * 0.33, h * 0.33, w * 0.67, h * 0.67, (255, 176, 120))
    c.ell(w * 0.39, h * 0.37, w * 0.60, h * 0.58, (255, 236, 170))
    return c.finish()

def periodic_height(w, harmonics, base, amp, seed):
    import random
    r = random.Random(seed)
    ph = [(k, r.random() * 6.283, r.uniform(0.4, 1.0) / k) for k in harmonics]
    tot = sum(a for _, _, a in ph)
    return [base + amp * sum(a * math.sin(2 * math.pi * k * x / w + p) for k, p, a in ph) / tot for x in range(w)]

def d_hills(w, h):
    """Anime coast backdrop: puffy outlined clouds, a snow-capped peak, pastel ridges."""
    c = Canvas(w, h)
    import random
    r = random.Random(7)
    # the big peak, centred so the strip still wraps
    px0 = 512
    peak = [(px0 - 150, h), (px0 - 70, h * 0.50), (px0 - 22, h * 0.20), (px0 + 22, h * 0.20), (px0 + 70, h * 0.50), (px0 + 150, h)]
    c.poly([(x - 2 * (1 if x < px0 else -1), y) for x, y in peak], INK + (255,))
    c.poly(peak, (126, 110, 176))
    c.poly([(px0 - 22, h * 0.20), (px0 + 22, h * 0.20), (px0 + 70, h * 0.50), (px0 + 40, h * 0.40), (px0 + 14, h * 0.50), (px0 - 12, h * 0.38), (px0 - 40, h * 0.48), (px0 - 70, h * 0.50)], (255, 244, 246))
    c.poly([(px0 + 22, h * 0.20), (px0 + 70, h * 0.50), (px0 + 150, h), (px0 + 40, h)], (96, 82, 146))
    # ridges (front): pastel greens, ink line on top
    for layer, (col, base, amp, harm) in enumerate([((120, 170, 170), h * 0.70, h * 0.16, (3, 5, 9)),
                                                     ((70, 150, 120), h * 0.86, h * 0.10, (4, 8, 15))]):
        ys = periodic_height(w, harm, base, amp, 21 + layer)
        top = [(x, ys[x]) for x in range(0, w, 4)] + [(w, ys[0])]
        c.poly([(x, y - 2) for x, y in top] + [(w, h), (0, h)], INK + (255,))
        c.poly(top + [(w, h), (0, h)], col)
    return c.finish()

def d_mesas(w, h):
    """Anime sunset buttes: lavender far ridge, orange mid buttes, deep-red near rocks;
    cel-shaded (lit left, shadowed right) with an ink outline."""
    c = Canvas(w, h)
    import random
    r = random.Random(5)
    layers = [((206, 140, 176), (170, 106, 150), 0.38), ((246, 150, 112), (196, 98, 88), 0.52), ((176, 74, 70), (128, 50, 60), 0.74)]
    for layer, (col, sh, top) in enumerate(layers):
        x = 0
        while x < w + 120:
            mw = r.randint(60, 150) if layer < 2 else r.randint(34, 90)
            gap = r.randint(8, 50)
            ht = h * (1 - top) * r.uniform(0.6, 1.0)
            y0 = h - ht
            for dx in (0, -w):
                xx = x + dx
                body = [(xx, h), (xx + 8, y0 + 8), (xx + 14, y0), (xx + mw - 14, y0), (xx + mw - 8, y0 + 8), (xx + mw, h)]
                cx = xx + mw / 2.0
                c.poly([(px + (2 if px > cx else -2), py - 2 if py < h - 1 else py) for px, py in body], INK + (255,))
                c.poly(body, col)
                c.poly([(xx + mw * 0.62, y0), (xx + mw - 14, y0), (xx + mw - 8, y0 + 8), (xx + mw, h), (xx + mw * 0.7, h)], sh)
                c.rect(xx + 14, y0 + 2, xx + max(18, mw * 0.45), y0 + 4, shade(col, 1.25))
            x += mw + gap
    return c.finish()

def d_city_base(w, h):
    import random
    r = random.Random(9)
    c = Canvas(w, h)
    for layer, (col, win, top) in enumerate([((34, 20, 64), (120, 80, 200, 90), 0.30), ((24, 14, 48), (255, 190, 90, 190), 0.55)]):
        x = 0
        while x < w:
            bw = r.randint(18, 48) if layer else r.randint(26, 60)
            ht = h * r.uniform(0.25, 1 - top * 0.2) * (1.0 if layer else 0.85)
            y0 = h - ht
            c.rect(x, y0, x + bw, h, col)
            for yy in range(int(y0) + 6, h - 4, 7):
                for xx in range(x + 3, x + bw - 3, 6):
                    if r.random() < 0.35: c.rect(xx, yy, xx + 2.5, yy + 3, win)
            x += bw + r.randint(0, 6)
    return c.finish()

def d_city(w, h):
    import random
    r = random.Random(41)
    c = Canvas(w, h)
    mx, my = 820, 34                                     # a huge pink moon behind the towers
    c.ell(mx - 40, my - 40, mx + 40, my + 40, INK + (255,))
    c.ell(mx - 37, my - 37, mx + 37, my + 37, (255, 150, 196))
    c.ell(mx - 26, my - 30, mx + 10, my + 2, (255, 210, 228))
    x = 0
    while x < w:                                         # far, hazy towers
        bw = r.randint(24, 60); ht = h * r.uniform(0.35, 0.8)
        c.rect(x, h - ht, x + bw, h, (112, 60, 160, 255))
        c.rect(x, h - ht, x + 3, h, (150, 90, 200, 255))
        x += bw + r.randint(0, 8)
    far = c.finish()
    return Image.alpha_composite(far, d_city_base(w, h))

def d_space_base(w, h):
    import random
    r = random.Random(3)
    c = Canvas(w, h)
    for i in range(110):
        x, y = r.random() * w, r.random() * h * 0.8
        s = r.choice([0.8, 1.0, 1.4, 2.0])
        c.ell(x, y, x + s, y + s, (255, 255, 255, r.randint(120, 255)))
    ys = periodic_height(w, (2, 3, 7, 12), h * 0.78, h * 0.10, 21)
    c.poly([(x, ys[x]) for x in range(0, w, 4)] + [(w, ys[0]), (w, h), (0, h)], (46, 30, 96, 230))
    for k in range(6):                       # crystal spires on the far ridge
        cx = (k + 0.5) * w / 6.0 + r.uniform(-20, 20); ht = r.uniform(0.2, 0.5) * h
        c.poly([(cx - 8, h), (cx, h - ht), (cx + 8, h)], (110, 90, 220, 220))
    return c.finish()

def d_space(w, h):
    import random
    r = random.Random(19)
    c = Canvas(w, h)
    for k, col in enumerate(((60, 230, 170, 70), (80, 190, 255, 60), (170, 120, 255, 55))):      # aurora ribbons
        ph = r.uniform(0, 6.28)
        top = [(x, h * (0.18 + 0.12 * k) + 8 * math.sin(x / 90.0 + ph) + 5 * math.sin(x / 37.0 + k)) for x in range(0, w + 8, 8)]
        bot = [(x, y + 26 + 6 * math.sin(x / 61.0 + ph)) for x, y in reversed(top)]
        c.poly(top + bot, col)
    for ix in (170, 520, 860):                           # floating islands far off
        iy = h * r.uniform(0.38, 0.58); iw = r.uniform(26, 40)
        c.poly([(ix - iw - 2, iy), (ix + iw + 2, iy), (ix + 2, iy + 22), (ix - 2, iy + 22)], INK + (255,))
        c.poly([(ix - iw, iy), (ix + iw, iy), (ix, iy + 20)], (86, 70, 150))
        c.rect(ix - iw, iy - 4, ix + iw, iy + 1, (106, 200, 150), 2)
    return Image.alpha_composite(c.finish(), d_space_base(w, h))

def d_text(txt, size, fill, stroke=(0, 0, 0), sw=4, pad=10):
    def f(w, h):
        f_ = font(size)
        im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        bb = d.textbbox((0, 0), txt, font=f_, stroke_width=sw)
        tx = (w - (bb[2] - bb[0])) / 2 - bb[0]; ty = (h - (bb[3] - bb[1])) / 2 - bb[1]
        d.text((tx, ty), txt, font=f_, fill=fill, stroke_width=sw, stroke_fill=stroke)
        return im
    return f

def d_blimp(w, h):
    c = Canvas(w, h)
    cx, cy = w / 2.0, h * 0.42
    c.poly([(w * 0.12, cy), (w * 0.02, cy - 18), (w * 0.2, cy - 6)], (255, 90, 170))
    c.poly([(w * 0.12, cy), (w * 0.02, cy + 18), (w * 0.2, cy + 6)], (255, 90, 170))
    c.ell(w * 0.08, cy - 22, w * 0.96, cy + 22, (96, 70, 200))
    c.ell(w * 0.12, cy - 18, w * 0.92, cy - 2, (140, 110, 240))
    c.rect(w * 0.30, cy - 8, w * 0.74, cy + 8, (255, 90, 170), 3)
    c.rect(w * 0.34, cy - 4, w * 0.70, cy + 4, (255, 236, 120), 2)
    c.rect(cx - 16, cy + 22, cx + 16, cy + 30, (60, 50, 120), 3)
    c.line([(cx - 10, cy + 20), (cx - 10, cy + 24)], (60, 50, 120), 2)
    c.line([(cx + 10, cy + 20), (cx + 10, cy + 24)], (60, 50, 120), 2)
    return c.finish()

def d_drone(w, h):
    c = Canvas(w, h)
    cx, cy = w / 2.0, h / 2.0
    c.rect(cx - 12, cy - 2, cx + 12, cy + 7, (210, 210, 240), 3)
    c.ell(cx - 5, cy + 1, cx + 5, cy + 6, (255, 80, 140))
    for sx in (-1, 1):
        c.line([(cx + sx * 12, cy), (cx + sx * 20, cy - 6)], (150, 150, 190), 2)
        c.rect(cx + sx * 20 - 9, cy - 9, cx + sx * 20 + 9, cy - 6, (120, 220, 255), 1)
    return c.finish()

def d_isle(w, h):
    c = Canvas(w, h)
    cx = w / 2.0
    c.poly([(cx - 52, 30), (cx + 52, 30), (cx + 30, 56), (cx + 10, 76), (cx - 12, 62), (cx - 34, 52)], (118, 92, 150))
    c.poly([(cx + 10, 30), (cx + 52, 30), (cx + 30, 56), (cx + 10, 76)], (86, 66, 120))
    c.ell(cx - 56, 22, cx + 56, 40, (110, 214, 150))
    c.ell(cx - 40, 24, cx + 20, 32, (170, 244, 190))
    c.poly([(cx - 8, 28), (cx, 4), (cx + 8, 28)], (130, 220, 255))
    c.poly([(cx + 14, 28), (cx + 22, 12), (cx + 28, 28)], (200, 150, 255))
    return c.finish()

def d_warn(w, h):
    c = Canvas(w, h)
    cx = w / 2.0
    c.rect(cx - 3, 40, cx + 3, h, (90, 90, 110))
    c.poly([(cx, 2), (w - 3, 46), (3, 46)], (255, 214, 60))
    c.poly([(cx, 10), (w - 11, 41), (11, 41)], (255, 240, 130))
    pts = []
    for i in range(26):
        a = i * 0.34
        rr = 2 + i * 0.52
        pts.append((cx + math.cos(a) * rr, 29 + math.sin(a) * rr * 0.8))
    c.line(pts, (60, 30, 80), 2.5)
    ex, ey = pts[-1]
    c.poly([(ex, ey - 5), (ex + 6, ey + 3), (ex - 5, ey + 3)], (60, 30, 80))
    return c.finish()

def d_cowsign(w, h):
    """Yellow diamond 'cow crossing' warning sign on a post, a black cow on it."""
    c = Canvas(w, h)
    cx = w / 2.0
    c.rect(cx - 3, 60, cx + 3, h, (90, 90, 110))
    c.poly([(cx, 1), (w - 2, 31), (cx, 61), (2, 31)], (255, 214, 60))
    c.poly([(cx, 7), (w - 8, 31), (cx, 55), (8, 31)], (255, 240, 130))
    K = (34, 26, 44)
    c.ell(cx - 12, 24, cx + 9, 36, K)                      # body
    c.ell(cx + 5, 20, cx + 15, 30, K)                      # head
    c.poly([(cx + 7, 21), (cx + 5, 16), (cx + 9, 20)], K)  # horn
    c.poly([(cx + 13, 21), (cx + 16, 16), (cx + 14, 22)], K)
    for lx in (cx - 10, cx - 5, cx + 1, cx + 6):           # legs
        c.rect(lx, 33, lx + 3, 44, K)
    c.line([(cx - 12, 28), (cx - 17, 36)], K, 2)           # tail
    return c.finish()

LOGO_STREAKS = "bold"    # "off" / "bold" / "faint"
def d_logo(w, h):
    f_ = font(78)
    txt = "V32Racer"
    sw = 7
    probe = ImageDraw.Draw(Image.new("RGBA", (4, 4)))
    bb = probe.textbbox((0, 0), txt, font=f_, stroke_width=sw)
    tx = (w - (bb[2] - bb[0])) / 2 - bb[0]; ty = (h - (bb[3] - bb[1])) / 2 - bb[1] - 2
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    if LOGO_STREAKS == "bold":                           # cyan / fuchsia streaks: wedges whose tips point at each
        for k in range(7):                               # other near the middle, widening out to the sprite's edges
            yy = 12 + k * 14
            tip = 120 + (k % 3) * 22                     # cyan tip (x), pointing right
            for x in range(0, w):
                hh = min(6, 1 + (tip - x) // 7) if x < tip else 0     # thickness grows towards the edge
                if hh > 0: d.rectangle([x, yy + 2 - hh // 2, x, yy + 2 - hh // 2 + hh - 1], fill=(140, 235, 255, 255))
            tip2 = w - 120 - ((k + 1) % 3) * 22          # fuchsia tip (x), pointing left
            for x in range(tip2, w):
                hh = min(6, 1 + (x - tip2) // 7)
                if hh > 0: d.rectangle([x, yy + 7 - hh // 2, x, yy + 7 - hh // 2 + hh - 1], fill=(255, 130, 200, 255))
    elif LOGO_STREAKS == "faint":                        # (the old look)
        for k in range(7):
            yy = 14 + k * 14
            d.rectangle([4, yy, 80 + (k % 3) * 30, yy + 2], fill=(130, 220, 255, 200))
            d.rectangle([w - 80 - (k % 3) * 30, yy + 6, w - 4, yy + 8], fill=(255, 150, 200, 200))
        d.line([(tx + 10, ty + 16), (tx + (bb[2] - bb[0]) - 20, ty + 16)], fill=(255, 255, 255, 190), width=3)
    d.text((tx + 5, ty + 6), txt, font=f_, fill=INK + (255,), stroke_width=sw, stroke_fill=INK + (255,))
    d.text((tx, ty), txt, font=f_, fill=(255, 255, 255), stroke_width=sw, stroke_fill=INK + (255,))
    d.text((tx, ty), txt, font=f_, fill=(255, 255, 255), stroke_width=3, stroke_fill=(255, 255, 255))
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).text((tx, ty), txt, font=f_, fill=255)
    grad = Image.new("RGBA", (w, h))
    gp = grad.load()
    for y in range(h):
        t = min(1.0, max(0.0, (y - ty) / float(bb[3] - bb[1])))
        if t < 0.5: col = (255, int(120 + 110 * t), int(190 - 80 * t), 255)    # pink -> peach
        else: col = (255, int(230 - 70 * (t - 0.5) * 2), int(120 - 60 * (t - 0.5) * 2), 255)
        for x in range(w): gp[x, y] = col
    im.paste(grad, (0, 0), mask)
    d = ImageDraw.Draw(im)
    return im

def d_bar(c0, c1):              # horizontal gradient strip (HUD bars)
    def f(w, h):
        im = Image.new("RGBA", (w, h))
        px = im.load()
        for x in range(w):
            t = x / max(1, w - 1)
            col = tuple(int(c0[i] + (c1[i] - c0[i]) * t) for i in range(3)) + (255,)
            for y in range(h): px[x, y] = col
        return im
    return f

# Road strips: one region per (theme, stripe parity) holding the WHOLE road
# cross-section (rumble | asphalt [+ lane dashes] | rumble), so a band of road
# is a single GPU draw.  Proportions: 24 px of rumble each side of 400 px of
# asphalt, i.e. a band 2.24 x the road's half width wide.
ROAD_ASPHALT = [(96, 88), (82, 74), (84, 74), (88, 78), ((46, 120, 144), (40, 108, 132)), ((44, 36, 92), (36, 30, 80)), ((104, 100, 102), (94, 90, 94))]
ROAD_RUM = {4: ((60, 224, 232), (240, 252, 255)), 5: ((255, 70, 200), (90, 240, 255)), 6: ((244, 190, 60), (252, 250, 242))}
ROAD_LANE = {4: (200, 250, 255), 5: (200, 180, 255)}
def d_roadstrip(theme, par):
    def f(w, h):
        im = Image.new("RGBA", (w, h), (0, 0, 0, 255))
        px = im.load()
        a = ROAD_ASPHALT[theme][par]
        asp = a if isinstance(a, tuple) else (a, a, a + 6)
        rr = ROAD_RUM.get(theme, ((206, 40, 44), (236, 236, 240)))
        rum = rr[par]
        lane = ROAD_LANE.get(theme, (232, 232, 232))
        for x in range(w):
            for y in range(h):
                if x < 24 or x >= w - 24: px[x, y] = rum + (255,)
                else: px[x, y] = asp + (255,)
        if par == 0:
            for c in (w // 2 - 67, w // 2 + 67):
                for x in range(c - 8, c + 8):
                    for y in range(h): px[x, y] = lane + (255,)
        return im
    return f

# ----------------------------------------------------------------------------
# Anime extras: cherry tree and the emotes drawn over craft.
# ----------------------------------------------------------------------------
def d_sakura(w, h):
    c = Canvas(w, h)
    c.poly([(w * 0.46, h), (w * 0.47, h * 0.5), (w * 0.53, h * 0.5), (w * 0.56, h)], (110, 70, 62))
    c.line([(w * 0.5, h * 0.62), (w * 0.28, h * 0.42)], (110, 70, 62), 4)
    c.line([(w * 0.5, h * 0.58), (w * 0.72, h * 0.38)], (110, 70, 62), 4)
    for (cx, cy, r, f) in [(0.28, 0.38, 0.24, 0.92), (0.72, 0.36, 0.24, 0.92), (0.50, 0.26, 0.30, 1.0),
                           (0.36, 0.20, 0.20, 1.06), (0.66, 0.18, 0.18, 1.08), (0.50, 0.44, 0.22, 0.86)]:
        c.ell(w * (cx - r), h * (cy - r * 0.8), w * (cx + r), h * (cy + r * 0.8), shade((255, 170, 200), f))
    for (cx, cy) in [(0.34, 0.30), (0.58, 0.20), (0.70, 0.34), (0.46, 0.38), (0.26, 0.42)]:
        c.ell(w * cx - 3, h * cy - 3, w * cx + 3, h * cy + 3, (255, 236, 244))
    return c.finish()

def d_emo_excl(w, h):
    c = Canvas(w, h)
    cx = w / 2.0
    c.rect(cx - 7, 4, cx + 7, h * 0.56, (255, 70, 70), 6)
    c.ell(cx - 7, h * 0.70, cx + 7, h * 0.70 + 14, (255, 70, 70))
    c.rect(cx - 3.5, 8, cx - 1, h * 0.48, (255, 190, 170), 2)
    for ang in (-0.9, -0.45, 0.45, 0.9):
        c.line([(cx + math.sin(ang) * 20, h * 0.34 - math.cos(ang) * 6),
                (cx + math.sin(ang) * 28, h * 0.34 - math.cos(ang) * 12)], (255, 220, 90), 3)
    return c.finish()

def d_emo_star(w, h):
    c = Canvas(w, h)
    cx, cy = w / 2.0, h / 2.0
    def star(x, y, R, r, col):
        pts = []
        for i in range(8):
            a = i * math.pi / 4 - math.pi / 2
            rr = R if i % 2 == 0 else r
            pts.append((x + math.cos(a) * rr, y + math.sin(a) * rr))
        c.poly(pts, col)
    star(cx, cy, 22, 6, (255, 214, 70, 255))
    star(cx, cy, 13, 4, (255, 255, 230, 255))
    star(cx + 18, cy - 14, 8, 2.5, (255, 250, 190, 255))
    star(cx - 17, cy + 15, 7, 2.2, (255, 250, 190, 255))
    return c.finish()

def d_emo_drop(w, h):
    c = Canvas(w, h)
    cx = w / 2.0
    c.poly([(cx, 3), (cx + 6, h * 0.40), (cx - 6, h * 0.40)], (110, 205, 255))
    c.ell(cx - 12, h * 0.30, cx + 12, h - 4, (110, 205, 255))
    c.ell(cx - 7, h * 0.52, cx - 2, h * 0.74, (235, 250, 255))
    c.ell(cx + 2, h * 0.74, cx + 8, h * 0.84, (70, 150, 230))
    return c.finish()

# ----------------------------------------------------------------------------
# Underwater and space art (new courses).  Props go on the main sheet; the
# backdrops, drifting sprites and sun / planet go on the second sheet.
# ----------------------------------------------------------------------------
def d_coral(w, h):
    c = Canvas(w, h)
    for cx, hh, col in ((0.28, 0.60, (255, 112, 140)), (0.52, 0.92, (255, 160, 110)), (0.74, 0.70, (214, 110, 226))):
        x = w * cx; top = h * (1 - hh)
        c.line([(x, h), (x, top + 10)], col, 9)
        c.line([(x, h * 0.66), (x - 13, top + 22)], col, 7)
        c.line([(x, h * 0.52), (x + 12, top + 28)], col, 7)
        for bx, by in ((x, top + 8), (x - 13, top + 20), (x + 12, top + 26)):
            c.ell(bx - 6, by - 7, bx + 6, by + 6, shade(col, 1.3))
    return c.finish()

def d_kelp(w, h):
    c = Canvas(w, h)
    for off, col in ((-6, (36, 150, 120)), (7, (60, 190, 140))):
        pts = [(w / 2 + off + 9 * math.sin(i * 0.7 + off), h - i * (h / 16.0)) for i in range(17)]
        c.line(pts, col, 9)
        for i in range(3, 16, 4):
            x, y = pts[i]
            c.ell(x - 9, y - 4, x + 9, y + 4, shade(col, 1.25))
    return c.finish()

def d_jelly(w, h):
    c = Canvas(w, h)
    cx = w / 2.0
    for k in range(5):
        x = cx - 14 + k * 7
        c.line([(x, 40), (x + 3 * math.sin(k), 62), (x - 3 * math.sin(k), 84), (x, h - 4)], (255, 196, 226), 2.5)
    c.ell(cx - 24, 6, cx + 24, 52, (255, 150, 200))
    c.rect(cx - 24, 34, cx + 24, 46, (255, 150, 200), 6)
    c.ell(cx - 15, 12, cx + 5, 26, (255, 226, 240))
    c.ell(cx + 4, 28, cx + 16, 38, (230, 110, 190))
    return c.finish()

def d_asteroid(w, h):
    import random
    r = random.Random(5)
    c = Canvas(w, h)
    cx, cy = w / 2.0, h / 2.0
    pts = []
    for i in range(14):
        a = i * 2 * math.pi / 14
        rr = r.uniform(0.78, 1.0)
        pts.append((cx + math.cos(a) * (w * 0.46) * rr, cy + math.sin(a) * (h * 0.44) * rr))
    c.poly(pts, (132, 112, 140))
    c.poly([pts[i] for i in (10, 11, 12, 13, 0, 1)] + [(cx, cy)], (166, 146, 172))
    c.poly([pts[i] for i in (4, 5, 6, 7, 8)] + [(cx, cy)], (96, 80, 112))
    for (x, y, rr) in ((0.36, 0.40, 9), (0.62, 0.58, 7), (0.52, 0.30, 5)):
        c.ell(w * x - rr, h * y - rr * 0.7, w * x + rr, h * y + rr * 0.7, (84, 68, 100))
    return c.finish()

def d_beacon(w, h):
    c = Canvas(w, h)
    cx = w / 2.0
    c.rect(cx - 3, 26, cx + 3, h, (70, 76, 128))
    c.rect(cx - 9, h - 8, cx + 9, h, (60, 64, 110), 2)
    for rr, a in ((20, 70), (14, 120)):
        c.ell(cx - rr, 14 - rr, cx + rr, 14 + rr, (90, 240, 255, a))
    c.ell(cx - 8, 6, cx + 8, 22, (150, 255, 255))
    c.ell(cx - 4, 9, cx, 14, (255, 255, 255))
    return c.finish()

def _puffs(c, cx, cy, ink, fill, belly, rr, n=5):
    import random
    r = random.Random(int(cx * 7 + cy * 13) & 0xffff)
    puffs = []
    for k in range(n):
        rx = r.uniform(rr * 0.55, rr)
        puffs.append((cx + (k - n // 2) * rr * 0.55 + r.uniform(-3, 3), cy + abs(k - n // 2) * 2.5 + r.uniform(-5, 1), rx, rx * 0.62))
    for (x, y, rx, ry) in puffs:
        c.ell(x - rx - 2, y - ry - 2, x + rx + 2, y + ry + 2, ink)
    c.rect(cx - rr * 1.5 - 2, cy + 6, cx + rr * 1.5 + 2, cy + 14, ink, 4)
    for (x, y, rx, ry) in puffs:
        c.ell(x - rx, y - ry, x + rx, y + ry, fill)
    c.rect(cx - rr * 1.5, cy + 8, cx + rr * 1.5, cy + 12, belly, 3)

def d_cloud_a(w, h):
    c = Canvas(w, h)
    _puffs(c, w / 2.0, h * 0.42, INK + (255,), (255, 246, 244, 255), (255, 200, 214, 255), 26)
    return c.finish()

def d_cloud_b(w, h):
    c = Canvas(w, h)
    cx, cy, L = w / 2.0, h / 2.0, w * 0.46
    c.poly([(cx - L, cy + 3), (cx - L * 0.6, cy - 5), (cx + L * 0.5, cy - 5), (cx + L, cy + 2), (cx + L * 0.4, cy + 8), (cx - L * 0.5, cy + 8)], INK + (255,))
    c.poly([(cx - L + 3, cy + 3), (cx - L * 0.6, cy - 3), (cx + L * 0.5, cy - 3), (cx + L - 3, cy + 2), (cx + L * 0.4, cy + 6), (cx - L * 0.5, cy + 6)], (255, 226, 232, 255))
    c.rect(cx - L * 0.5, cy - 1, cx + L * 0.2, cy + 1.5, (255, 255, 255, 255), 1)
    return c.finish()

def d_fish_school(w, h):
    import random
    r = random.Random(9)
    c = Canvas(w, h)
    cols = [(255, 176, 60), (255, 120, 90), (110, 210, 255), (255, 226, 90)]
    for k in range(7):
        x = 12 + (k % 4) * 20 + r.uniform(-4, 4); y = 8 + (k // 4) * 18 + r.uniform(-3, 3)
        col = cols[k % 4]
        c.poly([(x - 14, y), (x - 22, y - 7), (x - 22, y + 7)], shade(col, 0.85))
        c.ell(x - 14, y - 7, x + 10, y + 7, col)
        c.ell(x + 3, y - 3, x + 6, y, (30, 24, 50))
        c.rect(x - 8, y - 1, x + 4, y + 1.5, shade(col, 1.3), 1)
    return c.finish()

def d_ray(w, h):
    c = Canvas(w, h)
    cx, cy = w / 2.0, h / 2.0
    c.line([(cx, cy), (cx - 8, h - 4), (cx - 22, h - 2)], (40, 90, 150), 3)
    c.poly([(cx, cy - 14), (w - 4, cy - 2), (cx + 24, cy + 8), (cx, cy + 14), (cx - 24, cy + 8), (4, cy - 2)], (52, 116, 188))
    c.poly([(cx, cy - 8), (w - 18, cy - 1), (cx + 16, cy + 5), (cx, cy + 9), (cx - 16, cy + 5), (18, cy - 1)], (96, 170, 226))
    c.ell(cx - 3, cy - 4, cx + 3, cy, (230, 250, 255))
    return c.finish()

def d_sat(w, h):
    c = Canvas(w, h)
    cx, cy = w / 2.0, h / 2.0
    c.rect(cx - 9, cy - 8, cx + 9, cy + 8, (200, 206, 230), 2)
    c.rect(cx - 4, cy - 4, cx + 4, cy + 4, (100, 120, 200), 1)
    for sx in (-1, 1):
        x0 = cx + sx * 12
        c.rect(min(x0, x0 + sx * 20), cy - 9, max(x0, x0 + sx * 20), cy + 9, (60, 110, 220))
        for k in range(1, 4):
            xx = x0 + sx * k * 5
            c.line([(xx, cy - 9), (xx, cy + 9)], (150, 190, 255), 1)
    c.line([(cx, cy - 8), (cx, cy - 16)], (230, 230, 250), 1.5)
    c.ell(cx - 2, cy - 19, cx + 2, cy - 15, (255, 90, 120))
    return c.finish()

def d_comet(w, h):
    c = Canvas(w, h)
    cy = h / 2.0
    c.poly([(w - 10, cy - 5), (0, cy), (w - 10, cy + 5)], (150, 220, 255, 150))
    c.poly([(w - 10, cy - 3), (24, cy), (w - 10, cy + 3)], (230, 250, 255, 220))
    c.ell(w - 16, cy - 7, w - 2, cy + 7, (255, 255, 255))
    return c.finish()

def d_planet(w, h):
    c = Canvas(w, h)
    cx, cy = w / 2.0, h / 2.0
    R = w * 0.30
    def ring(front):
        pts = []
        for i in range(0, 181):
            a = math.radians(i) + (0 if front else math.pi)
            pts.append((cx + math.cos(a) * R * 1.55, cy + math.sin(a) * R * 0.34 + 0))
        return pts
    c.line(ring(False), (236, 196, 150, 255), 7)
    c.ell(cx - R, cy - R, cx + R, cy + R, (150, 90, 190))
    c.ell(cx - R * 0.9, cy - R * 0.62, cx + R * 0.9, cy - R * 0.36, (200, 120, 200))
    c.ell(cx - R * 0.95, cy + R * 0.05, cx + R * 0.95, cy + R * 0.3, (116, 74, 170))
    c.ell(cx - R * 0.7, cy - R * 0.85, cx + R * 0.1, cy - R * 0.4, (236, 170, 226))
    c.line(ring(True), (255, 218, 170, 255), 7)
    return c.finish()

def d_bg_reef(w, h):
    import random
    r = random.Random(13)
    c = Canvas(w, h)
    for k in range(7):                                   # light beams from the surface
        x0 = 80 + k * 150 + r.uniform(-30, 30)
        c.poly([(x0, 0), (x0 + 40, 0), (x0 + 70, h), (x0 - 20, h)], (230, 255, 255, 60))
    ys = periodic_height(w, (3, 6, 11), h * 0.52, h * 0.22, 31)            # far rock spires
    c.poly([(x, ys[x]) for x in range(0, w, 4)] + [(w, ys[0]), (w, h), (0, h)], (60, 118, 188, 255))
    wx = 640                                                                  # a whale, far away
    c.poly([(wx - 70, 40), (wx + 20, 32), (wx + 70, 38), (wx + 100, 28), (wx + 96, 50), (wx + 70, 42), (wx + 20, 46), (wx - 70, 48)], (44, 96, 168, 230))
    ys = periodic_height(w, (4, 9, 16), h * 0.74, h * 0.12, 33)            # reef ridge
    top = [(x, ys[x]) for x in range(0, w, 4)] + [(w, ys[0])]
    c.poly([(x, y - 2) for x, y in top] + [(w, h), (0, h)], INK + (255,))
    c.poly(top + [(w, h), (0, h)], (36, 140, 168, 255))
    for x in range(10, w, 34):                                                # coral heads on it
        y = ys[x] - 3
        col = r.choice([(255, 126, 150), (255, 170, 120), (206, 120, 232)])
        rr = r.uniform(5, 9)
        c.ell(x - rr - 1.5, y - rr - 1.5, x + rr + 1.5, y + rr * 0.4 + 1.5, INK + (255,))
        c.ell(x - rr, y - rr, x + rr, y + rr * 0.4, col)
    ys = periodic_height(w, (7, 14, 23), h * 0.90, h * 0.06, 35)
    c.poly([(x, ys[x]) for x in range(0, w, 4)] + [(w, ys[0]), (w, h), (0, h)], (18, 88, 112, 255))
    return c.finish()

def d_bg_nebula(w, h):
    import random
    r = random.Random(17)
    c = Canvas(w, h)
    for k in range(9):
        x = r.uniform(0, w); y = r.uniform(h * 0.25, h * 0.85); rx = r.uniform(70, 160); ry = rx * 0.45
        col = r.choice([(176, 70, 200), (90, 80, 230), (240, 90, 170), (70, 150, 240)])
        for dx in (-w, 0, w):
            c.ell(x + dx - rx, y - ry, x + dx + rx, y + ry, col + (150,))
    im = c.finish().filter(ImageFilter.GaussianBlur(7))
    c2 = Canvas(w, h)
    for i in range(130):
        x, y = r.random() * w, r.random() * h * 0.85
        sz = r.choice([0.8, 1.0, 1.4, 2.0])
        c2.ell(x, y, x + sz, y + sz, (255, 255, 255, r.randint(120, 255)))
    mx, my = 300, 46                                                           # a small crescent moon
    c2.ell(mx - 16, my - 16, mx + 16, my + 16, INK + (255,))
    c2.ell(mx - 14, my - 14, mx + 14, my + 14, (230, 224, 250))
    c2.ell(mx - 8, my - 16, mx + 20, my + 12, INK + (0,))
    out = Image.alpha_composite(im, c2.finish())
    return out

# ----------------------------------------------------------------------------
# MOO MEADOWS (countryside): cartoon cows, a barn, a windmill, hay, fences,
# sunflowers, a hot-air balloon, a daytime sun and the patchwork-hills backdrop.
# ----------------------------------------------------------------------------
def _inked(c, box, fill, th=1.6):
    x0, y0, x1, y1 = box
    c.ell(x0 - th, y0 - th, x1 + th, y1 + th, INK + (255,))
    c.ell(x0, y0, x1, y1, fill)

def d_cow(spot, side, happy, flower):
    """A chibi front-facing cow: huge head, big shiny eyes (or happy arcs),
    pink muzzle, blush, floppy ears, little horns, a collar and a bell.
    side = +1 / -1 picks the side of the head spot, ear and tail."""
    def f(w, h):
        c = Canvas(w, h)
        WHITE = (255, 250, 244)
        SHADE = (226, 214, 224)
        PINK = (255, 178, 190)
        HOOF = (70, 58, 76)
        sx = side
        for lx in (0.20, 0.66):                                   # legs
            c.rect(w * lx, h * 0.80, w * (lx + 0.14), h * 0.985, WHITE, 3)
            c.rect(w * lx, h * 0.93, w * (lx + 0.14), h * 0.995, HOOF, 2)
        # tail hangs down one side, ending in a tuft
        tx = 0.90 if sx > 0 else 0.10
        tail = [(w * tx, h * 0.60), (w * (tx + 0.07 * sx), h * 0.68), (w * (tx + 0.05 * sx), h * 0.80)]
        c.line(tail, INK + (255,), 4.2)
        c.line(tail, WHITE, 2)
        _inked(c, (w * (tx + 0.05 * sx) - 5, h * 0.78, w * (tx + 0.05 * sx) + 5, h * 0.88), spot, 1.2)
        _inked(c, (w * 0.08, h * 0.46, w * 0.92, h * 0.94), WHITE)  # body
        c.ell(w * 0.14, h * 0.74, w * 0.86, h * 0.92, SHADE)
        c.ell(w * 0.10, h * 0.48, w * 0.90, h * 0.90, WHITE)
        for (cx, cy, rx, ry) in [(0.22, 0.66, 0.11, 0.09), (0.80, 0.78, 0.10, 0.08), (0.30, 0.84, 0.07, 0.05)]:
            if sx < 0: cx = 1 - cx
            c.ell(w * (cx - rx), h * (cy - ry), w * (cx + rx), h * (cy + ry), spot)
        c.rect(w * 0.30, h * 0.66, w * 0.70, h * 0.72, (230, 70, 90), 2)          # collar + bell
        c.ell(w * 0.44, h * 0.68, w * 0.56, h * 0.82, INK + (255,))
        c.ell(w * 0.455, h * 0.69, w * 0.545, h * 0.80, (255, 212, 70))
        c.ell(w * 0.48, h * 0.72, w * 0.52, h * 0.75, (255, 246, 190))
        for e in (-1, 1):                                                          # ears
            ex = 0.5 + e * 0.37
            _inked(c, (w * (ex - 0.13), h * 0.22, w * (ex + 0.13), h * 0.38), spot if e == sx else WHITE)
            c.ell(w * (ex - 0.07), h * 0.25, w * (ex + 0.07), h * 0.35, PINK)
        for e in (-1, 1):                                                          # horns
            hx = 0.5 + e * 0.19
            c.poly([(w * (hx - 0.05), h * 0.14), (w * (hx + 0.05), h * 0.14), (w * (hx + e * 0.07), h * 0.02)], INK + (255,))
            c.poly([(w * (hx - 0.035), h * 0.13), (w * (hx + 0.035), h * 0.13), (w * (hx + e * 0.055), h * 0.045)], (255, 236, 176))
        _inked(c, (w * 0.20, h * 0.10, w * 0.80, h * 0.66), WHITE, 1.8)             # head
        c.ell(w * 0.24, h * 0.52, w * 0.76, h * 0.64, SHADE)
        c.ell(w * 0.22, h * 0.11, w * 0.78, h * 0.60, WHITE)
        px = 0.5 + sx * 0.17                                                       # spot round one eye
        c.ell(w * (px - 0.15), h * 0.14, w * (px + 0.15), h * 0.44, spot)
        c.ell(w * 0.40, h * 0.07, w * 0.60, h * 0.18, tuple(min(255, int(v * 1.5)) for v in spot))
        _inked(c, (w * 0.28, h * 0.44, w * 0.72, h * 0.67), PINK, 1.4)             # muzzle
        c.ell(w * 0.31, h * 0.46, w * 0.69, h * 0.64, (255, 200, 208))
        c.ell(w * 0.37, h * 0.52, w * 0.43, h * 0.58, (150, 70, 96))
        c.ell(w * 0.57, h * 0.52, w * 0.63, h * 0.58, (150, 70, 96))
        c.line([(w * 0.44, h * 0.61), (w * 0.50, h * 0.635), (w * 0.56, h * 0.61)], (150, 70, 96), 1.4)
        for e in (-1, 1):                                                          # eyes
            ex = 0.5 + e * 0.145
            if happy:
                c.line([(w * (ex - 0.07), h * 0.34), (w * ex, h * 0.255), (w * (ex + 0.07), h * 0.34)], INK + (255,), 3.2)
            else:
                c.ell(w * (ex - 0.085), h * 0.20, w * (ex + 0.085), h * 0.46, INK + (255,))
                c.ell(w * (ex - 0.065), h * 0.235, w * (ex + 0.065), h * 0.45, (120, 70, 44))
                c.ell(w * (ex - 0.05), h * 0.30, w * (ex + 0.05), h * 0.45, (190, 120, 70))
                c.ell(w * (ex - 0.058), h * 0.215, w * (ex + 0.012), h * 0.31, (255, 255, 255))
                c.ell(w * (ex + 0.015), h * 0.36, w * (ex + 0.05), h * 0.41, (255, 255, 255))
        for e in (-1, 1):                                                          # blush
            ex = 0.5 + e * 0.235
            c.ell(w * (ex - 0.05), h * 0.43, w * (ex + 0.05), h * 0.50, (255, 140, 170, 190))
        if flower:
            fx, fy = 0.5 - sx * 0.12, 0.10
            for k in range(5):
                a = k * 2 * math.pi / 5
                px_, py_ = w * fx + math.cos(a) * 5, h * fy + math.sin(a) * 5
                c.ell(px_ - 4, py_ - 4, px_ + 4, py_ + 4, (255, 170, 210))
            c.ell(w * fx - 3, h * fy - 3, w * fx + 3, h * fy + 3, (255, 224, 90))
        return c.finish()
    return f

def d_barn(w, h):
    c = Canvas(w, h)
    RED, DK, TRIM = (214, 70, 66), (150, 46, 58), (255, 248, 238)
    c.rect(w * 0.12, h * 0.42, w * 0.88, h, RED)                                   # walls
    c.rect(w * 0.12, h * 0.42, w * 0.20, h, DK)
    c.rect(w * 0.12, h * 0.42, w * 0.155, h, TRIM); c.rect(w * 0.845, h * 0.42, w * 0.88, h, TRIM)
    for i in range(1, 6):                                                          # board lines
        c.rect(w * 0.12, h * (0.42 + i * 0.10), w * 0.88, h * (0.42 + i * 0.10) + 1.2, DK)
    c.poly([(w * 0.02, h * 0.50), (w * 0.17, h * 0.22), (w * 0.34, h * 0.06), (w * 0.66, h * 0.06),
            (w * 0.83, h * 0.22), (w * 0.98, h * 0.50), (w * 0.88, h * 0.50), (w * 0.12, h * 0.50)], (122, 56, 78))
    c.poly([(w * 0.10, h * 0.46), (w * 0.20, h * 0.25), (w * 0.35, h * 0.10), (w * 0.65, h * 0.10),
            (w * 0.80, h * 0.25), (w * 0.90, h * 0.46)], (170, 70, 84))
    c.rect(w * 0.20, h * 0.255, w * 0.80, h * 0.285, (210, 110, 110))              # roof highlight
    c.rect(w * 0.40, h * 0.20, w * 0.60, h * 0.40, TRIM)                           # hay-loft door
    c.rect(w * 0.42, h * 0.22, w * 0.58, h * 0.38, (240, 200, 96))
    c.rect(w * 0.425, h * 0.30, w * 0.575, h * 0.38, (214, 168, 70))
    c.rect(w * 0.34, h * 0.62, w * 0.66, h, TRIM)                                  # big door
    c.rect(w * 0.36, h * 0.65, w * 0.64, h, (176, 52, 60))
    c.line([(w * 0.37, h * 0.66), (w * 0.63, h * 0.99)], TRIM, 3); c.line([(w * 0.63, h * 0.66), (w * 0.37, h * 0.99)], TRIM, 3)
    c.rect(w * 0.495, h * 0.65, w * 0.505, h, TRIM)
    return c.finish()

def d_windmill(w, h):
    c = Canvas(w, h)
    hx, hy = w * 0.5, h * 0.30
    c.poly([(w * 0.30, h), (w * 0.38, h * 0.36), (w * 0.62, h * 0.36), (w * 0.70, h)], (244, 238, 226))
    c.poly([(w * 0.58, h * 0.36), (w * 0.62, h * 0.36), (w * 0.70, h), (w * 0.60, h)], (206, 196, 190))
    c.rect(w * 0.44, h * 0.72, w * 0.56, h, (150, 96, 70), 2)                      # door
    c.rect(w * 0.45, h * 0.50, w * 0.55, h * 0.60, (130, 190, 230), 2)             # window
    c.poly([(w * 0.34, h * 0.38), (hx, h * 0.18), (w * 0.66, h * 0.38)], (214, 70, 66))
    c.ell(hx - 5, hy - 5, hx + 5, hy + 5, (214, 70, 66)); c.ell(hx - 2, hy - 2, hx + 2, hy + 2, (255, 214, 120))
    return c.finish()

def d_sails(w, h):
    """The windmill's four sails alone, hub at the centre of the sprite, so the
    road renderer can spin them (a rotozoom about the hub)."""
    c = Canvas(w, h)
    hx, hy = w * 0.5, h * 0.5
    for k in range(4):                                                             # four sails
        a = math.radians(28 + k * 90)
        ux, uy = math.cos(a), math.sin(a)
        nx, ny = -uy, ux
        L = w * 0.46
        c.poly([(hx + ux * 6 + nx * 1.5, hy + uy * 6 + ny * 1.5), (hx + ux * L + nx * 1.5, hy + uy * L + ny * 1.5),
                (hx + ux * L - nx * 7, hy + uy * L - ny * 7), (hx + ux * 12 - nx * 7, hy + uy * 12 - ny * 7)], (250, 244, 232))
        c.line([(hx + ux * 6, hy + uy * 6), (hx + ux * L, hy + uy * L)], (150, 96, 70), 2.6)
        for t in (0.35, 0.6, 0.85):
            c.line([(hx + ux * L * t, hy + uy * L * t), (hx + ux * L * t - nx * 7, hy + uy * L * t - ny * 7)], (200, 150, 110), 1.2)
    c.ell(hx - 5, hy - 5, hx + 5, hy + 5, (214, 70, 66)); c.ell(hx - 2, hy - 2, hx + 2, hy + 2, (255, 214, 120))
    return c.finish()

def d_haybale(w, h):
    c = Canvas(w, h)
    cx, cy, R = w / 2.0, h * 0.54, h * 0.44
    c.ell(cx - R * 1.02, cy + R * 0.55, cx + R * 1.02, cy + R * 1.02, (170, 130, 60, 140))   # base shade
    c.ell(cx - R, cy - R, cx + R, cy + R, (236, 200, 96))
    for rr, col in ((0.82, (210, 164, 70)), (0.60, (236, 200, 96)), (0.38, (210, 164, 70)), (0.18, (236, 200, 96))):
        c.ell(cx - R * rr, cy - R * rr, cx + R * rr, cy + R * rr, col)
    c.ell(cx - R * 0.78, cy - R * 0.9, cx - R * 0.2, cy - R * 0.5, (255, 232, 150))
    c.line([(cx - R * 0.9, cy + R * 0.1), (cx + R * 0.9, cy + R * 0.1)], (190, 70, 70), 2)   # ribbon
    return c.finish()

def d_fence(w, h):
    c = Canvas(w, h)
    WOOD, SH = (250, 244, 232), (214, 200, 190)
    for ry in (h * 0.30, h * 0.62):
        c.rect(0, ry, w, ry + h * 0.14, WOOD)
        c.rect(0, ry + h * 0.09, w, ry + h * 0.14, SH)
    for px in (w * 0.06, w * 0.40, w * 0.72):
        c.poly([(px, h * 0.06), (px + 8, h * 0.06), (px + 11, h * 0.18), (px + 4, h * 0.0), (px - 3, h * 0.18)], WOOD)
        c.rect(px - 2, h * 0.14, px + 10, h, WOOD)
        c.rect(px + 6, h * 0.14, px + 10, h, SH)
    return c.finish()

def d_sunflower(w, h):
    c = Canvas(w, h)
    cx, cy, R = w / 2.0, h * 0.30, w * 0.40
    c.line([(cx, h), (cx + 2, cy + 8)], (60, 150, 70), 5)
    c.poly([(cx + 1, h * 0.78), (w * 0.88, h * 0.62), (w * 0.80, h * 0.80)], (84, 180, 90))
    c.poly([(cx - 1, h * 0.66), (w * 0.10, h * 0.50), (w * 0.20, h * 0.68)], (84, 180, 90))
    for k in range(14):
        a = k * 2 * math.pi / 14
        px, py = cx + math.cos(a) * R * 0.78, cy + math.sin(a) * R * 0.78
        c.ell(px - 6, py - 6, px + 6, py + 6, (255, 214, 60) if k % 2 else (255, 232, 100))
    c.ell(cx - R * 0.58, cy - R * 0.58, cx + R * 0.58, cy + R * 0.58, (122, 74, 44))
    c.ell(cx - R * 0.42, cy - R * 0.42, cx + R * 0.42, cy + R * 0.42, (92, 54, 36))
    for ex in (-1, 1):                                                              # tiny face
        c.ell(cx + ex * 5 - 2.2, cy - 4 - 2.4, cx + ex * 5 + 2.2, cy - 4 + 2.4, (255, 255, 255))
    c.line([(cx - 4, cy + 4), (cx, cy + 7), (cx + 4, cy + 4)], (255, 220, 190), 1.4)
    return c.finish()

def d_balloon(w, h):
    c = Canvas(w, h)
    cx = w / 2.0
    c.line([(cx - 9, h * 0.62), (cx - 6, h * 0.86)], (110, 80, 60), 1.4); c.line([(cx + 9, h * 0.62), (cx + 6, h * 0.86)], (110, 80, 60), 1.4)
    c.poly([(w * 0.20, h * 0.44), (w * 0.80, h * 0.44), (w * 0.64, h * 0.66), (w * 0.36, h * 0.66)], (255, 140, 170))
    c.ell(w * 0.06, h * 0.02, w * 0.94, h * 0.62, (255, 140, 170))
    c.ell(w * 0.24, h * 0.02, w * 0.76, h * 0.62, (255, 246, 226))
    c.ell(w * 0.40, h * 0.02, w * 0.60, h * 0.62, (130, 210, 250))
    c.ell(w * 0.14, h * 0.08, w * 0.34, h * 0.28, (255, 230, 236))
    c.rect(cx - 8, h * 0.84, cx + 8, h * 0.98, (160, 110, 70), 2)
    return c.finish()

def d_sun_day(w, h):
    c = Canvas(w, h)
    cx, cy = w / 2.0, h / 2.0
    for r, col in ((0.50, (255, 250, 190, 80)), (0.42, (255, 240, 150, 120))):
        c.ell(cx - w * r, cy - h * r, cx + w * r, cy + h * r, col)
    for k in range(12):
        a = k * math.pi / 6
        ca, sa = math.cos(a), math.sin(a)
        na, nb = -sa, ca
        r0, r1 = w * 0.31, w * (0.43 if k % 2 == 0 else 0.38)
        for grow, col in ((2.0, INK + (255,)), (0.0, (255, 214, 70, 255))):
            c.poly([(cx + ca * r0 + na * (7 + grow), cy + sa * r0 + nb * (7 + grow)),
                    (cx + ca * (r1 + grow), cy + sa * (r1 + grow)),
                    (cx + ca * r0 - na * (7 + grow), cy + sa * r0 - nb * (7 + grow))], col)
    c.ell(cx - w * 0.27, cy - h * 0.27, cx + w * 0.27, cy + h * 0.27, INK + (255,))
    c.ell(cx - w * 0.245, cy - h * 0.245, cx + w * 0.245, cy + h * 0.245, (255, 204, 70))
    c.ell(cx - w * 0.20, cy - h * 0.20, cx + w * 0.20, cy + h * 0.20, (255, 232, 110))
    c.ell(cx - w * 0.13, cy - h * 0.17, cx + w * 0.07, cy - h * 0.02, (255, 250, 200))
    return c.finish()

BG_WIND_HUBS = []      # (x, y) of the horizon windmills' hubs on the BG_COUNTRY strip, for the spinning sails

def d_bg_country(w, h):
    """Anime countryside backdrop: pale far mountains, patchwork hills with
    tiny farms, windmills and cows, rolling near meadows with flowers."""
    import random
    r = random.Random(61)
    c = Canvas(w, h)
    ys = periodic_height(w, (2, 3, 5), h * 0.46, h * 0.10, 51)                      # far mountains
    c.poly([(x, ys[x]) for x in range(0, w, 4)] + [(w, ys[0]), (w, h), (0, h)], (170, 204, 238, 255))
    c.poly([(x, ys[x] + 4) for x in range(0, w, 4)] + [(w, ys[0] + 4), (w, h), (0, h)], (188, 216, 242, 255))
    mid = periodic_height(w, (3, 5, 8), h * 0.62, h * 0.07, 53)                      # patchwork hills
    top = [(x, mid[x]) for x in range(0, w, 4)] + [(w, mid[0])]
    c.poly([(x, y - 2) for x, y in top] + [(w, h), (0, h)], INK + (255,))
    c.poly(top + [(w, h), (0, h)], (168, 222, 140, 255))
    x = 10
    while x < w - 80:                                                               # field patches
        pw = r.randint(50, 110)
        col = r.choice([(240, 218, 120), (206, 232, 120), (146, 206, 120), (248, 184, 196), (232, 200, 96)])
        xs = [xx for xx in range(x, min(w - 1, x + pw), 4)]
        c.poly([(xx, mid[xx] + 5) for xx in xs] + [(xx, mid[xx] + 17) for xx in reversed(xs)], col)
        for j in range(1, 4):
            c.poly([(xx, mid[xx] + 5 + j * 3.6) for xx in xs] + [(xx, mid[xx] + 6.4 + j * 3.6) for xx in reversed(xs)], shade(col, 0.88))
        x += pw + r.randint(14, 60)
    del BG_WIND_HUBS[:]
    for bx, kind in ((150, 0), (330, 2), (520, 0), (700, 2), (880, 2)):             # tiny farms (kind 2 = windmill)
        by = mid[bx] + 3
        if kind == 0:
            c.rect(bx - 12, by - 15, bx + 12, by + 1, INK + (255,))
            c.rect(bx - 11, by - 14, bx + 11, by, (214, 70, 66))
            c.poly([(bx - 14, by - 13), (bx, by - 24), (bx + 14, by - 13)], INK + (255,))
            c.poly([(bx - 12, by - 14), (bx, by - 22), (bx + 12, by - 14)], (160, 56, 70))
            c.rect(bx - 3, by - 8, bx + 3, by, (255, 246, 232))
            c.rect(bx + 16, by - 21, bx + 23, by + 1, INK + (255,)); c.rect(bx + 17, by - 20, bx + 22, by, (214, 214, 226))
            c.ell(bx + 16, by - 25, bx + 24, by - 17, INK + (255,)); c.ell(bx + 17, by - 24, bx + 23, by - 18, (214, 70, 66))
        else:
            c.poly([(bx - 6, by + 1), (bx - 3, by - 24), (bx + 3, by - 24), (bx + 6, by + 1)], INK + (255,))
            c.poly([(bx - 4.5, by), (bx - 2, by - 23), (bx + 2, by - 23), (bx + 4.5, by)], (246, 240, 230))
            c.ell(bx - 2.2, by - 26.2, bx + 2.2, by - 21.8, INK + (255,)); c.ell(bx - 1.4, by - 25.4, bx + 1.4, by - 22.6, (214, 70, 66))
            BG_WIND_HUBS.append((bx, by - 24))                                       # sails are drawn live (Road.draw_background)
    for k in range(16):                                                              # tiny cows on the hills
        cx_ = r.randint(20, w - 20)
        cy_ = mid[cx_] + r.randint(6, 18)
        c.ell(cx_ - 4, cy_ - 2.4, cx_ + 4, cy_ + 2.4, INK + (255,))
        c.ell(cx_ - 3, cy_ - 1.6, cx_ + 3, cy_ + 1.6, (255, 250, 244))
        c.ell(cx_ - 1.6, cy_ - 1.4, cx_ + 0.2, cy_ + 0.4, (60, 50, 70))
    near = periodic_height(w, (4, 7, 13), h * 0.84, h * 0.06, 57)                    # near meadow
    top = [(x, near[x]) for x in range(0, w, 4)] + [(w, near[0])]
    c.poly([(x, y - 2) for x, y in top] + [(w, h), (0, h)], INK + (255,))
    c.poly(top + [(w, h), (0, h)], (112, 204, 100, 255))
    for k in range(26):                                                              # round trees on it
        tx = r.randint(14, w - 14)
        ty = near[tx] + 1
        rr = r.uniform(6, 10)
        pink = r.random() < 0.25
        c.rect(tx - 1.2, ty - rr * 0.6, tx + 1.2, ty + 2, INK + (255,))
        c.ell(tx - rr - 1.5, ty - rr * 2.1 - 1.5, tx + rr + 1.5, ty - rr * 0.1 + 1.5, INK + (255,))
        c.ell(tx - rr, ty - rr * 2.1, tx + rr, ty - rr * 0.1, (255, 170, 200) if pink else (70, 168, 84))
        c.ell(tx - rr * 0.6, ty - rr * 1.9, tx + rr * 0.1, ty - rr * 1.2, (255, 214, 230) if pink else (130, 214, 120))
    for k in range(70):                                                              # wildflowers
        fx = r.randint(4, w - 4)
        fy = near[fx] + r.randint(4, 12)
        c.ell(fx - 1.4, fy - 1.4, fx + 1.4, fy + 1.4, r.choice([(255, 240, 120), (255, 182, 214), (255, 255, 255)]))
    return c.finish()

# ----------------------------------------------------------------------------
# STAR FRONT (space battle): a deep-space backdrop with a distant fleet line,
# capital ships, beams and explosion frames for the staged battle drawn over it
# (Road.draw_battle), fighters for the drifting layer, a shattered moon, and
# wreckage / mines for the roadside.
# ----------------------------------------------------------------------------
def _star4(c, x, y, r, col, thin=0.18):
    """four-point anime sparkle"""
    c.poly([(x - r, y), (x - r * thin, y - r * thin), (x, y - r), (x + r * thin, y - r * thin),
            (x + r, y), (x + r * thin, y + r * thin), (x, y + r), (x - r * thin, y + r * thin)], col)

def _ship_sil(c, x, y, L, face, col, lit):
    """tiny capital-ship silhouette for the far fleet line (face +1 = bow right)"""
    f = face
    hh = L * 0.16
    c.poly([(x - f * L * 0.5, y - hh), (x + f * L * 0.25, y - hh), (x + f * L * 0.5, y + hh * 0.2),
            (x + f * L * 0.2, y + hh), (x - f * L * 0.5, y + hh)], col)
    c.rect(x - f * L * 0.12 - 1.5, y - hh - 4, x - f * L * 0.12 + 1.5, y - hh, col)       # bridge
    for k in range(3):
        xx = x - f * L * (0.3 - k * 0.18)
        c.rect(xx, y - 0.6, xx + 1.2, y + 0.6, lit)
    c.ell(x - f * L * 0.5 - 1.6, y - 1.6, x - f * L * 0.5 + 1.6, y + 1.6, (120, 230, 255, 255))   # engine

def d_bg_front(w, h):
    """Anime deep-space backdrop: banded nebula, stars, a distant fleet line with glints,
    a ring station, and a dark debris field along the horizon."""
    import random
    r = random.Random(71)
    c = Canvas(w, h)
    # nebula bands: flat, hard-edged ribbons (posterised later by the strip itself)
    bands = (((170, 50, 170, 165), 0.16, 10, 90.0), ((255, 128, 80, 150), 0.34, 6, 70.0),
             ((70, 170, 240, 150), 0.48, 9, 110.0), ((230, 80, 180, 130), 0.62, 5, 55.0))
    for k, (col, yc, th, per) in enumerate(bands):
        ph = r.uniform(0, 6.28)
        top = [(x, h * yc + 6 * math.sin(2 * math.pi * x * 3 / w + ph) + 3 * math.sin(2 * math.pi * x * 7 / w + k)) for x in range(0, w + 8, 8)]
        bot = [(x, y + th + 4 * math.sin(2 * math.pi * x * 5 / w + ph * 1.7)) for x, y in reversed(top)]
        c.poly(top + bot, col)
    for i in range(110):
        x, y = r.random() * w, r.random() * h * 0.7
        s = r.choice([0.8, 1.0, 1.0, 1.4])
        c.ell(x, y, x + s, y + s, (255, 255, 255, r.randint(140, 255)))
    for i in range(10):
        _star4(c, r.random() * w, r.uniform(4, h * 0.5), r.uniform(2.5, 4.5), (255, 255, 255, 230))
    # the ring station (wraps nowhere: x 690)
    sx, sy = 690, 44
    for (rr, col, wd) in ((30, (40, 26, 70, 255), 6), (30, (110, 96, 170, 255), 3)):
        c.d.ellipse([(sx - rr) * SS, (sy - rr * 0.42) * SS, (sx + rr) * SS, (sy + rr * 0.42) * SS], outline=col, width=int(wd * SS))
    c.rect(sx - 3, sy - 22, sx + 3, sy + 22, (40, 26, 70, 255))
    c.rect(sx - 1.5, sy - 20, sx + 1.5, sy + 20, (110, 96, 170, 255))
    for k in range(6):
        a = k * math.pi / 3
        c.ell(sx + 30 * math.cos(a) - 1, sy + 12.6 * math.sin(a) - 1, sx + 30 * math.cos(a) + 1, sy + 12.6 * math.sin(a) + 1, (255, 230, 120, 255))
    # the far fleet line: allies (bow right) on one side, the enemy (bow left) on the other
    for i in range(26):
        x = (i + 0.5) * w / 26 + r.uniform(-12, 12)
        face = 1 if (x % w) < w * 0.5 else -1
        L = r.uniform(14, 30)
        y = h * r.uniform(0.60, 0.76)
        col = (52, 36, 96, 255) if face > 0 else (78, 30, 64, 255)
        lit = (255, 236, 150, 255) if face > 0 else (140, 255, 170, 255)
        _ship_sil(c, x, y, L, face, col, lit)
    for i in range(7):                                           # distant hits on the line
        x = r.random() * w; y = h * r.uniform(0.58, 0.74)
        c.ell(x - 4, y - 4, x + 4, y + 4, (255, 150, 60, 200))
        _star4(c, x, y, 7, (255, 250, 220, 255))
    # debris field on the horizon
    ys = periodic_height(w, (5, 11, 19), h * 0.88, h * 0.05, 73)
    c.poly([(x, ys[x]) for x in range(0, w, 4)] + [(w, ys[0]), (w, h), (0, h)], (26, 16, 48, 255))
    for i in range(40):
        x = r.random() * w; y = ys[int(x) % w] - r.uniform(0, 5); s = r.uniform(2, 5)
        c.poly([(x - s, y), (x - s * 0.3, y - s * 0.8), (x + s, y - s * 0.3), (x + s * 0.4, y + s * 0.5)], (40, 28, 70, 255))
    return c.finish()

def d_cruiser(w, h):
    """allied battlecruiser, side view, bow to the right"""
    c = Canvas(w, h)
    my = h * 0.56
    hull = (226, 232, 246); dark = (150, 162, 196); blue = (52, 102, 214); red = (224, 46, 62)
    c.poly([(10, my - 9), (w * 0.62, my - 11), (w - 4, my - 2), (w * 0.70, my + 9), (14, my + 11), (4, my)], hull)
    c.poly([(14, my + 2), (w * 0.70, my + 2), (w * 0.86, my + 3), (w * 0.70, my + 9), (14, my + 11)], dark)
    c.poly([(w * 0.22, my - 1.5), (w * 0.86, my - 1.5), (w * 0.92, my + 1.2), (w * 0.22, my + 1.2)], blue)
    c.poly([(w * 0.30, my - 10), (w * 0.38, my - 22), (w * 0.50, my - 22), (w * 0.54, my - 11)], hull)        # bridge
    c.rect(w * 0.40, my - 19, w * 0.49, my - 16, (90, 220, 255))
    c.rect(w * 0.44, my - 28, w * 0.45, my - 22, dark)
    for gx in (0.58, 0.68):                                                                                   # main turrets
        c.rect(w * gx - 5, my - 15, w * gx + 5, my - 10, dark, 1.5)
        c.rect(w * gx, my - 14, w * gx + 16, my - 12.4, hull)
    c.poly([(w - 4, my - 2), (w - 18, my - 4), (w - 18, my + 1)], red)
    for ey in (-6, 2):                                                                                        # engines
        c.rect(2, my + ey - 1, 12, my + ey + 5, dark, 1)
        c.ell(-3, my + ey - 1, 5, my + ey + 5, (120, 236, 255))
    c.poly([(16, my - 9), (34, my - 9), (24, my - 18), (18, my - 18)], red)                                    # tail fin
    return c.finish()

def d_dread(w, h):
    """enemy dreadnought, side view, bow to the left: dark, spiked, green-lit"""
    c = Canvas(w, h)
    my = h * 0.52
    hull = (92, 30, 62); dark = (54, 18, 44); edge = (160, 52, 92); glow = (110, 255, 160)
    c.poly([(4, my), (w * 0.25, my - 12), (w * 0.62, my - 14), (w - 6, my - 8), (w - 2, my + 6),
            (w * 0.60, my + 15), (w * 0.22, my + 10)], hull)
    c.poly([(4, my), (w * 0.22, my + 10), (w * 0.60, my + 15), (w - 2, my + 6), (w * 0.5, my + 4)], dark)
    c.poly([(w * 0.30, my - 12), (w * 0.40, my - 26), (w * 0.46, my - 13)], edge)                            # spikes
    c.poly([(w * 0.55, my - 13), (w * 0.70, my - 24), (w * 0.68, my - 11)], edge)
    c.poly([(w * 0.42, my + 12), (w * 0.52, my + h * 0.46), (w * 0.58, my + 14)], edge)
    c.poly([(4, my), (w * 0.14, my - 4), (w * 0.14, my + 4)], edge)                                           # ram
    for k in range(5):
        x = w * (0.28 + k * 0.1)
        c.rect(x, my - 3, x + 6, my - 1.5, glow)
    c.ell(w * 0.16, my - 4, w * 0.22, my + 1, glow)                                                          # the eye
    c.ell(w * 0.175, my - 3, w * 0.195, my, (240, 255, 240))
    for ey in (-6, 3):
        c.ell(w - 8, my + ey - 1, w + 2, my + ey + 5, (255, 90, 70))
    return c.finish()

def d_beam(core, glow):
    def f(w, h):
        c = Canvas(w, h)
        cy = h / 2.0
        c.poly([(0, cy - 1), (6, cy - h * 0.48), (w, cy - h * 0.40), (w, cy + h * 0.40), (6, cy + h * 0.48), (0, cy + 1)], glow + (150,))
        c.poly([(0, cy), (8, cy - h * 0.26), (w, cy - h * 0.22), (w, cy + h * 0.22), (8, cy + h * 0.26)], glow + (255,))
        c.poly([(2, cy), (10, cy - h * 0.12), (w, cy - h * 0.10), (w, cy + h * 0.10), (10, cy + h * 0.12)], core + (255,))
        return c.finish()
    return f

def d_expl(phase):
    """anime explosion, four frames: flash, bloom, fireball + shock ring, smoke and debris"""
    def f(w, h):
        import random
        r = random.Random(40 + phase)
        c = Canvas(w, h)
        cx, cy = w / 2.0, h / 2.0
        if phase == 0:
            c.ell(cx - 12, cy - 12, cx + 12, cy + 12, (255, 220, 120, 140))
            for k in range(8):
                a = k * math.pi / 4 + 0.2
                L = 30 if k % 2 == 0 else 18
                c.poly([(cx + math.cos(a) * L, cy + math.sin(a) * L), (cx + math.cos(a + 0.5) * 4, cy + math.sin(a + 0.5) * 4),
                        (cx + math.cos(a - 0.5) * 4, cy + math.sin(a - 0.5) * 4)], (255, 255, 230, 255))
            c.ell(cx - 7, cy - 7, cx + 7, cy + 7, (255, 255, 255, 255))
        elif phase == 1:
            for k in range(7):
                a = k * 2 * math.pi / 7 + r.uniform(-0.2, 0.2)
                L = r.uniform(24, 31)
                c.poly([(cx + math.cos(a) * L, cy + math.sin(a) * L), (cx + math.cos(a + 0.42) * 12, cy + math.sin(a + 0.42) * 12),
                        (cx + math.cos(a - 0.42) * 12, cy + math.sin(a - 0.42) * 12)], (255, 150, 50, 255))
            c.ell(cx - 19, cy - 19, cx + 19, cy + 19, (255, 196, 60, 255))
            c.ell(cx - 13, cy - 14, cx + 12, cy + 11, (255, 250, 190, 255))
            c.ell(cx - 7, cy - 8, cx + 6, cy + 5, (255, 255, 255, 255))
        elif phase == 2:
            c.d.ellipse([(cx - 30) * SS, (cy - 30) * SS, (cx + 30) * SS, (cy + 30) * SS], outline=(255, 255, 255, 220), width=int(2 * SS))
            for k in range(9):
                a = r.uniform(0, 6.28); d = r.uniform(10, 16); rr = r.uniform(8, 12)
                x, y = cx + math.cos(a) * d, cy + math.sin(a) * d
                c.ell(x - rr, y - rr, x + rr, y + rr, (230, 80, 40, 255))
            c.ell(cx - 18, cy - 18, cx + 18, cy + 18, (255, 140, 40, 255))
            c.ell(cx - 11, cy - 12, cx + 10, cy + 8, (255, 220, 90, 255))
            c.ell(cx - 5, cy - 6, cx + 4, cy + 2, (255, 255, 230, 255))
            for k in range(6):
                a = r.uniform(0, 6.28); d = r.uniform(22, 28)
                x, y = cx + math.cos(a) * d, cy + math.sin(a) * d
                c.rect(x - 1.5, y - 1.5, x + 1.5, y + 1.5, (255, 230, 160, 255))
        else:
            c.d.ellipse([(cx - 31) * SS, (cy - 31) * SS, (cx + 31) * SS, (cy + 31) * SS], outline=(255, 210, 170, 110), width=int(1 * SS))
            for k in range(8):
                a = k * 2 * math.pi / 8 + r.uniform(-0.3, 0.3); d = r.uniform(12, 18); rr = r.uniform(7, 10)
                x, y = cx + math.cos(a) * d, cy + math.sin(a) * d
                c.ell(x - rr - 1.5, y - rr - 1.5, x + rr + 1.5, y + rr + 1.5, (255, 120, 50, 255))
                c.ell(x - rr, y - rr, x + rr, y + rr, (86, 70, 104, 255))
                c.ell(x - rr * 0.6, y - rr * 0.8, x + rr * 0.3, y - rr * 0.1, (120, 104, 140, 255))
            for k in range(8):
                a = r.uniform(0, 6.28); d = r.uniform(24, 30)
                x, y = cx + math.cos(a) * d, cy + math.sin(a) * d
                c.poly([(x - 2, y), (x, y - 2.5), (x + 2.5, y + 1), (x, y + 2)], (200, 190, 220, 255))
        return c.finish()
    return f

def d_fighter(enemy, fire):
    """dogfighter, bow to the LEFT (the drifters fly leftward); fire = laser bolts ahead of the nose"""
    def f(w, h):
        c = Canvas(w, h)
        cy = h * 0.5
        x0 = 20                                   # nose (room for the bolts ahead of it)
        if not enemy:
            body = (240, 242, 250); acc = (226, 46, 62); wing = (60, 110, 220); can = (90, 220, 255); fl = (120, 236, 255)
        else:
            body = (176, 64, 116); acc = (255, 110, 160); wing = (124, 40, 92); can = (120, 255, 170); fl = (255, 90, 70)
        c.poly([(w - 4, cy - 2), (w + 4, cy - 4), (w + 4, cy + 4), (w - 4, cy + 2)], fl + (255,))          # exhaust (clipped)
        c.poly([(x0 + 14, cy), (w - 10, cy - 10 if not enemy else cy - 11), (w - 4, cy - 8), (w - 8, cy)], wing)    # top wing
        c.poly([(x0 + 14, cy + 1), (w - 8, cy + 10), (w - 3, cy + 9), (w - 10, cy + 1)], shade(wing, 0.8))
        c.poly([(x0, cy + 1), (x0 + 12, cy - 3), (w - 5, cy - 3.5), (w - 3, cy + 2.5), (x0 + 12, cy + 4)], body)
        c.poly([(x0 + 10, cy - 3), (x0 + 16, cy - 7), (x0 + 22, cy - 3.5)], can)
        c.rect(x0 + 18, cy + 0.5, w - 8, cy + 1.8, acc)
        if fire:
            for (yy, xx) in ((cy - 2.5, 4), (cy + 2.5, 0)):
                c.rect(xx, yy - 0.9, xx + 12, yy + 0.9, (255, 255, 200, 255))
                c.ell(xx - 1, yy - 1.6, xx + 2.5, yy + 1.6, (255, 255, 255, 255))
            _star4(c, x0 + 1, cy + 1, 5, (255, 250, 200, 255))
        return c.finish()
    return f

def d_moon_broken(w, h):
    """a shattered moon: a bite blown out of it, a molten crack, fragments drifting off"""
    import random
    r = random.Random(77)
    c = Canvas(w, h)
    cx, cy, R = w * 0.40, h * 0.52, 33
    c.ell(cx - R - 6, cy - R - 6, cx + R + 6, cy + R + 6, (200, 180, 255, 60))
    c.ell(cx - R - 2, cy - R - 2, cx + R + 2, cy + R + 2, INK + (255,))
    c.ell(cx - R, cy - R, cx + R, cy + R, (196, 188, 222))
    c.ell(cx - R, cy - R * 0.2, cx + R * 0.6, cy + R, (150, 140, 186))
    for (x, y, rr) in ((-12, -14, 6), (6, 8, 8), (-16, 12, 5), (10, -18, 4)):
        c.ell(cx + x - rr, cy + y - rr, cx + x + rr, cy + y + rr, (130, 120, 170))
    # the bite: an inked jagged notch on the upper right, glowing inside
    bite = [(cx + R * 0.95, cy - R * 0.70), (cx + R * 0.30, cy - R * 0.45), (cx + R * 0.48, cy - R * 0.05),
            (cx + R * 0.10, cy + R * 0.20), (cx + R * 0.70, cy + R * 0.42), (cx + R * 1.2, cy + R * 0.2), (cx + R * 1.2, cy - R * 0.9)]
    c.poly(bite, (0, 0, 0, 0))
    c.line(bite[:5], INK + (255,), 2.4)
    c.line([(cx + R * 0.30, cy - R * 0.45), (cx + R * 0.48, cy - R * 0.05), (cx + R * 0.10, cy + R * 0.20), (cx + R * 0.70, cy + R * 0.42)], (255, 140, 60, 255), 3)
    c.line([(cx + R * 0.10, cy + R * 0.20), (cx - R * 0.3, cy + R * 0.35)], (255, 120, 50, 255), 1.6)
    # fragments drifting away to the upper right
    for (x, y, s) in ((0.82, 0.30, 7), (0.92, 0.55, 5), (0.74, 0.12, 4), (0.96, 0.20, 3), (0.86, 0.78, 3)):
        px, py = w * x, h * y
        pts = [(px + math.cos(a) * s * r.uniform(0.7, 1.1), py + math.sin(a) * s * r.uniform(0.7, 1.1)) for a in [k * 2 * math.pi / 6 for k in range(6)]]
        c.poly([(qx + 1.2, qy + 1.2) for qx, qy in pts], INK + (255,))
        c.poly(pts, (176, 166, 206))
        c.ell(px - 1.2, py + s * 0.2 - 1, px + 1.2, py + s * 0.2 + 1, (255, 150, 70))
    return c.finish()

def d_wreck(w, h):
    """a drifting chunk of broken hull: plating, exposed ribs, fires"""
    c = Canvas(w, h)
    hull = (200, 206, 226); dark = (110, 116, 150); rib = (70, 72, 104)
    body = [(6, h * 0.42), (w * 0.55, h * 0.30), (w * 0.62, h * 0.18), (w * 0.70, h * 0.38), (w * 0.80, h * 0.26),
            (w * 0.86, h * 0.52), (w * 0.78, h * 0.62), (w * 0.84, h * 0.80), (w * 0.50, h * 0.78), (10, h * 0.68)]
    c.poly(body, hull)
    c.poly([(10, h * 0.58), (w * 0.84, h * 0.66), (w * 0.84, h * 0.80), (w * 0.50, h * 0.78), (10, h * 0.68)], dark)
    c.rect(18, h * 0.47, w * 0.52, h * 0.51, (52, 102, 214))
    for k in range(5):                                                   # ribs sticking out of the break
        x = w * (0.66 + k * 0.06)
        c.line([(x, h * 0.40), (x + 6, h * (0.18 + 0.1 * (k % 2)))], rib, 2.2)
    for (x, y, s) in ((0.72, 0.45, 9), (0.40, 0.33, 6)):                 # fires
        px, py = w * x, h * y
        c.poly([(px - s, py + s * 0.4), (px - s * 0.3, py - s * 1.4), (px + s * 0.1, py - s * 0.4), (px + s * 0.5, py - s * 1.7), (px + s, py + s * 0.4)], (255, 120, 40))
        c.poly([(px - s * 0.5, py + s * 0.3), (px, py - s * 0.8), (px + s * 0.5, py + s * 0.3)], (255, 230, 120))
    for k in range(4):
        x = 20 + k * 14
        c.rect(x, h * 0.36, x + 4, h * 0.39, (255, 236, 150))
    return c.finish()

def d_mine(w, h):
    """space mine: spiked sphere, red light"""
    c = Canvas(w, h)
    cx, cy, R = w / 2.0, h * 0.46, w * 0.27
    for k in range(8):
        a = k * math.pi / 4
        c.poly([(cx + math.cos(a) * R * 1.75, cy + math.sin(a) * R * 1.75), (cx + math.cos(a + 0.3) * R * 0.9, cy + math.sin(a + 0.3) * R * 0.9),
                (cx + math.cos(a - 0.3) * R * 0.9, cy + math.sin(a - 0.3) * R * 0.9)], (120, 110, 140))
    c.ell(cx - R, cy - R, cx + R, cy + R, (80, 60, 92))
    c.ell(cx - R * 0.8, cy - R * 0.85, cx + R * 0.2, cy - R * 0.1, (120, 96, 136))
    c.rect(cx - R, cy - 1.5, cx + R, cy + 1.5, (200, 170, 60))
    c.ell(cx - 5, cy - 5, cx + 5, cy + 5, (255, 60, 60))
    c.ell(cx - 2.5, cy - 3.5, cx + 0.5, cy - 0.5, (255, 220, 220))
    return c.finish()

# ----------------------------------------------------------------------------
# Item table:  name, w, h, hot_x, hot_y (region-relative), draw function
# hot_* may be fractions of w/h (floats <= 1.0 with a trailing 'f') -- here we
# give explicit pixel values through lambdas for clarity.
# ----------------------------------------------------------------------------
CAR_W, CAR_H = 96, 60
ITEMS = [
    # name,            w,    h,   hotx,        hoty,        fn
    ("SOLID",          8,    8,   4,           4,           d_solid),
    ("SHADOW",         96,   20,  48,          10,          d_shadow),
    ("FLAME0",         28,   30,  14,          0,           d_flame(0)),
    ("FLAME1",         28,   30,  14,          0,           d_flame(1)),
    ("CAR_PLAYER",     CAR_W, CAR_H, 48,       CAR_H - 6,   anime(d_car((226, 40, 52), (255, 220, 60), (36, 56, 96)), 2, 5)),
    ("CAR_RIVAL",      CAR_W, CAR_H, 48,       CAR_H - 6,   anime(d_car((236, 236, 242), (70, 70, 84), (30, 40, 70), (150, 150, 165)), 2, 5)),
    ("BANNER",         512,  40,  256,         40,          d_banner),
    # roadside props (hot-spot = bottom centre)
    ("PINE",           80,   128, 40,          126,         anime(d_pine, 2, 5)),
    ("BUSHTREE",       96,   112, 48,          110,         anime(d_bush_tree, 2, 5)),
    ("PALM",           96,   144, 48,          142,         anime(d_palm, 2, 5)),
    ("CACTUS",         56,   112, 28,          110,         anime(d_cactus, 2, 6)),
    ("ROCK",           96,   64,  48,          62,          anime(d_rock, 2, 5)),
    ("MESA",           96,   144, 48,          142,         anime(d_mesa, 2, 6)),
    ("PYLON",          48,   160, 24,          158,         anime(d_pylon, 2, 6)),
    ("TOWER",          96,   192, 48,          190,         anime(d_tower, 2, 6)),
    ("LAMP",           40,   128, 12,          126,         anime(d_lamp, 1, 6)),
    ("CRYSTAL",        64,   128, 32,          126,         anime(d_crystal, 2, 6)),
    ("FLOATROCK",      96,   96,  48,          60,          anime(d_float_rock, 2, 6)),
    ("CHEVRON_L",      64,   72,  32,          70,          d_chevron(-1)),
    ("CHEVRON_R",      64,   72,  32,          70,          d_chevron(1)),
    ("BILLBOARD",      160,  96,  80,          94,          anime(d_billboard, 2, 6)),
    # big text
    ("LOGO",           640,  110, 320,         55,          d_logo),
    ("BIG_3",          96,   110, 48,          55,          d_text("3", 96, (255, 90, 70))),
    ("BIG_2",          96,   110, 48,          55,          d_text("2", 96, (255, 190, 60))),
    ("BIG_1",          96,   110, 48,          55,          d_text("1", 96, (120, 255, 120))),
    ("BIG_GO",         220,  110, 110,         55,          d_text("GO!", 96, (255, 255, 120))),
    ("BAR_SPEED",      64,   8,   0,           0,           d_bar((60, 200, 255), (255, 80, 60))),
    ("BAR_BOOST",      64,   8,   0,           0,           d_bar((255, 190, 40), (255, 250, 150))),
    ("ROAD_0_0",      448,  8,   224,         4,           d_roadstrip(0, 0)),
    ("ROAD_0_1",      448,  8,   224,         4,           d_roadstrip(0, 1)),
    ("ROAD_1_0",      448,  8,   224,         4,           d_roadstrip(1, 0)),
    ("ROAD_1_1",      448,  8,   224,         4,           d_roadstrip(1, 1)),
    ("ROAD_2_0",      448,  8,   224,         4,           d_roadstrip(2, 0)),
    ("ROAD_2_1",      448,  8,   224,         4,           d_roadstrip(2, 1)),
    ("ROAD_3_0",      448,  8,   224,         4,           d_roadstrip(3, 0)),
    ("ROAD_3_1",      448,  8,   224,         4,           d_roadstrip(3, 1)),
    ("ROAD_4_0",      448,  8,   224,         4,           d_roadstrip(4, 0)),
    ("ROAD_4_1",      448,  8,   224,         4,           d_roadstrip(4, 1)),
    ("ROAD_5_0",      448,  8,   224,         4,           d_roadstrip(5, 0)),
    ("ROAD_5_1",      448,  8,   224,         4,           d_roadstrip(5, 1)),
    ("ROAD_6_0",      448,  8,   224,         4,           d_roadstrip(6, 0)),
    ("ROAD_6_1",      448,  8,   224,         4,           d_roadstrip(6, 1)),
    ("SAKURA",        96,   128, 48,          126,         anime(d_sakura, 2, 5)),
    ("CORAL",         80,   96,  40,          94,          anime(d_coral, 2, 5)),
    ("KELP",          48,   128, 24,          126,         anime(d_kelp, 2, 5)),
    ("JELLY",         56,   112, 28,          110,         anime(d_jelly, 2, 5)),
    ("ASTEROID",      96,   72,  48,          60,          anime(d_asteroid, 2, 5)),
    ("WARN",         56,   88,  28,          86,          anime(d_warn, 2, 6)),
    ("BEACON",        40,   112, 20,          110,         anime(d_beacon, 2, 5)),
    ("EMO_EXCL",      44,   56,  22,          56,          lambda w, h: toon(d_emo_excl(w, h), 2, 0)),
    ("EMO_STAR",      56,   56,  28,          28,          lambda w, h: toon(d_emo_star(w, h), 2, 0)),
    ("EMO_DROP",      40,   52,  20,          52,          lambda w, h: toon(d_emo_drop(w, h), 2, 0)),
    # MOO MEADOWS
    ("COW_A",         96,   96,  48,          94,          anime(d_cow((52, 44, 60), 1, False, False), 2, 5)),
    ("COW_B",         96,   96,  48,          94,          anime(d_cow((176, 112, 72), -1, True, True), 2, 5)),
    ("BARN",          128,  112, 64,          110,         anime(d_barn, 2, 5)),
    ("WINDMILL",      96,   144, 48,          142,         anime(d_windmill, 2, 5)),
    ("HAYBALE",       64,   56,  32,          54,          anime(d_haybale, 2, 5)),
    ("FENCE",         96,   48,  48,          46,          anime(d_fence, 2, 6)),
    ("SUNFLOWER",     56,   96,  28,          94,          anime(d_sunflower, 2, 5)),
    ("SAILS",         96,   96,  48,          48,          anime(d_sails, 2, 5)),
]
# Regions added after this point are placed into the free space the packer leaves, so every
# region above keeps its id AND its place on the sheet (append new items below, never above).
ITEMS_FIXED = len(ITEMS)
ITEMS += [
    # STAR FRONT: backdrop strip (drawn through a scratch window on this sheet, see
    # Road.draw_background), the staged battle (Road.draw_battle), roadside wreckage.
    ("BG_FRONT",      1024, 96,  0,           96,          d_bg_front),
    ("CRUISER",       160,  48,  80,          27,          lambda w, h: toon(d_cruiser(w, h), 2, 5)),
    ("DREAD",         176,  56,  88,          29,          lambda w, h: toon(d_dread(w, h), 2, 5)),
    ("BEAM_A",        96,   12,  0,           6,           d_beam((255, 255, 255), (90, 220, 255))),
    ("BEAM_E",        96,   12,  0,           6,           d_beam((255, 255, 240), (120, 255, 150))),
    ("EXPL0",         64,   64,  32,          32,          d_expl(0)),
    ("EXPL1",         64,   64,  32,          32,          d_expl(1)),
    ("EXPL2",         64,   64,  32,          32,          d_expl(2)),
    ("EXPL3",         64,   64,  32,          32,          d_expl(3)),
    ("WRECK",         112,  72,  56,          60,          anime(d_wreck, 2, 5)),
    ("MINE",          56,   56,  28,          50,          anime(d_mine, 2, 5)),
    # MOO MEADOWS: the 'cow crossing' warning sign
    ("COWSIGN",       56,   88,  28,          86,          anime(d_cowsign, 2, 6)),
]

# Second sheet (assets/V32Racer_bg.png): everything drawn only by the
# background pass -- backdrops, sun / planet and the drifting sprites.  Region
# ids start at 100 so they never collide with the main sheet's.
ITEMS2 = [
    ("SUN",            160,  160, 80,          80,          d_sun),
    ("PLANET",         256,  256, 128,         128,         d_planet),
    ("CLOUD_A",        128,  56,  64,          28,          d_cloud_a),
    ("CLOUD_B",        176,  26,  88,          13,          d_cloud_b),
    ("FISH",           96,   44,  48,          22,          lambda w, h: ImageOps.mirror(toon(d_fish_school(w, h), 1, 5))),
    ("RAY",            128,  48,  64,          24,          anime(d_ray, 2, 5)),
    ("SAT",            64,   40,  32,          20,          anime(d_sat, 1, 5)),
    ("COMET",          96,   24,  16,          12,          lambda w, h: ImageOps.mirror(d_comet(w, h))),
    ("BLIMP",          176,  64,  88,          32,          anime(d_blimp, 2, 5)),
    ("DRONE",          56,   32,  28,          16,          anime(d_drone, 1, 5)),
    ("ISLE",           144,  80,  72,          40,          anime(d_isle, 2, 5)),
    ("BG_HILLS",       1024, 96,  0,           96,          d_hills),
    ("BG_MESAS",       1024, 96,  0,           96,          d_mesas),
    ("BG_CITY",        1024, 96,  0,           96,          d_city),
    ("BG_SPACE",       1024, 96,  0,           96,          d_space),
    ("BG_REEF",        1024, 96,  0,           96,          d_bg_reef),
    ("BG_NEBULA",      1024, 96,  0,           96,          d_bg_nebula),
    ("SUN_DAY",        160,  160, 80,          80,          d_sun_day),
    ("BALLOON",        56,   72,  28,          36,          anime(d_balloon, 2, 5)),
    ("BG_COUNTRY",     1024, 96,  0,           96,          d_bg_country),
]
ITEMS2_FIXED = len(ITEMS2)          # (as ITEMS_FIXED: later regions go into the free space)
ITEMS2 += [
    # STAR FRONT: the shattered moon (sun slot) and the dogfighters (drifters; FIGHTER_A0/A1
    # are swapped on a frame counter so the allied fighters fire)
    ("MOON_BROKEN",   112,  80,  45,          42,          d_moon_broken),
    ("FIGHTER_A0",    64,   24,  40,          12,          lambda w, h: toon(d_fighter(False, False)(w, h), 1, 5)),
    ("FIGHTER_A1",    64,   24,  40,          12,          lambda w, h: toon(d_fighter(False, True)(w, h), 1, 5)),
    ("FIGHTER_E",     64,   24,  40,          12,          lambda w, h: toon(d_fighter(True, False)(w, h), 1, 5)),
]
REGION2_BASE = 100

# Props: (REGION name, world width in road units).  Index in this list + 1 is
# the PROP id used by the track (0 means "nothing").  hit = 0 -> no collision.
PROPS = [
    ("PINE", 520, 0.0), ("BUSHTREE", 600, 0.0), ("PALM", 560, 0.0),
    ("CACTUS", 340, 0.0), ("ROCK", 560, 0.0), ("MESA", 1500, 0.0),
    ("PYLON", 300, 0.0), ("TOWER", 1100, 0.0), ("LAMP", 260, 0.0),
    ("CRYSTAL", 520, 0.0), ("FLOATROCK", 800, 0.0), ("SAKURA", 600, 0.0),
    ("CORAL", 520, 0.0), ("KELP", 360, 0.0), ("JELLY", 420, 0.0), ("ASTEROID", 700, 0.0), ("BEACON", 300, 0.0), ("WARN", 380, 0.0),
    ("CHEVRON_L", 520, 0.0), ("CHEVRON_R", 520, 0.0), ("BILLBOARD", 1100, 0.0),
    ("COW_A", 480, 0.0), ("COW_B", 480, 0.0), ("COW_B", 320, 0.0, "CALF"), ("BARN", 900, 0.0),
    ("WINDMILL", 520, 0.0), ("HAYBALE", 340, 0.0), ("FENCE", 640, 0.0), ("SUNFLOWER", 300, 0.0),
    ("WRECK", 900, 0.0), ("MINE", 340, 0.0), ("COWSIGN", 380, 0.0),
]

def pack(items):
    """Shelf packer: returns {name: (x, y)} and the used height."""
    order = sorted(range(len(items)), key=lambda i: (-items[i][2], -items[i][1]))
    pos = {}
    x = y = shelf_h = 0
    for i in order:
        name, w, h = items[i][0], items[i][1], items[i][2]
        if x + w + PAD > SHEET_W:
            x = 0; y += shelf_h + PAD; shelf_h = 0
        pos[name] = (x, y)
        x += w + PAD; shelf_h = max(shelf_h, h)
    return pos, y + shelf_h

def pack_skyline(items):
    """Bottom-left skyline packer: each region goes where it sits lowest (leftmost
    on a tie), so small sprites fill the gaps beside the big ones."""
    sky = [0] * SHEET_W
    wide = [i for i in range(len(items)) if items[i][1] >= SHEET_W]      # full-width strips go underneath
    order = sorted([i for i in range(len(items)) if i not in wide], key=lambda i: (-items[i][2], -items[i][1], i))
    pos = {}
    for i in order:
        name, w, h = items[i][0], items[i][1], items[i][2]
        best = None
        for x in range(0, SHEET_W - w + 1):
            y = max(sky[x:x + w])
            if best is None or y < best[0]:
                best = (y, x)
        y, x = best
        pos[name] = (x, y)
        for xx in range(x, min(SHEET_W, x + w + PAD)):
            sky[xx] = y + h + PAD
    y = max(sky)
    for i in wide:
        pos[items[i][0]] = (0, y)
        y += items[i][2] + PAD
    return pos, y - PAD

def place_extra(items, pos):
    """Place items (not yet in pos) into the space the packed regions leave free: lowest, then
    leftmost corner position (x at 0 or a region's right edge, y at 0 or a region's bottom edge)
    where the item and its PAD overlap nothing.  Deterministic; the packed regions never move."""
    rects = []
    byname = {it[0]: it for it in items}
    for name, (x, y) in pos.items():
        rects.append((x, y, x + byname[name][1] + PAD, y + byname[name][2] + PAD))
    order = sorted([it for it in items if it[0] not in pos], key=lambda it: (-it[2], -it[1], it[0]))
    for (name, w, h) in [(it[0], it[1], it[2]) for it in order]:
        xs = sorted(set([0] + [r[2] for r in rects]))
        ys = sorted(set([0] + [r[3] for r in rects]))
        best = None
        for y in ys:
            if y + h > SHEET_H: break
            for x in xs:
                if x + w > SHEET_W: continue
                if any(x < r[2] and r[0] < x + w + PAD and y < r[3] and r[1] < y + h + PAD for r in rects): continue
                best = (x, y); break
            if best: break
        assert best, "no room on the sheet for %s (%dx%d)" % (name, w, h)
        pos[name] = best
        rects.append((best[0], best[1], best[0] + w + PAD, best[1] + h + PAD))
    return pos, max(r[3] for r in rects) - PAD

def build_sheet(items, png_name, packer=pack, nfixed=None):
    if nfixed is None: nfixed = len(items)
    pos, used_h = packer(items[:nfixed])
    if nfixed < len(items):
        pos, used_h = place_extra(items, pos)
    assert used_h <= SHEET_H, "sprite sheet overflow (%s: %d)" % (png_name, used_h)
    sheet = Image.new("RGBA", (SHEET_W, SHEET_H), (0, 0, 0, 0))
    for (name, w, h, hx, hy, fn) in items:
        im = fn(w, h)
        assert im.size == (w, h), name
        sheet.paste(im, pos[name], im)
    png = os.path.join(ROOT, "assets", png_name)
    sheet.save(png)
    with zipfile.ZipFile(png + ".zip", "w", zipfile.ZIP_DEFLATED) as z:
        z.write(png, os.path.basename(png))
    return pos, used_h

def main():
    pos1, used1 = build_sheet(ITEMS, "V32Racer_sprites.png", pack, ITEMS_FIXED)
    pos2, used2 = build_sheet(ITEMS2, "V32Racer_bg.png", pack_skyline, ITEMS2_FIXED)
    ids = {it[0]: i for i, it in enumerate(ITEMS)}
    ids2 = {it[0]: REGION2_BASE + i for i, it in enumerate(ITEMS2)}
    allids = dict(ids); allids.update(ids2)
    both = [(it, pos1[it[0]], ids[it[0]]) for it in ITEMS] + [(it, pos2[it[0]], ids2[it[0]]) for it in ITEMS2]
    byname = {it[0]: it for it in ITEMS + ITEMS2}
    lines = ["-- GENERATED by tools/gen_sprites.py -- do not edit by hand.",
             "-- Sheets: assets/V32Racer_sprites.png (%d regions, %d rows used) and"
             % (len(ITEMS), used1),
             "--         assets/V32Racer_bg.png (%d regions, ids from %d, %d rows used)."
             % (len(ITEMS2), REGION2_BASE, used2), ""]
    for (it, (x, y), rid) in both:
        lines.append("REGION_%-12s = %d" % (it[0], rid))
    lines += ["", "REGION_COUNT = %d" % len(ITEMS), "",
              "-- Region sizes in texels (for scale maths).", "REGION_W = {}", "REGION_H = {}"]
    for (it, (x, y), rid) in both:
        lines.append("REGION_W[%d] = %d; REGION_H[%d] = %d" % (rid, it[1], rid, it[2]))
    lines += ["", "-- Top row of each region on its sheet (the backdrop window reads its strip from here).", "REGION_SY = {}"]
    for (it, (x, y), rid) in both:
        lines.append("REGION_SY[%d] = %d" % (rid, y))
    lines += ["", "-- Called once from Game.init(): defines every region of both textures.",
              "function Regions.define_all(tex, texb)"]
    for (it, (x, y), rid) in both:
        name, w, h, hx, hy, fn = it
        t = "tex" if rid < REGION2_BASE else "texb"
        lines.append("    Regions.define(%s, %d, %d, %d, %d, %d, %d, %d)  -- %s"
                     % (t, rid, x, y, x + w - 1, y + h - 1, hx, hy, name))
    lines += ["end", "", "-- Roadside props: PROP id (1..PROP_COUNT; 0 = none) -> region, world width,",
              "-- and K = world units per texel (screen scale = K * perspective scale).",
              "PROP_COUNT = %d" % len(PROPS), "PROP_REGION = {}", "PROP_K = {}", "PROP_HIT = {}"]
    for i, (name, ww, hit, *alias) in enumerate(PROPS):
        it = byname[name]
        lines.append("PROP_REGION[%d] = %d; PROP_K[%d] = %.4f; PROP_HIT[%d] = %.3f  -- %s"
                     % (i + 1, allids[name], i + 1, ww / float(it[1]), i + 1, hit, name))
    for i, (name, ww, hit, *alias) in enumerate(PROPS):
        lines.append("PROP_%s = %d" % (alias[0] if alias else name, i + 1))
    lines += ["", "-- Horizon windmills on the BG_COUNTRY strip: hub position in strip texels (the sails are spun live).",
              "BG_WIND_N = %d" % len(BG_WIND_HUBS), "BG_WIND_X = {}", "BG_WIND_Y = {}"]
    for i, (hx_, hy_) in enumerate(BG_WIND_HUBS):
        lines.append("BG_WIND_X[%d] = %.1f; BG_WIND_Y[%d] = %.1f" % (i, hx_, i, hy_))
    out = os.path.join(ROOT, "src", "regions_gen.lua")
    with open(out, "w") as fh:
        fh.write("\n".join(lines) + "\n")
    print("main sheet %d rows, bg sheet %d rows; %d + %d regions; wrote %s" % (used1, used2, len(ITEMS), len(ITEMS2), out))

if __name__ == "__main__":
    main()
