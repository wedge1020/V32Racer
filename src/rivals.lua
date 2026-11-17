-- ============================================================================
-- RIVALS
--
-- Seven computer-driven craft.  All state lives in fixed arrays indexed by
-- rival number (0..RIVAL_COUNT-1): no per-frame allocation.
--
--   RIV_Z[i]    distance along the track, continuous across laps (0 = the
--               start line of lap 1; negative on the starting grid)
--   RIV_X[i]    lateral position, half-road units
--   RIV_V[i]    speed, units per frame
--   RIV_TOP[i]  the speed this driver would like to hold on a straight
--   RIV_LANE[i] the lane (lateral target) the driver is aiming for
--
-- Rivals.prepare() fills the RV_* arrays the renderer reads: the rivals that
-- are on screen, sorted FAR to NEAR (so the painter's pass meets them in order).
-- ============================================================================

Rivals = {}

RIV_Z    = {}
RIV_X    = {}
RIV_V    = {}
RIV_TOP  = {}
RIV_LANE = {}
RIV_R    = {}
RIV_G    = {}
RIV_B    = {}
RIV_EMO  = {}          -- emote over the craft: 0 none, 1 sweat drop (being caught), 2 star (just passed)
RIV_EMT  = {}          -- frames left on a star
RIV_PDZ  = {}          -- last frame's distance ahead of the player (to spot a pass)
RIV_BUMP = {}          -- frames left on the "just bumped" cool-down

RV_CNT = 0
RV_N   = {}            -- segment (relative to the camera segment) the rival is in
RV_T   = {}            -- 0..1 position inside that segment
RV_X   = {}
RV_R   = {}
RV_G   = {}
RV_B   = {}
RV_E   = {}            -- emote kind
RV_ET  = {}            -- emote timer
RV_K   = {}            -- 0 = rival craft, 1 = the MOO MEADOWS cow (drawn from the same list)

-- The cow (course 6 only).  One at a time; COW_ON 0 = none on the road.
--   COW_Z    distance along the track (continuous across laps), COW_X half-road units
--   COW_DIR  which way it slides once hit (-1 / +1), COW_HIT 1 once the player has hit it
--   COW_NEXT the player distance at which the next cow may appear
COW_ACT  = 0           -- 1 on the cow course (set by Rivals.reset)
COW_ON   = 0
COW_Z    = 0
COW_X    = 0
COW_DIR  = 1
COW_HIT  = 0
COW_NEXT = 0
COW_SEED = 1
COW_HX   = 0.36        -- lateral half-hitbox (half-road units): about a craft's half-width + the cow's
COW_HZ   = 220         -- fore/aft half-hitbox (units)
COW_SLIDE = 0.0055     -- sideways speed once hit (half-road units per frame)

-- Difficulty (0 EASY .. 3 CHALLENGING).  EASY is the original behaviour.
DIFFICULTY = 1        -- MEDIUM by default
DIFF_NAME = {}
DIFF_NAME[0] = "EASY"
DIFF_NAME[1] = "MEDIUM"
DIFF_NAME[2] = "HARD"
DIFF_NAME[3] = "CHALLENGING"
DF_SKILL  = 0        -- added to every rival's pace
DF_CORNER = 0.042    -- speed lost per unit of curvature
DF_BEHIND = 1.12     -- boost when the player is well ahead
DF_BEHZ   = -4000    -- how far behind a rival must be to get it
DF_AHEAD  = 0.90     -- lift off when far ahead
DF_ACCEL  = 0.7      -- acceleration cap
DF_BLOCK  = 0        -- 0 keep clear of the player, 1 weave, 2 defend the racing line
DF_DASH   = 0        -- chance-free speed nudge near the player

function Rivals.set_difficulty(d)
    if d < 0 then d = 0 end
    if d > 3 then d = 3 end
    DIFFICULTY = d
    if TRK_N > 0 then Track.mark_leadin() end
    if d == 0 then
        DF_SKILL = 0;     DF_CORNER = 0.042; DF_BEHIND = 1.12; DF_BEHZ = -4000; DF_AHEAD = 0.90; DF_ACCEL = 0.7;  DF_BLOCK = 0
    elseif d == 1 then
        DF_SKILL = 0.025; DF_CORNER = 0.034; DF_BEHIND = 1.08; DF_BEHZ = -5000; DF_AHEAD = 0.93; DF_ACCEL = 0.85; DF_BLOCK = 0
    elseif d == 2 then
        DF_SKILL = 0.05;  DF_CORNER = 0.026; DF_BEHIND = 1.20; DF_BEHZ = -2400; DF_AHEAD = 0.96; DF_ACCEL = 1.0;  DF_BLOCK = 1
    else
        DF_SKILL = 0.075; DF_CORNER = 0.018; DF_BEHIND = 1.26; DF_BEHZ = -1800; DF_AHEAD = 0.98; DF_ACCEL = 1.2;  DF_BLOCK = 2
    end
end

function Rivals.init()
    for i = 0, RIVAL_COUNT - 1 do
        RIV_Z[i] = 0; RIV_X[i] = 0; RIV_V[i] = 0; RIV_TOP[i] = 0; RIV_LANE[i] = 0
        RIV_R[i] = 255; RIV_G[i] = 255; RIV_B[i] = 255; RIV_BUMP[i] = 0
        RIV_EMO[i] = 0; RIV_EMT[i] = 0; RIV_PDZ[i] = 0; RV_E[i] = 0; RV_ET[i] = 0
        RV_K[i] = 0; RV_N[i] = 0; RV_T[i] = 0; RV_X[i] = 0; RV_R[i] = 255; RV_G[i] = 255; RV_B[i] = 255
    end
    -- Livery (the rival sprite is light grey, so these tint it).
    Rivals.set_difficulty(DIFFICULTY)
    RIV_R[0] = 90;  RIV_G[0] = 160; RIV_B[0] = 255
    RIV_R[1] = 80;  RIV_G[1] = 220; RIV_B[1] = 120
    RIV_R[2] = 255; RIV_G[2] = 170; RIV_B[2] = 60
    RIV_R[3] = 210; RIV_G[3] = 100; RIV_B[3] = 255
    RIV_R[4] = 255; RIV_G[4] = 110; RIV_B[4] = 170
    RIV_R[5] = 70;  RIV_G[5] = 230; RIV_B[5] = 230
    RIV_R[6] = 255; RIV_G[6] = 240; RIV_B[6] = 90
end

-- Lay the field out on the starting grid: rows of two, 520 units apart, the
-- front row just behind the line.  The player takes the last slot.
function Rivals.reset(course)
    local sk = course
    if sk > 3 then sk = 3 end
    if course == 6 then sk = 1 end          -- MOO MEADOWS: an easy cruise
    local skill = 0.90 + sk * 0.025 + DF_SKILL
    for i = 0, RIVAL_COUNT - 1 do
        local row = i // 2
        local col = i % 2
        RIV_Z[i]    = -260 - row * 520
        RIV_X[i]    = col * 0.9 - 0.45
        RIV_LANE[i] = RIV_X[i]
        RIV_V[i]    = 0
        local top = skill - 0.02 + i * 0.015
        -- nobody on EASY/MEDIUM out-runs an unboosted player on a clean straight
        local cap = 0.95 + 0.04 * DIFFICULTY
        if DIFFICULTY < 2 and top > cap then top = cap end
        RIV_TOP[i]  = MAX_SPEED * top
        RIV_BUMP[i] = 0
    end
    COW_ACT = 0
    if course == 6 then COW_ACT = 1 end
    COW_ON = 0; COW_HIT = 0
    COW_SEED = 12345
    COW_XI = 0
end

-- Tiny deterministic LCG, 0..1.
function Rivals.cow_rand()
    COW_SEED = (COW_SEED * 1103 + 12849) % 65536
    return COW_SEED / 65536
end

-- Is z a place a cow may stand?  Not in the first or last stretch of a lap, not on the
-- last lap's final stretch, not near any boost pad (or its lead-in markers), no barrel roll.
function Rivals.cow_spot_ok(z)
    local L = TRK_LEN
    local lp = z % L
    if lp < L * 0.05 or lp > L * 0.97 then return 0 end
    if z > RACE_LAPS * L - L * 0.15 then return 0 end
    local seg = math.floor(lp / SEG_LEN)
    for d = -12, 12, 2 do
        if TRK_PROP[(seg + d + TRK_N) % TRK_N] >= 4096 then return 0 end
    end
    if Track.rollx_at(lp) ~= 0 then return 0 end
    return 1
end

-- Cows cross the road at the fence gaps (TRK_XING).  A cow is spawned beyond the
-- fence on one side, a couple of seconds before the player gets there, and plods
-- across the road at COW_WALK.  Hitting it stops the player dead; the cow then
-- slides on, away from the player.  About two crossings in three have a cow.
COW_XI   = 0           -- index of the next crossing to consider (counts on across laps)
COW_WALK = 0.0075      -- plodding speed across the road (half-road units per frame)
function Rivals.cow_update(dt, pz)
    if COW_ON == 0 then
        if TRK_XN == 0 or PL_FINISHED == 1 then return end
        local L = TRK_LEN
        local lap = COW_XI // TRK_XN
        local k = COW_XI % TRK_XN
        local zc = lap * L + TRK_XING[k] * SEG_LEN + 100
        if zc < pz - 2000 then
            COW_XI = COW_XI + 1
        elseif zc - pz < 38000 then
            COW_XI = COW_XI + 1
            if Rivals.cow_rand() < 0.67 and zc < RACE_LAPS * L - L * 0.15 and Rivals.cow_spot_ok(zc) == 1 then
                COW_ON = 1; COW_HIT = 0
                COW_Z = zc
                if Rivals.cow_rand() < 0.5 then COW_X = -1.6; COW_DIR = 1 else COW_X = 1.6; COW_DIR = -1 end
            end
        end
        return
    end
    if COW_HIT == 1 then
        COW_X = COW_X + COW_DIR * COW_SLIDE * dt
    else
        COW_X = COW_X + COW_DIR * COW_WALK * dt
    end
    local dz = COW_Z - pz
    if dz < -1800 or COW_X > 1.7 or COW_X < -1.7 or PL_FINISHED == 1 then
        COW_ON = 0
        return
    end
    if COW_HIT == 0 and PL_CRASH <= 0 and dz < COW_HZ + PL_V * dt and dz > -COW_HZ then
        local dx = COW_X - PL_X
        if dx < COW_HX and dx > -COW_HX then
            COW_HIT = 1
            PL_V = 0
            PL_BOOST = 0
            PL_CRASH = 24
            PL_STAR = 26
            PL_EVENT = 4
            if dx > 0 then COW_DIR = 1 else COW_DIR = -1 end
        end
    end
end

-- Where the player starts (the 8th grid slot).
function Rivals.player_start_z()
    return -260 - 3 * 520 - 520
end

function Rivals.player_start_x()
    return 0.45
end

function Rivals.update(dt, pz, px, racing)
    local L = TRK_LEN
    local alert = 0
    for i = 0, RIVAL_COUNT - 1 do
        local z = RIV_Z[i]
        local v = RIV_V[i]
        if racing == 1 then
            local c = Track.curve_at(z + 400)
            if c < 0 then c = -c end
            local target = RIV_TOP[i] * (1 - DF_CORNER * c)
            -- rubber band: back off when far ahead, push when well behind
            local gap = z - pz
            if gap > 14000 then
                target = target * DF_AHEAD
            elseif gap < DF_BEHZ then
                target = target * DF_BEHIND
            end
            -- keep clear of whoever is just ahead in the same lane
            if (i + system.frames()) % 3 == 0 then
                local lane = RIV_LANE[i]
                local blocked = 0
                for j = 0, RIVAL_COUNT - 1 do
                    if j ~= i then
                        local dz = RIV_Z[j] - z
                        if dz > 0 and dz < 2200 and math.abs(RIV_X[j] - RIV_X[i]) < 0.42 then
                            blocked = 1
                            if RIV_V[j] < target then target = RIV_V[j] end
                            if RIV_X[i] > 0 then lane = RIV_X[i] - 0.8 else lane = RIV_X[i] + 0.8 end
                        end
                    end
                end
                if COW_ON == 1 then
                    local dzc = COW_Z - z
                    if dzc > 0 and dzc < 2200 and math.abs(COW_X - RIV_X[i]) < 0.62 then
                        blocked = 1
                        if RIV_X[i] > COW_X then lane = COW_X + 0.8 else lane = COW_X - 0.8 end
                        if lane > 0.82 then lane = COW_X - 0.8 end
                        if lane < -0.82 then lane = COW_X + 0.8 end
                    end
                end
                local dzp = pz - z
                if dzp > 0 and dzp < 2200 and math.abs(px - RIV_X[i]) < 0.42 then
                    if RIV_X[i] > px then lane = px + 0.75 else lane = px - 0.75 end
                end
                -- HARD and up: a rival just ahead of you slides across to block the racing line
                if DF_BLOCK > 0 and blocked == 0 and dzp < 0 and dzp > -1800 and math.abs(px - RIV_X[i]) < 0.9 then
                    if DF_BLOCK == 1 then lane = RIV_X[i] + (px - RIV_X[i]) * 0.5 else lane = px end
                end
                if blocked == 0 and DF_BLOCK == 0 and math.abs(lane) > 0.8 then lane = lane * 0.6 end
                if lane > 0.82 then lane = 0.82 end
                if lane < -0.82 then lane = -0.82 end
                RIV_LANE[i] = lane
            end
            local dv = target - v
            if dv > DF_ACCEL then dv = DF_ACCEL end
            if dv < -2.5 then dv = -2.5 end
            v = v + dv * dt
        else
            v = 0
        end
        RIV_V[i] = v
        RIV_Z[i] = z + v * dt
        local dxl = RIV_LANE[i] - RIV_X[i]
        if dxl > 0.012 then dxl = 0.012 end
        if dxl < -0.012 then dxl = -0.012 end
        RIV_X[i] = RIV_X[i] + dxl * dt
        if RIV_BUMP[i] > 0 then RIV_BUMP[i] = RIV_BUMP[i] - dt end

        -- emotes: a sweat drop on a craft you are catching, a star when
        -- one passes the other, "!" over you when someone fast closes behind
        local dz = RIV_Z[i] - pz
        local adx = RIV_X[i] - px
        if adx < 0 then adx = -adx end
        if racing == 1 then
            local pdz = RIV_PDZ[i]
            if pdz ~= 0 and PL_V > 60 and adx < 0.9 and ((pdz > 0 and dz <= 0) or (pdz < 0 and dz >= 0)) and dz > -700 and dz < 700 then
                RIV_EMO[i] = 2
                RIV_EMT[i] = 26
                Audio.pass(0.9 - adx * 0.5)
            end
            RIV_PDZ[i] = dz
            if RIV_EMT[i] > 0 then
                RIV_EMT[i] = RIV_EMT[i] - dt
                if RIV_EMT[i] <= 0 then RIV_EMO[i] = 0 end
            elseif dz > 500 and dz < 2800 and adx < 0.75 and PL_V > RIV_V[i] + 8 and PL_V > 90 then
                RIV_EMO[i] = 1
            else
                RIV_EMO[i] = 0
            end
            if dz < -500 and dz > -2600 and adx < 0.7 and RIV_V[i] > PL_V + 8 and PL_V > 90 then alert = 1 end
        else
            RIV_EMO[i] = 0; RIV_EMT[i] = 0; RIV_PDZ[i] = 0
        end
    end
    PL_ALERT = alert
    if COW_ACT == 1 and racing == 1 then Rivals.cow_update(dt, pz) end
end

-- Build the sorted list of on-screen rivals for the renderer.
-- `base` is the camera's segment number (floor(pos / SEG_LEN)).
function Rivals.prepare(base)
    local N = TRK_N
    local L = TRK_LEN
    local DRAW = RD_DRAW
    local cnt = 0
    for i = 0, RIVAL_COUNT - 1 do
        local rz = (RIV_Z[i] + 4 * L) % L
        local seg = math.floor(rz / SEG_LEN)
        local n = (seg - base + N) % N
        if n >= 4 and n < DRAW then
            -- insertion into the descending list
            local j = cnt
            while j > 0 and RV_N[j - 1] < n do
                RV_N[j] = RV_N[j - 1]; RV_T[j] = RV_T[j - 1]; RV_X[j] = RV_X[j - 1]
                RV_R[j] = RV_R[j - 1]; RV_G[j] = RV_G[j - 1]; RV_B[j] = RV_B[j - 1]
                RV_E[j] = RV_E[j - 1]; RV_ET[j] = RV_ET[j - 1]; RV_K[j] = RV_K[j - 1]
                j = j - 1
            end
            RV_N[j] = n
            RV_T[j] = rz / SEG_LEN - seg
            RV_X[j] = RIV_X[i]
            RV_R[j] = RIV_R[i]; RV_G[j] = RIV_G[i]; RV_B[j] = RIV_B[i]
            RV_E[j] = RIV_EMO[i]; RV_ET[j] = RIV_EMT[i]; RV_K[j] = 0
            cnt = cnt + 1
        end
    end
    -- the cow joins the same far-to-near list, so hills hide it like a rival
    if COW_ON == 1 then
        local rz = (COW_Z + 4 * L) % L
        local seg = math.floor(rz / SEG_LEN)
        local n = (seg - base + N) % N
        if n >= 4 and n < DRAW then
            local j = cnt
            while j > 0 and RV_N[j - 1] < n do
                RV_N[j] = RV_N[j - 1]; RV_T[j] = RV_T[j - 1]; RV_X[j] = RV_X[j - 1]
                RV_R[j] = RV_R[j - 1]; RV_G[j] = RV_G[j - 1]; RV_B[j] = RV_B[j - 1]
                RV_E[j] = RV_E[j - 1]; RV_ET[j] = RV_ET[j - 1]; RV_K[j] = RV_K[j - 1]
                j = j - 1
            end
            RV_N[j] = n
            RV_T[j] = rz / SEG_LEN - seg
            RV_X[j] = COW_X
            RV_E[j] = 0; RV_ET[j] = 0; RV_K[j] = 1
            cnt = cnt + 1
        end
    end
    RV_CNT = cnt
end

-- Number of rivals ahead of distance `z` (the player's race position - 1).
function Rivals.count_ahead(z)
    local c = 0
    for i = 0, RIVAL_COUNT - 1 do
        if RIV_Z[i] > z then c = c + 1 end
    end
    return c
end
