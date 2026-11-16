-- Course geometry check:  python3 tools/gen_courses.py (writes /tmp/w/courses.json), then
--   texlua tools/preview/mmcheck.lua [/tmp/w/courses.json]
-- For every course: Track.load it in the game code, integrate TRK_CURVE * k from the start
-- heading (the designed layout's convention, see tools/gen_courses.py), and check that
--   * the integrated lap closes (end point and heading),
--   * the baked minimap points lie on it (pixels),
--   * the whole integrated line stays near the minimap polyline (pixels),
--   * Hud.mm_pos puts a craft at 0/25/50/75% of the lap where the geometry says.
local M = dofile("tools/preview/mock.lua")
init(); M.step(2)
local js = io.open(arg[1] or "/tmp/w/courses.json"):read("a")
local function num(c, key)
  local blk = js:match('"' .. c .. '"%s*:%s*(%b{})')
  return tonumber(blk:match('"' .. key .. '"%s*:%s*([%-%d%.eE]+)'))
end
local function segdist(px, py, ax, ay, bx, by)
  local dx, dy = bx - ax, by - ay
  local L = dx * dx + dy * dy
  local t = 0
  if L > 0 then t = math.max(0, math.min(1, ((px - ax) * dx + (py - ay) * dy) / L)) end
  return math.sqrt((ax + dx * t - px) ^ 2 + (ay + dy * t - py) ^ 2)
end
local bad = 0
for c = 0, 7 do
  Track.load(c)
  local k, h0, sc, cx, cy = num(c, "k"), num(c, "h0"), num(c, "sc"), num(c, "cx"), num(c, "cy")
  local turns, mmz = num(c, "turns") or 1, num(c, "mmz") or 0     -- laps of turning; oblique height shift of the minimap
  local N = TRK_N
  local X, Y = {}, {}
  local x, y, h = 0, 0, h0
  local minx, maxx, miny, maxy = 0, 0, 0, 0
  for i = 0, N - 1 do
    X[i] = (x - cx) * sc; Y[i] = (y - mmz * TRK_HILL[i] - cy) * sc
    local m = h + k * TRK_CURVE[i] * 0.5
    x = x + math.cos(m); y = y + math.sin(m)
    h = h + k * TRK_CURVE[i]
    minx = math.min(minx, x); maxx = math.max(maxx, x); miny = math.min(miny, y); maxy = math.max(maxy, y)
  end
  local size = math.max(maxx - minx, maxy - miny)
  local gap = math.sqrt(x * x + y * y)
  local turn = math.deg(h - h0)
  Hud.minimap_build()
  -- points on the line
  local pdev = 0
  for j = 0, MM_PTS - 1 do
    local i = math.floor(MM_T[j] * N + 0.5) % N
    pdev = math.max(pdev, math.sqrt((MM_X[j] - X[i]) ^ 2 + (MM_Y[j] - Y[i]) ^ 2))
  end
  -- line near the polyline (each segment against the chord it falls in)
  local ldev = 0
  for i = 0, N - 1 do
    local f = i / N
    local j = 0
    while j + 1 < MM_PTS and MM_T[j + 1] <= f do j = j + 1 end
    local j2 = (j + 1) % MM_PTS
    ldev = math.max(ldev, segdist(X[i], Y[i], MM_X[j], MM_Y[j], MM_X[j2], MM_Y[j2]))
  end
  -- markers
  local mk = {}
  for q = 0, 3 do
    local f = q * 0.25
    Hud.mm_pos(f * TRK_LEN, 0, 0)
    local i = math.floor(f * N)
    mk[#mk + 1] = string.format("%.2f", math.sqrt((MM_PX - X[i]) ^ 2 + (MM_PY - Y[i]) ^ 2))
  end
  -- a craft 2 laps on, and one behind the line on the grid
  Hud.mm_pos(2 * TRK_LEN + 0.5 * TRK_LEN, 0, 0)
  local i = math.floor(0.5 * N)
  local lap2 = math.sqrt((MM_PX - X[i]) ^ 2 + (MM_PY - Y[i]) ^ 2)
  Hud.mm_pos(-1040, 0, 0)
  i = N - math.floor(1040 / (TRK_LEN / N) + 0.5)
  local grid = math.sqrt((MM_PX - X[i]) ^ 2 + (MM_PY - Y[i]) ^ 2)
  local ok = gap < 0.01 * size and math.abs(math.abs(turn) - 360 * turns) < 0.5 and pdev < 0.5 and ldev < 1.5
  for _, v in ipairs(mk) do if tonumber(v) > 0.6 then ok = false end end
  if lap2 > 0.6 or grid > 0.6 then ok = false end
  if not ok then bad = bad + 1 end
  io.write(string.format("course %d N=%d  closes: gap %.2f seg (%.3f%%) turn %.3f deg  minimap: points %.2fpx line %.2fpx  markers 0/25/50/75%%: %s px  lap3 %.2f grid %.2f  %s",
    c, N, gap, 100 * gap / size, turn, pdev, ldev, table.concat(mk, " "), lap2, grid, ok and "OK" or "FAIL"), "\n")
end
if bad > 0 then io.write(bad, " course(s) FAIL\n"); os.exit(1) end
io.write("all courses OK\n")
