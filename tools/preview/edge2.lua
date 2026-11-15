-- Sweep for road "slicing": dumps NS frames along a course with the craft pinned at lateral PX
-- (steering into it).  texlua tools/preview/edge2.lua COURSE PX NS outprefix
local M = dofile("tools/preview/mock.lua")
local course = tonumber(arg[1]) or 0
local PX = tonumber(arg[2]) or 1.0
local NS = tonumber(arg[3]) or 10
local pre = arg[4] or "/tmp/s"
init(); M.step(1,4); M.step(2); GM_SEL = course; Game.attract_reset(course); M.step(1,5)
M.step(60*3+10, nil, {[5]=true})
if arg[5] then Road.set_quality(tonumber(arg[5])) end
for i = 1, NS do
  for _ = 1, 330 do
    local h = {[5]=true}
    if PL_X > 0.15 then h[0]=true elseif PL_X < -0.15 then h[1]=true end
    M.step(1, nil, h)
  end
  local function hold()
    local h = {[5]=true}
    if PX > 0 then h[0]=true elseif PX < 0 then h[1]=true end
    if PX ~= 0 then PL_X = PX end
    return h
  end
  for _ = 1, 40 do M.step(1, nil, hold()) end
  M.log = {}
  M.step(1, nil, hold())
  local f = io.open(string.format("%s_%d_%+.1f_%02d.txt", pre, course, PX, i), "w")
  f:write(table.concat(M.log, "\n"), "\n")
  for id,r in pairs(M.reg) do f:write(string.format("G %d %d %d %d %d %d %d\n", id, r[1],r[2],r[3],r[4],r[5],r[6])) end
  f:write(string.format("I %.4f %.4f %.4f\n", PL_ROLL or 0, PL_CAMROLL or 0, PL_BANK or 0))
  f:close()
end
