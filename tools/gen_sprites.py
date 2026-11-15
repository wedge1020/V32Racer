#!/usr/bin/env python3
"""
gen_sprites.py -- draws every sprite RIMRUNNER uses and packs them into one
texture, then writes the region table the game includes.

    python3 tools/gen_sprites.py        (from the project root; needs Pillow)

Writes
    assets/rimrunner_sprites.png      the sprite sheet (1024x1024 max)
    assets/rimrunner_sprites.png.zip  (the Makefile restores a missing PNG from it)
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

def d_logo(w, h):
    f_ = font(78)
    txt = "V32Racer"
    sw = 7
    probe = ImageDraw.Draw(Image.new("RGBA", (4, 4)))
    bb = probe.textbbox((0, 0), txt, font=f_, stroke_width=sw)
    tx = (w - (bb[2] - bb[0])) / 2 - bb[0]; ty = (h - (bb[3] - bb[1])) / 2 - bb[1] - 2
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    for k in range(7):                                   # speed streaks behind the letters
        yy = 14 + k * 14
        d.rectangle([4, yy, 80 + (k % 3) * 30, yy + 2], fill=(130, 220, 255, 200))
        d.rectangle([w - 80 - (k % 3) * 30, yy + 6, w - 4, yy + 8], fill=(255, 150, 200, 200))
    d.line([(tx + 10, ty + 16), (tx + (bb[2] - bb[0]) - 20, ty + 16)], fill=(255, 255, 255, 190), width=3)   # behind the letters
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
ROAD_ASPHALT = [(96, 88), (82, 74), (84, 74), (88, 78), ((46, 120, 144), (40, 108, 132)), ((44, 36, 92), (36, 30, 80))]
ROAD_RUM = {4: ((60, 224, 232), (240, 252, 255)), 5: ((255, 70, 200), (90, 240, 255))}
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
    ("LOGO",           560,  110, 280,         55,          d_logo),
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
]

# Second sheet (assets/rimrunner_bg.png): everything drawn only by the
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

def build_sheet(items, png_name):
    pos, used_h = pack(items)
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
    pos1, used1 = build_sheet(ITEMS, "rimrunner_sprites.png")
    pos2, used2 = build_sheet(ITEMS2, "rimrunner_bg.png")
    ids = {it[0]: i for i, it in enumerate(ITEMS)}
    ids2 = {it[0]: REGION2_BASE + i for i, it in enumerate(ITEMS2)}
    allids = dict(ids); allids.update(ids2)
    both = [(it, pos1[it[0]], ids[it[0]]) for it in ITEMS] + [(it, pos2[it[0]], ids2[it[0]]) for it in ITEMS2]
    byname = {it[0]: it for it in ITEMS + ITEMS2}
    lines = ["-- GENERATED by tools/gen_sprites.py -- do not edit by hand.",
             "-- Sheets: assets/rimrunner_sprites.png (%d regions, %d rows used) and"
             % (len(ITEMS), used1),
             "--         assets/rimrunner_bg.png (%d regions, ids from %d, %d rows used)."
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
    for i, (name, ww, hit) in enumerate(PROPS):
        it = byname[name]
        lines.append("PROP_REGION[%d] = %d; PROP_K[%d] = %.4f; PROP_HIT[%d] = %.3f  -- %s"
                     % (i + 1, allids[name], i + 1, ww / float(it[1]), i + 1, hit, name))
    for i, (name, ww, hit) in enumerate(PROPS):
        lines.append("PROP_%s = %d" % (name, i + 1))
    out = os.path.join(ROOT, "src", "regions_gen.lua")
    with open(out, "w") as fh:
        fh.write("\n".join(lines) + "\n")
    print("main sheet %d rows, bg sheet %d rows; %d + %d regions; wrote %s" % (used1, used2, len(ITEMS), len(ITEMS2), out))

if __name__ == "__main__":
    main()
