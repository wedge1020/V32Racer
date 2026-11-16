#!/usr/bin/env python3
"""Seam sweep: seam.lua + raster metrics over courses/lateral positions/quality/boost.
usage (from the project root):  python3 -I tools/preview/sweep.py [--quick] [--frames N] [--gap G]
            [--courses 0,1,..] [--px -1,0,1] [--quality 0,1,2] [--boost 0,1] [--jobs J] [--keep DIR] [--tex2 F]
--quick = courses 1,3 / quality 0 / boost 0 (all three PX).  Default grid: courses 0..6, PX {-1,0,1},
quality 0..2, boost 0/1 (126 configs x FRAMES sample frames), run in parallel; --pos trunc.
Table columns are the worst (max) holes/spill and mean rough/rough_ideal over the sampled frames."""
import sys, os, argparse, subprocess, tempfile, glob, itertools
from multiprocessing import Pool
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import raster

TEX = None

def work(job):
    global TEX
    course, px, q, boost, frames, gap, d, tex2 = job
    pre = os.path.join(d, "s%d_%d_%d" % (course, q, boost))
    r = subprocess.run(["texlua", "tools/preview/seam.lua", str(course), "%g" % px, str(frames), pre, str(q), str(boost), str(gap)],
                       capture_output=True, text=True)
    if r.returncode != 0:
        return job, None, r.stderr.strip().splitlines()[-1:] 
    if TEX is None:
        TEX = raster.load_tex({0: raster.TEXFILES[0], 1: raster.TEXFILES[1], 2: tex2 or raster.TEXFILES[2]})
    res = []
    for f in sorted(glob.glob("%s_%d_%+.1f_*.txt" % (pre, course, px))):
        ops, quads = raster.parse(f)
        _, road = raster.render(ops, TEX, "trunc")
        ideal = raster.ideal_from_quads(quads)
        holes = raster.morph(ideal, False) & ~road
        spill = road & ~raster.morph(ideal, True)
        res.append((int(holes.sum()), int(spill.sum()), int(ideal.sum()), raster.roughness(road), raster.roughness(ideal), f))
    return job, res, None

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--quick", action="store_true")
    ap.add_argument("--frames", type=int, default=3)
    ap.add_argument("--gap", type=int, default=150)
    ap.add_argument("--courses"); ap.add_argument("--px"); ap.add_argument("--quality"); ap.add_argument("--boost")
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 2)
    ap.add_argument("--keep"); ap.add_argument("--tex2")
    a = ap.parse_args()
    L = lambda s, dflt: [float(v) if "." in v else int(v) for v in s.split(",")] if s else dflt
    courses = L(a.courses, [1, 3] if a.quick else list(range(7)))
    pxs = [float(v) for v in a.px.split(",")] if a.px else [-1.0, 0.0, 1.0]
    qs = L(a.quality, [0] if a.quick else [0, 1, 2])
    boosts = L(a.boost, [0] if a.quick else [0, 1])
    d = a.keep or tempfile.mkdtemp(prefix="seam_")
    os.makedirs(d, exist_ok=True)
    jobs = [(c, p, q, b, a.frames, a.gap, d, a.tex2) for c, p, q, b in itertools.product(courses, pxs, qs, boosts)]
    rows = []
    with Pool(a.jobs) as pool:
        for job, res, err in pool.imap(work, jobs):
            c, p, q, b = job[:4]
            if not res:
                print("course %d px %+.1f q%d boost %d: FAILED %s" % (c, p, q, b, err)); continue
            rows.append(((c, p, q, b), res))
    print("%-6s %-5s %-2s %-5s | %7s %7s %8s | %7s %11s" % ("course", "px", "q", "boost", "holes", "spill", "ideal", "rough", "rough_ideal"))
    worst = {"holes": (-1, None), "spill": (-1, None), "rough": (-1, None)}
    for key, res in rows:
        c, p, q, b = key
        h = max(r[0] for r in res); s = max(r[1] for r in res); i = sum(r[2] for r in res) // len(res)
        ro = sum(r[3] for r in res) / len(res); ri = sum(r[4] for r in res) / len(res)
        print("%-6d %+5.1f %-2d %-5d | %7d %7d %8d | %7.3f %11.3f" % (c, p, q, b, h, s, i, ro, ri))
        for r in res:
            for nm, v in (("holes", r[0]), ("spill", r[1]), ("rough", r[3])):
                if v > worst[nm][0]: worst[nm] = (v, (key, r[5]))
    for nm in ("holes", "spill", "rough"):
        v, w = worst[nm]
        if w: print("worst %-5s = %s%s  at course %d px %+.1f q%d boost %d  (%s)" % (nm, ("%.3f" if nm == "rough" else "%d") % v, "", *w[0], w[1]))
    if not a.keep: print("logs in", d)

if __name__ == "__main__":
    main()
