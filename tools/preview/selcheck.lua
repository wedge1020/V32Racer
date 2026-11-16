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
local margin = 8
local ix0, ix1 = SEL_X0 + SEL_BORD, SEL_X1 - SEL_BORD     -- inner (text) area, inclusive
local function fits(what, x, w, lim0, lim1)
  local r = x + w - 1
  io.write(string.format("  %-34s x %3d..%3d  (limit %d..%d, slack right %d)\n", what, x, r, lim0, lim1, lim1 - r))
  if x < lim0 + margin or r > lim1 - margin then fail(what .. " leaves the box (margin " .. margin .. ")") end
end
local function check(c)
  local nm, bl = COURSE_NAME[c], COURSE_BLURB[c]
  fits("name " .. nm, SEL_TXT_X, wid(nm), ix0, ix1)
  fits("desc " .. bl, SEL_TXT_X, wid(bl), ix0, ix1)
  -- name line (left) must clear the BEST label; desc is on its own line
  if SEL_TXT_X + wid(nm) + margin > SEL_BEST_X then fail("name " .. nm .. " collides with BEST") end
end
for c = 0, COURSES - 1 do check(c) end
fits("BEST -:--.--", SEL_BEST_X, SEL_BEST_W, ix0, ix1)
fits("BEST 9:59.99", SEL_BEST_X, wid("BEST ") + wid("9:59.99"), ix0, ix1)
if SEL_BEST_X + 50 ~= SEL_BEST_X + wid("BEST") + 10 then fail("BEST time offset") end
-- difficulty row
fits("DIFFICULTY", SEL_TXT_X, wid("DIFFICULTY"), ix0, ix1)
local longest = ""
for i = 0, 3 do if #DIFF_NAME[i] > #longest then longest = DIFF_NAME[i] end end
fits("diff name " .. longest, SEL_NAME_X, wid(longest), ix0, ix1)
if SEL_NAME_X < SEL_TXT_X + wid("DIFFICULTY") + 10 then fail("DIFFICULTY label touches its value") end
if SEL_NAME_X + wid(longest) + 10 > SEL_PIP_X then fail("difficulty name touches the pips") end
fits("pips", SEL_PIP_X, 3 * 22 + 17, ix0, ix1)
if SEL_PIP_X + 3 * 22 + 17 + margin > SEL_X1 - 40 then fail("pips touch the > arrow") end
fits("> arrow", SEL_X1 - 40, W, ix0, ix1)
fits("< arrow", SEL_ARROW_X, W, ix0, ix1)
local help = "UP/DOWN COURSE  LEFT/RIGHT DIFFICULTY  A START"
fits("help line", 320 - #help * 5, wid(help), 0, SW - 1)
fits("title", 320 - #"SELECT COURSE" * 5, wid("SELECT COURSE"), 0, SW - 1)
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
if SEL_DIFF_Y <= prevbot then fail("difficulty box overlaps the last course box") end
if SEL_DIFF_TY < SEL_DIFF_Y + SEL_BORD or SEL_DIFF_TY + H - 1 > SEL_DIFF_Y + SEL_DIFF_H - 1 - SEL_BORD then fail("difficulty text leaves its box") end
local dbot = SEL_DIFF_Y + SEL_DIFF_H - 1
io.write(string.format("  difficulty box %d..%d, text %d..%d, help %d..%d\n", SEL_DIFF_Y, dbot, SEL_DIFF_TY, SEL_DIFF_TY + H - 1, SEL_HELP_Y, SEL_HELP_Y + H - 1))
if SEL_HELP_Y <= dbot then fail("help line overlaps the difficulty box") end
if SEL_HELP_Y + H - 1 > SH - 1 - 4 then fail("help line too close to the bottom") end
if COURSES ~= 8 then fail('expected 8 courses, got ' .. COURSES) end
if SEL_BAR_H < 4 + H then fail("title text exceeds its bar") end
if bad > 0 then io.write(bad, " problem(s)\n"); os.exit(1) end
io.write("selcheck OK\n")
