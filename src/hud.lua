-- ============================================================================
-- HUD
--
-- Text is drawn with print() (BIOS font, 10 px per character).  print() takes
-- a number directly without allocating, but `"POS " .. n` would allocate a
-- new string every frame and v32lua never frees them -- so every label is a
-- literal and every number is its own print() call.
-- ============================================================================

Hud = {}

HUD_TOAST = ""
HUD_TOAST_T = 0

PLACE_TXT = {}
PLACE_TXT[0] = "1ST"
PLACE_TXT[1] = "2ND"
PLACE_TXT[2] = "3RD"
PLACE_TXT[3] = "4TH"
PLACE_TXT[4] = "5TH"
PLACE_TXT[5] = "6TH"
PLACE_TXT[6] = "7TH"
PLACE_TXT[7] = "8TH"

function Hud.toast(text, frames)
    HUD_TOAST = text
    HUD_TOAST_T = frames
end

-- print(x, y, number) allocates a fresh string every call in this v32lua
-- (and nothing ever frees it), so numbers are printed from this table of
-- strings, built once.
NUMSTR = {}
function Hud.init()
    for i = 0, 999 do NUMSTR[i] = tostring(i) end
    Hud.init_speedlines()
end

-- an integer 0..999 at x, y
function Hud.num(x, y, n)
    n = math.floor(n)
    if n < 0 then n = 0 end
    if n > 999 then n = 999 end
    print(x, y, NUMSTR[n])
end

-- text centred on screen column cx (BIOS font = 10 px per character)
function Hud.center(cx, y, text)
    print(cx - #text * 5, y, text)
end

-- M:SS.cc from a frame count
function Hud.time(x, y, frames)
    local f = math.floor(frames)
    local secs = f // 60
    local mins = secs // 60
    local s = secs % 60
    local cs = ((f % 60) * 100) // 60
    Hud.num(x, y, mins)
    print(x + 10, y, ":")
    Hud.num(x + 20, y, s // 10)
    Hud.num(x + 30, y, s % 10)
    print(x + 40, y, ".")
    Hud.num(x + 50, y, cs // 10)
    Hud.num(x + 60, y, cs % 10)
end

-- A filled rectangle with an alpha backing, for legibility over the road.
function Hud.panel(x0, y0, x1, y1)
    rectfill(x0, y0, x1, y1, rgba(30, 18, 52, 175))
    rectfill(x0, y0, x1, y0 + 1, rgba(255, 150, 200, 255))
    rectfill(x0, y1 - 1, x1, y1, rgba(130, 220, 255, 255))
end

-- A segmented bar: `frac` 0..1 of `n` blocks lit, colour ramp cyan -> red.
function Hud.speedbar(x, y, frac)
    rectfill(x - 2, y - 2, x + 12 * 16 - 1, y + 11, rgba(36, 22, 52, 255))
    local lit = math.floor(frac * 12 + 0.5)
    for i = 0, 11 do
        local x0 = x + i * 16
        if i < lit then
            local t = i / 11
            rectfill(x0, y, x0 + 13, y + 9, rgba(60 + 195 * t, 210 - 150 * t, 255 - 215 * t))
        else
            rectfill(x0, y, x0 + 13, y + 9, rgba(30, 34, 46, 190))
        end
    end
end

-- Attitude gauge: a bar rolled to the craft's roll, a thinner one for the
-- road's bank.  (Rolled bars are drawn with the sprite sheet's solid block.)
function Hud.attitude(cx, cy, roll, bank)
    Hud.panel(cx - 46, cy - 24, cx + 46, cy + 24)
    ioports.gpu.texture = TEX_MAIN
    ioports.gpu.region = REGION_SOLID
    ioports.gpu.multiply = rgba(120, 220, 255)
    ioports.gpu.scaleX = 9
    ioports.gpu.scaleY = 0.25
    ioports.gpu.angle = ROT_SIGN * bank
    ioports.gpu.x = cx
    ioports.gpu.y = cy
    ioports.gpu.draw("rotozoom")
    ioports.gpu.multiply = rgba(255, 240, 120)
    ioports.gpu.scaleX = 7
    ioports.gpu.scaleY = 0.6
    ioports.gpu.angle = ROT_SIGN * roll
    ioports.gpu.draw("rotozoom")
    ioports.gpu.multiply = 0xFFFFFFFF
    ioports.gpu.region = REGION_SOLID
    local deg = math.floor(roll * 57.2958 + 0.5)
    if deg < 0 then
        print(cx - 30, cy + 8, "L")
        Hud.num(cx - 20, cy + 8, -deg)
    else
        print(cx - 30, cy + 8, "R")
        Hud.num(cx - 20, cy + 8, deg)
    end
end

function Hud.draw_race()
    ioports.gpu.multiply = 0xFFFFFFFF

    -- top bar
    Hud.panel(0, 0, SCREEN_W - 1, 30)
    print(10, 8, "POS")
    Hud.num(50, 8, PL_PLACE)
    print(60, 8, "/8")
    print(240, 8, "LAP")
    local lap = PL_LAP
    if lap > RACE_LAPS then lap = RACE_LAPS end
    Hud.num(280, 8, lap)
    print(290, 8, "/")
    Hud.num(300, 8, RACE_LAPS)
    print(380, 8, "TIME")
    Hud.time(430, 8, PL_TIME)
    print(520, 8, "BEST")
    if PL_BEST_LAP > 0 then
        Hud.time(565, 8, PL_BEST_LAP)
    else
        print(565, 8, "-:--.--")
    end

    -- bottom: speed
    Hud.panel(0, SCREEN_H - 40, 232, SCREEN_H - 1)
    Hud.speedbar(8, SCREEN_H - 30, PL_V / BOOST_SPEED)
    Hud.num(8, SCREEN_H - 16, PL_V * SPEED_TO_KMH)
    print(58, SCREEN_H - 16, "KM/H")
    if PL_BOOST > 0 then
        print(120, SCREEN_H - 16, "BOOST")
        rectfill(172, SCREEN_H - 14, 172 + 56 * PL_BOOST / BOOST_FRAMES, SCREEN_H - 6, rgba(255, 220, 60))
    end

    -- bottom right: attitude gauge
    Hud.attitude(SCREEN_W - 56, SCREEN_H - 30, PL_ROLL, PL_BANK)
    print(SCREEN_W - 86, SCREEN_H - 58, "BANK")

    -- toast
    if HUD_TOAST_T > 0 then
        Hud.center(HALF_W, 56, HUD_TOAST)
    end
end

function Hud.draw_debug(cpu, gpu_left)
    local used = (9 * SCREEN_W * SCREEN_H - gpu_left) / (SCREEN_W * SCREEN_H)
    rectfill(0, 34, 160, 74, rgba(0, 0, 0, 150))
    print(6, 38, "CPU")
    Hud.num(46, 38, cpu / 2500)
    print(86, 38, "%")
    print(6, 54, "GPU")
    Hud.num(46, 54, math.floor(used))
    print(66, 54, ".")
    Hud.num(76, 54, math.floor(used * 10) % 10)
    print(96, 54, "/9 Q")
    Hud.num(136, 54, RD_QUALITY)
end


-- ----------------------------------------------------------------------------
-- Anime-style speed lines: thin streaks radiating from the vanishing point,
-- sliding outward faster the faster you go.  They avoid the bottom sector
-- (road and craft).  One draw each; none below 70% of top speed.
-- ----------------------------------------------------------------------------
local SL_N = 32
SL_COS = {}
SL_SIN = {}
SL_ANG = {}
SL_PH  = {}

function Hud.init_speedlines()
    for i = 1, SL_N do
        -- golden-angle spread over the circle, skipping the downward sector
        local a = (i * 2.399963) % 6.2831853
        if a > 0.9 and a < 2.24 then a = a + 1.5 end
        a = a % 6.2831853
        SL_ANG[i] = a
        SL_COS[i] = math.cos(a)
        SL_SIN[i] = math.sin(a)
        SL_PH[i]  = (i * 0.6180339) % 1.0
    end
end

function Hud.speedlines(sp, boosting)
    if sp < 0.70 and boosting == 0 then return end
    local cnt = math.floor((sp - 0.70) / 0.30 * 20 + 0.5)
    if cnt > 20 then cnt = 20 end
    local rate = 0.040 + sp * 0.050
    local thick = 0.20
    local lenk = 1.0
    local col = 0x90FFFFFF
    if boosting == 1 then
        -- boost: every streak, thicker, longer, brighter, faster; the first
        -- moments after a pad are a full burst
        cnt = SL_N
        rate = 0.170
        thick = 0.34
        lenk = 1.7
        col = 0xE0FFFFFF
        if PL_BOOST > BOOST_FRAMES - 28 then
            lenk = 2.4
            thick = 0.46
        end
    end
    local tt = (system.frames() * rate) % 1.0
    ioports.gpu.texture = TEX_MAIN
    ioports.gpu.region = REGION_SOLID
    ioports.gpu.multiply = col
    ioports.gpu.scaleY = thick
    for i = 1, cnt do
        local u = (tt + SL_PH[i]) % 1.0
        local r = 170 + u * u * 280
        local len = (14 + u * 110) * lenk
        local x = HALF_W + SL_COS[i] * r
        local y = 150 + SL_SIN[i] * r
        if x > -60 and x < 700 and y > -60 and y < 420 then
            ioports.gpu.x = x
            ioports.gpu.y = y
            ioports.gpu.scaleX = len / 8
            ioports.gpu.angle = ROT_SIGN * SL_ANG[i]
            ioports.gpu.draw("rotozoom")
        end
    end
    ioports.gpu.multiply = 0xFFFFFFFF
end
