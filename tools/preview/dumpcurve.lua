-- Dump each course's curvature for the minimap outline generator:
--   texlua tools/preview/dumpcurve.lua OUTDIR      (writes OUTDIR/curve_C.txt)
local M = dofile("tools/preview/mock.lua")
init(); M.step(2)
local dir = arg[1] or "/tmp"
for c = 0, 6 do
  Track.load(c)
  local f = io.open(string.format("%s/curve_%d.txt", dir, c), "w")
  for i = 0, TRK_N - 1 do f:write(string.format("%.5f\n", TRK_CURVE[i])) end
  f:close()
  print(c, TRK_N)
end
