-- Road-seam sampler: like edge2.lua, plus the IDEAL road outline appended to each log as Q lines.
--   texlua tools/preview/seam.lua COURSE PX NS PREFIX [QUALITY [BOOST [GAP]]]
-- BOOST=1 keeps the craft boosting (the game has no boost button: boost comes from pads, so the
-- tool tops up PL_BOOST every frame).  GAP = frames of driving between samples (default 330).
-- Log files: PREFIX_COURSE_PX_NN.txt  = mock.lua draw log + `Q x1 y1 .. x4 y4 0` quads + `I roll camroll bank`.
-- The projection mirrors the head of Road.render (src/road.lua); Road.render is wrapped (no src hooks)
-- to capture (pos, px, roll).  Constants are parsed from src/constants.lua (they are chunk-locals).
local M = dofile("tools/preview/mock.lua")
local course = tonumber(arg[1]) or 0
local PX = tonumber(arg[2]) or 1.0
local NS = tonumber(arg[3]) or 10
local pre = arg[4] or "/tmp/s"
local BOOST = tonumber(arg[6]) or 0
local GAP = tonumber(arg[7]) or 330

local K = {}
for l in io.lines("src/constants.lua") do
  local n, v = l:match("^local%s+([%u][%w_]*)%s*=%s*([%-%d%.]+)")
  if n then K[n] = tonumber(v) end
end
for _, n in ipairs{"SEG_LEN","ROAD_HALF","CAM_H","FOCAL","HORIZON_Y","CAR_Y","PLAYER_Z","HALF_W","SCREEN_W","SCREEN_H"} do
  assert(K[n], "constant "..n.." not found in src/constants.lua")
end

local cap = nil
local orig = Road.render
Road.render = function(pos, px, roll)
  cap = {pos=pos, px=px, roll=roll, DRAW=RD_DRAW, P=RD_PITCH, RX=RD_RX}
  return orig(pos, px, roll)
end

-- Ideal quads for the captured frame.  Returns a list of {x1,y1,...,x4,y4}.
local function ideal_quads(c)
  local N, DRAW, P = TRK_N, c.DRAW, c.P
  local SEG_LEN, ROAD_HALF, CAM_H, FOCAL = K.SEG_LEN, K.ROAD_HALF, K.CAM_H, K.FOCAL
  local HORIZON_Y, HALF_W, PV = K.HORIZON_Y, K.HALF_W, K.CAR_Y
  local pos, px, roll = c.pos, c.px, c.roll
  local sinR, cosR, rs = math.sin(roll), math.cos(roll), ROT_SIGN
  local base = math.floor(pos / SEG_LEN)
  local pct = pos / SEG_LEN - base
  local bankC = Track.bank_at(pos + K.PLAYER_Z)
  local camX = px * ROAD_HALF * math.cos(bankC)
  local drop = px * ROAD_HALF * math.sin(bankC)
  if drop > CAM_H * 0.50 then drop = CAM_H * 0.50 end
  if drop < -CAM_H * 0.50 then drop = -CAM_H * 0.50 end
  local camY = CAM_H + Track.hill_at(pos + K.PLAYER_Z) - drop
  local x, dx = 0, -TRK_CURVE[base % N] * pct
  for n = 0, DRAW - 1 do
    x = x + dx
    dx = dx + TRK_CURVE[(base + n) % N]
  end
  local function corners(u, v, w, a)
    local sv = v - PV
    local cx = HALF_W + u * cosR + sv * sinR
    local cy = PV - u * sinR + sv * cosR
    local hw = 1.12 * w
    local ca, sa = math.cos(rs * a), math.sin(rs * a)
    return cx - hw * ca, cy - hw * sa, cx + hw * ca, cy + hw * sa
  end
  local quads = {}
  local rxrel, rxprev = 0, 0
  local uF, vF, wF, aF = 0, 0, 0, 0
  for n = DRAW, 4, -1 do
    local idx = (base + n) % N
    if n < DRAW then
      dx = dx - TRK_CURVE[idx]
      x = x - dx
    end
    local z = (n - pct) * SEG_LEN
    local s = FOCAL / z
    local uN = (x - camX) * s
    local vN = HORIZON_Y - s * (TRK_HILL[idx] - camY)
    local wN = s * ROAD_HALF
    local aN = TRK_BANK[idx] - roll
    if TRK_HASRX then
      local rxs = TRK_RX[(base + RD_TWK * n) % N]
      if n == DRAW then
        rxrel = rxs - c.RX
        if rxrel > 3.14159265 then rxrel = rxrel - 6.2831853 end
        if rxrel < -3.14159265 then rxrel = rxrel + 6.2831853 end
      else
        local d = rxs - rxprev
        if d > 3.14159265 then d = d - 6.2831853 end
        if d < -3.14159265 then d = d + 6.2831853 end
        rxrel = rxrel + d
      end
      rxprev = rxs
      local tw = (n - 8) / 16
      if tw < 0 then tw = 0 end
      if tw > 1 then tw = 1 end
      aN = aN - RD_TWIST * tw * tw * (3 - 2 * tw) * rxrel
    end
    if n == DRAW then
      uF, vF, wF, aF = uN, vN, wN, aN
    else
      local hseg = vN - vF
      if hseg >= P or (n == 4 and hseg > 0.5) then
        local fx1, fy1, fx2, fy2 = corners(uF, vF, wF, aF)
        local nx1, ny1, nx2, ny2 = corners(uN, vN, wN, aN)
        quads[#quads+1] = {fx1, fy1, fx2, fy2, nx2, ny2, nx1, ny1}
        uF, vF, wF, aF = uN, vN, wN, aN
      elseif hseg <= 0 then
        uF, vF, wF, aF = uN, vN, wN, aN
      end
    end
  end
  return quads
end

init(); M.step(1,4); M.step(2); GM_SEL = course; Game.attract_reset(course); M.step(1,5)
M.step(60*3+10, nil, {[5]=true})
if arg[5] then Road.set_quality(tonumber(arg[5])) end
local function boost() if BOOST == 1 and PL_BOOST < 30 then PL_BOOST = 30 end end
for i = 1, NS do
  for _ = 1, GAP do
    local h = {[5]=true}
    if PL_X > 0.15 then h[0]=true elseif PL_X < -0.15 then h[1]=true end
    boost()
    M.step(1, nil, h)
  end
  local function hold()
    local h = {[5]=true}
    if PX > 0 then h[0]=true elseif PX < 0 then h[1]=true end
    if PX ~= 0 then PL_X = PX end
    boost()
    return h
  end
  for _ = 1, 40 do M.step(1, nil, hold()) end
  M.log = {}
  cap = nil
  M.step(1, nil, hold())
  local f = io.open(string.format("%s_%d_%+.1f_%02d.txt", pre, course, PX, i), "w")
  f:write(table.concat(M.log, "\n"), "\n")
  if cap then
    for _, q in ipairs(ideal_quads(cap)) do
      f:write(string.format("Q %.3f %.3f %.3f %.3f %.3f %.3f %.3f %.3f 0\n", q[1],q[2],q[3],q[4],q[5],q[6],q[7],q[8]))
    end
  end
  f:write(string.format("I %.4f %.4f %.4f\n", PL_ROLL or 0, PL_CAMROLL or 0, PL_BANK or 0))
  f:close()
  M.log = nil
end
