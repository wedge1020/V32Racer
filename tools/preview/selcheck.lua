-- Course-select layout check:  texlua tools/preview/selcheck.lua  (from the project root)
-- Every string's pixel width comes from the BIOS font cell (SEL_FONT_W x SEL_FONT_H).
local M = dofile("tools/preview/mock.lua")
local bad = 0
local COURSES = 0
while COURSE_NAME[COURSES] ~= nil do COURSES = COURSES + 1 end
local function fail(msg) io.write("FAIL: ", msg, "\n"); bad = bad + 1 end
local W, H = SEL_FONT_W, SEL_FONT_H
local SW, SH = 640, 360
local function wid(s) return #s * W end
SCREEN_W = SCREEN_W or 640; SCREEN_H = SCREEN_H or 360
local margin = 8
local ix0, ix1 = SEL_X0 + SEL_BORD, SEL_X1 - SEL_BORD     -- inner (text) area, inclusive
local function fits(what, x, w, lim0, lim1)
  local r = x + w - 1
  io.write(string.format("  %-34s x %3d..%3d  (limit %d..%d, slack right %d)\n", what, x, r, lim0, lim1, lim1 - r))
  if x < lim0 + margin or r > lim1 - margin then fail(what .. " leaves the box (margin " .. margin .. ")") end
end
local LANGS = {[0] = "EN", [1] = "ES", [2] = "FR"}
local function check(c)
  local nm, bl = COURSE_NAME[c], T(S_BLURB + c)
  fits("name " .. nm, SEL_TXT_X, wid(nm), ix0, ix1)
  fits("desc " .. bl, SEL_TXT_X, wid(bl), ix0, ix1)
  -- name line (left) must clear the BEST label; desc is on its own line
  if SEL_TXT_X + wid(nm) + margin > SEL_BEST_X then fail("name " .. nm .. " collides with BEST") end
end
-- every language: course rows, BEST column, top bar (title + difficulty indicator), help line
for lg = 0, LANG_COUNT - 1 do
  LANG = lg
  io.write("== ", LANGS[lg], "\n")
  for c = 0, COURSES - 1 do check(c) end
  local bl = T(S_BEST)
  local bx = SEL_BEST_X + wid(bl) + W
  fits("BEST label", SEL_BEST_X, wid(bl), ix0, ix1)
  fits("BEST 9:59.99", bx, wid("9:59.99"), ix0, ix1)
  fits("BEST -:--.--", bx, wid("-:--.--"), ix0, ix1)
  -- top bar: title (centred) < difficulty name < pips, all clear of one another
  local ttl = T(S_SELECT)
  local tx = 320 - #ttl * 5
  fits("title " .. ttl, tx, wid(ttl), 0, SW - 1)
  local longest = ""
  for i = 0, 3 do if #T(S_DIFF + i) > #longest then longest = T(S_DIFF + i) end end
  fits("diff name " .. longest, SEL_IND_X, wid(longest), 0, SW - 1)
  if tx + wid(ttl) + margin > SEL_IND_X then fail("title touches the difficulty name") end
  if SEL_IND_X + wid(longest) + margin > SEL_IND_PIP_X then fail("difficulty name touches the pips") end
  fits("pips", SEL_IND_PIP_X, 3 * SEL_IND_PIP_DX + SEL_IND_PIP_W, 0, SW - 1)
  if SEL_IND_PIP_Y < 2 or SEL_IND_PIP_Y + 9 > SEL_BAR_H - 2 then fail("pips leave the title bar") end
  local help = T(S_SEL_HELP)
  fits("help line", 320 - #help * 5, wid(help), 0, SW - 1)
end
LANG = 0
-- vertical
local prevbot = SEL_BAR_H
for i = 0, COURSES - 1 do
  local y = SEL_Y0 + i * SEL_PITCH
  local top, bot = y, y + SEL_BOX_H - 1
  local itop, ibot = top + SEL_BORD, bot - SEL_BORD
  local n0, n1 = y + SEL_NAME_DY, y + SEL_NAME_DY + H - 1
  local d0, d1 = y + SEL_DESC_DY, y + SEL_DESC_DY + H - 1
  if top <= prevbot then fail("box " .. i .. " overlaps the one above") end
  if d0 <= n1 then fail("row " .. i .. ": name and description lines overlap") end
  if n0 < itop or d1 > ibot then fail("row " .. i .. ": text leaves the highlight (inner " .. itop .. ".." .. ibot .. ", text " .. n0 .. ".." .. d1 .. ")") end
  prevbot = bot
end
io.write(string.format("  rows: %d..%d, name %d..%d desc %d..%d in inner %d..%d (row 0)\n", SEL_Y0, prevbot, SEL_Y0 + SEL_NAME_DY, SEL_Y0 + SEL_NAME_DY + H - 1, SEL_Y0 + SEL_DESC_DY, SEL_Y0 + SEL_DESC_DY + H - 1, SEL_Y0 + SEL_BORD, SEL_Y0 + SEL_BOX_H - 1 - SEL_BORD))
io.write(string.format("  help %d..%d\n", SEL_HELP_Y, SEL_HELP_Y + H - 1))
if SEL_HELP_Y <= prevbot then fail("help line overlaps the last course box") end
if SEL_HELP_Y + H - 1 > SH - 1 - 4 then fail("help line too close to the bottom") end
if COURSES ~= 8 then fail('expected 8 courses, got ' .. COURSES) end
if SEL_BAR_H < SEL_IND_Y + H then fail("title text exceeds its bar") end

-- Title menu (all languages): rows, labels, values and hint lines inside their panel / the screen
io.write("== title menu\n")
local px0, px1 = TM_PANEL_X0, TM_PANEL_X1
local lastrow = TM_Y0 + (TM_ROWS - 1) * TM_PITCH
if lastrow + H - 1 > px1 and false then end
if TM_Y0 + (TM_ROWS - 1) * TM_PITCH + 26 >= TM_HINT_Y then fail("title panel reaches the hint line") end
if TM_HINT_Y + H > SCREEN_H - 24 then fail("title hint overlaps the controls line") end
if TM_Y0 - 10 <= 168 + H then fail("title panel overlaps the tagline") end
for lg = 0, LANG_COUNT - 1 do
  LANG = lg
  io.write("-- ", LANGS[lg], "\n")
  for _, id in ipairs{S_PLAY, S_LANGUAGE, S_DIFFICULTY, S_SETTINGS} do
    fits("label " .. T(id), TM_LABEL_X, wid(T(id)), px0, px1)
    if TM_LABEL_X + wid(T(id)) + margin > TM_LT_X then fail("label " .. T(id) .. " touches the < arrow") end
  end
  local vals = {}
  for i = 0, LANG_COUNT - 1 do vals[#vals + 1] = LANG_NAME[i] end
  for i = 0, 3 do vals[#vals + 1] = T(S_DIFF + i) end
  for _, v in ipairs(vals) do
    fits("< " .. v .. " >", TM_LT_X, TM_VAL_X - TM_LT_X + wid(v) + W + W, px0, px1)
  end
  fits("cursor", TM_CUR_X, W, px0, px1)
  for _, id in ipairs{S_TAGLINE, S_TITLE_HELP, S_CONTROLS} do
    fits("line " .. T(id), 320 - #T(id) * 5, wid(T(id)), 0, SW - 1)
  end
end
LANG = 0

-- Pause / settings panel (x 40..599), results box (x 150..489), HUD
local function lines_fit(what, ids, cx, lim0, lim1)
  for _, id in ipairs(ids) do
    local sx = cx - #T(id) * 5
    fits(what .. " " .. T(id), sx, wid(T(id)), lim0, lim1)
  end
end
for lg = 0, LANG_COUNT - 1 do
  LANG = lg
  io.write("== ", LANGS[lg], " pause / results / HUD\n")
  lines_fit("pause title", {S_PAUSED, S_SETTINGS}, 320, 40, 599)
  lines_fit("pause help", {S_BANK_HELP}, 320, 40, 599)
  for _, id in ipairs{S_RESUME, S_BACK, S_MUSICVOL, S_SFXVOL, S_QUALITY, S_BANKDIR, S_QUIT} do
    fits("pause label " .. T(id), 200, wid(T(id)), 40, 429)           -- values start at x = 430
  end
  for _, id in ipairs{S_Q_HIGH, S_Q_MED, S_Q_LOW, S_NORMAL, S_FLIPPED} do fits("pause value " .. T(id), 430, wid(T(id)), 40, 599) end
  lines_fit("results", {S_COMPLETE, S_RECORD, S_PRESS_A}, 320, 150, 489)
  for p = 0, 7 do lines_fit("place", {S_PLACE + p}, 320, 150, 489) end
  fits("results time label " .. T(S_TIME), 170, wid(T(S_TIME)), 150, 329)
  fits("results best lap label " .. T(S_RBESTLAP), 170, wid(T(S_RBESTLAP)), 150, 329)
  fits("results time", 330, wid("0:00.00"), 150, 489)
  for i = 0, 3 do
    local dn = T(S_DIFF + i)
    fits("results diff " .. dn, 480 - wid(dn), wid(dn), 150, 489)
    if i == 3 and 480 - wid(dn) < 320 + 5 * 8 + margin then fail("difficulty name touches the place text") end
  end
  -- race HUD top bar columns 10 / 165 / 330 / 490
  local cols = {}
  local lab = T(S_LAP); local lx = 165 + wid(lab) + W
  fits("hud LAP n/n", 165, wid(lab) + W + 3 * W, 0, 329)
  lab = T(S_TIME); fits("hud TIME", 330, wid(lab) + W + 7 * W, 0, 489)
  lab = T(S_BESTLAP); fits("hud BEST", 490, wid(lab) + W + 7 * W, 0, SW - 1)
  fits("hud POS n/8", 10, wid(T(S_POS)) + W + 2 * W + 20, 0, 164)
  fits("hud BANK label", 584 - #T(S_BANK) * 5, wid(T(S_BANK)), 538, 630)
  fits("hud toast", 320 - #T(S_AUTOQ) * 5, wid(T(S_AUTOQ)), 0, SW - 1)
end
LANG = 0
if bad > 0 then io.write(bad, " problem(s)\n"); os.exit(1) end
io.write("selcheck OK\n")
