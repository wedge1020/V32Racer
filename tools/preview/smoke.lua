-- Headless smoke test: texlua tools/preview/smoke.lua  (run from the project root)
-- Splices the --#include files, stubs the console API, then plays scripted
-- frames through every game state to catch runtime errors and NaNs.
local function slurp(p) local f=assert(io.open(p)); local s=f:read("a"); f:close(); return s end
local function splice(p)
  return (slurp(p):gsub('\n%-%-#include "([^"]+)"', function(q) return "\n"..splice(q) end))
end
local src = splice("V32Racer.lua")
local draws, frame, keys, held = 0, 0, {}, {}
local function nop() end
local gpu = setmetatable({}, {__index=function() return nop end, __newindex=function(t,k,v) rawset(t,k,v) end})
gpu.draw = function() draws = draws + 1 end
gpu.blending = nop; gpu.pixels = 3000000
ioports = {gpu = gpu, spu = {}, inp = {}}
rectfill = function() draws = draws + 1 end
function rgba(r,g,b,a) r,g,b,a=math.floor(r),math.floor(g),math.floor(b),math.floor(a or 255); return (a<<24)|(b<<16)|(g<<8)|r end
print = nop
function btn(i) return held[i] or false end
function btnp(i) return keys[i] or false end
music = setmetatable({}, {__index=function() return nop end})
sfx = music
local mc = {}
memcard = {save=function(v,p) mc[p]=v end, load=function(p) return mc[p] end, title=nop}
system = {frames=function() return frame end, cycles=function() return 150000 end}
TEX_MAIN = 0
TEX_B = 1
TEX_R = 2
local names = {"MUSIC0","MUSIC1","MUSIC2","MUSIC3","MUSIC4","SND_ENGINE","SND_BOOST","SND_CRASH","SND_BUMP","SND_SCRAPE","SND_BEEP","SND_GO","SND_LAP","SND_FINISH","SND_BLIP","SND_SELECT"}
for i,n in ipairs(names) do _G[n]=i end
local chunk = assert(load(src, "rimrunner", "t"))
chunk()
local function bad(v) return v ~= v or v == math.huge or v == -math.huge end
local function step(n, press, hold)
  for _=1,n do
    frame = frame + 1
    keys = {}; held = hold or {}
    if press and _==1 then keys[press]=true end
    game_loop()
    for _,k in ipairs{"PL_Z","PL_X","PL_V","PL_ROLL","PL_CAMROLL","PL_BANK"} do
      if bad(_G[k]) then error(k.." is NaN/inf at frame "..frame) end
    end
  end
end
init()
step(120)                       -- title attract
step(1, 4)                      -- start -> select
step(5)
step(1, 3); step(1, 2)          -- move selection
for c=0,6 do
  step(1, 5)                    -- A: start race c  (selection index = c after moves)
  step(60*3+10, nil, {[5]=true})   -- countdown
  step(60*60, nil, {[5]=true, [1]=(c%2==0), [0]=(c%2==1), [9]=(c==2), [10]=(c==3)})
  io.write(string.format("course %d: state=%d lap=%s place=%s z=%.0f v=%.1f\n", GM_COURSE, GM_STATE, tostring(PL_LAP), tostring(PL_PLACE), PL_Z, PL_V))
  Game.enter_select(); GM_SEL = (c+1)%7
end
step(1,4); step(1,2); step(1,5); step(1,5)
io.write("OK frames=", frame, " draws=", draws, "\n")

-- Autopilot: steer toward the lane centre, full throttle, expect finish.
for c=0,6 do
  GM_SEL=c; Game.enter_select(); step(1,5); step(60*3+10,nil,{[5]=true})
  local f0=frame
  while GM_STATE ~= 4 and frame-f0 < 60*60*8 do
    local h={[5]=true}
    if PL_X > 0.15 then h[0]=true elseif PL_X < -0.15 then h[1]=true end
    step(1,nil,h)
  end
  io.write(string.format("auto course %d: len=%d finished=%s frames=%d lap=%d x=%.2f\n", c, TRK_LEN, tostring(GM_STATE==4), frame-f0, PL_LAP, PL_X))
end
