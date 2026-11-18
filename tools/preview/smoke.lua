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
local prints = 0
function print(x, y, v)       -- every print() must get a string or a number (a nil means a missing T() id)
  if type(v) ~= "string" and type(v) ~= "number" then error("print(" .. tostring(x) .. "," .. tostring(y) .. ") of " .. tostring(v) .. " at frame " .. frame) end
  if x ~= x or y ~= y then error("print at NaN") end
  prints = prints + 1
end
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
local chunk = assert(load(src, "V32Racer", "t"))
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
-- Title menu: rows 0 PLAY, 1 LANGUAGE, 2 DIFFICULTY, 3 SETTINGS.  Buttons: 0 left, 1 right,
-- 2 up, 3 down, 4 START, 5 A, 6 B.
local function expect(what, ok) if not ok then error("title menu: " .. what .. " (frame " .. frame .. ")") end end
expect("starts on PLAY / English", GM_TMENU == 0 and LANG == 0)
step(1, 2); expect("up wraps to SETTINGS", GM_TMENU == 3)
step(1, 3); expect("down wraps to PLAY", GM_TMENU == 0)
step(1, 3); expect("on LANGUAGE", GM_TMENU == 1)
for lg = 1, 3 do
  step(1, 5); expect("A cycles language", LANG == lg % 3)
  for id = 0, LS_N - 1 do expect("string " .. id .. " missing in language " .. LANG, type(T(id)) == "string" and #T(id) > 0) end
  step(3)                       -- draw title in this language
end
step(1, 1); expect("right -> ES", LANG == 1)
step(1, 0); step(1, 0); expect("left wraps -> FR", LANG == 2)
step(1, 1); expect("back to EN", LANG == 0)
expect("language saved", memcard.load(6) == 1)
step(1, 3); expect("on DIFFICULTY", GM_TMENU == 2)
local d0 = DIFFICULTY
step(1, 1); expect("right raises difficulty", DIFFICULTY == math.min(3, d0 + 1))
step(1, 0); step(1, 0); step(1, 0); step(1, 0); expect("left clamps to EASY", DIFFICULTY == 0)
step(1, 5); expect("A cycles difficulty", DIFFICULTY == 1)
step(1, 5); step(1, 5); step(1, 5); expect("A wraps to EASY", DIFFICULTY == 0)
expect("difficulty saved", memcard.load(5) == 1)
do   -- EASY marks the lead-in on the loaded course; MEDIUM clears them
  local function marks() local n = 0; for i = 0, TRK_N - 1 do if TRK_PROP[i] >= 16384 then n = n + 1 end end; return n end
  expect("EASY lead-in markers present", marks() > 0)
  step(1, 5); expect("MEDIUM", DIFFICULTY == 1); expect("markers cleared", marks() == 0)
  step(1, 0); expect("EASY again", DIFFICULTY == 0); expect("markers back", marks() > 0)
end
step(1, 3); expect("on SETTINGS", GM_TMENU == 3)
step(1, 5); expect("A opens settings", GM_PAUSED == 1 and GM_SETFROM == 1)
step(5)
for i = 1, 6 do step(1, 3) end
expect("menu has 7 rows (no QUIT)", GM_MENU >= 0 and GM_MENU <= 6)
step(1, 3); step(1, 3); step(1, 3); step(1, 3); step(1, 3)
expect("menu wraps within 0..6", GM_MENU <= 6)
-- RESET RECORDS (row 5): the first A asks, the second clears
GM_BEST[0] = 1234; memcard.save(1234, (10 + DIFFICULTY * 8))
while GM_MENU ~= 6 do step(1, 3) end
step(1, 5); expect("reset asks first", GM_RSTCONF == 1 and GM_BEST[0] == 1234)
step(1, 3); step(1, 2); expect("leaving the row cancels", GM_RSTCONF == 0 and GM_MENU == 6)
step(1, 5); step(1, 5); expect("second A clears", GM_BEST[0] == 0 and GM_RSTCONF == 2 and memcard.load((10 + DIFFICULTY * 8)) == 0)
-- BOOST BLUR (row 5): defaults to STRONG (3), left lowers it, right is clamped at 3
expect("blur defaults to STRONG", GM_BLURI == 3)
step(1, 2); expect("up to the blur row", GM_MENU == 5)
step(1, 0); expect("left lowers blur", GM_BLURI == 2)
step(1, 1); step(1, 1); expect("right clamps at STRONG", GM_BLURI == 3)
step(1, 0); step(1, 0); step(1, 0); step(1, 0); expect("left clamps at OFF", GM_BLURI == 0)
step(1, 1); step(1, 1); expect("MEDIUM now", GM_BLURI == 2)
local q0 = RD_QUALITY
step(1, 6); expect("B backs out of settings", GM_PAUSED == 0 and GM_SETFROM == 0 and GM_STATE == 0)
Game.save_settings(); expect("blur saved on the card (+1)", memcard.load(7) == 3)
step(1, 5); expect("settings again", GM_PAUSED == 1); step(1, 4); expect("START closes too", GM_PAUSED == 0)
step(5)
step(1, 2); step(1, 2); step(1, 2); expect("on PLAY", GM_TMENU == 0)
step(1, 5); expect("A on PLAY -> select", GM_STATE == 1)
step(1, 6); expect("B -> title", GM_STATE == 0 and GM_TMENU == 0)
step(1, 3); step(1, 2); step(1, 4); expect("START on PLAY -> select", GM_STATE == 1)
step(5)
-- select screen in all three languages (prints are type-checked)
for lg = 0, 2 do LANG = lg; step(3) end
LANG = 0
step(1, 3); expect("select runs by difficulty: SUNSET COAST then MOO MEADOWS", GM_SEL == 6)
step(1, 3); expect("then RED MESA RUN", GM_SEL == 1)
step(1, 2); step(1, 2)          -- move selection back to the top
for c=0,7 do
  step(1, 5)                    -- A: start race c  (selection index = c after moves)
  step(60*3+10, nil, {[5]=true})   -- countdown
  step(60*60, nil, {[5]=true, [1]=(c%2==0), [0]=(c%2==1), [9]=(c==2), [10]=(c==3)})
  io.write(string.format("course %d: state=%d lap=%s place=%s z=%.0f v=%.1f\n", GM_COURSE, GM_STATE, tostring(PL_LAP), tostring(PL_PLACE), PL_Z, PL_V))
  Game.enter_select(); GM_SEL = (c+1)%8
end
step(1,4); step(1,2); step(1,5); step(1,5)
io.write("OK frames=", frame, " draws=", draws, "\n")

-- Autopilot: steer toward the lane centre, full throttle, expect finish.
for c=0,7 do
  GM_SEL=c; Game.enter_select(); step(1,5); step(60*3+10,nil,{[5]=true})
  local f0=frame
  while GM_STATE ~= 4 and frame-f0 < 60*60*8 do
    local h={[5]=true}
    if PL_X > 0.15 then h[0]=true elseif PL_X < -0.15 then h[1]=true end
    step(1,nil,h)
  end
  io.write(string.format("auto course %d: len=%d finished=%s frames=%d lap=%d x=%.2f\n", c, TRK_LEN, tostring(GM_STATE==4), frame-f0, PL_LAP, PL_X))
end

-- Results screen, pause panel (with QUIT) and HUD in all three languages: every print() is type-checked above.
for lg = 0, 2 do
  LANG = lg
  GM_SEL = 0; Game.enter_select(); step(1, 5); step(60*3+10, nil, {[5]=true})
  step(120, nil, {[5]=true})                                   -- HUD in the race
  step(1, 4); assert(GM_PAUSED == 1 and GM_SETFROM == 0, "pause")
  for r = 0, 5 do step(1, 3) end; step(1, 3)                   -- walks the 6 rows (QUIT is row 5) and wraps
  step(1, 4)                                                   -- START closes the pause
  assert(GM_PAUSED == 0, "unpause")
  PL_TIME = 5000; PL_BEST_LAP = 1700
  Game.finish_race(); GM_TIMER = 200; step(40)                 -- results panel
  for p = 0, 7 do GM_RESULT_PLACE = p; step(1) end
end
LANG = 0
io.write("languages OK prints=", prints, "\n")
