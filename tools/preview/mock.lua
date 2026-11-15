-- Shared headless mock of the Vircon32 API for the preview tools.
-- Run from the project root:  texlua tools/preview/<tool>.lua
-- Exposes M.step(n, press, hold), M.stats (GPU budget model) and M.src.
local M = {}
local function slurp(p) local f=assert(io.open(p)); local s=f:read("a"); f:close(); return s end
local function splice(p)
  return (slurp(p):gsub('\n%-%-#include "([^"]+)"', function(q) return "\n"..splice(q) end))
end
M.src = splice("rimrunner.lua")
M.frame, M.keys, M.held = 0, {}, {}
local function nop() end
-- GPU budget model (see doc/TIC80.md / headless README): a draw costs its whole
-- scaled region size capped at one screen, x1.15 if scaled, +0.25 if rotated,
-- on screen or not; clear = half a screen; budget 9 screens per frame.
local SCREEN = 640*360
M.stats = {draws=0, cost=0, byline={}, clears=0}
local gpu = {pixels = 3000000}
M.reg = {}
setmetatable(gpu, {__index=function() return nop end})
local function charge(mode)
  local rw, rh = REGION_W[gpu.region or 0] or 8, REGION_H[gpu.region or 0] or 8
  local sx, sy = gpu.scaleX or 1, gpu.scaleY or 1
  local area = rw*math.abs(sx) * rh*math.abs(sy)
  if area > SCREEN then area = SCREEN end
  local f = 1
  if mode == "zoom" or mode == "rotozoom" or mode == 2 or mode == 3 then
    if sx ~= 1 or sy ~= 1 then f = f + 0.15 end
  end
  if mode == "rotate" or mode == "rotozoom" or mode == 1 or mode == 3 then f = f + 0.25 end
  local c = area * f
  M.stats.draws = M.stats.draws + 1
  M.stats.cost = M.stats.cost + c
  local info = debug.getinfo(3, "l")
  local k = info and info.currentline or 0
  local b = M.stats.byline[k]
  if not b then b = {n=0, c=0}; M.stats.byline[k] = b end
  b.n = b.n + 1; b.c = b.c + c
end
M.log = nil     -- set to a table to record draws (for render.py)
gpu.draw = function(mode)
  charge(mode or "draw")
  if M.log then
    local r = gpu.region or 0
    M.log[#M.log+1] = string.format("D %d %.3f %.3f %.4f %.4f %.5f %d %d %d %d %d %d %d", r, gpu.x or 0, gpu.y or 0,
      gpu.scaleX or 1, gpu.scaleY or 1, gpu.angle or 0, gpu.multiply or 0xFFFFFFFF,
      gpu.minX or 0, gpu.minY or 0, gpu.maxX or 0, gpu.maxY or 0, gpu.hotX or 0, gpu.hotY or 0)
  end
end
gpu.clear = function(r,g,b) M.stats.cost = M.stats.cost + SCREEN/2
  if M.log then M.log[#M.log+1] = string.format("C %d %d %d", math.floor(r or 0), math.floor(g or 0), math.floor(b or 0)) end end
gpu.blending = nop
ioports = {gpu = gpu, spu = {}, inp = {}}
function rectfill(x1,y1,x2,y2,c)
  if M.log then M.log[#M.log+1] = string.format("R %d %d %d %d %d", math.floor(x1),math.floor(y1),math.floor(x2),math.floor(y2),math.floor(c or 0xFFFFFFFF)) end
  local a = (math.abs(x2-x1)+1)*(math.abs(y2-y1)+1); if a > SCREEN then a = SCREEN end
  M.stats.draws = M.stats.draws + 1; M.stats.cost = M.stats.cost + a*1.15
end
function rgba(r,g,b,a) r,g,b,a=math.floor(r),math.floor(g),math.floor(b),math.floor(a or 255); return (a<<24)|(b<<16)|(g<<8)|r end
print = nop
function btn(i) return M.held[i] or false end
function btnp(i) return M.keys[i] or false end
music = setmetatable({}, {__index=function() return nop end}); sfx = music
local mc = {}
memcard = {save=function(v,p) mc[p]=v end, load=function(p) return mc[p] end, title=nop}
system = {frames=function() return M.frame end, cycles=function() return 150000 end}
TEX_MAIN = 0
TEX_B = 1
for i,n in ipairs{"MUSIC0","MUSIC1","MUSIC2","MUSIC3","MUSIC4","SND_ENGINE","SND_BOOST","SND_CRASH","SND_BUMP","SND_SCRAPE","SND_BEEP","SND_GO","SND_LAP","SND_FINISH","SND_BLIP","SND_SELECT"} do _G[n]=i end
assert(load(M.src, "=rr", "t"))()
local od = Regions.define
Regions.define = function(t,id,a,b,c,d,hx,hy) M.reg[id]={a,b,c,d,a+hx,b+hy}; od(t,id,a,b,c,d,hx,hy) end
local function bad(v) return v ~= v or v == math.huge or v == -math.huge end
-- Lua VM instructions per frame (a rough CPU proxy)
M.ops = 0
local COUNT = 100
debug.sethook(function() local i=debug.getinfo(2,"S"); if i and i.short_src=="rr" then M.ops = M.ops + COUNT end end, "", COUNT)
function M.reset_stats() M.stats.draws=0; M.stats.cost=0; M.stats.byline={}; M.ops=0 end
function M.step(n, press, hold)
  for i=1,n do
    M.frame = M.frame + 1
    M.keys = {}; M.held = hold or {}
    if press and i==1 then M.keys[press]=true end
    game_loop()
    for _,k in ipairs{"PL_Z","PL_X","PL_V","PL_ROLL","PL_CAMROLL","PL_BANK"} do
      if bad(_G[k]) then error(k.." is NaN/inf at frame "..M.frame) end
    end
  end
end
function M.lines() local t={} for l in (M.src.."\n"):gmatch("(.-)\n") do t[#t+1]=l end return t end
return M
