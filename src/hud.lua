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


-- ----------------------------------------------------------------------------
-- Track minimap.  The outline is integrated from TRK_CURVE (heading += curve),
-- forced to close, fitted into a box and kept as MM_PTS points; it is rebuilt
-- once per Track.load.  Per frame it costs MM_PTS line draws plus one dot per
-- craft, so MM_PTS is the knob if the GPU budget gets tight.
-- ----------------------------------------------------------------------------
MM_PTS    = 28
MM_W      = 76            -- drawing box inside the panel
MM_H      = 54
MM_SERIAL = -1
MM_X = {}
MM_Y = {}

function Hud.minimap_build()
    local N = TRK_N
    if N < 8 then return end
    local sum = 0
    local sabs = 0
    for i = 0, N - 1 do
        local c = TRK_CURVE[i]
        sum = sum + c
        sabs = sabs + (c < 0 and -c or c)
    end
    local base = sum < 0 and -sum or sum
    if base < sabs * 0.5 then base = sabs * 0.5 end
    if base < 0.001 then base = 1 end
    local K = 6.2831853 / base
    -- integrate at PTS*4 resolution (every step is N/(PTS*4) segments long)
    local steps = MM_PTS * 4
    local h = 0
    local x = 0
    local y = 0
    local RX = {}
    local RY = {}
    local per = N / steps
    for s = 0, steps - 1 do
        RX[s] = x
        RY[s] = y
        local c = 0
        local i0 = math.floor(s * per)
        local i1 = math.floor((s + 1) * per) - 1
        for i = i0, i1 do c = c + TRK_CURVE[i] end
        h = h + c * K * 0.5
        x = x + math.cos(h)
        y = y + math.sin(h)
        h = h + c * K * 0.5
    end
    -- close the loop: spread the end-point error over the whole lap
    local minx = 1e9
    local maxx = -1e9
    local miny = 1e9
    local maxy = -1e9
    for s = 0, steps - 1 do
        RX[s] = RX[s] - x * s / steps
        RY[s] = RY[s] - y * s / steps
        if RX[s] < minx then minx = RX[s] end
        if RX[s] > maxx then maxx = RX[s] end
        if RY[s] < miny then miny = RY[s] end
        if RY[s] > maxy then maxy = RY[s] end
    end
    local w = maxx - minx
    local hh = maxy - miny
    if w < 1 then w = 1 end
    if hh < 1 then hh = 1 end
    local sc = MM_W / w
    if MM_H / hh < sc then sc = MM_H / hh end
    local ox = -(minx + maxx) * 0.5 * sc
    local oy = -(miny + maxy) * 0.5 * sc
    for j = 0, MM_PTS - 1 do
        MM_X[j] = RX[j * 4] * sc + ox
        MM_Y[j] = RY[j * 4] * sc + oy
    end
    MM_SERIAL = TRK_SERIAL
end

-- one solid-colour dot / line piece, centred on screen x, y
function Hud.mm_dot(x, y, size, col)
    ioports.gpu.multiply = col
    ioports.gpu.scaleX = size
    ioports.gpu.scaleY = size
    ioports.gpu.angle = 0
    ioports.gpu.x = x
    ioports.gpu.y = y
    ioports.gpu.draw("rotozoom")
end

-- position of lap-distance z (continuous across laps) in screen space
function Hud.mm_pos(z, cx, cy)
    local f = (z / (SEG_LEN * TRK_N)) % 1.0 * MM_PTS
    local j = math.floor(f)
    local t = f - j
    local j2 = j + 1
    if j2 >= MM_PTS then j2 = 0 end
    MM_PX = cx + MM_X[j] + (MM_X[j2] - MM_X[j]) * t
    MM_PY = cy + MM_Y[j] + (MM_Y[j2] - MM_Y[j]) * t
end

function Hud.minimap(cx, cy)
    if MM_SERIAL ~= TRK_SERIAL then Hud.minimap_build() end
    if MM_SERIAL ~= TRK_SERIAL then return end
    Hud.panel(cx - 46, cy - 31, cx + 46, cy + 31)
    ioports.gpu.texture = TEX_MAIN
    ioports.gpu.region = REGION_SOLID
    -- outline
    local col = rgba(190, 170, 235, 230)
    ioports.gpu.multiply = col
    ioports.gpu.scaleY = 0.18
    for j = 0, MM_PTS - 1 do
        local j2 = j + 1
        if j2 >= MM_PTS then j2 = 0 end
        local ax = MM_X[j]
        local ay = MM_Y[j]
        local dx = MM_X[j2] - ax
        local dy = MM_Y[j2] - ay
        local len = math.sqrt(dx * dx + dy * dy)
        ioports.gpu.scaleX = (len + 1.0) / 8
        ioports.gpu.angle = ROT_SIGN * math.atan2(dy, dx)
        ioports.gpu.x = cx + ax + dx * 0.5
        ioports.gpu.y = cy + ay + dy * 0.5
        ioports.gpu.draw("rotozoom")
    end
    -- start/finish tick
    Hud.mm_dot(cx + MM_X[0], cy + MM_Y[0], 0.5, rgba(255, 255, 255))
    -- rivals (their own colours), then the player on top
    for i = 0, RIVAL_COUNT - 1 do
        Hud.mm_pos(RIV_Z[i], cx, cy)
        Hud.mm_dot(MM_PX, MM_PY, 0.55, rgba(40, 30, 60))
        Hud.mm_dot(MM_PX, MM_PY, 0.38, rgba(RIV_R[i], RIV_G[i], RIV_B[i]))
    end
    Hud.mm_pos(PL_Z, cx, cy)
    Hud.mm_dot(MM_PX, MM_PY, 1.00, rgba(255, 255, 255))
    Hud.mm_dot(MM_PX, MM_PY, 0.70, rgba(255, 220, 40))
    Hud.mm_dot(MM_PX, MM_PY, 0.34, rgba(255, 50, 50))
    ioports.gpu.multiply = 0xFFFFFFFF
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
    -- and above it: the track, with you (yellow/red) and the rivals
    Hud.minimap(SCREEN_W - 56, SCREEN_H - 96)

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
SL_T   = 0          -- animation phase 0..1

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
    local col = TH_SL_COL
    if boosting == 1 then
        -- boost: every streak, thicker, longer, brighter, faster; the first
        -- moments after a pad are a full burst
        cnt = SL_N
        rate = 0.170
        thick = 0.34
        lenk = 1.7
        col = TH_SL_COLB
        if PL_BOOST > BOOST_FRAMES - 28 then
            lenk = 2.4
            thick = 0.46
        end
    end
    -- The phase is ACCUMULATED.  (It used to be frames * rate: whenever the speed
    -- changed, the whole pattern jumped by frames * dRate, so easing off made the
    -- streaks appear to run backwards.)
    SL_T = (SL_T + rate) % 1.0
    local tt = SL_T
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
