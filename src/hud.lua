-- ============================================================================
-- HUD
--
-- Text is drawn with print() (BIOS font, 10 px per character).  print() takes
-- a number directly without allocating, but `"POS " .. n` would allocate a
-- new string every frame and v32lua never frees them -- so every label is a
-- literal and every number is its own print() call.  Words come from T(id)
-- (src/lang.lua), which is a table lookup, so they never allocate either; a
-- label of any width is followed by its number at x + 10 * #label + 10.
-- ============================================================================

Hud = {}

HUD_TOAST = ""
HUD_TOAST_T = 0

-- (finishing places 1ST..8TH are strings S_PLACE + n in src/lang.lua)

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
-- Track minimap: a baked outline per course, one line draw per point plus a
-- few draws per craft.
-- ----------------------------------------------------------------------------
MM_PTS    = MM_NPTS       -- points per outline (src/minimap_gen.lua); draw calls = MM_PTS + dots
MM_CORNER = 1     -- 1 = upper right, under the top bar; 0 = lower right, above the BANK gauge
MM_SERIAL = -1
MM_X = {}
MM_Y = {}
MM_T = {}         -- lap fraction (0..1) of each outline point
MM_B = {}         -- MM_B[b] = last point at or before lap fraction b / MM_NB
MM_PX = 0
MM_PY = 0

-- The outlines are baked by tools/gen_courses.py from the same designed layouts the
-- courses are built from, so they are the true shape.  Points are spaced by distance
-- and turning (denser in the bends), each with its lap fraction.
function Hud.minimap_build()
    local d = MM_DATA[TRK_COURSE]
    local t = MM_TDATA[TRK_COURSE]
    local b = MM_BDATA[TRK_COURSE]
    for j = 0, MM_PTS - 1 do
        MM_X[j] = d[j * 2 + 1]
        MM_Y[j] = d[j * 2 + 2]
        MM_T[j] = t[j + 1]
    end
    for j = 0, MM_NB - 1 do
        MM_B[j] = b[j + 1]
    end
    MM_SERIAL = TRK_SERIAL
end

-- one dot centred on screen x, y, in the multiply colour the caller has set.
-- (The colour must be assigned to ioports.gpu.multiply right where rgba() is
-- called: passed through a function argument it came out black.)
function Hud.mm_dot(x, y, size)
    ioports.gpu.scaleX = size
    ioports.gpu.scaleY = size
    ioports.gpu.angle = 0
    ioports.gpu.x = x
    ioports.gpu.y = y
    ioports.gpu.draw("rotozoom")
end

-- position of lap-distance z (continuous across laps) in screen space: find the
-- outline points either side of its lap fraction (bucket, then a step or two) and
-- interpolate between them by lap fraction
function Hud.mm_pos(z, cx, cy)
    local f = (z / (SEG_LEN * TRK_N)) % 1.0
    local b = math.floor(f * MM_NB)
    if b >= MM_NB then b = MM_NB - 1 end
    if b < 0 then b = 0 end
    local j = MM_B[b]
    while j + 1 < MM_PTS and MM_T[j + 1] <= f do j = j + 1 end
    local j2 = j + 1
    local t1 = 1.0
    if j2 >= MM_PTS then
        j2 = 0
    else
        t1 = MM_T[j2]
    end
    local t = (f - MM_T[j]) / (t1 - MM_T[j])
    MM_PX = cx + MM_X[j] + (MM_X[j2] - MM_X[j]) * t
    MM_PY = cy + MM_Y[j] + (MM_Y[j2] - MM_Y[j]) * t
end

function Hud.minimap(cx, cy)
    if MM_SERIAL ~= TRK_SERIAL then Hud.minimap_build() end
    if MM_SERIAL ~= TRK_SERIAL then return end
    -- backing: a dark, nearly opaque panel with a light border, so the pale
    -- outline reads on every theme
    rectfill(cx - 46, cy - 31, cx + 46, cy + 31, rgba(150, 140, 200, 255))
    rectfill(cx - 45, cy - 30, cx + 45, cy + 30, rgba(8, 6, 20, 225))
    ioports.gpu.texture = TEX_MAIN
    ioports.gpu.region = REGION_SOLID
    -- outline (light on every theme)
    ioports.gpu.multiply = rgba(235, 242, 255, 255)
    ioports.gpu.scaleY = 0.25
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
    ioports.gpu.multiply = rgba(255, 255, 255)
    Hud.mm_dot(cx + MM_X[0], cy + MM_Y[0], 0.5)
    -- rivals (their own colours), then the player on top
    for i = 0, RIVAL_COUNT - 1 do
        Hud.mm_pos(RIV_Z[i], cx, cy)
        ioports.gpu.multiply = rgba(255, 255, 255)
        Hud.mm_dot(MM_PX, MM_PY, 0.62)
        ioports.gpu.multiply = rgba(RIV_R[i], RIV_G[i], RIV_B[i])
        Hud.mm_dot(MM_PX, MM_PY, 0.42)
    end
    Hud.mm_pos(PL_Z, cx, cy)
    ioports.gpu.multiply = rgba(255, 255, 255)
    Hud.mm_dot(MM_PX, MM_PY, 1.00)
    ioports.gpu.multiply = rgba(255, 220, 40)
    Hud.mm_dot(MM_PX, MM_PY, 0.70)
    ioports.gpu.multiply = rgba(255, 50, 50)
    Hud.mm_dot(MM_PX, MM_PY, 0.34)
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
        print(cx - 30, cy + 8, T(S_LEFT))
        Hud.num(cx - 20, cy + 8, -deg)
    else
        print(cx - 30, cy + 8, T(S_RIGHT))
        Hud.num(cx - 20, cy + 8, deg)
    end
end

function Hud.draw_race()
    ioports.gpu.multiply = 0xFFFFFFFF

    -- top bar
    Hud.panel(0, 0, SCREEN_W - 1, 30)
    -- (columns at 10 / 165 / 330 / 490; the widest label of the three languages
    -- keeps every column clear of the next and the BEST time inside x = 639)
    local lx = 0
    print(10, 8, T(S_POS))
    Hud.num(50, 8, PL_PLACE)
    print(60, 8, "/8")
    local lab = T(S_LAP)
    print(165, 8, lab)
    lx = 165 + #lab * 10 + 10
    local lap = PL_LAP
    if lap > RACE_LAPS then lap = RACE_LAPS end
    Hud.num(lx, 8, lap)
    print(lx + 10, 8, "/")
    Hud.num(lx + 20, 8, RACE_LAPS)
    lab = T(S_TIME)
    print(330, 8, lab)
    Hud.time(330 + #lab * 10 + 10, 8, PL_TIME)
    lab = T(S_BESTLAP)
    print(490, 8, lab)
    lx = 490 + #lab * 10 + 10
    if PL_BEST_LAP > 0 then
        Hud.time(lx, 8, PL_BEST_LAP)
    else
        print(lx, 8, "-:--.--")
    end

    -- bottom: speed
    Hud.panel(0, SCREEN_H - 40, 232, SCREEN_H - 1)
    Hud.speedbar(8, SCREEN_H - 30, PL_V / BOOST_SPEED)
    Hud.num(8, SCREEN_H - 16, PL_V * SPEED_TO_KMH)
    print(58, SCREEN_H - 16, T(S_KMH))
    if PL_BOOST > 0 then
        print(120, SCREEN_H - 16, T(S_BOOST))
        rectfill(172, SCREEN_H - 14, 172 + 56 * PL_BOOST / BOOST_FRAMES, SCREEN_H - 6, rgba(255, 220, 60))
    end

    -- bottom right: attitude gauge
    Hud.attitude(SCREEN_W - 56, SCREEN_H - 30, PL_ROLL, PL_BANK)
    Hud.center(SCREEN_W - 56, SCREEN_H - 58, T(S_BANK))
    -- the track, with you (yellow/red) and the rivals
    if MM_CORNER == 1 then
        Hud.minimap(SCREEN_W - 56, 66)
    else
        Hud.minimap(SCREEN_W - 56, SCREEN_H - 96)
    end

    -- toast
    if HUD_TOAST_T > 0 then
        Hud.center(HALF_W, 56, HUD_TOAST)
    end
end

function Hud.draw_debug(cpu, gpu_left)
    local used = (9 * SCREEN_W * SCREEN_H - gpu_left) / (SCREEN_W * SCREEN_H)
    rectfill(0, 34, 140, 74, rgba(0, 0, 0, 150))
    -- (each number sits right against its neighbours: no gaps)
    print(6, 38, "CPU")
    local c = math.floor(cpu / 2500)
    if c > 999 then c = 999 end
    local x = 46
    if c >= 10 then x = x + 10 end
    if c >= 100 then x = x + 10 end
    Hud.num(46, 38, c)
    print(x + 10, 38, "%")
    print(6, 54, "GPU")
    Hud.num(46, 54, math.floor(used))
    print(56, 54, ".")
    Hud.num(66, 54, math.floor(used * 10) % 10)
    print(76, 54, "/9 Q")
    Hud.num(116, 54, RD_QUALITY)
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

SL_BE = 0           -- boost ease 0..1 (tunnel-vision streaks grow in/out over ~12 frames)

function Hud.speedlines(sp, boosting)
    if boosting == 1 then
        SL_BE = SL_BE + 0.075
        if SL_BE > 1 then SL_BE = 1 end
    elseif SL_BE > 0 then
        SL_BE = SL_BE - 0.075
        if SL_BE < 0 then SL_BE = 0 end
    end
    local be = SL_BE
    if sp < 0.70 and be <= 0 then return end
    local cnt = math.floor((sp - 0.70) / 0.30 * 20 + 0.5)
    if cnt > 20 then cnt = 20 end
    if cnt < 0 then cnt = 0 end
    local rate = 0.040 + sp * 0.050
    local thick = 0.20
    local lenk = 1.0
    local push = 0
    local cr, cg, cb, ca = TH_SL_R, TH_SL_G, TH_SL_B, TH_SL_AC
    if be > 0 then
        -- boost: every streak, longer, faster, pushed out toward the screen
        -- edges so the middle stays clear (tunnel vision); the first moments
        -- after a pad are a fuller burst.  Thin, so the drawn area stays level.
        local burst = (PL_BOOST - (BOOST_FRAMES - 40)) / 12
        if burst < 0 then burst = 0 end
        if burst > 1 then burst = 1 end
        cnt = cnt + (SL_N - cnt) * be
        rate = rate + (0.170 - rate) * be
        thick = 0.20 + (0.34 + burst * 0.08 - 0.20) * be
        lenk = 1.0 + (6.0 + burst * 1.5) * be
        push = -80 * be
        if be > 0.5 then cr = TH_SL_RB; cg = TH_SL_GB; cb = TH_SL_BB; ca = TH_SL_AB end
    end
    -- The phase is ACCUMULATED.  (It used to be frames * rate: whenever the speed
    -- changed, the whole pattern jumped by frames * dRate, so easing off made the
    -- streaks appear to run backwards.)
    SL_T = (SL_T + rate) % 1.0
    local tt = SL_T
    ioports.gpu.texture = TEX_MAIN
    ioports.gpu.region = REGION_SOLID
    ioports.gpu.multiply = rgba(cr, cg, cb, ca)
    ioports.gpu.scaleY = thick
    for i = 1, math.floor(cnt + 0.5) do
        local u = (tt + SL_PH[i]) % 1.0
        local len0 = 14 + u * 110
        local len = len0 * lenk
        -- the inner end stays put (plus the push), the outer end runs on
        local r = 170 + u * u * 280 + (len - len0) * 0.5 + push
        local x = HALF_W + SL_COS[i] * r
        local y = 150 + SL_SIN[i] * r
        -- cull on the streak's INNER end: a long streak's centre is far off screen
        local ri = r - len * 0.5
        local xi = HALF_W + SL_COS[i] * ri
        local yi = 150 + SL_SIN[i] * ri
        if xi > -20 and xi < 660 and yi > -20 and yi < 380 then
            ioports.gpu.x = x
            ioports.gpu.y = y
            ioports.gpu.scaleX = len / 8
            ioports.gpu.angle = ROT_SIGN * SL_ANG[i]
            ioports.gpu.draw("rotozoom")
        end
    end
    ioports.gpu.multiply = 0xFFFFFFFF
end
