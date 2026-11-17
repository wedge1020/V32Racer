-- ============================================================================
-- TRACK
--
-- A course is a ring of fixed-length segments.  Per segment i (0-based):
--
--   TRK_CURVE[i]  how hard the road bends at i   (0 straight; + = right, - = left;
--                 2 gentle, 4 medium, 6 tight)
--   TRK_HILL[i]   road height (world units) at the START of segment i
--   TRK_BANK[i]   roll of the road surface at the start of segment i, radians
--                 (+ = the RIGHT edge is lower, i.e. the road leans right,
--                  which is the correct way to bank a right-hand curve)
--   TRK_PROP[i]   pad_lane*4096 + left_id*64 + right_id (pad_lane 0 = none, 1/2/3 = left/centre/right boost pad,
--                 4/5/6 = EASY lead-in marker for a pad in that lane: see Track.mark_leadin)
--
-- The arrays are allocated once (MAX_SEGS entries) and rewritten by
-- Track.load(), because v32lua has no garbage collector: nothing here
-- allocates after start-up.
--
-- Courses are written with Track.sec(), which eases the curve, the hill and
-- the bank in and out together, so a banked corner rolls in smoothly, holds,
-- and rolls back out.
-- ============================================================================

Track = {}

TRK_CURVE = {}
TRK_HILL  = {}
TRK_BANK  = {}
TRK_S     = 1          -- section length scale (LEN_SCALE) for the course being built
TRK_RX    = {}          -- barrel-roll angle of segment i, radians (0..2pi): only the world outside the road turns by it
TRK_PROP  = {}
TRK_N     = 0          -- segments in the loaded course
TRK_COURSE = 0         -- course number last loaded
TRK_SERIAL = 0         -- bumped by every Track.load (the HUD minimap rebuilds on change)
TRK_LEN   = 0          -- TRK_N * SEG_LEN
TRK_Y     = 0          -- builder: current road height
TRK_SEED  = 1
TRK_COURSE = 0

-- Per-course scenery theme (set by Track.load)
TH_BACKDROP = 0        -- REGION_BG_*
TH_SUN      = 1        -- 1 = draw the sun / planet sprite (TH_SUN_*)
TH_SUN_REG  = 0        -- its region (second texture)
TH_SUN_U    = 150      -- horizontal offset from screen centre
TH_SUN_V    = -64      -- vertical offset from the horizon
TH_SUN_S    = 1.1      -- scale
TH_DR_N     = 0        -- 0 = no drifting sprites (clouds, fish, satellites ...), else drawn
TH_DR_A     = 0        -- the two drifting-sprite regions
TH_DR_B     = 0
TH_DR_SC    = 1.0
TH_DR_VA    = 1.0      -- speed multiplier of the two drifting-sprite types
TH_DR_VB    = 1.0
TH_DR_BOB   = 0        -- vertical bob, pixels
TH_DR_MUL   = 0xFFFFFFFF
TRK_XWK = {}                 -- NEON SPIRE: 1 on the segments of a crosswalk (Road.crosswalk)
TRK_FNC = {}                 -- MOO MEADOWS: 1 where the road edge is fenced (Road.fenceline)
TRK_XING = {}; TRK_XN = 0   -- MOO MEADOWS cow crossings: segment of each fence gap
TRK_OV0 = -1; TRK_OV1 = -1   -- STAR FRONT: segments over which the spiral's upper turn hangs overhead
TRK_HASRX   = false    -- the course has at least one barrel roll
TRK_NB      = 0        -- number of barrel rolls
TRK_BARREL  = {}       -- first segment of each
TH_VOID     = 0        -- 1 = no ground at all (the track floats in space)
-- Anime speed lines (Hud.speedlines): colour at cruising speed and while boosting.
-- Packed words from rgba() -- NOT hex literals in a variable, which float32 rounds.
-- Dark ink reads best on the bright courses; the night and space courses use white.
TH_SL_R = 0; TH_SL_G = 0; TH_SL_B = 0   -- ink components (packed with rgba() at the draw)
TH_SL_AC = 150; TH_SL_AB = 235          -- alpha at cruise / boost
TH_SL_RB = 0; TH_SL_GB = 0; TH_SL_BB = 0 -- boost ink
TH_STARS    = 0
-- Sky gradient (top, mid, horizon), ground (two alternating shades), fog
TH_SKY0_R = 0; TH_SKY0_G = 0; TH_SKY0_B = 0
TH_SKY1_R = 0; TH_SKY1_G = 0; TH_SKY1_B = 0
TH_SKY2_R = 0; TH_SKY2_G = 0; TH_SKY2_B = 0
TH_GR1_R = 0; TH_GR1_G = 0; TH_GR1_B = 0
TH_GR2_R = 0; TH_GR2_G = 0; TH_GR2_B = 0
TH_FOG_R = 0; TH_FOG_G = 0; TH_FOG_B = 0
TH_WINDMILLS = 0       -- 1 = spin sails over the backdrop's windmills (MOO MEADOWS)
TH_BATTLE = 0          -- 1 = the staged space battle over the backdrop (STAR FRONT, Road.draw_battle)
TH_BGTEX = 0           -- texture of the backdrop strip (TEX_B; TEX_MAIN for STAR FRONT) ...
TH_BGWR = 0            -- ... and the scratch region its window is drawn through on that texture
TH_ROADSET = 0         -- which baked road strip set (REGION_ROAD_<set>_<parity>)
TH_RD1 = 0             -- asphalt shade, even stripes
TH_RD2 = 0             -- asphalt shade, odd stripes

COURSE_NAME = {}
COURSE_NAME[0] = "SUNSET COAST"
COURSE_NAME[1] = "RED MESA RUN"
COURSE_NAME[2] = "NEON SPIRE"
COURSE_NAME[3] = "SKYLOOP"
COURSE_NAME[4] = "REEF RUSH"
COURSE_NAME[5] = "ORBIT RUN"
COURSE_NAME[6] = "MOO MEADOWS"
COURSE_BLURB = {}
COURSE_BLURB[0] = "EASY  - gentle banked curves"
COURSE_BLURB[1] = "MEDIUM - hills and long banks"
COURSE_BLURB[2] = "HARD  - steep banks, tight turns"
COURSE_BLURB[3] = "EXPERT - the road rolls, even on the straights"
COURSE_BLURB[4] = "MEDIUM - underwater swells and sweeping bends"
COURSE_BLURB[5] = "HARD  - deep space, barrel rolls"
COURSE_BLURB[6] = "EASY  - cows, hay and gentle hills"
COURSE_NAME[7] = "STAR FRONT"
COURSE_BLURB[7] = "EXPERT - a space battle and a spiral dive"

PROP_OFF = {}          -- lateral distance (half-road units) a prop of each kind stands at
PROP_JS  = {}          -- extra scatter: each segment pushes a prop out by 0..4 * PROP_JS[kind]

function Track.init()
    for i = 0, MAX_SEGS - 1 do
        TRK_CURVE[i] = 0
        TRK_HILL[i]  = 0
        TRK_BANK[i]  = 0
        TRK_RX[i]    = 0
        TRK_PROP[i]  = 0
        TRK_FNC[i]   = 0
        TRK_XWK[i]   = 0
    end
    for k = 1, PROP_COUNT do
        PROP_OFF[k] = 1.30 + (PROP_K[k] * REGION_W[PROP_REGION[k]]) * 0.5 / ROAD_HALF
        PROP_JS[k]  = 0.20
    end
    -- MOO MEADOWS: the animals and farm buildings wander well away from the
    -- road (fences stay put, hugging it)
    PROP_JS[PROP_COW_A] = 0.60; PROP_JS[PROP_COW_B] = 0.60; PROP_JS[PROP_CALF] = 0.60
    PROP_JS[PROP_HAYBALE] = 0.45; PROP_JS[PROP_SUNFLOWER] = 0.40
    PROP_JS[PROP_BARN] = 0.40; PROP_JS[PROP_WINDMILL] = 0.40
    PROP_JS[PROP_COWSIGN] = 0.0
end

function Track.reset()
    for i = 0, MAX_SEGS - 1 do
        TRK_CURVE[i] = 0
        TRK_HILL[i]  = 0
        TRK_BANK[i]  = 0
        TRK_RX[i]    = 0
        TRK_PROP[i]  = 0
        TRK_FNC[i]   = 0
        TRK_XWK[i]   = 0
    end
    TRK_N = 0
    TRK_Y = 0
    TRK_SEED = 1
end

-- Tiny deterministic generator (period 65536; every intermediate stays far
-- below 2^24, so it is exact in float32).
function Track.rnd()
    TRK_SEED = (TRK_SEED * 75 + 74) % 65537
    return TRK_SEED / 65537
end

-- Smooth 0..1 ramp.
function Track.ease(t)
    return (1 - math.cos(t * 3.14159265)) * 0.5
end

-- Append a road section: `enter` segments easing the curve/bank in, `hold`
-- segments at full value, `leave` segments easing back out.  `hill` is the
-- total change in road height over the whole section.
function Track.sec(enter, hold, leave, curve, hill, bank)
    enter = math.floor(enter * TRK_S + 0.5)
    hold  = math.floor(hold  * TRK_S + 0.5)
    leave = math.floor(leave * TRK_S + 0.5)
    if enter + hold + leave < 1 then hold = 1 end
    local total = enter + hold + leave
    local y0 = TRK_Y
    local n = TRK_N
    for i = 0, total - 1 do
        local e = 1
        if i < enter then
            e = Track.ease(i / enter)
        elseif i >= enter + hold then
            e = 1 - Track.ease((i - enter - hold + 1) / leave)
        end
        TRK_CURVE[n] = curve * e
        TRK_BANK[n]  = bank * e
        TRK_RX[n]    = 0
        TRK_HILL[n]  = y0 + hill * Track.ease(i / total)
        n = n + 1
    end
    TRK_N = n
    TRK_Y = y0 + hill
end

function Track.straight(n)
    Track.sec(0, n, 0, 0, 0, 0)
end

-- A banked section that is NOT a curve: the road rolls while running straight
-- (the "stunt" bank).  bank in radians, ramps in over `enter`, out over `leave`.
function Track.roll(enter, hold, leave, bank)
    Track.sec(enter, hold, leave, 0, 0, bank)
end

-- A barrel roll, felt from inside: over `n` segments (dir = 1 clockwise, -1
-- anticlockwise) the world turns one whole revolution relative to the road,
-- while the road ahead stays ordinary road.  The total turn T eases 0 -> 2pi
-- along the section; part of it is carried by an ordinary bank,
-- TRK_BANK = BARREL_BANK * sin(T/2) (it steepens on the way in, is steepest
-- upside down and unwinds on the way out), the rest by TRK_RX = T - bank, the
-- angle the sky/backdrop are rolled by.  bank + RX == T, so the horizon turns
-- smoothly and only ever one way, starting as soon as the craft enters.
-- Straight and level; the road and craft never leave the screen.
BARREL_BANK = 0.80
function Track.barrel(n, dir)
    local y0 = TRK_Y
    local m = TRK_N
    TRK_HASRX = true
    TRK_BARREL[TRK_NB] = m
    TRK_NB = TRK_NB + 1
    for i = 0, n - 1 do
        TRK_CURVE[m] = 0
        TRK_HILL[m]  = y0
        local t = 6.2831853 * Track.ease(i / (n - 1))
        local b = BARREL_BANK * math.sin(t * 0.5)
        if dir < 0 then t = -t; b = -b end
        local a = t - b
        if a < 0 then a = a + 6.2831853 end
        if i == n - 1 then a = 0; b = 0 end  -- one whole turn == none: the next piece starts level
        TRK_BANK[m] = b
        TRK_RX[m] = a
        m = m + 1
    end
    TRK_N = m
end

-- Bring the road back to its starting height so the lap joins up.
function Track.close()
    local d = -TRK_Y
    if d > 400 or d < -400 then
        Track.sec(0, 60, 0, 0, d, 0)
    else
        Track.sec(0, 12, 0, 0, d, 0)
    end
end

-- Boost pad on segments seg .. seg+len-1 in lane (-1 left, 0 centre, 1 right).
function Track.pad(seg, len, lane)
    seg = math.floor(seg * TRK_S)
    len = math.floor(len * TRK_S + 0.5)
    Track.pad_raw(seg, len, lane)
end

function Track.pad_raw(seg, len, lane)
    for i = seg, seg + len - 1 do
        TRK_PROP[i] = TRK_PROP[i] % 4096 + (lane + 2) * 4096
    end
end

-- EASY only: advance markers in the lane of each boost pad.  TRK_PROP flag 4/5/6 =
-- marker in the left / centre / right lane (flags 1..3 are pads; nothing but the
-- renderer looks at 4..6, and Player ignores them).  Marked on segments 2..40
-- before a pad (every 2nd one in the last 12, every 3rd beyond).  Called by
-- Track.load and whenever the difficulty changes (it clears old marks first).
function Track.mark_leadin()
    local N = TRK_N
    if N <= 0 then return end
    for i = 0, N - 1 do
        if TRK_PROP[i] >= 16384 then TRK_PROP[i] = TRK_PROP[i] % 4096 end
    end
    if DIFFICULTY ~= 0 then return end
    for s = 0, N - 1 do
        local f = math.floor(TRK_PROP[s] / 4096)
        if f >= 1 and f <= 3 and math.floor(TRK_PROP[(s + N - 1) % N] / 4096) ~= f then
            -- (96 segments is about 1.1 s at top speed: the first marker is on
            -- screen before the pad itself comes into view)
            for d = 2, 96 do
                if (d <= 16 and d % 4 == 0) or (d > 16 and d % 8 == 0) then
                    local m = (s + N - d) % N
                    if TRK_PROP[m] < 4096 then TRK_PROP[m] = TRK_PROP[m] + (f + 3) * 4096 end
                end
            end
        end
    end
end

-- Scatter roadside props.  a/b/c are PROP ids (0 = skip); `density` is the
-- chance (0..1) that a given side of a given step gets a prop.
function Track.decorate(a, b, c, step, density)
    for i = 6, TRK_N - 1, step do
        local l = 0
        local r = 0
        if Track.rnd() < density then
            local k = Track.rnd()
            if k < 0.45 then l = a elseif k < 0.8 then l = b else l = c end
        end
        if Track.rnd() < density then
            local k = Track.rnd()
            if k < 0.45 then r = a elseif k < 0.8 then r = b else r = c end
        end
        TRK_PROP[i] = math.floor(TRK_PROP[i] / 4096) * 4096 + l * 64 + r
    end
end

-- Lead-in to every barrel roll: a boost pad, then spiral warning signs on both
-- sides of the road that get closer together as the roll approaches.
function Track.warn_barrels()
    for b = 0, TRK_NB - 1 do
        local m = TRK_BARREL[b]
        Track.pad_raw(m - 46, 8, 0)
        local offs = { 84, 66, 50, 36, 24, 14, 6 }
        for k = 1, 7 do
            local i = m - offs[k]
            if i > 4 then
                local fl = math.floor(TRK_PROP[i] / 4096) * 4096
                TRK_PROP[i] = fl + PROP_WARN * 64 + PROP_WARN
            end
        end
    end
end

-- Corner signs: in every hard bend put chevrons on the OUTSIDE of the curve.
function Track.signs()
    for i = 4, TRK_N - 1, 4 do
        local c = TRK_CURVE[i]
        if c >= 3.4 then
            local p = TRK_PROP[i]
            TRK_PROP[i] = math.floor(p / 4096) * 4096 + PROP_CHEVRON_R * 64 + (p % 64)       -- left side, pointing right
        elseif c <= -3.4 then
            local p = TRK_PROP[i]
            TRK_PROP[i] = math.floor(p / 64) * 64 + PROP_CHEVRON_L   -- right side, pointing left
        end
    end
end

-- ----------------------------------------------------------------------------
-- The courses.  Rough lap time at top speed is segments / 57 seconds.
-- ----------------------------------------------------------------------------
function Track.build_course0()
    -- SUNSET COAST: gentle, wide, a lot of "learn to lean".  Layout, hills and pads:
    -- src/courses_gen.lua (tools/gen_courses.py).
    Track.layout_course0()
    Track.decorate(PROP_SAKURA, PROP_PINE, PROP_PALM, 3, 0.55)
    Track.signs()
    TH_BACKDROP = REGION_BG_HILLS; TH_SUN = 1; TH_VOID = 0; TH_STARS = 0
    TH_DR_N = 8; TH_DR_VA = 1.0; TH_DR_VB = 1.7
    TH_SKY0_R = 86;  TH_SKY0_G = 88;  TH_SKY0_B = 196
    TH_SKY1_R = 238; TH_SKY1_G = 120; TH_SKY1_B = 168
    TH_SKY2_R = 255; TH_SKY2_G = 196; TH_SKY2_B = 140
    TH_GR1_R = 96;  TH_GR1_G = 196; TH_GR1_B = 120
    TH_GR2_R = 84;  TH_GR2_G = 178; TH_GR2_B = 108
    TH_FOG_R = 255; TH_FOG_G = 190; TH_FOG_B = 170
    TH_ROADSET = 0; TH_RD1 = 78; TH_RD2 = 70
end

function Track.build_course1()
    -- RED MESA RUN: long banks, rolling hills.
    -- Layout, hills and pads: src/courses_gen.lua (tools/gen_courses.py).
    Track.layout_course1()
    Track.decorate(PROP_CACTUS, PROP_ROCK, PROP_MESA, 3, 0.55)
    Track.signs()
    TH_BACKDROP = REGION_BG_MESAS; TH_SUN = 1; TH_VOID = 0; TH_STARS = 0
    TH_DR_N = 8; TH_DR_A = REGION_CLOUD_A; TH_DR_B = REGION_BLIMP; TH_DR_SC = 1.0
    TH_DR_VA = 1.0; TH_DR_VB = 0.55; TH_DR_MUL = rgba(255, 210, 184)
    TH_SUN_U = 120; TH_SUN_V = -52; TH_SUN_S = 1.5
    TH_SKY0_R = 70;  TH_SKY0_G = 60;  TH_SKY0_B = 160
    TH_SKY1_R = 238; TH_SKY1_G = 104; TH_SKY1_B = 110
    TH_SKY2_R = 255; TH_SKY2_G = 206; TH_SKY2_B = 120
    TH_GR1_R = 214; TH_GR1_G = 120; TH_GR1_B = 84
    TH_GR2_R = 196; TH_GR2_G = 104; TH_GR2_B = 72
    TH_FOG_R = 255; TH_FOG_G = 176; TH_FOG_B = 130
    TH_ROADSET = 1; TH_RD1 = 82; TH_RD2 = 74
end

function Track.build_course2()
    -- NEON SPIRE: night city, steep banks, tight esses.
    -- Layout, hills and pads: src/courses_gen.lua (tools/gen_courses.py).
    Track.layout_course2()
    Track.decorate(PROP_PYLON, PROP_TOWER, PROP_LAMP, 3, 0.62)
    Track.signs()
    TH_BACKDROP = REGION_BG_CITY; TH_SUN = 0; TH_VOID = 0; TH_STARS = 1
    TH_DR_N = 8; TH_DR_A = REGION_DRONE; TH_DR_B = REGION_BLIMP; TH_DR_SC = 0.9
    TH_DR_VA = 2.6; TH_DR_VB = 0.5; TH_DR_BOB = 3; TH_DR_MUL = rgba(232, 208, 255)
    TH_SKY0_R = 18;  TH_SKY0_G = 8;   TH_SKY0_B = 64
    TH_SKY1_R = 96;  TH_SKY1_G = 30;  TH_SKY1_B = 140
    TH_SKY2_R = 255; TH_SKY2_G = 96;  TH_SKY2_B = 170
    TH_GR1_R = 36;  TH_GR1_G = 26;  TH_GR1_B = 74
    TH_GR2_R = 28;  TH_GR2_G = 20;  TH_GR2_B = 62
    TH_FOG_R = 190; TH_FOG_G = 64;  TH_FOG_B = 150
    TH_ROADSET = 2; TH_RD1 = 84; TH_RD2 = 74
end

function Track.build_course3()
    -- SKYLOOP: a ribbon in the void.  The road rolls hard, even on straights.
    -- Layout, hills and pads: src/courses_gen.lua (tools/gen_courses.py).
    Track.layout_course3()
    Track.decorate(PROP_CRYSTAL, PROP_FLOATROCK, PROP_PYLON, 4, 0.50)
    Track.signs()
    TH_BACKDROP = REGION_BG_SPACE; TH_SUN = 0; TH_VOID = 1; TH_STARS = 1
    TH_DR_N = 6; TH_DR_A = REGION_ISLE; TH_DR_B = REGION_DRONE; TH_DR_SC = 1.0
    TH_DR_VA = 0.5; TH_DR_VB = 2.2; TH_DR_BOB = 4; TH_DR_MUL = rgba(224, 232, 255)
    TH_SKY0_R = 8;   TH_SKY0_G = 10;  TH_SKY0_B = 44
    TH_SKY1_R = 28;  TH_SKY1_G = 40;  TH_SKY1_B = 118
    TH_SKY2_R = 84;  TH_SKY2_G = 120; TH_SKY2_B = 200
    TH_GR1_R = 8;   TH_GR1_G = 6;   TH_GR1_B = 28
    TH_GR2_R = 12;  TH_GR2_G = 8;   TH_GR2_B = 36
    TH_FOG_R = 40;  TH_FOG_G = 24;  TH_FOG_B = 100
    TH_ROADSET = 3; TH_RD1 = 88; TH_RD2 = 78
end

function Track.build_course4()
    -- REEF RUSH: underwater.  Long swells, a huge sweeping carousel and a slalom.
    -- Layout, hills and pads: src/courses_gen.lua (tools/gen_courses.py).
    Track.layout_course4()
    Track.decorate(PROP_KELP, PROP_CORAL, PROP_JELLY, 3, 0.60)
    Track.signs()
    TH_BACKDROP = REGION_BG_REEF; TH_SUN = 0; TH_VOID = 0; TH_STARS = 0
    TH_DR_N = 8; TH_DR_A = REGION_FISH; TH_DR_B = REGION_RAY; TH_DR_SC = 1.0
    TH_DR_VA = 2.4; TH_DR_VB = 0.7; TH_DR_BOB = 5
    TH_SKY0_R = 120; TH_SKY0_G = 226; TH_SKY0_B = 236
    TH_SKY1_R = 48;  TH_SKY1_G = 158; TH_SKY1_B = 214
    TH_SKY2_R = 20;  TH_SKY2_G = 92;  TH_SKY2_B = 164
    TH_GR1_R = 26;  TH_GR1_G = 112; TH_GR1_B = 140
    TH_GR2_R = 20;  TH_GR2_G = 98;  TH_GR2_B = 126
    TH_FOG_R = 30;  TH_FOG_G = 120; TH_FOG_B = 180
    TH_ROADSET = 4; TH_RD1 = 78; TH_RD2 = 70
end

function Track.build_course5()
    -- ORBIT RUN: deep space, a planet on the horizon, three barrel rolls.
    -- Layout, hills and pads: src/courses_gen.lua (tools/gen_courses.py).
    Track.layout_course5()
    Track.decorate(PROP_ASTEROID, PROP_BEACON, PROP_CRYSTAL, 3, 0.50)
    Track.signs()
    TH_BACKDROP = REGION_BG_NEBULA; TH_SUN = 1; TH_VOID = 1; TH_STARS = 1
    TH_SUN_REG = REGION_PLANET; TH_SUN_U = -170; TH_SUN_V = -74; TH_SUN_S = 0.9
    TH_DR_N = 6; TH_DR_A = REGION_SAT; TH_DR_B = REGION_COMET; TH_DR_SC = 1.0
    TH_DR_VA = 0.6; TH_DR_VB = 4.0
    TH_SKY0_R = 6;   TH_SKY0_G = 4;   TH_SKY0_B = 26
    TH_SKY1_R = 40;  TH_SKY1_G = 16;  TH_SKY1_B = 84
    TH_SKY2_R = 112; TH_SKY2_G = 40;  TH_SKY2_B = 146
    TH_GR1_R = 8;   TH_GR1_G = 6;   TH_GR1_B = 26
    TH_GR2_R = 6;   TH_GR2_G = 4;   TH_GR2_B = 20
    TH_FOG_R = 70;  TH_FOG_G = 34;  TH_FOG_B = 120
    TH_ROADSET = 5; TH_RD1 = 78; TH_RD2 = 70
end

-- Roadside prop for MOO MEADOWS.  zone 0 = cow pasture, 1 = orchard, 2 = farmyard.
function Track.meadow_pick(zone)
    local k = Track.rnd()
    if zone == 0 then
        if k < 0.30 then return PROP_COW_A end
        if k < 0.55 then return PROP_COW_B end
        if k < 0.68 then return PROP_CALF end
        if k < 0.82 then return PROP_COW_A end
        if k < 0.92 then return PROP_HAYBALE end
        return PROP_SUNFLOWER
    elseif zone == 1 then
        if k < 0.34 then return PROP_BUSHTREE end
        if k < 0.58 then return PROP_SAKURA end
        if k < 0.80 then return PROP_PINE end
        if k < 0.92 then return PROP_SUNFLOWER end
        return PROP_COW_B
    end
    if k < 0.12 then return PROP_BARN end
    if k < 0.22 then return PROP_BARN end        -- (windmills live on the horizon, where their sails can be seen turning)
    if k < 0.46 then return PROP_HAYBALE end
    if k < 0.64 then return PROP_COW_B end
    if k < 0.82 then return PROP_SUNFLOWER end
    return PROP_COW_A
end

-- Scenery in stretches: a few dozen segments of cow pasture, then an orchard,
-- then a farmyard with a barn or a windmill, and so on (pastures come twice as often).
-- MOO MEADOWS: both sides of the road are fenced (a white strip just off the edge and a post every 6th segment),
-- except at the four cow crossings, where two panels are left out on each side.
-- Pasture, orchard and farmyard scenery stands between the panels.
function Track.decorate_meadow()
    -- the crossing spots: near these fractions of the lap, on a gentle straight
    for k = 0, 3 do
        local seg = math.floor(TRK_N * (0.21 + k * 0.23))
        for j = 0, 80 do
            local m = (seg + j) % TRK_N
            if TRK_CURVE[m] < 1.0 and TRK_CURVE[m] > -1.0 and TRK_PROP[m] < 4096 then
                seg = m
                break
            end
        end
        TRK_XING[k] = seg
    end
    TRK_XN = 4
    local zone = 0
    local left = 0
    for i = 6, TRK_N - 1, 3 do
        if left <= 0 then
            zone = math.floor(Track.rnd() * 3.99)
            if zone == 3 then zone = 0 end
            left = 10 + math.floor(Track.rnd() * 14)
        end
        left = left - 1
        local f = PROP_FENCE
        if i % 6 ~= 0 then f = 0 end               -- a post every 6th segment
        for k = 0, TRK_XN - 1 do
            local d = i - TRK_XING[k]
            if d >= -5 and d <= 5 then f = 0 end
        end
        -- the white strip along the edge, in every segment but the crossings' gaps
        for j = i, i + 2 do
            local fl = 1
            for k = 0, TRK_XN - 1 do
                local d = j - TRK_XING[k]
                if d >= -6 and d <= 6 then fl = 0 end
            end
            if j < TRK_N then TRK_FNC[j] = fl end
        end
        TRK_PROP[i] = math.floor(TRK_PROP[i] / 4096) * 4096 + f * 64 + f
        -- 'cow crossing' signs, both sides, two of them (about 26 and 11 segments, i.e. ~5000 and ~2000 units) before each gap
        -- (they stand in the otherwise unused i + 2 slot)
        for k = 0, TRK_XN - 1 do
            local d = TRK_XING[k] - (i + 2)
            if (d >= 25 and d <= 27) or (d >= 10 and d <= 12) then
                TRK_PROP[i + 2] = math.floor(TRK_PROP[i + 2] / 4096) * 4096 + PROP_COWSIGN * 64 + PROP_COWSIGN
            end
        end
        -- scenery in between
        local dens = 0.62
        if zone == 1 then dens = 0.50 end
        local l = 0
        local r = 0
        if Track.rnd() < dens then l = Track.meadow_pick(zone) end
        if Track.rnd() < dens then r = Track.meadow_pick(zone) end
        if l == PROP_FENCE then l = 0 end
        if r == PROP_FENCE then r = 0 end
        TRK_PROP[i + 1] = math.floor(TRK_PROP[i + 1] / 4096) * 4096 + l * 64 + r
    end
end

-- NEON SPIRE: a few zebra crossings (three segments long) on the gentle straights, clear of the
-- boost pads, the start line and each other.
function Track.crosswalks()
    local N = TRK_N
    local want = 7
    local step = math.floor(N / want)
    for k = 0, want - 1 do
        local s0 = math.floor(step * (k + 0.5))
        for j = 0, step - 1 do
            local m = (s0 + j) % N
            local ok = 1
            if m < 40 or m > N - 20 then ok = 0 end
            if ok == 1 then
                for q = -4, 45 do
                    local r = (m + q) % N
                    if TRK_PROP[r] >= 4096 then ok = 0 end      -- (also keeps clear of the EASY lead-in marks)
                    if q <= 6 and (TRK_CURVE[r] > 0.5 or TRK_CURVE[r] < -0.5 or TRK_BANK[r] > 0.15 or TRK_BANK[r] < -0.15) then ok = 0 end
                end
            end
            if ok == 1 then
                TRK_XWK[m] = 1; TRK_XWK[m + 1] = 1; TRK_XWK[m + 2] = 1
                break
            end
        end
    end
end

function Track.build_course6()
    -- MOO MEADOWS: an easy cruise through the pastures: gentle bends, rolling
    -- hills to crest, lazy esses between the cow fields.
    -- Layout, hills and pads: src/courses_gen.lua (tools/gen_courses.py).
    Track.layout_course6()
    Track.decorate_meadow()
    -- everything but the fence stands well back from it
    for k = 1, PROP_COUNT do
        PROP_OFF[k] = PROP_OFF[k] + 0.50
    end
    Track.signs()
    TH_BACKDROP = REGION_BG_COUNTRY; TH_WINDMILLS = 1; TH_SUN = 1; TH_VOID = 0; TH_STARS = 0
    TH_SUN_REG = REGION_SUN_DAY; TH_SUN_U = 170; TH_SUN_V = -60; TH_SUN_S = 0.62
    TH_DR_N = 8; TH_DR_A = REGION_CLOUD_A; TH_DR_B = REGION_BALLOON; TH_DR_SC = 0.85
    TH_DR_VA = 1.0; TH_DR_VB = 0.35; TH_DR_BOB = 2; TH_DR_MUL = rgba(238, 248, 255)
    TH_SKY0_R = 70;  TH_SKY0_G = 148; TH_SKY0_B = 236
    TH_SKY1_R = 130; TH_SKY1_G = 204; TH_SKY1_B = 250
    TH_SKY2_R = 255; TH_SKY2_G = 240; TH_SKY2_B = 204
    TH_GR1_R = 112; TH_GR1_G = 204; TH_GR1_B = 100
    TH_GR2_R = 98;  TH_GR2_G = 188; TH_GR2_B = 90
    TH_FOG_R = 132; TH_FOG_G = 208; TH_FOG_B = 112
    TH_ROADSET = 6; TH_RD1 = 82; TH_RD2 = 74
end

function Track.build_course7()
    -- STAR FRONT: through the battle line.  A barrel run, two sharp drops, and
    -- the spiral dive: one and a half turns going steadily down, banked in.
    -- Layout, hills and pads: src/courses_gen.lua (tools/gen_courses.py).
    Track.layout_course7()
    Track.decorate(PROP_WRECK, PROP_ASTEROID, PROP_MINE, 3, 0.42)
    Track.signs()
    -- the spiral would be a thousand segments of solid chevrons: keep every third
    for i = 4, TRK_N - 1, 4 do
        local p = TRK_PROP[i]
        if TRK_CURVE[i] >= 4.5 and (p // 64) % 64 == PROP_CHEVRON_R and (i // 4) % 3 ~= 0 then
            local q = 0
            if (i // 4) % 3 == 2 then q = PROP_ASTEROID end
            TRK_PROP[i] = (p // 4096) * 4096 + q * 64 + p % 64
        end
    end
    -- the spiral: the longest run of hard right curve.  Once the road has
    -- dropped a full turn, the first turn passes overhead (Road.overpass).
    local rb, rl, rs0 = 0, 0, 0
    for i = 0, TRK_N - 1 do
        if TRK_CURVE[i] >= 4.5 then
            if rl == 0 then rs0 = i end
            rl = rl + 1
            if rl > rb then rb = rl; TRK_OV0 = rs0 end
        else
            rl = 0
        end
    end
    if rb > 0 then
        TRK_OV1 = TRK_OV0 + rb
        TRK_OV0 = TRK_OV0 + rb * 2 // 3 - 30
        TRK_OV1 = TRK_OV1 + 70
    end
    TH_BACKDROP = REGION_BG_FRONT; TH_BGTEX = TEX_MAIN; TH_BGWR = REGION_BGWIN_M
    TH_BATTLE = 1
    Road.init_battle()
    TH_SUN = 1; TH_VOID = 1; TH_STARS = 1
    TH_SUN_REG = REGION_MOON_BROKEN; TH_SUN_U = 140; TH_SUN_V = -60; TH_SUN_S = 1.0
    TH_DR_N = 6; TH_DR_A = REGION_FIGHTER_A0; TH_DR_B = REGION_FIGHTER_E; TH_DR_SC = 1.0
    TH_DR_VA = 6.0; TH_DR_VB = 6.8; TH_DR_BOB = 4
    TH_SKY0_R = 10;  TH_SKY0_G = 6;   TH_SKY0_B = 34
    TH_SKY1_R = 34;  TH_SKY1_G = 18;  TH_SKY1_B = 78
    TH_SKY2_R = 96;  TH_SKY2_G = 34;  TH_SKY2_B = 110
    TH_GR1_R = 10;  TH_GR1_G = 6;   TH_GR1_B = 26
    TH_GR2_R = 8;   TH_GR2_G = 4;   TH_GR2_B = 20
    TH_FOG_R = 90;  TH_FOG_G = 40;  TH_FOG_B = 110
    TH_ROADSET = 5; TH_RD1 = 78; TH_RD2 = 70
end

-- Build course `c` (0..COURSE_COUNT-1) into the shared arrays.
-- Course loading, in phases.  Track.load_begin(c) starts a load; each
-- Track.load_step() runs one phase (returns 1 while more remain, 0 when the
-- course is complete).  The select screen runs one step per frame so a load is
-- never a single multi-frame stall; Track.load(c) is the synchronous wrapper
-- (and finishes a phased load of the same course already in flight).
-- While TRK_PH ~= 0 (or after a cancel) the arrays are half-built: only
-- TRK_LOADED == c means course c is complete and drawable.
--   phase 1  clear the arrays, TRK_CHUNK entries per step
--   phase 2  theme defaults + the course builder + barrel warnings + pads (one step)
--   phase 3  bank smoothing, moving-average pass over TRK_CHUNK segments per step
--   phase 4  bank smoothing, write-back (clamped on the last pass)
--   phase 5  lead-in markers, minimap serial, done
local TRK_CHUNK = 3000
local TRK_SM_RAD = 5
local TRK_SM_PASSES = 2
TRK_LOADED = -1        -- course number whose arrays are complete; -1 = none / half-built
TRK_PH = 0             -- load phase in flight (0 = idle)
TRK_PC = 0             -- course being loaded
TRK_PI = 0             -- next index within the phase
TRK_PASS = 0           -- smoothing pass (1..TRK_SM_PASSES)
TRK_SS = 0             -- running window sum of the smoothing pass

function Track.load_begin(c)
    TRK_PC = c
    TRK_COURSE = c
    TRK_LOADED = -1
    TRK_PH = 1
    TRK_PI = 0
end

-- abandon a load in flight (the arrays stay half-built; TRK_LOADED stays -1)
function Track.load_cancel()
    TRK_PH = 0
end

function Track.load_step()
    local c = TRK_PC
    if TRK_PH == 1 then
        local e = TRK_PI + TRK_CHUNK
        if e > MAX_SEGS then e = MAX_SEGS end
        for i = TRK_PI, e - 1 do
            TRK_CURVE[i] = 0
            TRK_HILL[i]  = 0
            TRK_BANK[i]  = 0
            TRK_RX[i]    = 0
            TRK_PROP[i]  = 0
            TRK_FNC[i]   = 0
            TRK_XWK[i]   = 0
        end
        TRK_PI = e
        if e >= MAX_SEGS then TRK_PH = 2 end
        return 1
    end
    if TRK_PH == 2 then
        TH_WINDMILLS = 0
        TH_BATTLE = 0; TH_BGTEX = TEX_B; TH_BGWR = REGION_BGWIN
        TRK_N = 0
        TRK_Y = 0
        TRK_SEED = 1
        TRK_COURSE = c
        TRK_S = LEN_SCALE
        TH_SUN_REG = REGION_SUN; TH_SUN_U = 150; TH_SUN_V = -64; TH_SUN_S = 1.1
        TH_DR_N = 0; TH_DR_A = REGION_CLOUD_A; TH_DR_B = REGION_CLOUD_B; TH_DR_SC = 1.0
        TH_DR_VA = 1.0; TH_DR_VB = 1.5; TH_DR_BOB = 0; TH_DR_MUL = 0xFFFFFFFF
        TRK_HASRX = false; TRK_NB = 0
        for k = 1, PROP_COUNT do
            PROP_OFF[k] = 1.30 + (PROP_K[k] * REGION_W[PROP_REGION[k]]) * 0.5 / ROAD_HALF
        end
        TRK_OV0 = -1; TRK_OV1 = -1; TRK_XN = 0
        TH_SL_R = 0; TH_SL_G = 0; TH_SL_B = 0; TH_SL_RB = 0; TH_SL_GB = 0; TH_SL_BB = 0
        if c == 0 then
            Track.build_course0()
        elseif c == 1 then
            Track.build_course1()
        elseif c == 2 then
            Track.build_course2()
        elseif c == 3 then
            Track.build_course3()
        elseif c == 4 then
            Track.build_course4()
        elseif c == 5 then
            Track.build_course5()
        elseif c == 6 then
            Track.build_course6()
        else
            Track.build_course7()
        end
        if c == 2 then Track.crosswalks() end
        -- speed-line ink per theme: pale tints on the dark skies and the deep
        -- teal reef, dark inks on the bright courses
        if c == 0 then
            TH_SL_R = 24; TH_SL_G = 12; TH_SL_B = 64; TH_SL_RB = 24; TH_SL_GB = 12; TH_SL_BB = 64; TH_SL_AC = 150; TH_SL_AB = 235
        elseif c == 1 then
            TH_SL_R = 40; TH_SL_G = 8; TH_SL_B = 36; TH_SL_RB = 40; TH_SL_GB = 8; TH_SL_BB = 36; TH_SL_AC = 150; TH_SL_AB = 235
        elseif c == 2 then
            TH_SL_R = 255; TH_SL_G = 224; TH_SL_B = 250; TH_SL_RB = 255; TH_SL_GB = 224; TH_SL_BB = 250; TH_SL_AC = 150; TH_SL_AB = 240
        elseif c == 3 then
            TH_SL_R = 214; TH_SL_G = 232; TH_SL_B = 255; TH_SL_RB = 214; TH_SL_GB = 232; TH_SL_BB = 255; TH_SL_AC = 150; TH_SL_AB = 240
        elseif c == 4 then
            TH_SL_R = 226; TH_SL_G = 255; TH_SL_B = 255; TH_SL_RB = 226; TH_SL_GB = 255; TH_SL_BB = 255; TH_SL_AC = 150; TH_SL_AB = 240
        elseif c == 5 then
            TH_SL_R = 240; TH_SL_G = 218; TH_SL_B = 255; TH_SL_RB = 240; TH_SL_GB = 218; TH_SL_BB = 255; TH_SL_AC = 150; TH_SL_AB = 240
        elseif c == 7 then
            TH_SL_R = 220; TH_SL_G = 240; TH_SL_B = 255; TH_SL_RB = 255; TH_SL_GB = 236; TH_SL_BB = 200; TH_SL_AC = 150; TH_SL_AB = 240
        else
            TH_SL_R = 8; TH_SL_G = 36; TH_SL_B = 60; TH_SL_RB = 8; TH_SL_GB = 36; TH_SL_BB = 60; TH_SL_AC = 150; TH_SL_AB = 235
        end
        Track.warn_barrels()
        TRK_LEN = TRK_N * SEG_LEN
        -- extra boost pads: the longer lap has room for more of them, each on a
        -- reasonably straight bit of road
        for k = 0, 3 do
            local seg = math.floor(TRK_N * (0.10 + k * 0.23))
            for j = 0, 80 do
                local m = (seg + j) % TRK_N
                if TRK_CURVE[m] < 0.4 and TRK_CURVE[m] > -0.4 and TRK_PROP[m] < 4096 then
                    seg = m
                    break
                end
            end
            Track.pad_raw(seg, 8, (k % 3) - 1)
        end
        TRK_PH = 3
        TRK_PASS = 1
        TRK_PI = 0
        return 1
    end
    if TRK_PH == 3 then
        -- circular moving average of the bank over 2 * TRK_SM_RAD + 1 segments
        local N = TRK_N
        local w = 2 * TRK_SM_RAD + 1
        if TRK_PI == 0 then
            TRK_SS = 0
            for k = -TRK_SM_RAD, TRK_SM_RAD do TRK_SS = TRK_SS + TRK_BANK[(k + N) % N] end
        end
        local e = TRK_PI + TRK_CHUNK
        if e > N then e = N end
        local s = TRK_SS
        for i = TRK_PI, e - 1 do
            TRK_TMP[i] = s / w
            s = s + TRK_BANK[(i + TRK_SM_RAD + 1) % N] - TRK_BANK[(i - TRK_SM_RAD + N) % N]
        end
        TRK_SS = s
        TRK_PI = e
        if e >= N then TRK_PH = 4; TRK_PI = 0 end
        return 1
    end
    if TRK_PH == 4 then
        local N = TRK_N
        local e = TRK_PI + TRK_CHUNK * 2
        if e > N then e = N end
        if TRK_PASS >= TRK_SM_PASSES then
            for i = TRK_PI, e - 1 do
                local b = TRK_TMP[i]
                if b > 0.85 then b = 0.85 end
                if b < -0.85 then b = -0.85 end
                TRK_BANK[i] = b
            end
        else
            for i = TRK_PI, e - 1 do TRK_BANK[i] = TRK_TMP[i] end
        end
        TRK_PI = e
        if e >= N then
            TRK_PI = 0
            if TRK_PASS >= TRK_SM_PASSES then
                TRK_PH = 5
            else
                TRK_PASS = TRK_PASS + 1
                TRK_PH = 3
            end
        end
        return 1
    end
    if TRK_PH == 5 then
        Track.mark_leadin()
        TRK_SERIAL = TRK_SERIAL + 1       -- the HUD minimap rebuilds on change
        TRK_LOADED = c
        TRK_PH = 0
    end
    return 0
end

function Track.load(c)
    if TRK_PH == 0 or TRK_PC ~= c then Track.load_begin(c) end
    while Track.load_step() == 1 do end
end

-- Low-pass the road's bank (a circular moving average, `rad` segments each
-- side, `passes` times) so the road never twists faster than the eye can read.
TRK_TMP = {}
function Track.smooth_bank(rad, passes)
    local N = TRK_N
    local w = 2 * rad + 1
    for p = 1, passes do
        local s = 0
        for k = -rad, rad do s = s + TRK_BANK[(k + N) % N] end
        for i = 0, N - 1 do
            TRK_TMP[i] = s / w
            s = s + TRK_BANK[(i + rad + 1) % N] - TRK_BANK[(i - rad + N) % N]
        end
        for i = 0, N - 1 do TRK_BANK[i] = TRK_TMP[i] end
    end
end

-- Wrapped lookups used by game logic (not by the per-frame renderer).
function Track.curve_at(z)
    local i = math.floor(z / SEG_LEN) % TRK_N
    return TRK_CURVE[i]
end

function Track.bank_at(z)
    local s = z / SEG_LEN
    local i = math.floor(s)
    local f = s - i
    local a = i % TRK_N
    local b = (i + 1) % TRK_N
    return TRK_BANK[a] + (TRK_BANK[b] - TRK_BANK[a]) * f
end

-- Barrel-roll angle under z, interpolated the short way round.
function Track.rollx_at(z)
    local s = z / SEG_LEN
    local i = math.floor(s)
    local f = s - i
    local a = i % TRK_N
    local b = (i + 1) % TRK_N
    local d = TRK_RX[b] - TRK_RX[a]
    if d > 3.14159265 then d = d - 6.2831853 end
    if d < -3.14159265 then d = d + 6.2831853 end
    local r = TRK_RX[a] + d * f
    if r < 0 then r = r + 6.2831853 end
    return r
end

function Track.hill_at(z)
    local s = z / SEG_LEN
    local i = math.floor(s)
    local f = s - i
    local a = i % TRK_N
    local b = (i + 1) % TRK_N
    return TRK_HILL[a] + (TRK_HILL[b] - TRK_HILL[a]) * f
end
