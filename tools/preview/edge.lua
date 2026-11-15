-- Frame dump with the craft pinned to one side of the road (and steering into it).
-- texlua tools/preview/edge.lua COURSE PX FRAMES_AHEAD out.txt
local M = dofile("tools/preview/mock.lua")
local course = tonumber(arg[1]) or 0
local PX = tonumber(arg[2]) or 1.0
local AHEAD = tonumber(arg[3]) or 300
init(); M.step(1,4); M.step(2); GM_SEL = course; Game.attract_reset(course); M.step(1,5)
M.step(60*3+10, nil, {[5]=true})
local function hold()
  local h = {[5]=true}
  if PX > 0 then h[0]=true else h[1]=true end
  PL_X = PX
  return h
end
for _=1,AHEAD do M.step(1, nil, hold()) end
M.log = {}
M.step(1, nil, hold())
local f = io.open(arg[4], "w")
f:write(table.concat(M.log, "\n"), "\n")
for id,r in pairs(M.reg) do f:write(string.format("G %d %d %d %d %d %d %d\n", id, r[1],r[2],r[3],r[4],r[5],r[6])) end
f:write(string.format("I %.4f %.4f %.4f\n", PL_ROLL or 0, PL_CAMROLL or 0, PL_BANK or 0))
f:close()
io.write(string.format("x=%.2f roll=%.3f camroll=%.3f bank=%.3f v=%.0f\n", PL_X, PL_ROLL, PL_CAMROLL, PL_BANK, PL_V))
