-- Frame dump K segments before a barrel roll (shows the road ahead twisting).
--   texlua tools/preview/barrel.lua COURSE K_SEGMENTS_BEFORE out.txt [BARREL_INDEX]
local M = dofile("tools/preview/mock.lua")
local course = tonumber(arg[1]) or 5
local K = tonumber(arg[2]) or 30
init(); M.step(1,4); M.step(2); GM_SEL = course; Game.attract_reset(course); M.step(1,5)
M.step(60*3+10, nil, {[5]=true})
local b = TRK_BARREL[tonumber(arg[4]) or 0]
if not TRK_HASRX or not b then io.write("no barrel on course ", course, "\n") os.exit(1) end
PL_Z = (b - K) * 200 + 1200
M.step(2, nil, {[5]=true})
M.log = {}
M.step(1, nil, {[5]=true})
local f = io.open(arg[3], "w")
f:write(table.concat(M.log, "\n"), "\n")
for id,r in pairs(M.reg) do f:write(string.format("G %d %d %d %d %d %d %d\n", id, r[1],r[2],r[3],r[4],r[5],r[6])) end
f:write(string.format("I %.4f %.4f %.4f\n", PL_ROLL or 0, PL_CAMROLL or 0, PL_BANK or 0))
f:close()
io.write(string.format("barrel at %d, PL_RX=%.2f\n", b, PL_RX or 0))
