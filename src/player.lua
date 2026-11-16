-- ============================================================================
-- PLAYER
--
-- The craft's state is a handful of plain globals (PL_*): reading a global is
-- one load, reading a table field is a call, and this runs every frame.
--
--   PL_Z      distance along the track, continuous across laps (0 = the start
--             line of lap 1).  The camera sits PLAYER_Z behind it.
--   PL_X      lateral position in half-road units (-1..1 = the tarmac)
--   PL_V      speed, units per frame
--   PL_ROLL   the craft's actual roll, radians (road bank + lean + steering)
--   PL_LEAN   the roll the shoulder buttons are adding, radians
--   PL_CAMROLL  the camera's roll (follows PL_ROLL by CAM_ROLL_GAIN, smoothed)
--
-- Banking, in one paragraph: the road under the craft has a bank angle.  A
-- banked road pulls the craft toward its LOW side (gravity along the slope),
-- which in a correctly banked corner is the INSIDE of the turn and cancels the
-- centrifugal push outward.  Lean (L / R shoulder) rolls the craft on top of
-- the road's bank; leaning INTO a curve grips harder, at a cost in speed.
-- Very steep banks have a rail along the low edge so you cannot fall off.
-- ============================================================================

Player = {}

PL_Z = 0
PL_X = 0
PL_V = 0
PL_ROLL = 0
PL_LEAN = 0
PL_LEAN_IN = 0         -- -1 / 0 / +1: what the shoulder buttons ask for
PL_CAMROLL = 0
PL_FLY = 0             -- loudness of a roadside fly-by this frame (Game plays it)
PL_STAR = 0            -- frames left on the impact-star emote
PL_ALERT = 0           -- 1 while a faster rival is closing from behind (Rivals sets it)
PL_RX = 0              -- barrel-roll angle under the craft (the sky/backdrop turn by it; non-zero = in a roll)
PL_BANK = 0            -- road bank under the craft (last frame)
PL_CURVE = 0
PL_BOOST = 0           -- frames of boost left
PL_CRASH = 0           -- frames of crash cool-down left
PL_BOB = 0
PL_STEER = 0
PL_LAP = 1             -- 1-based current lap
PL_TIME = 0            -- race time in frames (starts at GO)
PL_LAPTIME = 0         -- time spent in the current lap
PL_LAST_LAP = 0        -- last completed lap
PL_BEST_LAP = 0
PL_FINISHED = 0
PL_PLACE = 1
PL_RAIL = 0            -- 1 while scraping a rail (HUD / sound hint)
PL_EVENT = 0           -- one-shot event flag read by Game: 1 lap, 2 boost, 3 crash, 4 bump, 5 finish

function Player.reset(z, x)
    PL_Z = z; PL_X = x; PL_V = 0
    PL_ROLL = 0; PL_LEAN = 0; PL_LEAN_IN = 0; PL_CAMROLL = 0
    PL_BANK = 0; PL_CURVE = 0; PL_RX = 0; PL_STAR = 0; PL_ALERT = 0
    PL_BOOST = 0; PL_CRASH = 0; PL_BOB = 0; PL_STEER = 0
    PL_LAP = 1; PL_TIME = 0; PL_LAPTIME = 0; PL_LAST_LAP = 0; PL_BEST_LAP = 0
    PL_FINISHED = 0; PL_PLACE = 1; PL_RAIL = 0; PL_EVENT = 0
end

-- Run the gameplay checks for the segments the craft moved through this frame.
-- z0 -> z1 are PL_Z before and after the move.
function Player.check_track(z0, z1)
    local N = TRK_N
    local s0 = math.floor(z0 / SEG_LEN) + 1
    local s1 = math.floor(z1 / SEG_LEN)
    for s = s0, s1 do
        local seg = (s + 4 * N) % N
        local pk = TRK_PROP[seg]
        if pk > 0 then
            -- boost pad (flag 1..3 = left / centre / right lane)
            if pk >= 4096 and pk < 16384 then
                local flag = math.floor(pk / 4096)
                local lane = (flag - 2) * 0.62
                if math.abs(PL_X - lane) < 0.40 then
                    PL_BOOST = BOOST_FRAMES
                    PL_EVENT = 2
                end
            end
            -- fly-by sound for anything that whips past at speed
            if pk % 4096 > 0 and PL_V > 90 then
                local fl = 0.25 + PL_V / BOOST_SPEED * 0.6
                if fl > PL_FLY then PL_FLY = fl end
            end
            -- roadside props are solid
            local pp = pk % 4096
            if pp > 0 and PL_CRASH <= 0 then
                local pl = math.floor(pp / 64)
                local pr = pp % 64
                if pl > 0 then
                    local ox = -(PROP_OFF[pl] + (seg * 13 % 5) * PROP_JS[pl])
                    local hw = PROP_K[pl] * REGION_W[PROP_REGION[pl]] * 0.5 / ROAD_HALF * 0.55
                    if math.abs(PL_X - ox) < hw + 0.16 then Player.crash(1) end
                end
                if pr > 0 and PL_CRASH <= 0 then
                    local ox = PROP_OFF[pr] + (seg * 7 % 5) * PROP_JS[pr]
                    local hw = PROP_K[pr] * REGION_W[PROP_REGION[pr]] * 0.5 / ROAD_HALF * 0.55
                    if math.abs(PL_X - ox) < hw + 0.16 then Player.crash(-1) end
                end
            end
        end
    end
end

-- Hit something at the roadside: lose most of the speed and get put back on
-- the tarmac.  `side` is the side of the road the obstacle stands on.
function Player.crash(side)
    PL_V = PL_V * 0.22
    PL_BOOST = 0
    PL_CRASH = 70
    PL_STAR = 26
    PL_EVENT = 3
    PL_X = -side * 0.9
end

-- Bump into a rival craft.
function Player.bump(dir, rival_v)
    if PL_CRASH > 0 then return end
    if PL_V > rival_v then PL_V = rival_v * 0.92 end
    PL_X = PL_X + dir * 0.10
    PL_CRASH = 24
    PL_STAR = 26
    PL_EVENT = 4
end

-- dt = frames since the last update (normally 1).  `drive` = 0 holds the
-- craft still (countdown / finished), 1 = normal control.
function Player.update(dt, drive)
    local steer = 0
    local gas = 0
    local brake = 0
    PL_LEAN_IN = 0
    if drive == 1 then
        if btn(0) then steer = steer - 1 end
        if btn(1) then steer = steer + 1 end
        if btn(5) then gas = 1 end
        if btn(6) then brake = 1 end
        if btn(9)  then PL_LEAN_IN = PL_LEAN_IN - 1 end
        if btn(10) then PL_LEAN_IN = PL_LEAN_IN + 1 end
    elseif drive == 2 then
        gas = 0                     -- finished: coast to a halt
        brake = 1
    end
    PL_STEER = steer

    -- ---- speed ----
    local v = PL_V
    local top = MAX_SPEED
    if PL_BOOST > 0 then
        top = BOOST_SPEED
        PL_BOOST = PL_BOOST - dt
        v = v + 3.8 * dt
    end
    if gas == 1 then
        v = v + ACCEL * dt
    else
        v = v - COAST * dt
    end
    if brake == 1 then v = v - BRAKE * dt end
    if PL_LEAN_IN ~= 0 then v = v - LEAN_DRAG * dt end
    if v > MAX_SPEED and PL_BOOST <= 0 then v = v - 2.0 * dt end
    local offroad = 0
    if PL_X > OFFROAD_X or PL_X < -OFFROAD_X then
        offroad = 1
        if v > OFFROAD_LIMIT then v = v - OFFROAD_DECEL * dt end
    end
    if v > top then v = top end
    if v < 0 then v = 0 end
    PL_V = v

    -- ---- track under the craft ----
    local bank = Track.bank_at(PL_Z)
    local curve = Track.curve_at(PL_Z)
    if PL_STAR > 0 then PL_STAR = PL_STAR - dt end
    PL_BANK = bank
    PL_RX = Track.rollx_at(PL_Z)
    PL_CURVE = curve
    local sp = v / MAX_SPEED

    -- ---- lateral motion ----
    local px = PL_X
    local sg = steer * STEER_RATE * sp
    if PL_LEAN_IN * steer > 0 then sg = sg * (1 + LEAN_STEER) end
    px = px + sg * dt

    -- Centrifugal push to the outside of the curve; leaning into it grips.
    local spc = sp
    if spc > 1.0 then spc = 1.0 end   -- boost must not fling the craft off
    local cf = curve * spc * spc * CENTRIFUGAL
    if PL_LEAN_IN * curve > 0 then
        cf = cf * (1 - LEAN_GRIP)
    elseif PL_LEAN_IN * curve < 0 then
        cf = cf * (1 + LEAN_GRIP)
    end

    -- Gravity along the banked surface: toward the low side.  The pull
    -- saturates at about 31 degrees.  It fades out as the craft stops, so a
    -- parked craft does not slide down a banked road.
    local eb = bank
    if eb > 0.55 then eb = 0.55 end
    if eb < -0.55 then eb = -0.55 end
    local stopf = v / 30
    if stopf > 1 then stopf = 1 end
    local pull = math.sin(eb) * BANK_PULL * (0.30 + 0.70 * math.min(sp, 1)) * stopf
    -- Leaning rolls the craft against the slope a little.
    -- In a barrel roll the bank is part of the roll, held for seconds: only a
    -- little of its pull is felt, or the craft would be dragged to the edge.
    if PL_RX ~= 0 then pull = pull * 0.4 end
    pull = pull + math.sin(PL_LEAN) * BANK_PULL * 0.45 * math.min(sp, 1)

    -- The sideways forces together may never out-muscle the steering, or a
    -- hard bank/curve combination would leave the craft impossible to steer
    -- across the road.
    local net = pull - cf
    local lim = STEER_RATE * (0.25 + 0.60 * math.min(sp, 1))
    if net > lim then net = lim end
    if net < -lim then net = -lim end
    px = px + net * dt

    -- Walls along BOTH edges of a steeply banked road (low side: the craft
    -- slides into it; high side: centrifugal force pins it there).
    PL_RAIL = 0
    -- (all through a barrel roll too, and there just inside the road edge, so
    -- the craft comes out of the roll on the road)
    if bank > 0.42 or bank < -0.42 or PL_RX ~= 0 then
        local rl = 1.04
        if PL_RX ~= 0 then rl = 0.96 end
        if px > rl then
            px = rl; PL_RAIL = 1
            if PL_V > 40 then PL_V = PL_V - 0.5 * dt end
        elseif px < -rl then
            px = -rl; PL_RAIL = 1
            if PL_V > 40 then PL_V = PL_V - 0.5 * dt end
        end
    end
    if px > MAX_PX then px = MAX_PX end
    if px < -MAX_PX then px = -MAX_PX end
    PL_X = px

    -- ---- advance ----
    local z0 = PL_Z
    PL_Z = PL_Z + PL_V * dt
    if drive == 1 or drive == 2 then
        Player.check_track(z0, PL_Z)
    end

    -- ---- attitude (what you see) ----
    local lean_target = PL_LEAN_IN * LEAN_MAX
    PL_LEAN = PL_LEAN + (lean_target - PL_LEAN) * LEAN_RATE
    local target = bank + PL_LEAN + steer * STEER_ROLL * math.min(sp, 1)
    PL_ROLL = PL_ROLL + (target - PL_ROLL) * 0.22
    PL_CAMROLL = PL_CAMROLL + (CAM_ROLL_GAIN * PL_ROLL - PL_CAMROLL) * ROLL_SMOOTH

    -- a little vertical vibration with speed, bigger on the grass
    local vib = sp * 0.9
    if offroad == 1 then vib = vib + 2.2 end
    PL_BOB = ((system.frames() % 4) - 1.5) * 0.5 * vib
    if PL_CRASH > 0 then PL_CRASH = PL_CRASH - dt end
end

-- Lap and finish bookkeeping.  Returns 1 when a new lap has just begun.
function Player.laps(dt)
    local lap = math.floor(PL_Z / TRK_LEN) + 1
    local newlap = 0
    PL_TIME = PL_TIME + dt
    PL_LAPTIME = PL_LAPTIME + dt
    if lap < 1 then lap = 1 end
    if lap > PL_LAP then
        PL_LAST_LAP = PL_LAPTIME
        if PL_BEST_LAP == 0 or PL_LAPTIME < PL_BEST_LAP then PL_BEST_LAP = PL_LAPTIME end
        PL_LAPTIME = 0
        PL_LAP = lap
        newlap = 1
        PL_EVENT = 1
    end
    if PL_Z >= RACE_LAPS * TRK_LEN and PL_FINISHED == 0 then
        PL_FINISHED = 1
        PL_EVENT = 5
    end
    return newlap
end

-- Bump checks against the rivals.
function Player.rival_contacts()
    local L = TRK_LEN
    for i = 0, RIVAL_COUNT - 1 do
        local dz = RIV_Z[i] - PL_Z
        if dz < HIT_Z and dz > -HIT_Z then
            local dxr = RIV_X[i] - PL_X
            if dxr < HIT_X and dxr > -HIT_X then
                local dir = 1
                if dxr > 0 then dir = -1 end
                Player.bump(dir, RIV_V[i])
                RIV_V[i] = RIV_V[i] * 0.96
                RIV_X[i] = RIV_X[i] - dir * 0.05
            end
        end
    end
end
