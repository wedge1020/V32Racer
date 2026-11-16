#!/usr/bin/env python3
"""gen_courses.py -- the V32Racer course layouts, designed in plan view.

    python3 tools/gen_courses.py [--write] [--png /tmp/w/courses.png] [--json /tmp/w/courses.json]

(without --write the Lua goes to /tmp/w/gen/ for a look first)

Each course is a CLOSED centreline made of straights and arcs (signed turn angle,
in-game curve value).  This tool
  * picks the scale k (radians of heading per unit of TRK_CURVE per segment) so that the
    lap keeps its old length while every arc keeps the in-game curve value it is authored
    with (so cornering, CENTRIFUGAL and the rival tuning stay where they were);
  * closes the loop: the arc angles must add up to exactly +-360 degrees, and two
    designated "free" straights (non-parallel) are solved for so the end meets the start;
    lengths are rounded to whole segments and the residual is re-checked (fails above 1%
    of the lap's bounding size);
  * checks the outline does not cross or nearly touch itself;
  * writes src/courses_gen.lua: Track.layout_courseN(), the Track.sec / Track.roll /
    Track.barrel / Track.pad_raw calls that lay down curve, bank and hills (bank follows the
    curve: bank = BK * curve per course, unless a piece says otherwise);
  * writes src/minimap_gen.lua: the true outline, MM_NPTS points spaced by track
    position AND turning (more points in the bends), with each point's lap fraction
    (MM_TDATA) and a bucket index (MM_BDATA) so Hud.mm_pos puts a craft exactly on the
    outline at its lap position;
  * draws a preview of all the outlines (Pillow, optional).

Geometry convention (screen coordinates, y down): heading h in radians, a segment with
curve c turns the heading by k*c (+ = right = clockwise on the map), positions advance one
unit per segment along the mid-segment heading.  Integrating TRK_CURVE*k from the stored
start heading reproduces the outline (tools/preview/mmcheck.lua checks this in the game).

Lengths here are in RAW segments; the emitted calls divide by LEN_SCALE (Track.sec
multiplies back), except Track.barrel, which takes raw segments.
"""
import math, os, sys, json

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def const(name):
    for l in open(os.path.join(ROOT, "src", "constants.lua")):
        p = l.split()
        if len(p) >= 4 and p[0] == "local" and p[1] == name and p[2] == "=":
            return float(p[3])
    raise SystemExit("constant %s not found" % name)

LEN_SCALE = const("LEN_SCALE")
MAX_SEGS = int(const("MAX_SEGS"))
PTS = 32                 # MM_NPTS: outline points (the HUD draws one line per point)
NB = 32                  # lap-fraction buckets for the marker lookup
BOX_W, BOX_H = 76.0, 54.0

# ---------------------------------------------------------------------------
# pieces
# ---------------------------------------------------------------------------
def S(n, hill=0, pad=None, free=True, drop=None, padf=0.4):
    """straight of n raw segments.  free: may be lengthened/shortened to close the loop (the solver
    picks the pair that needs the smallest change; the first and last straight and those next to
    a barrel roll are never free).  drop=(len, amt, "head"|"tail"): a SHARP fall of amt (height
    units) over `len` raw segments at the start/end of the straight, the rest of it carrying
    `hill` (so the straight's net height change is hill - amt)"""
    return dict(t="S", n=n, hill=hill, pad=pad, free=free, drop=drop, padf=padf)

def A(deg, c, ease=40, hill=0, bank=None, lv=None):
    """arc turning `deg` degrees (+ right), held at |curve| c, easing in over `ease`
    raw segments and out over `lv` (default = ease)"""
    return dict(t="A", deg=deg, c=abs(c), E=ease, L=(ease if lv is None else lv), hill=hill, bank=bank)

def R(enter, hold, leave, bank, hill=0, pad=None):
    """stunt roll: a straight whose surface banks (raw segments)"""
    return dict(t="R", E=enter, H=hold, L=leave, bank=bank, hill=hill, pad=pad)

def B(d):
    """barrel roll, 440 raw segments, straight (Track.barrel, unchanged)"""
    return dict(t="B", dir=d, n=440)

# ---------------------------------------------------------------------------
# the courses  (old lap lengths in segments are the length targets)
# ---------------------------------------------------------------------------
COURSES = {}

COURSES[0] = dict(name="SUNSET COAST", shape="kidney bean: one long concave left sweep on the coast side",
    old=3084, oldsum=4255, bk=0.118, pieces=[
    S(70, pad=0),
    A(+90, 2.8, 40),
    S(80, hill=1500, free=True, pad=-1),
    A(+70, 3.4, 36, hill=-1500),
    S(60),
    A(+60, 2.2, 40),
    A(-110, 2.6, 44),                # the dent: a long gentle left
    A(+70, 3.0, 36),
    S(90, hill=800, pad=1),
    A(+22, 3.0, 30), A(-22, 3.0, 30),    # lazy esses on the back straight
    S(80, hill=-800, free=True),
    A(+100, 4.2, 40),
    S(50, pad=0),
    A(+80, 3.6, 40, hill=1800),
    S(60, hill=-800, drop=(44, 1000, "head"), pad=0, padf=0.75),   # mild drop off the crest; pad ~85 segs before the line
])

COURSES[1] = dict(name="RED MESA RUN", shape="rounded triangle, one fast left-right kink on the long side",
    old=4212, oldsum=7402, bk=0.119, pieces=[
    S(80, pad=0),
    A(+120, 4.0, 48, hill=1200),
    S(160, hill=1400, free=True, pad=1),
    A(-35, 3.4, 40, hill=-1600),     # the fast kink
    A(+35, 3.4, 40),
    S(140, hill=1000, pad=-1),
    A(+130, 5.0, 52, hill=-2000),
    S(60),
    R(60, 80, 60, 0.45),
    S(160, hill=2200, free=True, pad=0, drop=(36, 1400, "tail")),   # mesa edge: long climb, sharp fall
    A(+85, 3.4, 56, hill=-800),
    A(+25, 5.4, 40),
    S(80, hill=800, pad=1),
    A(-20, 3.8, 36, hill=-800), A(+20, 3.8, 36),
    S(80, pad=0, padf=0.22),         # last-stretch pad, ~95 segs before the line
])

COURSES[2] = dict(name="NEON SPIRE", shape="city blocks: a stepped staircase of right-angle corners and a chicane",
    old=4024, oldsum=8774, bk=0.141, pieces=[
    S(70, pad=-1),
    A(+90, 5.4, 32),
    S(90, free=False),
    A(-90, 5.0, 32),                 # step 1
    S(90, hill=1500, pad=0, free=False),
    A(+90, 5.4, 32, hill=-1500),
    S(90, free=False),
    A(-90, 5.0, 32),                 # step 2
    S(60, free=True),
    A(+90, 5.8, 32),
    S(70, free=False),
    R(48, 60, 48, 0.80),
    A(+90, 4.4, 40, hill=2000),
    S(120, hill=-600, pad=1, drop=(32, 1400, "head")),   # off the crest: sharp drop, then a gentle run-out
    A(-30, 4.6, 28), A(+30, 4.6, 28),   # chicane
    S(60, free=True),
    A(+90, 6.0, 32),
    S(80, pad=0),
    R(40, 60, 40, -0.85),
    A(+45, 4.0, 36),
    A(-45, 4.0, 36),
    A(+90, 5.2, 40, hill=1200),
    S(80, hill=-1200, pad=0, padf=0.0),   # last-stretch pad at the start of the final straight (60 segs before the line)
])

COURSES[3] = dict(name="SKYLOOP", shape="teardrop: two converging barrel straights, a tight hairpin at the point, a twisting complex at the fat end",
    old=5512, oldsum=8672, bk=0.17, pieces=[
    S(60),
    R(60, 60, 60, 0.9), R(60, 60, 60, -0.9),
    S(110),
    B(1),
    S(40),
    A(+80, 4.0, 48),
    S(40),
    A(-30, 4.8, 40, hill=1400),
    A(+60, 5.6, 40, hill=-1400),
    R(52, 60, 52, -1.00),
    A(+90, 4.6, 48),
    S(60, free=True, hill=1500, drop=(36, 1500, "tail")),   # long climb, sharp drop
    A(-35, 5.0, 30, hill=1800), A(+35, 5.0, 30, hill=-1800),
    S(50, free=True),
    S(110),
    B(-1),
    S(40),
    A(+160, 6.2, 44, hill=1500),     # the hairpin
    R(72, 60, 72, 0.95, hill=-1500),
    S(70, pad=0, padf=0.72),         # last-stretch pad, ~100 segs before the line
])

COURSES[4] = dict(name="REEF RUSH", shape="snail: a huge three-quarter carousel round the reef bowl, a slalom tail out to one side",
    old=5136, oldsum=9249, bk=0.118, pieces=[
    S(100, pad=0),
    A(+130, 2.2, 64, hill=1800),     # the carousel ...
    S(30, hill=-1800, pad=1),
    A(+140, 2.4, 64, hill=1400),     # ... three-quarters of the way round the bowl
    S(60, hill=-1400),
    A(-90, 4.0, 48),                 # out of the bowl, left
    S(80, hill=-1600),
    A(-36, 4.2, 36, hill=1600), A(+36, 4.2, 36),   # slalom through the coral
    A(-36, 4.2, 36), A(+36, 4.2, 36),
    S(80, pad=-1),
    A(+90, 4.6, 48, hill=2000),      # round the end of the tail ...
    S(60, hill=-2000),
    A(+90, 4.8, 48, hill=1200),      # ... and back
    S(100, hill=-1200, pad=0),
    A(-24, 3.0, 44), A(+24, 3.0, 44),
    S(80, pad=0, padf=0.66),         # last-stretch pad, ~100 segs before the line (REEF RUSH)
])

COURSES[5] = dict(name="ORBIT RUN", shape="boot: barrel straight, hairpin, barrel back straight, a dogleg down and a long barrel climb home",
    old=5212, oldsum=8019, bk=0.12, pieces=[
    S(60),
    S(110, free=False),
    B(1),
    S(40),
    A(+170, 5.2, 48),                # the hairpin
    S(50),
    S(110, free=False, pad=1),
    B(-1),
    S(40),
    A(-60, 4.0, 40, hill=1600),      # dogleg
    S(60, hill=-1600),
    A(-36, 4.8, 36), A(+36, 4.8, 36),    # debris slalom
    S(60, hill=2000),
    A(+100, 4.2, 48, hill=-2000),
    S(80, pad=-1, hill=1400, drop=(34, 1400, "tail")),   # climb, sharp drop
    A(+60, 3.6, 48, hill=1500),
    S(60, hill=-1500, free=False),
    S(110, free=False),
    B(1),
    S(40),
    A(+90, 4.6, 48),
    S(60, pad=0, padf=0.72),         # last-stretch pad, ~100 segs before the line (ORBIT RUN)
])

COURSES[6] = dict(name="MOO MEADOWS", shape="rounded rectangle with a lazy esses side and a dip",
    old=3972, oldsum=5076, bk=0.105, pieces=[
    S(80, pad=0),
    A(+90, 2.6, 48, hill=1100),
    S(70, hill=900, free=True),
    A(-40, 3.0, 40, hill=-2000), A(+40, 3.0, 40),   # lazy esses ...
    A(-40, 3.0, 40), A(+40, 3.0, 40),               # ... between the cow fields
    S(80, hill=1400, pad=1),
    A(+90, 3.4, 48, hill=-1400),
    S(100, hill=1400, free=True, pad=-1),
    S(60, hill=-400, drop=(44, 1000, "head")),   # mild drop off the crest
    A(+90, 3.8, 48),
    S(60, hill=1600),
    A(-30, 2.4, 44, hill=-1600), A(+30, 2.4, 44),
    S(60, pad=0),
    A(+90, 3.2, 48, hill=1000),
    S(80, hill=-1000, pad=0, padf=0.55),   # last-stretch pad, ~100 segs before the line
])

# Course 7 winds round more than once: turns=2 means its bends add up to 720 degrees (the
# spiral dive overlaps itself in plan view, a whole loop lower).  bridge = height difference
# (world units) above which two stretches of road may cross or touch in plan view (one passes
# over the other); mmz = how far up the minimap (in plan-view segment units per world unit of
# height) the outline is shifted by the road's height: a slight oblique view, so the spiral
# reads as a coil instead of one circle drawn twice (tools/preview/mmcheck.lua applies the same).
COURSES[7] = dict(name="STAR FRONT", shape="light bulb: a descending 1.5-turn spiral dive at the far end, two sharp drops, a barrel run",
    old=5300, k=0.0020, turns=2, bridge=2400, mmz=0.007, bk=0.125, pieces=[
    S(70, pad=0),
    A(+90, 4.2, 44),
    S(140, hill=3600),                       # climb
    A(-45, 4.6, 36), A(+45, 4.6, 36),        # wreck slalom
    S(90, hill=1800, pad=1),
    S(44, hill=-2400, free=False),           # SHARP DROP 1
    A(+70, 4.8, 44),
    S(60),
    S(110, free=False),
    B(-1),
    S(40),
    A(-50, 4.0, 40, hill=1800),
    S(130, hill=3800, pad=0),                # long climb to the top of the spiral
    S(50, free=False),
    A(+540, 4.6, 48, hill=-9800),            # THE SPIRAL: one and a half turns, a steady dive
    S(80, pad=-1),
    A(-50, 4.6, 40, hill=1800),
    S(100, hill=1800),
    S(40, hill=-2600, free=False),           # SHARP DROP 2
    A(+90, 5.0, 44),
    S(60, hill=1600),
    A(-30, 4.0, 36), A(+30, 4.0, 36),
    A(+30, 4.4, 40, hill=-1400),
    S(200),
    S(140, pad=0, free=False),               # final stretch: a strip ~85 segments before the line, to fight back on
])

# ---------------------------------------------------------------------------
def ease(t):
    return (1 - math.cos(t * 3.14159265)) * 0.5

def sec_profile(E, H, L):
    """per-segment e values exactly as Track.sec produces them"""
    out = []
    tot = E + H + L
    for i in range(tot):
        e = 1.0
        if i < E:
            e = ease(i / E)
        elif i >= E + H:
            e = 1 - ease((i - E - H + 1) / L)
        out.append(e)
    return out

def half(n):
    """raw segments -> Track.sec argument"""
    v = n / LEN_SCALE
    if abs(v - round(v)) < 1e-9:
        return "%d" % round(v)
    return ("%.3f" % v).rstrip("0")

def lay(course, k, deltas=None, scale=1.0):
    """per-segment curve list plus a piece table, for a given k; deltas = {piece index: extra
    raw segments} for the free straights"""
    segs = []        # curve values
    plan = []        # (piece, E, H, L, c, start_seg)
    for pi, p in enumerate(course["pieces"]):
        st = len(segs)
        if p["t"] == "S":
            n = p["n"] * scale
            if deltas and pi in deltas:
                n = n + deltas[pi]
            n = max(int(round(n)), 0)
            segs += [0.0] * n
            plan.append((p, 0, n, 0, 0.0, st))
        elif p["t"] == "R":
            n = p["E"] + p["H"] + p["L"]
            segs += [0.0] * n
            plan.append((p, p["E"], p["H"], p["L"], 0.0, st))
        elif p["t"] == "B":
            segs += [0.0] * p["n"]
            plan.append((p, 0, p["n"], 0, 0.0, st))
        else:
            th = math.radians(abs(p["deg"]))
            need = th / (k * p["c"])            # sum of e needed at curve c
            E, L = p["E"], p["L"]
            base = sum(sec_profile(E, 0, L))
            while base > need and (E > 2 or L > 2):
                E = max(2, int(E * 0.85)); L = max(2, int(L * 0.85))
                base = sum(sec_profile(E, 0, L))
            H = max(0, int(round(need - base)))
            tot = sum(sec_profile(E, H, L))
            c = round(th / (k * tot), 4)
            if p["deg"] < 0: c = -c
            segs += [c * e for e in sec_profile(E, H, L)]
            plan.append((p, E, H, L, c, st))
    return segs, plan

def integrate(segs, k, h0=0.0):
    xs, ys = [0.0], [0.0]
    h = h0
    x = y = 0.0
    for c in segs:
        m = h + k * c * 0.5
        x += math.cos(m); y += math.sin(m)
        h += k * c
        xs.append(x); ys.append(y)
    return xs, ys, h

MIN_FREE = 24
def free_min(P, pi):
    """shortest a free straight may become (the start/finish straights keep some length)"""
    return 60 if pi == 0 or pi == len(P) - 1 else MIN_FREE

def free_ok(P, pi):
    if pi > 0 and P[pi - 1]["t"] == "B": return False
    if pi < len(P) - 1 and P[pi + 1]["t"] == "B": return False
    return P[pi]["t"] == "S" and P[pi]["free"]

def solve(course, k, target, fixed=None):
    """Spread the closing correction over the free straights: minimise sum((d_i/L_i)^2)
    subject to  sum(d_i * u_i) = -(end point)  and  sum(d_i) = target - laplength
    (u_i = direction of straight i).  Linear: the arcs' displacement does not depend on
    the straights.  Returns {piece index: d_i}."""
    tot = sum(p["deg"] for p in course["pieces"] if p["t"] == "A")
    T = 360 * course.get("turns", 1)
    assert abs(abs(tot) - T) < 1e-6, "%s: turns add up to %g, not +-%d" % (course["name"], tot, T)
    hl = sum(p.get("hill", 0) - (p["drop"][1] if p.get("drop") else 0) for p in course["pieces"])
    assert hl == 0, "%s: hills add up to %d, not 0 (the lap must join up; no Track.close)" % (course["name"], hl)
    fixed = fixed or {}
    segs, plan = lay(course, k, fixed)
    xs, ys, h = integrate(segs, k)
    hs = [0.0]
    for c in segs: hs.append(hs[-1] + k * c)
    P = course["pieces"]
    fr = [(pi, hs[plan[pi][5]], P[pi]["n"]) for pi in range(len(P)) if free_ok(P, pi) and pi not in fixed]
    # minimise sum(d_i^2 / W_i) + MU * (sum(d) - dl)^2  subject to the 2 closure equations.
    # Q = diag(1/W) + MU 11^T,  Q^-1 by Sherman-Morrison;  d = Q^-1 (MU dl 1 + A^T lam)
    if len(fr) < 2: raise SystemExit("%s: fewer than two free straights" % course["name"])
    MU = course.get("mu", 0.0004)   # lap-length pull: small, so the authored proportions win
    W = [n * n for (_, _, n) in fr]
    A = [[math.cos(d) for (_, d, _) in fr], [math.sin(d) for (_, d, _) in fr]]
    b = [-xs[-1], -ys[-1]]
    dl = target - len(segs)
    sW = sum(W)
    def qinv(v):            # Q^-1 v
        Wv = [W[q] * v[q] for q in range(len(fr))]
        f = MU * sum(Wv) / (1 + MU * sW)
        return [Wv[q] - W[q] * f for q in range(len(fr))]
    d0 = qinv([MU * dl] * len(fr))
    G = [qinv(A[0]), qinv(A[1])]
    M = [[sum(A[i][q] * G[j][q] for q in range(len(fr))) for j in range(2)] for i in range(2)]
    r = [b[i] - sum(A[i][q] * d0[q] for q in range(len(fr))) for i in range(2)]
    det = M[0][0] * M[1][1] - M[0][1] * M[1][0]
    if abs(det) < 1e-9: raise SystemExit("%s: free straights are all parallel" % course["name"])
    lam = [(r[0] * M[1][1] - r[1] * M[0][1]) / det, (M[0][0] * r[1] - M[1][0] * r[0]) / det]
    d = {fr[q][0]: d0[q] + G[0][q] * lam[0] + G[1][q] * lam[1] for q in range(len(fr))}
    # any that came out too short are pinned at their minimum and the rest re-solved
    short = [pi for pi, v in d.items() if P[pi]["n"] + v < free_min(P, pi) - 0.5]
    if short and len(fr) - len(short) >= 2:
        f2 = dict(fixed)
        for pi in short: f2[pi] = free_min(P, pi) - P[pi]["n"]
        return solve(course, k, target, f2)
    d.update(fixed)
    return d

def build(course, verbose=False):
    """k keeps the lap's total cornering (sum of |curve| over a lap) at the old course's value:
    every arc keeps its authored curve value and the bends add up to as many curve-segments
    as before.  The free straights are then adjusted (least change, in proportion to their
    length) so the lap closes at the old length."""
    target = course["old"] * course.get("lenf", 1.0)
    th = sum(math.radians(abs(p["deg"])) for p in course["pieces"] if p["t"] == "A")
    k = course["k"] if "k" in course else th / course["oldsum"] * course.get("kf", 1.0)
    d = solve(course, k, target)
    deltas = {pi: round(v) for pi, v in d.items()}
    wild = max(abs(v) for v in deltas.values()) > 4 * MAX_SEGS
    if wild:
        deltas = {pi: 0 for pi in deltas}
    segs, plan = lay(course, k, deltas)
    n = len(segs)
    xs, ys, h = integrate(segs, k)
    w = max(xs) - min(xs); hh = max(ys) - min(ys)
    resid = math.hypot(xs[-1], ys[-1])
    size = max(w, hh)
    T = 360 * course.get("turns", 1)
    herr = math.degrees(h) - (T if h > 0 else -T)
    errs = []
    if wild: errs.append("closure needs absurd straights (free ones nearly parallel?)")
    if resid > 0.01 * size or abs(herr) > 0.5:
        errs.append("closure error %.2f segs (%.2f%% of %.0f), heading %.3f deg" % (resid, 100 * resid / size, size, herr))
    if n > MAX_SEGS:
        errs.append("%d segments > MAX_SEGS" % n)
    short = [pi for pi, v in deltas.items() if course["pieces"][pi]["n"] + v < free_min(course["pieces"], pi)]
    if short:
        errs.append("free straights %s would be shorter than %d" % (short, MIN_FREE))
    frees = " ".join("#%d:%d%+d" % (pi, course["pieces"][pi]["n"], v) for pi, v in sorted(deltas.items()))
    return dict(k=k, n=n, frees=frees, segs=segs, plan=plan, resid=resid, size=size, herr=herr, errs=errs)

# ---------------------------------------------------------------------------
def heights(plan, n):
    """road height at the start of every segment (and the end), exactly as Track.sec / Track.barrel lay it"""
    hs = [0.0] * (n + 1)
    y = 0.0
    for (p, E, H, Lv, cv, st) in plan:
        tot = E + H + Lv
        hill = p.get("hill", 0) if p["t"] != "B" else 0
        for i in range(tot):
            hs[st + i] = y + hill * ease(i / tot)
        y += hill
    hs[n] = y
    return hs

def crossings(px, py, step=3, hz=None, sep=None):
    """self-crossings of the outline; with heights hz, crossings more than `sep` apart in height are bridges"""
    P = list(range(0, len(px) - 1, step))
    pts = [(px[i], py[i]) for i in P] + [(px[-1], py[-1])]
    def ccw(a, b, c): return (c[1] - a[1]) * (b[0] - a[0]) - (b[1] - a[1]) * (c[0] - a[0])
    n = 0; m = len(pts) - 1
    for i in range(m):
        a, b = pts[i], pts[i + 1]
        minx, maxx = min(a[0], b[0]), max(a[0], b[0]); miny, maxy = min(a[1], b[1]), max(a[1], b[1])
        for j in range(i + 2, m):
            if i == 0 and j == m - 1: continue
            c, d = pts[j], pts[j + 1]
            if max(c[0], d[0]) < minx or min(c[0], d[0]) > maxx or max(c[1], d[1]) < miny or min(c[1], d[1]) > maxy: continue
            if ccw(a, b, c) * ccw(a, b, d) < 0 and ccw(c, d, a) * ccw(c, d, b) < 0:
                if hz is not None and abs(hz[min(i * step, len(hz) - 1)] - hz[min(j * step, len(hz) - 1)]) > sep: continue
                n += 1
    return n

def clearance(px, py, gap, hz=None, sep=None):
    """smallest distance between two points of the line more than `gap` segments apart (with
    heights hz: and less than `sep` apart in height)"""
    N = len(px) - 1
    best = 1e9
    idx = list(range(0, N, 4))
    for ii, i in enumerate(idx):
        for j in idx[ii + 1:]:
            d = j - i
            if d < gap or N - d < gap: continue
            if hz is not None and abs(hz[i] - hz[j]) > sep: continue
            e = math.hypot(px[i] - px[j], py[i] - py[j])
            if e < best: best = e
    return best

def orient(xs, ys, hz=None, mmz=0.0):
    """rotation (applied about the origin) that makes the outline biggest in the HUD box
    (hz / mmz: the oblique height shift of minimap(), applied after the rotation)"""
    best = None
    for deg in range(0, 360, 2):
        a = math.radians(deg); ca, sa = math.cos(a), math.sin(a)
        rx = [x * ca - y * sa for x, y in zip(xs, ys)]
        ry = [x * sa + y * ca for x, y in zip(xs, ys)]
        if hz: ry = [v - mmz * z for v, z in zip(ry, hz)]
        sc = min(BOX_W / (max(rx) - min(rx)), BOX_H / (max(ry) - min(ry)))
        if best is None or sc > best[0] + 1e-9:
            best = (sc, a, (max(rx) + min(rx)) / 2, (max(ry) + min(ry)) / 2)
    return best

def mm_points(px, py, segs, k, beta):
    """PTS indices along the lap, spaced by length + beta * turning"""
    N = len(segs)
    turn = [abs(k * c) for c in segs]
    T = sum(turn)
    m = [0.0]
    for i in range(N):
        m.append(m[-1] + 1.0 / N + beta * turn[i] / T)
    tot = m[-1]
    idx = [0]
    j = 0
    for p in range(1, PTS):
        goal = tot * p / PTS
        while m[j + 1] < goal: j += 1
        i = j if goal - m[j] < m[j + 1] - goal else j + 1
        i = max(i, idx[-1] + 1)
        idx.append(i)
    return idx

def mm_marker(f, X, Y, Tf, Bk):
    """Python twin of Hud.mm_pos"""
    b = int(f * NB)
    j = Bk[b]
    while j + 1 < PTS and Tf[j + 1] <= f: j += 1
    j2 = j + 1
    t1 = 1.0
    if j2 >= PTS: j2 = 0
    else: t1 = Tf[j2]
    t = (f - Tf[j]) / (t1 - Tf[j])
    return X[j] + (X[j2] - X[j]) * t, Y[j] + (Y[j2] - Y[j]) * t

def seg_dist(px, py, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    L = dx * dx + dy * dy
    t = 0 if L == 0 else max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / L))
    return math.hypot(ax + dx * t - px, ay + dy * t - py)

def minimap(r, mmz=0.0):
    xs, ys, _ = integrate(r["segs"], r["k"])
    hz = heights(r["plan"], r["n"]) if mmz else None
    sc, a, cx, cy = orient(xs, ys, hz, mmz)
    ca, sa = math.cos(a), math.sin(a)
    X = [((x * ca - y * sa) - cx) * sc for x, y in zip(xs, ys)]
    if hz: Y = [((x * sa + y * ca) - mmz * z - cy) * sc for x, y, z in zip(xs, ys, hz)]
    else: Y = [((x * sa + y * ca) - cy) * sc for x, y in zip(xs, ys)]
    N = r["n"]
    best = None
    for beta in (0.0, 0.5, 1.0, 1.5, 2.0, 3.0):
        idx = mm_points(X, Y, r["segs"], r["k"], beta)
        PX = [X[i] for i in idx]; PY = [Y[i] for i in idx]
        dev = 0.0
        for i in range(0, N, 2):
            j = max(q for q in range(PTS) if idx[q] <= i)
            j2 = (j + 1) % PTS
            dev = max(dev, seg_dist(X[i], Y[i], PX[j], PY[j], PX[j2], PY[j2]))
        if best is None or dev < best[0]:
            best = (dev, beta, idx)
    dev, beta, idx = best
    PX = [round(X[i], 1) for i in idx]; PY = [round(Y[i], 1) for i in idx]
    Tf = [round(i / N, 5) for i in idx]
    Bk = []
    for b in range(NB):
        f = b / NB
        Bk.append(max(q for q in range(PTS) if Tf[q] <= f + 1e-9))
    mk = []
    for f in (0.0, 0.25, 0.5, 0.75):
        mx, my = mm_marker(f, PX, PY, Tf, Bk)
        i = int(f * N)
        mk.append(math.hypot(mx - X[i], my - Y[i]))
    r.update(mm_X=PX, mm_Y=PY, mm_T=Tf, mm_B=Bk, mm_dev=dev, mm_beta=beta, mm_mark=mk,
             h0=a, mm_sc=sc, mm_cx=cx, mm_cy=cy, X=X, Y=Y, mm_idx=idx)

# ---------------------------------------------------------------------------
def emit_course(c, course, r):
    k = r["k"]; bk = course["bk"]
    cvals = [abs(v) for v in r["segs"] if abs(v) > 0.4]
    L = []
    L.append("-- %d %s: %s" % (c, course["name"], course["shape"]))
    L.append("--   k = %.6f rad per curve unit per segment, %d segments, closure residual %.2f segments (%.3f%% of %.0f)" %
             (k, r["n"], r["resid"], 100 * r["resid"] / r["size"], r["size"]))
    L.append("function Track.layout_course%d()" % c)
    pads = []
    for (p, E, H, Lv, cv, st) in r["plan"]:
        hill = p.get("hill", 0)
        t = p["t"]
        if t == "S":
            if p.get("drop"):
                dl = min(p["drop"][0], H // 2)
                a, b = (dl, H - dl) if p["drop"][2] == "head" else (H - dl, dl)
                if p["drop"][2] == "head":
                    L.append("    Track.sec(0, %s, 0, 0, %d, 0)   -- sharp drop" % (half(dl), -p["drop"][1]))
                    L.append("    Track.sec(0, %s, 0, 0, %d, 0)" % (half(H - dl), hill))
                else:
                    L.append("    Track.sec(0, %s, 0, 0, %d, 0)" % (half(H - dl), hill))
                    L.append("    Track.sec(0, %s, 0, 0, %d, 0)   -- sharp drop" % (half(dl), -p["drop"][1]))
            elif hill:
                L.append("    Track.sec(0, %s, 0, 0, %d, 0)" % (half(H), hill))
            else:
                L.append("    Track.straight(%s)" % half(H))
            if p["pad"] is not None:
                pads.append((st + int(H * p.get("padf", 0.4)), p["pad"]))
        elif t == "R":
            L.append("    Track.sec(%s, %s, %s, 0, %d, %.2f)" % (half(E), half(H), half(Lv), hill, p["bank"]))
            if p["pad"] is not None:
                pads.append((st + int((E + H + Lv) * 0.4), p["pad"]))
        elif t == "B":
            L.append("    Track.barrel(%d, %d)" % (p["n"], p["dir"]))
        else:
            b = p["bank"] if p["bank"] is not None else bk * cv
            L.append("    Track.sec(%s, %s, %s, %.4f, %d, %.3f)%s" % (half(E), half(H), half(Lv), cv, hill, b,
                     "   -- %+d deg" % p["deg"]))
    for (s, lane) in pads:
        L.append("    Track.pad_raw(%d, %d, %d)" % (s, int(6 * LEN_SCALE), lane))
    L.append("end")
    return L

def write_lua(R, dest):
    out = ["-- Generated by tools/gen_courses.py -- do not edit; change the layouts there and re-run.",
           "-- Each Track.layout_courseN() lays down one closed course (curve, bank, hills, its own boost",
           "-- pads); Track.build_courseN() adds decoration, signs and the theme.",
           "-- k: in-game curve value -> map heading change per segment (radians); see tools/gen_courses.py.", ""]
    for c in range(len(COURSES)):
        out += emit_course(c, COURSES[c], R[c]) + [""]
    open(os.path.join(dest, "courses_gen.lua"), "w").write("\n".join(out))
    mm = ["-- Generated by tools/gen_courses.py -- do not edit.",
          "-- The true course outlines: MM_DATA[c] = x, y pairs (pixels about the minimap centre),",
          "-- MM_TDATA[c] = lap fraction of each point, MM_BDATA[c][b+1] = last point at or before",
          "-- lap fraction b/MM_NB (so Hud.mm_pos needs no search).",
          "MM_DATA = {}", "MM_TDATA = {}", "MM_BDATA = {}", "MM_NPTS = %d" % PTS, "MM_NB = %d" % NB]
    for c in range(len(COURSES)):
        r = R[c]
        v = []
        for x, y in zip(r["mm_X"], r["mm_Y"]):
            v += ["%.1f" % x, "%.1f" % y]
        mm.append("MM_DATA[%d] = {%s}" % (c, ", ".join(v)))
        mm.append("MM_TDATA[%d] = {%s}" % (c, ", ".join(("%.5f" % t) for t in r["mm_T"])))
        mm.append("MM_BDATA[%d] = {%s}" % (c, ", ".join(str(b) for b in r["mm_B"])))
    open(os.path.join(dest, "minimap_gen.lua"), "w").write("\n".join(mm) + "\n")

def preview(R, path):
    try:
        from PIL import Image, ImageDraw
    except ImportError:
        print("(no Pillow: preview skipped)"); return
    S_ = 4          # px per minimap px
    cw, ch = int(BOX_W * S_) + 60, int(BOX_H * S_) + 80
    img = Image.new("RGB", (cw * 4, ch * 2 + 50), (20, 18, 34))
    d = ImageDraw.Draw(img)
    for c in range(len(COURSES)):
        r = R[c]
        ox, oy = (c % 4) * cw + cw // 2, (c // 4) * ch + ch // 2 + 10
        pts = [(ox + x * S_, oy + y * S_) for x, y in zip(r["X"], r["Y"])]
        # true line coloured by curve sign (right = orange, left = cyan)
        for i in range(len(pts) - 1):
            cv = r["segs"][i] if i < len(r["segs"]) else 0
            col = (200, 200, 210)
            if cv > 0.4: col = (255, 150, 60)
            if cv < -0.4: col = (80, 210, 255)
            d.line([pts[i], pts[i + 1]], fill=col, width=5)
        mp = [(ox + x * S_, oy + y * S_) for x, y in zip(r["mm_X"], r["mm_Y"])]
        d.line(mp + [mp[0]], fill=(255, 255, 255), width=1)
        for p in mp: d.ellipse([p[0] - 2, p[1] - 2, p[0] + 2, p[1] + 2], fill=(255, 255, 255))
        sx, sy = pts[0]
        d.ellipse([sx - 6, sy - 6, sx + 6, sy + 6], outline=(255, 40, 40), width=3)
        # direction arrow a little after the start
        q = pts[min(60, len(pts) - 1)]
        d.line([pts[0], q], fill=(255, 40, 40), width=3)
        d.rectangle([ox - BOX_W * S_ / 2, oy - BOX_H * S_ / 2, ox + BOX_W * S_ / 2, oy + BOX_H * S_ / 2], outline=(90, 80, 130))
        d.text((ox - cw // 2 + 8, oy - ch // 2 - 4), "%d %s  N=%d (was %d)  k=%.5f" % (c, COURSES[c]["name"], r["n"], COURSES[c]["old"], r["k"]), fill=(255, 255, 255))
    d.text((10, 2 * ch + 4), "orange = right-hand curve, cyan = left\nwhite = minimap polyline (%d pts)\nred ring = start, line = direction" % PTS, fill=(255, 255, 255))
    img.save(path)
    print("preview:", path)

def main():
    png = "/tmp/w/courses.png"; js = "/tmp/w/courses.json"
    a = sys.argv[1:]
    if "--png" in a: png = a[a.index("--png") + 1]
    if "--json" in a: js = a[a.index("--json") + 1]
    R = {}
    ok = True
    for c in range(len(COURSES)):
        co = COURSES[c]
        r = build(co)
        minimap(r, co.get("mmz", 0.0))
        xs, ys, _ = integrate(r["segs"], r["k"])
        if "bridge" in co:
            hz = heights(r["plan"], r["n"])
            r["cross"] = crossings(xs, ys, 3, hz, co["bridge"])
            r["clear"] = clearance(xs, ys, 160, hz, co["bridge"]) / r["size"]
        else:
            r["cross"] = crossings(xs, ys)
            r["clear"] = clearance(xs, ys, 160) / r["size"]
        R[c] = r
        cv = [abs(v) for v in r["segs"] if abs(v) > 0.4]
        cv.sort()
        lefts = sum(1 for (p, *_ ) in r["plan"] if p["t"] == "A" and p["deg"] < 0)
        rights = sum(1 for (p, *_ ) in r["plan"] if p["t"] == "A" and p["deg"] > 0)
        print("%d %-13s N=%4d (old %4d, %+5.1f%%) k=%.6f frees=%s resid=%.2f seg (%.3f%%) heading %+.4f deg  |c| peak %.2f median %.2f  sum %.0f  L/R %d/%d  cross=%d clear=%.3f  mm dev %.2fpx beta %.1f markers %s" % (
            c, co["name"], r["n"], co["old"], 100.0 * (r["n"] - co["old"]) / co["old"], r["k"], r["frees"], r["resid"],
            100 * r["resid"] / r["size"], r["herr"], cv[-1], cv[len(cv) // 2], sum(abs(v) for v in r["segs"]),
            lefts, rights, r["cross"], r["clear"], r["mm_dev"], r["mm_beta"], " ".join("%.2f" % m for m in r["mm_mark"])))
        for e in r["errs"]: print("   ERROR", e)
        if r["errs"] or r["cross"] or r["clear"] < 0.04 or not lefts or not rights or abs(r["n"] - co["old"]) > 0.1 * co["old"]:
            print("   ^^^ FAILS a design check"); ok = False
    dest = os.path.join(ROOT, "src") if "--write" in a else "/tmp/w/gen"
    os.makedirs(dest, exist_ok=True)
    write_lua(R, dest)
    print("wrote", dest + "/courses_gen.lua and minimap_gen.lua")
    preview(R, png)
    json.dump({str(c): dict(k=R[c]["k"], h0=R[c]["h0"], sc=R[c]["mm_sc"], cx=R[c]["mm_cx"], cy=R[c]["mm_cy"], n=R[c]["n"],
                                 turns=COURSES[c].get("turns", 1), mmz=COURSES[c].get("mmz", 0.0))
               for c in R}, open(js, "w"), indent=1)
    if not ok: sys.exit(1)

if __name__ == "__main__":
    main()
