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
    # clouds (back): outlined puffs with a pink belly
    for cx in range(60, w, 150):
        cy = h * r.uniform(0.18, 0.48)
        puffs = []
        for k in range(5):
            rx = r.uniform(16, 30)
            puffs.append((cx + (k - 2) * 15 + r.uniform(-4, 4), cy + abs(k - 2) * 2.5 + r.uniform(-6, 1), rx, rx * 0.62))
        for (x, y, rx, ry) in puffs:
            c.ell(x - rx - 2, y - ry - 2, x + rx + 2, y + ry + 2, INK + (255,))
        c.rect(cx - 62, cy + 6, cx + 62, cy + 14, INK + (255,), 4)
        for (x, y, rx, ry) in puffs:
            c.ell(x - rx, y - ry, x + rx, y + ry, (255, 246, 244, 255))
        c.rect(cx - 60, cy + 8, cx + 60, cy + 12, (255, 200, 214), 3)
    # stratus: long flat streaks, higher up, between the puffs
    for cx in range(135, w, 150):
        cy = h * r.uniform(0.06, 0.20)
        L = r.uniform(46, 74)
        c.poly([(cx - L, cy + 3), (cx - L * 0.6, cy - 3), (cx + L * 0.5, cy - 3), (cx + L, cy + 2), (cx + L * 0.4, cy + 6), (cx - L * 0.5, cy + 6)], INK + (255,))
        c.poly([(cx - L + 3, cy + 3), (cx - L * 0.6, cy - 1), (cx + L * 0.5, cy - 1), (cx + L - 3, cy + 2), (cx + L * 0.4, cy + 4), (cx - L * 0.5, cy + 4)], (255, 226, 232, 255))
        c.rect(cx - L * 0.5, cy + 1, cx + L * 0.2, cy + 2.5, (255, 255, 255, 255), 1)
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
    c = Canvas(w, h)
    import random
    r = random.Random(5)
    for layer, (col, top) in enumerate([((150, 84, 80), 0.35), ((176, 96, 70), 0.50), ((120, 60, 50), 0.70)]):
        x = 0
        while x < w:
            mw = r.randint(60, 150) if layer < 2 else r.randint(30, 80)
            gap = r.randint(10, 60)
            ht = h * (1 - top) * r.uniform(0.6, 1.0)
            y0 = h - ht
            c.poly([(x, h), (x + 8, y0 + 8), (x + 14, y0), (x + mw - 14, y0), (x + mw - 8, y0 + 8), (x + mw, h)], col)
            x += mw + gap
        # make seamless: the last block wraps over the left edge
    c.poly([(0, h), (0, h * 0.5), (20, h * 0.46), (20, h)], (176, 96, 70))
    return c.finish()

def d_city(w, h):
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

def d_space(w, h):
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

def d_logo(w, h):
    f_ = font(68)
    txt = "RIMRUNNER"
    sw = 5
    probe = ImageDraw.Draw(Image.new("RGBA", (4, 4)))
    bb = probe.textbbox((0, 0), txt, font=f_, stroke_width=sw)
    tx = (w - (bb[2] - bb[0])) / 2 - bb[0]; ty = (h - (bb[3] - bb[1])) / 2 - bb[1] - 4
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.text((tx + 4, ty + 5), txt, font=f_, fill=(0, 0, 0, 170), stroke_width=sw, stroke_fill=(0, 0, 0, 170))
    d.text((tx, ty), txt, font=f_, fill=(255, 255, 255), stroke_width=sw, stroke_fill=(150, 20, 40))
    # vertical gradient inside the letters: white-hot top, orange bottom
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).text((tx, ty), txt, font=f_, fill=255)
    grad = Image.new("RGBA", (w, h))
    gp = grad.load()
    for y in range(h):
        t = min(1.0, max(0.0, (y - ty) / float(bb[3] - bb[1])))
        col = (255, int(250 - 120 * t), int(150 - 110 * t), 255)
        for x in range(w): gp[x, y] = col
    im.paste(grad, (0, 0), mask)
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
ROAD_ASPHALT = [(96, 88), (82, 74), (84, 74), (88, 78)]     # per theme: even, odd stripes
def d_roadstrip(theme, par):
    def f(w, h):
        im = Image.new("RGBA", (w, h), (0, 0, 0, 255))
        px = im.load()
        a = ROAD_ASPHALT[theme][par]
        rum = (206, 40, 44) if par == 0 else (236, 236, 240)
        for x in range(w):
            for y in range(h):
                if x < 24 or x >= w - 24: px[x, y] = rum + (255,)
                else: px[x, y] = (a, a, a + 6, 255)
        if par == 0:
            for c in (w // 2 - 67, w // 2 + 67):
                for x in range(c - 8, c + 8):
                    for y in range(h): px[x, y] = (232, 232, 232, 255)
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
    ("SUN",            160,  160, 80,          80,          d_sun),
    ("BANNER",         512,  40,  256,         40,          d_banner),
    # roadside props (hot-spot = bottom centre)
    ("PINE",           80,   128, 40,          126,         anime(d_pine, 2, 5)),
    ("BUSHTREE",       96,   112, 48,          110,         anime(d_bush_tree, 2, 5)),
    ("PALM",           96,   144, 48,          142,         anime(d_palm, 2, 5)),
    ("CACTUS",         56,   112, 28,          110,         d_cactus),
    ("ROCK",           96,   64,  48,          62,          anime(d_rock, 2, 5)),
    ("MESA",           96,   144, 48,          142,         d_mesa),
    ("PYLON",          48,   160, 24,          158,         d_pylon),
    ("TOWER",          96,   192, 48,          190,         d_tower),
    ("LAMP",           40,   128, 12,          126,         d_lamp),
    ("CRYSTAL",        64,   128, 32,          126,         d_crystal),
    ("FLOATROCK",      96,   96,  48,          60,          d_float_rock),
    ("CHEVRON_L",      64,   72,  32,          70,          d_chevron(-1)),
    ("CHEVRON_R",      64,   72,  32,          70,          d_chevron(1)),
    ("BILLBOARD",      160,  96,  80,          94,          d_billboard),
    # backdrops, scrolled horizontally and drawn twice for wrap-around
    ("BG_HILLS",       1024, 96,  0,           96,          d_hills),
    ("BG_MESAS",       1024, 96,  0,           96,          d_mesas),
    ("BG_CITY",        1024, 96,  0,           96,          d_city),
    ("BG_SPACE",       1024, 96,  0,           96,          d_space),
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
    ("SAKURA",        96,   128, 48,          126,         anime(d_sakura, 2, 5)),
    ("EMO_EXCL",      44,   56,  22,          56,          lambda w, h: toon(d_emo_excl(w, h), 2, 0)),
    ("EMO_STAR",      56,   56,  28,          28,          lambda w, h: toon(d_emo_star(w, h), 2, 0)),
    ("EMO_DROP",      40,   52,  20,          52,          lambda w, h: toon(d_emo_drop(w, h), 2, 0)),
]

# Props: (REGION name, world width in road units).  Index in this list + 1 is
# the PROP id used by the track (0 means "nothing").  hit = 0 -> no collision.
PROPS = [
    ("PINE", 520, 0.0), ("BUSHTREE", 600, 0.0), ("PALM", 560, 0.0),
    ("CACTUS", 340, 0.0), ("ROCK", 560, 0.0), ("MESA", 1500, 0.0),
    ("PYLON", 300, 0.0), ("TOWER", 1100, 0.0), ("LAMP", 260, 0.0),
    ("CRYSTAL", 520, 0.0), ("FLOATROCK", 800, 0.0), ("SAKURA", 600, 0.0),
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

def main():
    pos, used_h = pack(ITEMS)
    assert used_h <= SHEET_H, "sprite sheet overflow (%d)" % used_h
    sheet = Image.new("RGBA", (SHEET_W, SHEET_H), (0, 0, 0, 0))
    for (name, w, h, hx, hy, fn) in ITEMS:
        im = fn(w, h)
        assert im.size == (w, h), name
        sheet.paste(im, pos[name], im)
    png = os.path.join(ROOT, "assets", "rimrunner_sprites.png")
    sheet.save(png)
    with zipfile.ZipFile(png + ".zip", "w", zipfile.ZIP_DEFLATED) as z:
        z.write(png, os.path.basename(png))

    ids = {it[0]: i for i, it in enumerate(ITEMS)}
    lines = ["-- GENERATED by tools/gen_sprites.py -- do not edit by hand.",
             "-- Sheet: assets/rimrunner_sprites.png (%dx%d, %d regions, %d rows used)."
             % (SHEET_W, SHEET_H, len(ITEMS), used_h), ""]
    for (name, w, h, hx, hy, fn) in ITEMS:
        lines.append("REGION_%-12s = %d" % (name, ids[name]))
    lines += ["", "REGION_COUNT = %d" % len(ITEMS), "",
              "-- Region sizes in texels (for scale maths).", "REGION_W = {}", "REGION_H = {}"]
    for (name, w, h, hx, hy, fn) in ITEMS:
        lines.append("REGION_W[%d] = %d; REGION_H[%d] = %d" % (ids[name], w, ids[name], h))
    lines += ["", "-- Top row of each region on the sheet (the backdrop window reads its strip from here).", "REGION_SY = {}"]
    for (name, w, h, hx, hy, fn) in ITEMS:
        lines.append("REGION_SY[%d] = %d" % (ids[name], pos[name][1]))
    lines += ["", "-- Called once from Game.init(): defines every region of `tex`.",
              "function Regions.define_all(tex)"]
    for (name, w, h, hx, hy, fn) in ITEMS:
        x, y = pos[name]
        lines.append("    Regions.define(tex, %d, %d, %d, %d, %d, %d, %d)  -- %s"
                     % (ids[name], x, y, x + w - 1, y + h - 1, hx, hy, name))
    lines += ["end", "", "-- Roadside props: PROP id (1..PROP_COUNT; 0 = none) -> region, world width,",
              "-- and K = world units per texel (screen scale = K * perspective scale).",
              "PROP_COUNT = %d" % len(PROPS), "PROP_REGION = {}", "PROP_K = {}", "PROP_HIT = {}"]
    for i, (name, ww, hit) in enumerate(PROPS):
        it = ITEMS[ids[name]]
        lines.append("PROP_REGION[%d] = %d; PROP_K[%d] = %.4f; PROP_HIT[%d] = %.3f  -- %s"
                     % (i + 1, ids[name], i + 1, ww / float(it[1]), i + 1, hit, name))
    for i, (name, ww, hit) in enumerate(PROPS):
        lines.append("PROP_%s = %d" % (name, i + 1))
    out = os.path.join(ROOT, "src", "regions_gen.lua")
    with open(out, "w") as fh:
        fh.write("\n".join(lines) + "\n")
    print("sheet %dx%d, %d regions, %d rows used; wrote %s" % (SHEET_W, SHEET_H, len(ITEMS), used_h, out))

if __name__ == "__main__":
    main()
