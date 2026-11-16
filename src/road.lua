-- ============================================================================
-- ROAD RENDERER
--
-- Classic pseudo-3D ("OutRun style") road, with the one change that makes
-- banking possible: every horizontal band of road is drawn as a ROTATED
-- rectangle, and the whole picture is rolled around the player's car.
--
--   * The track is projected into screen space with the usual perspective
--     divide (see Road.render): each segment edge gets a screen x, a screen
--     y and a half-width in pixels.  Hills move the edges up and down; the
--     curve moves them sideways.
--   * Between two edges the road is filled with thin horizontal bands.  Each
--     band is one scaled + rotated copy of a solid white 8x8 region, tinted
--     with the GPU's multiply colour: rumble strip, asphalt, lane lines.
--   * A band's angle is (bank of the road at that edge) - (camera roll).  A
--     road whose bank changes along its length therefore TWISTS on screen,
--     and the camera roll tilts the whole world (horizon included).
--   * Bands are drawn far to near, so nearer road paints over farther road;
--     hills and crests occlude correctly without any clipping maths.  Roadside
--     props and rival craft are drawn in the same pass at the segment they
--     belong to, so a crest hides them too.
--   * Everything rotates about the pivot (HALF_W, CAR_Y), the point on the
--     road under the player's car, so the car stays put while the world rolls
--     around it -- a camera rolling about the car's long axis.
--
-- Conventions: screen y grows downward; angles are CLOCKWISE-positive on
-- screen; ROT_SIGN converts to the GPU's convention (see constants.lua).
-- "unrolled" coordinates are before the camera roll is applied.
--
-- Cost notes (v32lua): table reads are calls and the GPU ports are inline, so
-- the hot loop reads each track array once per segment, keeps the far edge of
-- the segment in locals instead of arrays, and writes GPU ports directly.
-- ============================================================================

Road = {}

RD_QUALITY = 0
RD_DRAW    = 100       -- segments drawn
RD_PITCH   = 4         -- band height in pixels
RD_SIN     = 0
RD_PV      = 322   -- y of the pivot the world rolls about (CAR_Y, or nearer screen centre in a barrel roll)
RD_RX      = 0     -- barrel-roll angle of the road under the craft (set by Game)
RD_TWIST   = 0     -- (unused since v0.13.1: the road ahead no longer twists;
RD_TWK     = 3     --  kept only for tools/preview/seam.lua's ideal outline)
RD_COS     = 1
RD_ROLL    = 0
RD_SCROLL  = 0         -- backdrop scroll, pixels (Game advances it with the curve)
RD_FD      = 0         -- 1 = the bands of Road.bands fade out toward the far end (set by Road.render around that one call)
RD_FS0     = 0         -- ...reciprocal distance (in segments) of the stretch's far edge,
RD_FS1     = 0         -- ...and of its near edge,
RD_FA0     = 0         -- ...and (segments to the end of the drawn road) / RD_FADE at distance 0
RD_MPH     = 0         -- phase of the EASY lead-in marker blink (frames // 6)
RD_FADE    = 18        -- segments at the far end drawn with falling alpha
RD_FOG_A   = 60        -- alpha of each of the four haze layers
RD_FOGB    = 1.0       -- ...less this fraction of it at a layer whose road is banked 90 degrees (a flat slab cannot follow a tilted road)
RD_PROP_W = {}
RD_PROP_M = {}         -- radius of a prop sprite's bounding circle, texels (culling when props swing round)
RD_PC = 1              -- cos / sin / sprite angle of the frame the roadside props stand in:
RD_PS = 0              --   the road's own (roll), or in a barrel roll the outside world's
RD_PA = 0              --   (roll + RD_RX): props turn with the sky, see Road.objects

-- ----------------------------------------------------------------------------
-- Road fill (see Road.render).  The road texture TEX_R (tools/gen_road.py)
-- holds, per (roadset, stripe parity) block of 64 rows, the cross-section
-- PRE-SHEARED row by row: a window of h rows of it is a parallelogram, so a
-- band drawn from it has slanted sides like the true road.  The band window
-- and the solid swatches are scratch regions whose bounds are rewritten
-- through the ports (as REGION_BGWIN is for the backdrop).
-- ----------------------------------------------------------------------------
local RD_REG_BAND = 61     -- TEX_R: window of a sheared tile
local RD_REG_SW   = 62     -- TEX_R: 62..64 rumble / asphalt / lane swatch, parity 0; 65..67 parity 1
RD_TAPER   = 3.0
RD_TAPK    = 0.02
RD_W2      = 80
RD_M2K     = 0.10
RD_OV      = 1.25      -- each band reaches this many pixels past its near edge (no seams)
RD_M2M     = 0.7       -- near bands stop this far (px) inside the outer rumble line
RD_STR     = 0.5       -- a run of aligned rectangles is straight to within this (px)
RD_DCOV    = 0         -- 1 = cover the bands' baked lane dashes before drawing the dash rectangles
RD_SWSET   = -1        -- road set the swatch regions are defined for
RD_YLIM    = 0
-- the run of near road whose aligned rectangles are still to be drawn
RD_RON = 0; RD_RPAR = 0; RD_RNI = 0
RD_RFX = 0; RD_RFY = 0; RD_RFW = 0; RD_RFA = 0; RD_RFC = 1; RD_RFS = 0; RD_RFV = 0
RD_RNX = 0; RD_RNY = 0; RD_RNW = 0; RD_RNA = 0; RD_RNC = 1; RD_RNS = 0; RD_RNV = 0
-- lateral directions at the far / near end of an aligned rectangle (Road.arect)
RD_E1C = 1; RD_E1S = 0; RD_E0C = 1; RD_E0S = 0
-- objects (gantry, props, rivals) at edges inside the run, drawn after its rectangles
RD_QCNT = 0
RD_QN = {}; RD_QI = {}; RD_QU = {}; RD_QV = {}; RD_QW = {}; RD_QA = {}; RD_QPK = {}
RD_QPU = {}; RD_QPV = {}; RD_QPW = {}; RD_QPA = {}
RD_RVI = 0
RD_NRN = -1

RD_STAR_U = {}
RD_STAR_V = {}

function Road.init()
    -- A fixed scatter of stars for the night / space courses (deterministic).
    local s = 11
    for i = 0, 47 do
        s = (s * 75 + 74) % 65537
        RD_STAR_U[i] = (s / 65537) * 1200 - 600
        s = (s * 75 + 74) % 65537
        RD_STAR_V[i] = (s / 65537) * 330 - 190
    end
    for i = 1, PROP_COUNT do
        RD_PROP_W[i] = REGION_W[PROP_REGION[i]]
        RD_PROP_M[i] = RD_PROP_W[i] * 0.5
        if REGION_H[PROP_REGION[i]] > RD_PROP_M[i] then RD_PROP_M[i] = REGION_H[PROP_REGION[i]] end
    end
    for i = 0, 7 do
        RD_QN[i] = 0; RD_QI[i] = 0; RD_QU[i] = 0; RD_QV[i] = 0; RD_QW[i] = 0; RD_QA[i] = 0
        RD_QPK[i] = 0; RD_QPU[i] = 0; RD_QPV[i] = 0; RD_QPW[i] = 0; RD_QPA[i] = 0
    end
    Road.init_drifters()
    Road.set_quality(0)
end

-- 0 = high, 1 = medium, 2 = low.
--   RD_DRAW   segments drawn
--   RD_PITCH  far road: segments are merged until a stretch is this many rows tall,
--             and bands are about this thick
--   RD_TAPER  far road: most a band's side may be off (pixels; the band cannot taper)
--   RD_TAPK   ...plus this fraction of the half-width (lets nearer M1 bands grow)
--   RD_W2     road nearer than where the half-width reaches this (pixels) is drawn
--             the "near" way: coarse bands under edge-aligned rumble / lane rectangles
--   RD_M2K    near road: a band's half-width may change by this fraction of it
function Road.set_quality(q)
    if q < 0 then q = 0 end
    if q > QUALITY_COUNT - 1 then q = QUALITY_COUNT - 1 end
    RD_QUALITY = q
    if q == 0 then
        RD_DRAW = 80; RD_PITCH = 4; RD_TAPER = 4.0; RD_TAPK = 0.03; RD_W2 = 110; RD_M2K = 0.25
    elseif q == 1 then
        RD_DRAW = 56; RD_PITCH = 5; RD_TAPER = 5.0; RD_TAPK = 0.04; RD_W2 = 120; RD_M2K = 0.30
    else
        RD_DRAW = 42; RD_PITCH = 6; RD_TAPER = 7.0; RD_TAPK = 0.05; RD_W2 = 140; RD_M2K = 0.35
    end
end

-- A solid rectangle in UNROLLED screen coordinates, rolled with the world.
-- cu = horizontal offset from the screen centre, cv = vertical position,
-- w/h = size in pixels, r/g/b/a = colour.  Expects REGION_SOLID selected.
function Road.rrect(cu, cv, w, h, r, g, b, a)
    local sv = cv - RD_PV
    ioports.gpu.scaleX = w / 8
    ioports.gpu.scaleY = h / 8
    ioports.gpu.angle = -ROT_SIGN * RD_ROLL
    ioports.gpu.x = HALF_W + cu * RD_COS + sv * RD_SIN
    ioports.gpu.y = RD_PV - cu * RD_SIN + sv * RD_COS
    ioports.gpu.multiply = rgba(r, g, b, a)
    ioports.gpu.draw("rotozoom")
end

-- Sky, sun, stars, backdrop, ground.  Everything is rolled with the camera.
-- During a barrel roll the sky turns about a pivot near the screen centre
-- (RD_RX) while the road itself stays put under the craft.
-- GPU budget notes: every draw is charged its whole scaled region size (capped
-- at one screen) whether or not it lands on screen, so the sky is sized to
-- what the rolled screen can actually show, and the backdrop strip is drawn
-- through a scratch region that is just a screen-wide window of the 1024 px
-- strip.  The backdrops, sun and drifting sprites live on the second texture.
DR_X = {}
DR_Y = {}
DR_S = {}
DR_V = {}
DR_P = {}

function Road.init_drifters()
    for i = 0, 7 do
        DR_X[i] = (i * 173) % 1100
        if i % 2 == 0 then
            -- back layer: higher, smaller, slower
            DR_Y[i] = 62 + (i * 29) % 50
            DR_S[i] = 0.75 + (i % 3) * 0.12
            DR_V[i] = 0.05 + (i % 3) * 0.015
            DR_P[i] = 0.25
        else
            -- front layer: lower, bigger, faster
            DR_Y[i] = 22 + (i * 31) % 40
            DR_S[i] = 1.05 + (i % 3) * 0.18
            DR_V[i] = 0.11 + (i % 3) * 0.03
            DR_P[i] = 0.60
        end
    end
end

-- Draw the drifting sprites of one layer (0 = back, 1 = front).  Sprites of
-- type A and type B drift at their own speeds (TH_DR_VA / VB), bob a little
-- (TH_DR_BOB) and are tinted by TH_DR_MUL.
function Road.draw_drifters(layer)
    local rs = ROT_SIGN
    local fr = system.frames()
    local hy = HORIZON_Y
    ioports.gpu.multiply = TH_DR_MUL
    ioports.gpu.angle = -rs * RD_ROLL
    local n1 = TH_DR_N - 1
    if n1 > 7 then n1 = 7 end
    for i = layer, n1, 2 do
        local vm
        if i % 3 == 2 then
            ioports.gpu.region = TH_DR_B
            vm = TH_DR_VB
        else
            ioports.gpu.region = TH_DR_A
            vm = TH_DR_VA
        end
        local x = DR_X[i] - fr * DR_V[i] * vm - RD_SCROLL * DR_P[i]
        x = x - 1100 * math.floor(x / 1100) - 230
        local sc = DR_S[i] * TH_DR_SC
        local cu = x - HALF_W
        local sv = hy - DR_Y[i] - RD_PV
        if TH_DR_BOB > 0 then sv = sv + TH_DR_BOB * math.sin(fr * 0.045 + i * 1.7) end
        ioports.gpu.scaleX = sc
        ioports.gpu.scaleY = sc
        ioports.gpu.x = HALF_W + cu * RD_COS + sv * RD_SIN
        ioports.gpu.y = RD_PV - cu * RD_SIN + sv * RD_COS
        ioports.gpu.draw("rotozoom")
    end
end

function Road.draw_background()
    local rs   = ROT_SIGN
    -- the sky's own roll and pivot (the road keeps RD_ROLL / CAR_Y)
    local oR = RD_ROLL
    local oS = RD_SIN
    local oC = RD_COS
    local oP = RD_PV
    RD_ROLL = oR + RD_RX
    RD_SIN  = math.sin(RD_ROLL)
    RD_COS  = math.cos(RD_ROLL)
    RD_PV   = CAR_Y + (180 - CAR_Y) * (1 - math.cos(RD_RX)) * 0.5
    local sinR = RD_SIN
    local cosR = RD_COS
    local asin = sinR
    if asin < 0 then asin = -asin end
    ioports.gpu.multiply = 0xFFFFFFFF
    ioports.gpu.clear(TH_GR1_R, TH_GR1_G, TH_GR1_B)
    ioports.gpu.region = REGION_SOLID
    local hy = HORIZON_Y

    -- Sky: three stacked rectangles reaching exactly as far as the rolled
    -- screen can see (top edge and half width grow with the roll).
    local acos = cosR
    if acos < 0 then acos = -acos end
    local ext = RD_PV
    if SCREEN_H - RD_PV > ext then ext = SCREEN_H - RD_PV end
    local top = RD_PV - (ext * acos + 322 * asin) - 2
    local wid = 2 * (322 * acos + ext * asin) + 6
    local b0 = hy - 60
    local b1 = hy - 24
    local b2 = hy + 8
    Road.rrect(0, (top + b0) * 0.5, wid, b0 - top, TH_SKY0_R, TH_SKY0_G, TH_SKY0_B, 255)
    Road.rrect(0, (b0 + b1) * 0.5, wid, b1 - b0 + 1, TH_SKY1_R, TH_SKY1_G, TH_SKY1_B, 255)
    Road.rrect(0, (b1 + b2) * 0.5, wid, b2 - b1 + 1, TH_SKY2_R, TH_SKY2_G, TH_SKY2_B, 255)

    if TH_STARS == 1 then
        for i = 0, 7 do
            Road.rrect(RD_STAR_U[i], hy + RD_STAR_V[i] * 0.55 - 30, 2, 2, 255, 255, 255, 200)
        end
    end

    -- second texture: sun / planet, back drifters, backdrop, front drifters
    ioports.gpu.texture = TEX_B
    local sv
    if TH_SUN == 1 then
        sv = hy + TH_SUN_V - RD_PV
        ioports.gpu.region = TH_SUN_REG
        ioports.gpu.scaleX = TH_SUN_S
        ioports.gpu.scaleY = TH_SUN_S
        ioports.gpu.angle = -rs * RD_ROLL
        ioports.gpu.x = HALF_W + TH_SUN_U * cosR + sv * sinR
        ioports.gpu.y = RD_PV - TH_SUN_U * sinR + sv * cosR
        ioports.gpu.multiply = 0xFFFFFFFF
        ioports.gpu.draw("rotozoom")
    end

    if TH_DR_N > 0 then Road.draw_drifters(0) end

    -- Backdrop: an 820 px window (a hard roll swings the corners of the screen out to ~365 px from the centre) of the 1024 px strip, scrolled; when the
    -- window runs off the end of the strip the rest comes from its start.
    local by0 = REGION_SY[TH_BACKDROP]
    local off = math.floor(RD_SCROLL) % 1024
    local off0 = off
    local BGW = 820
    local w1 = BGW
    if off + w1 > 1024 then w1 = 1024 - off end
    ioports.gpu.region = REGION_BGWIN
    ioports.gpu.scaleX = 1
    ioports.gpu.scaleY = 1
    ioports.gpu.angle = -rs * RD_ROLL
    ioports.gpu.multiply = 0xFFFFFFFF
    sv = hy + 6 - RD_PV
    local su = -BGW / 2
    for k = 0, 1 do
        if k == 1 then
            w1 = BGW - w1
            off = 0
            su = su + BGW - w1
        end
        if w1 > 0 then
            ioports.gpu.minX = off
            ioports.gpu.maxX = off + w1 - 1
            ioports.gpu.minY = by0
            ioports.gpu.maxY = by0 + 95
            ioports.gpu.hotX = off
            ioports.gpu.hotY = by0 + 96
            ioports.gpu.x = HALF_W + su * cosR + sv * sinR
            ioports.gpu.y = RD_PV - su * sinR + sv * cosR
            ioports.gpu.draw("rotozoom")
        end
    end

    -- The horizon windmills (painted into the strip without sails): spin their
    -- sails live, each at its own rate.  Strip texel (x, y) lies at window
    -- coordinate u = x - off0 - BGW/2 (the strip wraps at 1024), v = sv + y - 96.
    if TH_WINDMILLS == 1 then
        local fr = system.frames()
        ioports.gpu.texture = TEX_MAIN
        ioports.gpu.region = REGION_SAILS
        ioports.gpu.scaleX = 0.36
        ioports.gpu.scaleY = 0.36
        ioports.gpu.multiply = 0xFFFFFFFF
        for i = 0, BG_WIND_N - 1 do
            local d = BG_WIND_X[i] - off0
            if d < -40 then d = d + 1024 end
            if d > -40 and d < BGW + 40 then
                local u = d - BGW * 0.5
                local v = sv + BG_WIND_Y[i] - 96
                ioports.gpu.x = HALF_W + u * cosR + v * sinR
                ioports.gpu.y = RD_PV - u * sinR + v * cosR
                ioports.gpu.angle = rs * ((fr * (0.016 + i * 0.012) + i * 1.9) % 6.2831853 - RD_ROLL)
                ioports.gpu.draw("rotozoom")
            end
        end
        ioports.gpu.texture = TEX_B
    end

    if TH_DR_N > 0 then Road.draw_drifters(1) end

    ioports.gpu.texture = TEX_MAIN
    ioports.gpu.region = REGION_SOLID
    RD_ROLL = oR
    RD_SIN  = oS
    RD_COS  = oC
    RD_PV   = oP
end

-- One haze layer: from just above the horizon (or higher, vtop, where a banked or
-- climbing road reaches above it) down to screen row `vbot`.
function Road.fog(vtop, vbot, alpha)
    -- (this used to draw with whatever region was selected last, i.e. a stretched
    -- slice of the road texture or a sprite: a striped slab, and ~4x the fill cost)
    ioports.gpu.region = REGION_SOLID
    local top = HORIZON_Y - 24
    if vtop < top then
        top = vtop
        if top < HORIZON_Y - 48 then top = HORIZON_Y - 48 end
    end
    if vbot > HORIZON_Y + 34 then vbot = HORIZON_Y + 34 end    -- (a haze slab reaching far down a dip costs a lot of fill)
    if vbot > top + 2 then
        Road.rrect(0, (top + vbot) * 0.5, 760, vbot - top, TH_FOG_R, TH_FOG_G, TH_FOG_B, alpha)
    end
end

-- ----------------------------------------------------------------------------
-- Road fill helpers.
-- ----------------------------------------------------------------------------

-- The solid swatches of the current road set: regions RD_REG_SW + parity*3 +
-- (0 rumble, 1 asphalt, 2 lane), 8x8 with the hot spot in the middle.
function Road.def_swatches()
    RD_SWSET = TH_ROADSET
    for p = 0, 1 do
        local y0 = (TH_ROADSET * 2 + p) * 64
        for k = 0, 2 do
            Regions.define(TEX_R, RD_REG_SW + p * 3 + k, 688 + k * 16, y0, 695 + k * 16, y0 + 7, 4, 4)
        end
    end
    ioports.gpu.texture = TEX_MAIN
end

-- One edge-aligned rectangle of the selected 8x8 region, along the line A->B
-- (far -> near).  pwl = width measured along the road's lateral direction;
-- qs = 0: centred on the line; qs = -1 / +1: lying on the inner side of a
-- line on the left / right of the road.  The ends of a rectangle are square
-- while the road's stripes end along its lateral direction (RD_E1C/S at the
-- far end, RD_E0C/S at the near end): the far end is pulled in until it no
-- longer crosses the far boundary, the near end pushed out until it reaches
-- the near one (nearer road is drawn later and paints over the excess).
function Road.arect(ax, ay, bx, by, pwl, qs)
    local dx = bx - ax
    local dy = by - ay
    local L = math.sqrt(dx * dx + dy * dy)
    if L < 0.5 then return end
    local hx = dx / L
    local hy = dy / L
    -- q = g * (-hy, hx): the perpendicular, pointing inward when qs ~= 0
    local g = 1
    local e0q = RD_E0S * hx - RD_E0C * hy
    if qs * e0q > 0 then g = -1; e0q = -e0q end
    local e1q = g * (RD_E1S * hx - RD_E1C * hy)
    local pw = pwl * (e0q < 0 and -e0q or e0q)
    if pw < 0.6 then return end
    if e0q * e0q < 0.0225 then e0q = (e0q < 0 and -0.15 or 0.15) end
    if e1q * e1q < 0.0225 then e1q = (e1q < 0 and -0.15 or 0.15) end
    -- where each end's boundary (along e) crosses the rectangle's inner side
    local k1 = pw * (RD_E1C * hx + RD_E1S * hy) / e1q
    local k0 = pw * (RD_E0C * hx + RD_E0S * hy) / e0q
    local s0 = 0
    local s1 = L + 1
    local off = 0
    if qs == 0 then
        s0 = (k1 < 0 and -k1 or k1) * 0.5
        s1 = s1 + (k0 < 0 and -k0 or k0) * 0.5
    else
        if k1 > 0 then s0 = k1 end
        if k0 > 0 then s1 = s1 + k0 end
        off = pw * 0.5 * g
    end
    if s0 > L * 0.4 then s0 = L * 0.4 end
    if s1 > L * 1.4 + 1 then s1 = L * 1.4 + 1 end
    -- keep only the length that can reach the screen (a draw is charged its
    -- whole area): clip the centre line to the screen grown by the width
    ax = ax - hy * off
    ay = ay + hx * off
    local m = pw + 2
    local q = 0
    if hx > 0.001 then
        q = (-m - ax) / hx; if q > s0 then s0 = q end
        q = (SCREEN_W + m - ax) / hx; if q < s1 then s1 = q end
    elseif hx < -0.001 then
        q = (SCREEN_W + m - ax) / hx; if q > s0 then s0 = q end
        q = (-m - ax) / hx; if q < s1 then s1 = q end
    end
    if hy > 0.001 then
        q = (-m - ay) / hy; if q > s0 then s0 = q end
        q = (SCREEN_H + m - ay) / hy; if q < s1 then s1 = q end
    elseif hy < -0.001 then
        q = (SCREEN_H + m - ay) / hy; if q > s0 then s0 = q end
        q = (-m - ay) / hy; if q < s1 then s1 = q end
    end
    local mid = (s0 + s1) * 0.5
    local cx = ax + hx * mid
    local cy = ay + hy * mid
    if s1 > s0 and cx > -m - L and cx < SCREEN_W + m + L and cy > -m - L and cy < SCREEN_H + m + L then
        ioports.gpu.scaleX = pw * 0.125
        ioports.gpu.scaleY = (s1 - s0) * 0.125
        ioports.gpu.angle = ROT_SIGN * math.atan2(-hx, hy)
        ioports.gpu.x = math.floor(cx + 0.5)
        ioports.gpu.y = math.floor(cy + 0.5)
        ioports.gpu.draw("rotozoom")
    end
end

-- Can the open run be extended to the edge (nx, ny, nw, nc, ns) and stay
-- straight?  Every edge it would then pass over must lie within RD_STR px of
-- the straight outer rumble lines.
function Road.m2_ok(nx, ny, nw, nc, ns)
    -- (only the run's current near end is tested against the new line: the
    -- waypoints before it were tested against lines that end close to it)
    local k = 1.12 * RD_RFW
    local ax = RD_RFX - k * RD_RFC
    local ay = RD_RFY - k * RD_RFS
    local bx = RD_RFX + k * RD_RFC
    local by = RD_RFY + k * RD_RFS
    k = 1.12 * nw
    local dx = nx - k * nc - ax
    local dy = ny - k * ns - ay
    local ex = nx + k * nc - bx
    local ey = ny + k * ns - by
    k = 1.12 * RD_RNW
    local px = RD_RNX - k * RD_RNC
    local py = RD_RNY - k * RD_RNS
    local cr = dx * (py - ay) - dy * (px - ax)
    if cr * cr > RD_STR * RD_STR * (dx * dx + dy * dy) then return 0 end
    cr = ex * (2 * RD_RNY - py - by) - ey * (2 * RD_RNX - px - bx)
    if cr * cr > RD_STR * RD_STR * (ex * ex + ey * ey) then return 0 end
    return 1
end

-- Fill the road between edge F (far) and edge N (near) with nb bands, each
-- ONE draw of a window of h rows of a sheared tile of TEX_R: a parallelogram
-- whose far and near sides lie along the road's lateral direction and whose
-- short sides slant with the road, so neighbouring bands tile without steps.
-- (cx, cy = an edge's centre on the rolled screen, w = half-width, a = angle,
-- v = unrolled row for the off-screen test.)  A band cannot taper -- its far
-- and near sides are as wide as its middle -- so the caller picks nb to keep
-- that small, or (m2 = 1, near road) lays aligned rectangles over the sides:
-- then each band is held inside the outer rumble line (its lateral scale is
-- the band's far end, the narrowest).
function Road.bands(cxF, cyF, wF, aF, vF, cxN, cyN, wN, aN, vN, nb, par, m2)
    local k0 = 0
    if vN > RD_YLIM then
        k0 = math.floor((vN - RD_YLIM) * nb / (vN - vF))
        if k0 >= nb then return end
    end
    local rs  = ROT_SIGN
    local DX  = (cxN - cxF) / nb
    local DY  = (cyN - cyF) / nb
    local dca = (aF - aN) / nb
    local dab = dca
    if dab < 0 then dab = -dab end
    if dab * wN < 0.25 then
        -- (a turn this small is invisible: one angle for every band)
        aN = (aF + aN) * 0.5
        dca = 0
        dab = 0
    end
    dab = 1.12 * dab
    local dwb = (wF - wN) / nb
    local ov0 = RD_OV
    local y0  = (TH_ROADSET * 2 + par) * 64
    -- running values at the middle of band k (from the near edge)
    local kk = k0 + 0.5
    local cx = cxN - DX * kk
    local cy = cyN - DY * kk
    local ca = aN + dca * kk
    local f  = wN + dwb * kk
    -- a near band is held inside the outer rumble line: its lateral scale
    -- is its far end (the narrowest), less a margin
    if m2 == 1 then f = f + dwb * 0.5 - RD_M2M end
    local cc = math.cos(ca)
    local ss = math.sin(ca)
    -- (rotating the angle by dca per band: cos / sin by recurrence)
    local cd = 1
    local sd = 0
    if dca ~= 0 then
        cd = math.cos(dca)
        sd = math.sin(dca)
    end
    -- thickness and shear of a band; while the angle does not change they
    -- are the same for every band
    local th0 = DY * cc - DX * ss
    local sh0 = DX * cc + DY * ss
    local bx0 = 0
    local by0 = 0
    if dca == 0 then
        if th0 < 0.5 then th0 = 0.5 end
        local r = sh0 / th0
        if r > 4 then r = 4 end
        if r < -4 then r = -4 end
        bx0 = (r * cc - ss) * ov0 * 0.5
        by0 = (r * ss + cc) * ov0 * 0.5
        sh0 = sh0 + r * ov0
        th0 = th0 + ov0
    end
    ioports.gpu.texture = TEX_R
    ioports.gpu.region = RD_REG_BAND
    ioports.gpu.multiply = 0xFFFFFFFF
    ioports.gpu.minY = y0
    local fd = RD_FD
    for k = k0, nb - 1 do
        -- thickness (along the band's normal) and shear (along its lateral
        -- direction).  The band reaches past its near side (the nearer band
        -- paints over that) by RD_OV along its slant, plus, straight along
        -- the normal, what the twist opens between neighbouring bands at
        -- their ends (they differ in angle: a wedge, which this cannot be)
        local th = th0
        local sh = sh0
        local bx = cx + bx0
        local by = cy + by0
        if dca ~= 0 then
            th = DY * cc - DX * ss
            sh = DX * cc + DY * ss
            if th < 0.5 then th = 0.5 end
            local r = sh / th
            if r > 4 then r = 4 end
            if r < -4 then r = -4 end
            local ov = f * dab
            bx = cx + ((r * cc - ss) * ov0 - ss * ov) * 0.5
            by = cy + ((r * ss + cc) * ov0 + cc * ov) * 0.5
            sh = sh + r * ov0
            th = th + ov0 + ov
        end
        local ash = sh
        if ash < 0 then ash = -ash end
        -- the band's lateral extent that can reach the screen (a point at
        -- lateral l covers up to mg px around C + l*e)
        local L  = f * 1.12
        local mg = (th + ash) * 0.5 + 2
        local l0 = -L
        local l1 = L
        local R  = L + mg
        if bx < R or by < R or bx + R > SCREEN_W or by + R > SCREEN_H then
            local q = 0
            if cc > 0.0001 then
                q = (-mg - bx) / cc; if q > l0 then l0 = q end
                q = (SCREEN_W + mg - bx) / cc; if q < l1 then l1 = q end
            elseif cc < -0.0001 then
                q = (SCREEN_W + mg - bx) / cc; if q > l0 then l0 = q end
                q = (-mg - bx) / cc; if q < l1 then l1 = q end
            elseif bx < -mg or bx > SCREEN_W + mg then
                l1 = l0
            end
            if ss > 0.0001 then
                q = (-mg - by) / ss; if q > l0 then l0 = q end
                q = (SCREEN_H + mg - by) / ss; if q < l1 then l1 = q end
            elseif ss < -0.0001 then
                q = (SCREEN_H + mg - by) / ss; if q > l0 then l0 = q end
                q = (-mg - by) / ss; if q < l1 then l1 = q end
            elseif by < -mg or by > SCREEN_H + mg then
                l1 = l0
            end
        end
        if f > 0.2 and l1 > l0 then
            if fd == 1 then
                -- far end: this band's own alpha, from its distance (distance is
                -- linear in 1/z along the stretch): 0 at the end of the road
                -- rising to 255 RD_FADE segments in.  (One alpha for a whole
                -- merged stretch made a flat translucent slab with hard edges.)
                local fa = RD_FA0 - 1 / ((RD_FS0 + (RD_FS1 - RD_FS0) * (1 - (k + 0.5) / nb)) * RD_FADE)
                if fa >= 1 then
                    ioports.gpu.multiply = 0xFFFFFFFF
                else
                    if fa < 0 then fa = 0 end
                    ioports.gpu.multiply = rgba(255, 255, 255, 255 * fa * fa * (3 - 2 * fa))
                end
            end
            -- rows: the near tile (448 wide) shears 1/2 texel per row, the far
            -- tile (a quarter-size cross-section, 112 wide) 1 texel per row;
            -- the near one whenever it can shear far enough
            local sx = f * 0.005
            local h = math.floor(ash / sx * 2 + 0.5)
            local pxv = 0
            local xa = 0
            local xb = 0
            if h <= 64 then
                if h < 1 then h = 1 end
                xb = 447 + (h - 1) // 2
                -- pivot: the cross-section's centre averaged over the rows
                local hm = h // 2
                if h == hm * 2 then pxv = 223.5 + hm * 0.5 else pxv = 224 + hm * hm / h end
            else
                sx = f * 0.02
                h = math.floor(ash / sx + 0.5)
                if h > 64 then h = 64 end
                xa = 496
                xb = 606 + h
                pxv = 551.5 + h * 0.5
            end
            -- trim the window to the columns that can reach the screen (a draw
            -- is charged its whole area, on screen or not)
            if l0 > -L or l1 < L then
                local q0 = l0 / sx
                local q1 = l1 / sx
                if sh < 0 then
                    q0 = -q1
                    q1 = -l0 / sx
                end
                q0 = math.floor(pxv + q0)
                q1 = math.floor(pxv + q1) + 1
                if q0 > xa then xa = q0 end
                if q1 < xb then xb = q1 end
            end
            -- shear the other way = mirrored (the cross-section is symmetric)
            if sh < 0 then sx = -sx end
            local sy = th / h
            local hx = math.floor(pxv)
            local hy = h // 2
            ioports.gpu.minX = xa
            ioports.gpu.maxX = xb
            ioports.gpu.maxY = y0 + h - 1
            ioports.gpu.hotX = hx
            ioports.gpu.hotY = y0 + hy
            -- the hot spot is a whole texel: move the draw by the remainder
            local rx = (pxv - hx) * sx
            local ry = (h * 0.5 - hy) * sy
            ioports.gpu.scaleX = sx
            ioports.gpu.scaleY = sy
            ioports.gpu.angle = rs * ca
            ioports.gpu.x = math.floor(bx - rx * cc + ry * ss + 0.5)
            ioports.gpu.y = math.floor(by - rx * ss - ry * cc + 0.5)
            ioports.gpu.draw("rotozoom")
        end
        cx = cx - DX
        cy = cy - DY
        f = f + dwb
        if dca ~= 0 then
            ca = ca + dca
            local c2 = cc * cd - ss * sd
            ss = ss * cd + cc * sd
            cc = c2
        end
    end
    ioports.gpu.multiply = 0xFFFFFFFF
    ioports.gpu.texture = TEX_MAIN
    ioports.gpu.region = REGION_SOLID
end

-- Draw the open run of near road: coarse bands, then the aligned rectangles
-- (rumble strips, shoulders, lane dashes), then the objects that waited.
--
-- The bands' sides are off by up to their taper; the rectangles hide that:
--   * rumble strip: its outer edge on the true outer line, as wide as the
--     rumble at the near end PLUS one band's taper (covering where a band
--     falls short of the outer line);
--   * shoulder: asphalt from the true inner rumble line inward, cutting the
--     rumble strip back (it cannot taper) and covering the bands' own rumble
--     columns where they reach inside the inner line;
--   * lane dashes (even stripes): the bands carry baked dashes, off by up to
--     a third of their taper; covered with asphalt first (RD_DCOV), then one
--     clean dash rectangle per line.
function Road.m2_flush()
    if RD_RON == 0 then return end
    RD_RON = 0
    local fx = RD_RFX
    local fy = RD_RFY
    local fw = RD_RFW
    local fc = RD_RFC
    local fs = RD_RFS
    local fa = RD_RFA
    local nx = RD_RNX
    local ny = RD_RNY
    local nw = RD_RNW
    local na = RD_RNA
    local nv = RD_RNV
    -- bands: the half-width may change by RD_M2K of itself per band
    local nb = math.floor((nw - fw) / (RD_M2K * fw) + 0.9)
    local da = fa - na
    if da < 0 then da = -da end
    local nt = math.floor(da / 0.14) + 1
    if nt > 6 then nt = 6 end
    if nt > nb then nb = nt end
    if nb < 1 then nb = 1 end
    Road.bands(fx, fy, fw, fa, RD_RFV, nx, ny, nw, na, nv, nb, RD_RPAR, 1)
    local dwb = (nw - fw) / nb
    local t = 1
    if nv > RD_YLIM then
        -- the near end is below the rolled screen: only draw down to it
        t = 0
        if nv - RD_RFV > 0.5 then t = (RD_YLIM - RD_RFV) / (nv - RD_RFV) end
    end
    if t > 0 then
        local nc = RD_RNC
        local ns = RD_RNS
        if t < 1 then
            nx = fx + (nx - fx) * t
            ny = fy + (ny - fy) * t
            nw = fw + (nw - fw) * t
            nc = fc + (nc - fc) * t
            ns = fs + (ns - fs) * t
        end
        RD_E1C = fc; RD_E1S = fs; RD_E0C = nc; RD_E0S = ns
        -- half-width vectors at the two ends
        local ax = fw * fc
        local ay = fw * fs
        local bx = nw * nc
        local by = nw * ns
        local rg = RD_REG_SW + RD_RPAR * 3
        ioports.gpu.texture = TEX_R
        ioports.gpu.multiply = 0xFFFFFFFF
        ioports.gpu.region = rg
        local k = 1.12
        local pw = 0.12 * nw + dwb
        Road.arect(fx - k * ax, fy - k * ay, nx - k * bx, ny - k * by, pw, -1)
        Road.arect(fx + k * ax, fy + k * ay, nx + k * bx, ny + k * by, pw, 1)
        ioports.gpu.region = rg + 1
        pw = 0.12 * (nw - fw) + dwb + 1.5
        Road.arect(fx - ax, fy - ay, nx - bx, ny - by, pw, -1)
        Road.arect(fx + ax, fy + ay, nx + bx, ny + by, pw, 1)
        if RD_RPAR == 0 then
            pw = 0.04 * (fw + nw)
            local kf = 0.335
            local kn = 0.335
            if RD_DCOV == 1 then
                Road.arect(fx - kf * ax, fy - kf * ay, nx - kn * bx, ny - kn * by, 0.08 * nw + 0.7 * (dwb + RD_M2M) + 2, 0)
                Road.arect(fx + kf * ax, fy + kf * ay, nx + kn * bx, ny + kn * by, 0.08 * nw + 0.7 * (dwb + RD_M2M) + 2, 0)
            else
                -- the dash rectangle itself reaches inward over them: the
                -- bands' dashes lie inside the true ones, by up to 0.3 * taper
                local ex = 0.3 * (dwb + RD_M2M) + 0.5
                pw = pw + ex
                kf = 0.335 - 0.5 * ex / fw
                kn = 0.335 - 0.5 * ex / nw
            end
            ioports.gpu.region = rg + 2
            Road.arect(fx - kf * ax, fy - kf * ay, nx - kn * bx, ny - kn * by, pw, 0)
            Road.arect(fx + kf * ax, fy + kf * ay, nx + kn * bx, ny + kn * by, pw, 0)
        end
        ioports.gpu.texture = TEX_MAIN
        ioports.gpu.region = REGION_SOLID
    end
    for i = 0, RD_QCNT - 1 do
        Road.objects(RD_QN[i], RD_QI[i], RD_QU[i], RD_QV[i], RD_QW[i], RD_QA[i], RD_QPK[i], RD_QPU[i], RD_QPV[i], RD_QPW[i], RD_QPA[i])
    end
    RD_QCNT = 0
end

-- Start / finish line over a stretch: a solid band per sub-band, kept inside
-- the asphalt (it is not sheared, so its sides would otherwise stick out).
function Road.finish(cxF, cyF, wF, aF, cxN, cyN, wN, aN, nb, k0, idx)
    ioports.gpu.texture = TEX_MAIN
    ioports.gpu.region = REGION_SOLID
    if idx == 0 then
        ioports.gpu.multiply = rgba(240, 240, 240)
    else
        ioports.gpu.multiply = rgba(28, 24, 24)
    end
    local DX = (cxN - cxF) / nb
    local DY = (cyN - cyF) / nb
    for k = k0, nb - 1 do
        local t = (k + 0.5) / nb
        local ca = aN + (aF - aN) * t
        local cc = math.cos(ca)
        local ss = math.sin(ca)
        local th = DY * cc - DX * ss
        local sh = DX * cc + DY * ss
        if sh < 0 then sh = -sh end
        local hw = wN + (wF - wN) * t - sh * 0.5 - 1
        if th > 0.3 and hw > 1 then
            ioports.gpu.scaleX = hw * 0.25
            ioports.gpu.scaleY = (th + 1) * 0.125
            ioports.gpu.angle = ROT_SIGN * ca
            ioports.gpu.x = math.floor(cxN + (cxF - cxN) * t + 0.5)
            ioports.gpu.y = math.floor(cyN + (cyF - cyN) * t + 0.5)
            ioports.gpu.draw("rotozoom")
        end
    end
    ioports.gpu.multiply = 0xFFFFFFFF
end

-- Boost pad over a stretch: one aligned rectangle from its far to its near end.
function Road.pad(cxF, cyF, wF, aF, vF, cxN, cyN, wN, aN, vN, flag, idx)
    if vN > RD_YLIM then
        if vN - vF < 0.5 then return end
        local t = (RD_YLIM - vF) / (vN - vF)
        if t <= 0 then return end
        cxN = cxF + (cxN - cxF) * t
        cyN = cyF + (cyN - cyF) * t
        wN = wF + (wN - wF) * t
        aN = aF + (aN - aF) * t
    end
    RD_E1C = math.cos(aF); RD_E1S = math.sin(aF)
    RD_E0C = math.cos(aN); RD_E0S = math.sin(aN)
    local lF = (flag - 2) * 0.62 * wF
    local lN = (flag - 2) * 0.62 * wN
    ioports.gpu.texture = TEX_MAIN
    ioports.gpu.region = REGION_SOLID
    if idx % 2 == 0 then
        ioports.gpu.multiply = 0xFF28E2FF
    else
        ioports.gpu.multiply = 0xFF1482FF
    end
    Road.arect(cxF + lF * RD_E1C, cyF + lF * RD_E1S, cxN + lN * RD_E0C, cyN + lN * RD_E0S, 0.26 * (wF + wN), 0)
    ioports.gpu.multiply = 0xFFFFFFFF
end

-- EASY lead-in marker (TRK_PROP flag 4..6, lane = 1..3): a short bar in the pad's
-- lane across the middle of the stretch, in the pad colours, blinking in a wave
-- that runs toward the pad.
function Road.mark(cxF, cyF, wF, aF, vF, cxN, cyN, wN, aN, vN, lane, idx)
    if vN > RD_YLIM then
        if vN - vF < 0.5 then return end
        local t = (RD_YLIM - vF) / (vN - vF)
        if t <= 0 then return end
        cxN = cxF + (cxN - cxF) * t
        cyN = cyF + (cyN - cyF) * t
        wN = wF + (wN - wF) * t
        aN = aF + (aN - aF) * t
    end
    local aa = aF + (aN - aF) * 0.2
    local ab = aF + (aN - aF) * 0.8
    RD_E1C = math.cos(aa); RD_E1S = math.sin(aa)
    RD_E0C = math.cos(ab); RD_E0S = math.sin(ab)
    local wa = wF + (wN - wF) * 0.2
    local wb = wF + (wN - wF) * 0.8
    local la = (lane - 2) * 0.62 * wa
    local lb = (lane - 2) * 0.62 * wb
    ioports.gpu.texture = TEX_MAIN
    ioports.gpu.region = REGION_SOLID
    if (math.floor(idx / 3) + RD_MPH) % 2 == 0 then
        ioports.gpu.multiply = 0xFF28E2FF
    else
        ioports.gpu.multiply = 0xFF1482FF
    end
    Road.arect(cxF + (cxN - cxF) * 0.2 + la * RD_E1C, cyF + (cyN - cyF) * 0.2 + la * RD_E1S,
               cxF + (cxN - cxF) * 0.8 + lb * RD_E0C, cyF + (cyN - cyF) * 0.8 + lb * RD_E0S, 0.18 * (wa + wb), 0)
    ioports.gpu.multiply = 0xFFFFFFFF
end

-- Gantry, roadside props and rival craft at edge n (segment n for rivals).
function Road.objects(n, idx, uN, vN, wN, aN, pk, pU, pV, pW, pA)
    local rs = ROT_SIGN
    local roll = RD_ROLL
    local cosR = RD_COS
    local sinR = RD_SIN
    ioports.gpu.texture = TEX_MAIN
    -- -------------------------------------------------------------
    -- Start / finish gantry over segment 2
    -- -------------------------------------------------------------
    if idx == 2 and n < RD_DRAW and wN > 8 then
        ioports.gpu.angle = -rs * roll
        -- posts: from the road up to the banner (0.5 * half-road tall)
        ioports.gpu.region = REGION_SOLID
        ioports.gpu.scaleX = wN * 0.0200
        ioports.gpu.scaleY = wN * 0.0625
        ioports.gpu.multiply = rgba(214, 214, 224)
        for side = -1, 1, 2 do
            local pu = uN + side * wN * 1.12
            local pv = vN - wN * 0.25 - RD_PV
            ioports.gpu.x = HALF_W + pu * cosR + pv * sinR
            ioports.gpu.y = RD_PV - pu * sinR + pv * cosR
            ioports.gpu.draw("rotozoom")
        end
        -- chequered banner across the top (hot spot = bottom centre)
        local bv = vN - wN * 0.5 - RD_PV
        ioports.gpu.region = REGION_BANNER
        ioports.gpu.scaleX = wN * 2.4 / 512
        ioports.gpu.scaleY = wN * 0.34 / 40
        ioports.gpu.x = HALF_W + uN * cosR + bv * sinR
        ioports.gpu.y = RD_PV - uN * sinR + bv * cosR
        ioports.gpu.multiply = 0xFFFFFFFF
        ioports.gpu.draw("rotozoom")
        ioports.gpu.region = REGION_SOLID
    end

    -- -------------------------------------------------------------
    -- Roadside props standing at this edge (skipped when they would be
    -- far off the screen: they still cost fill there).  A prop stands at
    -- a lateral offset from the edge's road-centre point, in the frame of
    -- the outside world (RD_PC / RD_PS / RD_PA): the road's own frame, and
    -- in a barrel roll that frame turned by RD_RX about the road-centre
    -- point, so props swing round the road with the horizon.  Off the roll
    -- they can only be off to the left (left props) or the right, which is
    -- all that is tested; in a roll they can be anywhere.
    -- -------------------------------------------------------------
    if pk % 4096 ~= 0 and wN > 1.6 and wN < 300 then
        local pl = math.floor((pk % 4096) / 64)
        local pr = pk % 64
        local sv = vN - RD_PV
        local bx = HALF_W + uN * cosR + sv * sinR
        local by = RD_PV - uN * sinR + sv * cosR
        ioports.gpu.multiply = 0xFFFFFFFF
        if RD_RX == 0 then
            ioports.gpu.angle = -rs * roll
            if pl > 0 then
                local off = -(PROP_OFF[pl] + (idx * 13 % 5) * PROP_JS[pl]) * wN
                local px0 = bx + off * cosR
                if px0 > -90 - 0.5 * RD_PROP_W[pl] * PROP_K[pl] * wN / ROAD_HALF then
                    local sc = PROP_K[pl] * wN / ROAD_HALF
                    ioports.gpu.region = PROP_REGION[pl]
                    ioports.gpu.scaleX = sc
                    ioports.gpu.scaleY = sc
                    ioports.gpu.x = px0
                    ioports.gpu.y = by - off * sinR
                    ioports.gpu.draw("rotozoom")
                end
            end
            if pr > 0 then
                local off = (PROP_OFF[pr] + (idx * 7 % 5) * PROP_JS[pr]) * wN
                local px0 = bx + off * cosR
                if px0 < SCREEN_W + 90 + 0.5 * RD_PROP_W[pr] * PROP_K[pr] * wN / ROAD_HALF then
                    local sc = PROP_K[pr] * wN / ROAD_HALF
                    ioports.gpu.region = PROP_REGION[pr]
                    ioports.gpu.scaleX = sc
                    ioports.gpu.scaleY = sc
                    ioports.gpu.x = px0
                    ioports.gpu.y = by - off * sinR
                    ioports.gpu.draw("rotozoom")
                end
            end
        else
            -- barrel roll: the offset turns with the outside world
            local pc = RD_PC
            local ps = RD_PS
            ioports.gpu.angle = RD_PA
            for side = -1, 1, 2 do
                local k = pl
                if side == 1 then k = pr end
                if k > 0 then
                    local off
                    if side == 1 then
                        off = (PROP_OFF[k] + (idx * 7 % 5) * PROP_JS[k]) * wN
                    else
                        off = -(PROP_OFF[k] + (idx * 13 % 5) * PROP_JS[k]) * wN
                    end
                    local px0 = bx + off * pc
                    local py0 = by - off * ps
                    local sc = PROP_K[k] * wN / ROAD_HALF
                    local m = 90 + RD_PROP_M[k] * sc
                    if px0 > -m and px0 < SCREEN_W + m and py0 > -m and py0 < SCREEN_H + m then
                        ioports.gpu.region = PROP_REGION[k]
                        ioports.gpu.scaleX = sc
                        ioports.gpu.scaleY = sc
                        ioports.gpu.x = px0
                        ioports.gpu.y = py0
                        ioports.gpu.draw("rotozoom")
                    end
                end
            end
        end
        ioports.gpu.region = REGION_SOLID
    end

    -- -------------------------------------------------------------
    -- Rival craft whose position lies in segment n (between edge n
    -- and edge n+1).  These use the true neighbouring edge, so keep the
    -- previous edge values in step (see below).
    -- -------------------------------------------------------------
    while RD_NRN == n and n < RD_DRAW do
        local t   = RV_T[RD_RVI]
        local ru  = uN + (pU - uN) * t
        local rv  = vN + (pV - vN) * t
        local rw  = wN + (pW - wN) * t
        local pw  = pA - aN
        if pw > 3.14159265 then pw = pw - 6.2831853 end
        if pw < -3.14159265 then pw = pw + 6.2831853 end
        local ra  = aN + pw * t
        local sv  = rv - RD_PV
        local lat = RV_X[RD_RVI] * rw
        local bx  = HALF_W + ru * cosR + sv * sinR + lat * math.cos(ra)
        local by  = RD_PV - ru * sinR + sv * cosR + lat * math.sin(ra)
        local sc  = (CAR_WORLD_W / 96) * rw / ROAD_HALF
        ioports.gpu.angle = rs * ra
        ioports.gpu.scaleX = sc
        ioports.gpu.scaleY = sc
        ioports.gpu.x = bx
        ioports.gpu.y = by
        ioports.gpu.region = REGION_SHADOW
        ioports.gpu.multiply = 0xFFFFFFFF
        ioports.gpu.draw("rotozoom")
        ioports.gpu.region = REGION_CAR_RIVAL
        ioports.gpu.multiply = rgba(RV_R[RD_RVI], RV_G[RD_RVI], RV_B[RD_RVI])
        ioports.gpu.draw("rotozoom")
        ioports.gpu.multiply = 0xFFFFFFFF
        local ek = RV_E[RD_RVI]
        if ek ~= 0 then
            -- emote, upright on screen: sweat drop floating over a
            -- craft being caught, impact star on one just passed
            local es = sc * 1.15
            local fl = ((system.frames() // 4) % 4) * 0.6 * sc
            ioports.gpu.angle = 0
            ioports.gpu.scaleX = es
            ioports.gpu.scaleY = es
            ioports.gpu.x = bx
            if ek == 1 then
                ioports.gpu.region = REGION_EMO_DROP
                ioports.gpu.y = by - 58 * sc - fl
            else
                ioports.gpu.region = REGION_EMO_STAR
                ioports.gpu.y = by - 30 * sc
            end
            ioports.gpu.draw("rotozoom")
        end
        ioports.gpu.region = REGION_SOLID
        RD_RVI = RD_RVI + 1
        if RD_RVI < RV_CNT then RD_NRN = RV_N[RD_RVI] else RD_NRN = -1 end
    end
    ioports.gpu.region = REGION_SOLID
end

-- ----------------------------------------------------------------------------
-- The road itself.
--   pos   distance of the CAMERA along the track (units); the car is
--         PLAYER_Z ahead of it
--   px    lateral position of the car, -1..1 = the tarmac
--   roll  camera roll, radians, clockwise-positive
-- Rival craft come from Rivals.prepare() (RV_* arrays, sorted far to near).
-- ----------------------------------------------------------------------------
function Road.render(pos, px, roll)
    local N      = TRK_N
    local DRAW   = RD_DRAW
    local P      = RD_PITCH
    local sinR   = math.sin(roll)
    local cosR   = math.cos(roll)
    local asinR  = sinR
    if asinR < 0 then asinR = -asinR end
    local rs     = ROT_SIGN
    RD_ROLL = roll
    RD_PV   = CAR_Y
    RD_SIN  = sinR
    RD_COS  = cosR
    RD_MPH  = system.frames() // 6
    -- roadside props belong to the outside world: in a barrel roll they turn with
    -- the sky (the same angle, roll + RD_RX, as Road.draw_background)
    RD_PC = cosR
    RD_PS = sinR
    RD_PA = -rs * roll
    if RD_RX ~= 0 then
        RD_PA = -rs * (roll + RD_RX)
        RD_PC = math.cos(roll + RD_RX)
        RD_PS = math.sin(roll + RD_RX)
    end

    local base   = math.floor(pos / SEG_LEN)
    local pct    = pos / SEG_LEN - base
    -- The camera rides on the (banked) road surface at the car's lateral
    -- position: on a tilted road that point is displaced sideways by cos(bank)
    -- and DOWN the slope by sin(bank), so the view must follow it.
    local bankC  = Track.bank_at(pos + PLAYER_Z)
    local camX   = px * ROAD_HALF * math.cos(bankC)
    -- (the drop is capped: on a very steep bank the eye would otherwise sink
    -- below the road's centreline and the road would project above the horizon)
    local drop   = px * ROAD_HALF * math.sin(bankC)
    if drop > CAM_H * 0.50 then drop = CAM_H * 0.50 end
    if drop < -CAM_H * 0.50 then drop = -CAM_H * 0.50 end
    local camY   = CAM_H + Track.hill_at(pos + PLAYER_Z) - drop
    -- unrolled rows below this are off the rolled screen: not worth a draw
    local acosR  = cosR
    if acosR < 0 then acosR = -acosR end
    local ext    = RD_PV
    if SCREEN_H - RD_PV > ext then ext = SCREEN_H - RD_PV end
    local ylim   = RD_PV + ext * acosR + 330 * asinR + P

    ioports.gpu.texture = TEX_MAIN
    Road.draw_background()
    ioports.gpu.texture = TEX_MAIN
    ioports.gpu.region = REGION_SOLID

    -- Forward pass: how far the road has swung sideways by the far edge.
    local x  = 0
    local dx = -TRK_CURVE[base % N] * pct
    for n = 0, DRAW - 1 do
        x  = x + dx
        dx = dx + TRK_CURVE[(base + n) % N]
    end

    -- Haze layers go in after these segment numbers (far to near).
    -- four thin layers instead of one thick one: the far road dissolves into
    -- the haze gradually instead of ending in a visible shape
    local fog1 = math.floor(DRAW * 0.86)
    local fog2 = math.floor(DRAW * 0.68)
    local fog3 = math.floor(DRAW * 0.50)
    local fog4 = math.floor(DRAW * 0.34)
    local fog5 = -1
    local ftop = HORIZON_Y      -- highest screen row of the far end's (tilted) edge

    -- Rivals, sorted far to near by Rivals.prepare().
    RD_RVI = 0
    RD_NRN = -1
    if RV_CNT > 0 then RD_NRN = RV_N[0] end
    RD_YLIM = ylim
    RD_RON = 0
    RD_QCNT = 0
    if RD_SWSET ~= TH_ROADSET then Road.def_swatches() end

    -- Far edge of the stretch still to be filled (the last edge a band was
    -- drawn up to).  Segments shorter than a band are merged into the next.
    local nF = DRAW
    local fade0 = DRAW - RD_FADE
    local uF = 0
    local vF = 0
    local wF = 0
    local aF = 0
    local cxF = 0
    local cyF = 0
    -- the previous (farther) edge, for rivals standing in a segment
    local pU = 0
    local pV = 0
    local pW = 0
    local pA = 0

    for n = DRAW, 4, -1 do
        local idx = (base + n) % N
        if n < DRAW then
            dx = dx - TRK_CURVE[idx]
            x  = x - dx
        end

        -- Near edge of segment n (= far edge of segment n-1): perspective.
        local z  = (n - pct) * SEG_LEN
        local s  = FOCAL / z
        local uN = (x - camX) * s
        local vN = HORIZON_Y - s * (TRK_HILL[idx] - camY)
        local wN = s * ROAD_HALF
        local aN = TRK_BANK[idx] - roll
        -- (barrel rolls: the road ahead is drawn as ordinary road; only the
        -- world outside it turns, in Road.draw_background, by RD_RX)
        local pk = TRK_PROP[idx]

        if n == DRAW then
            -- (no far cap: the farthest RD_FADE segments of road are drawn with a falling
            -- alpha instead, so the road thins into the haze with no edge and no shape)
            uF = uN; vF = vN; wF = wN; aF = aN; nF = n
            local svr = vN - RD_PV
            cxF = HALF_W + uN * cosR + svr * sinR
            cyF = RD_PV - uN * sinR + svr * cosR
            ftop = vN - wN * math.abs(math.sin(TRK_BANK[idx]))
        else
            local hseg = vN - vF
            if hseg >= P or (n == 4 and hseg > 0.5) then
                -- ---------------------------------------------------------
                -- Fill from the last drawn edge F down to this one N.
                --
                -- Each band is ONE draw of a window of h rows of a sheared
                -- tile: a parallelogram whose far and near sides lie along
                -- the road's lateral direction and whose short sides slant
                -- with the road, so neighbouring bands tile without steps.
                -- What it cannot do is taper (both its far and near side
                -- are as wide as its middle): the band count is chosen to
                -- keep that error small (far road), or the near road's
                -- edges are redrawn as aligned rectangles over coarse bands
                -- ("M2", when the stretch is wider than RD_W2).
                -- ---------------------------------------------------------
                local par = math.floor(idx / RUMBLE_LEN) % 2
                local dw = aF - aN
                if dw > 3.14159265 then dw = dw - 6.2831853 end
                if dw < -3.14159265 then dw = dw + 6.2831853 end
                aF = aN + dw
                local flag = 0
                if pk >= 4096 then flag = math.floor(pk / 4096) end
                -- the two edges' centres on the (rolled) screen
                local sv  = vN - RD_PV
                local cxN = HALF_W + uN * cosR + sv * sinR
                local cyN = RD_PV - uN * sinR + sv * cosR
                local nb = 0
                local m2 = 0
                local ecN = 1
                local esN = 0
                if wF >= RD_W2 then
                    -- (not where the road is seen nearly edge-on: its lateral
                    -- direction nearly along the road on screen)
                    ecN = math.cos(aN)
                    esN = math.sin(aN)
                    local ddx = cxN - cxF
                    local ddy = cyN - cyF
                    local cr = ecN * ddy - esN * ddx
                    if cr * cr >= 0.25 * (ddx * ddx + ddy * ddy) then m2 = 1 end
                end
                if m2 == 1 then
                    -- NEAR ROAD: part of a run of straight road of one stripe,
                    -- drawn as a whole by Road.m2_flush (bands + rectangles)
                    if RD_RON == 1 then
                        if RD_RPAR ~= par or RD_RNI >= 6 or Road.m2_ok(cxN, cyN, wN, ecN, esN) == 0 then
                            Road.m2_flush()
                        end
                    end
                    if RD_RON == 1 then
                        -- extend the run through this stretch
                        RD_RNI = RD_RNI + 1
                        RD_RNA = RD_RNA - dw
                    else
                        RD_RON = 1; RD_RPAR = par; RD_RNI = 0
                        RD_RFX = cxF; RD_RFY = cyF; RD_RFW = wF; RD_RFA = aF; RD_RFV = vF
                        RD_RFC = math.cos(aF); RD_RFS = math.sin(aF)
                        RD_RNA = aN
                    end
                    RD_RNX = cxN; RD_RNY = cyN; RD_RNW = wN; RD_RNC = ecN; RD_RNS = esN; RD_RNV = vN
                    -- the start line and boost pads go over the rectangles
                    if idx <= 1 or flag > 0 then
                        nb = math.floor((wN - wF) / (RD_M2K * wF) + 0.9)
                        if nb < 1 then nb = 1 end
                        Road.m2_flush()
                    end
                else
                    -- FAR ROAD: bands thin enough that their taper stays under
                    -- RD_TAPER px; a road that twists quickly needs thinner
                    -- bands too, or each one sticks out as a tilted slab
                    nb = math.floor(hseg / P + 0.5)
                    local ntp = math.floor((wN - wF) * 1.12 / (RD_TAPER + RD_TAPK * wF)) + 1
                    if ntp > nb then nb = ntp end
                    local da = dw
                    if da < 0 then da = -da end
                    local nt = math.floor(da / 0.14) + 1
                    if nt > 6 then nt = 6 end
                    if nt > nb then nb = nt end
                    if nb < 1 then nb = 1 end
                    if nb > 32 then nb = 32 end
                    Road.m2_flush()
                    if nF > fade0 then
                        RD_FD = 1
                        RD_FS0 = 1 / (nF - pct)
                        RD_FS1 = 1 / (n - pct)
                        RD_FA0 = (DRAW - pct) / RD_FADE
                    end
                    Road.bands(cxF, cyF, wF, aF, vF, cxN, cyN, wN, aN, vN, nb, par, 0)
                    RD_FD = 0
                end
                if idx <= 1 then
                    -- the start / finish line is drawn unsheared: thin bands
                    local nf = (cxF - cxN) * 0.25
                    if nf < 0 then nf = -nf end
                    nf = math.floor(nf) + 1
                    if nf > 16 then nf = 16 end
                    if nf > nb then nb = nf end
                    local k0 = 0
                    if vN > ylim then k0 = math.floor((vN - ylim) * nb / hseg) end
                    Road.finish(cxF, cyF, wF, aF, cxN, cyN, wN, aN, nb, k0, idx)
                end
                if flag > 0 and wN > 5 then
                    if flag < 4 then
                        Road.pad(cxF, cyF, wF, aF, vF, cxN, cyN, wN, aN, vN, flag, idx)
                    elseif n <= fade0 and wN > 12 then
                        Road.mark(cxF, cyF, wF, aF, vF, cxN, cyN, wN, aN, vN, flag - 3, idx)
                    end
                end
                uF = uN; vF = vN; wF = wN; aF = aN; cxF = cxN; cyF = cyN; nF = n
            elseif hseg <= 0 then
                -- hidden behind a crest: start again from this edge
                Road.m2_flush()
                uF = uN; vF = vN; wF = wN; aF = aN; nF = n
                local svr = vN - RD_PV
                cxF = HALF_W + uN * cosR + svr * sinR
                cyF = RD_PV - uN * sinR + svr * cosR
            end
        end

        -- Gantry, props and rivals at this edge.  While a run of near-road
        -- rectangles is open they wait for it (they stand on top of it).
        if (idx == 2 and n < DRAW and wN > 8) or (pk % 4096 ~= 0 and wN > 1.6 and wN < 300) or (RD_NRN == n and n < DRAW) then
            if RD_RON == 1 and RD_QCNT < 8 then
                local q = RD_QCNT
                RD_QN[q] = n; RD_QI[q] = idx; RD_QU[q] = uN; RD_QV[q] = vN; RD_QW[q] = wN; RD_QA[q] = aN
                RD_QPK[q] = pk; RD_QPU[q] = pU; RD_QPV[q] = pV; RD_QPW[q] = pW; RD_QPA[q] = pA
                RD_QCNT = q + 1
            else
                Road.m2_flush()
                Road.objects(n, idx, uN, vN, wN, aN, pk, pU, pV, pW, pA)
            end
        end

        -- Haze layers
        if n == fog1 or n == fog2 or n == fog3 or n == fog4 then
            Road.m2_flush()
            -- (interpolated by pct: the bare edge row jumps back a segment every
            -- time the camera crosses a boundary, which made the haze band flicker)
            -- (and pushed down to the lowest corner of the edge: on a banked road the
            -- edge is tilted, and a slab ending at its middle would cut across the road
            -- diagonally, tinting half of a stretch and not the other half.  Road nearer
            -- than this edge is drawn after the slab and covers it.)
            local tb = math.sin(TRK_BANK[idx])
            if tb < 0 then tb = -tb end
            local fa = RD_FOG_A * (1 - RD_FOGB * tb)
            tb = wN * tb
            local vt = vN - tb
            if ftop < vt then vt = ftop end
            Road.fog(vt - 3, vN + (pV - vN) * pct + tb, fa)
            ioports.gpu.region = REGION_SOLID
        end

        pU = uN; pV = vN; pW = wN; pA = aN
    end
    Road.m2_flush()
    -- the rest of the frame expects the sprite texture, solid region, no tint
    ioports.gpu.texture = TEX_MAIN
    ioports.gpu.region = REGION_SOLID
    ioports.gpu.multiply = 0xFFFFFFFF
end

-- The player's craft, shadow and thrusters.
--   car_ang  roll of the craft relative to the (unrolled) world, radians
--   bank     roll of the road under it (shadow lies on the road)
--   roll     camera roll
--   bob      vertical offset in pixels (bumps, speed vibration)
--   boosting 1 while a boost burst is active
function Road.draw_player(car_ang, bank, roll, bob, boosting, speedfrac)
    local rs = ROT_SIGN
    local sc = (FOCAL / PLAYER_Z) * CAR_WORLD_W / 96
    -- the craft sits where the (rolled) world carries it: CAR_Y when the
    -- pivot is the craft itself, up the screen during a barrel roll
    local dv = CAR_Y - RD_PV
    local ax = HALF_W + dv * RD_SIN
    local ay = RD_PV + dv * RD_COS
    ioports.gpu.texture = TEX_MAIN
    ioports.gpu.multiply = 0xFFFFFFFF

    -- shadow on the road surface
    ioports.gpu.region = REGION_SHADOW
    ioports.gpu.scaleX = sc * 1.1
    ioports.gpu.scaleY = sc * 1.1
    ioports.gpu.angle = rs * (bank - roll)
    ioports.gpu.x = ax
    ioports.gpu.y = ay + 4
    ioports.gpu.draw("rotozoom")
    -- a second, tighter pass darkens the middle so the craft reads as
    -- hovering over the road (most useful mid barrel roll)
    ioports.gpu.scaleX = sc * 0.75
    ioports.gpu.scaleY = sc * 0.75
    ioports.gpu.draw("rotozoom")

    local ang = car_ang - roll
    local ca = math.cos(ang)
    local sa = math.sin(ang)
    local cy = ay + bob

    -- thrusters flicker on the frame counter
    local fr = REGION_FLAME0 + (system.frames() // 3) % 2
    local fl = sc * (0.55 + speedfrac * 0.75)
    if boosting == 1 then fl = fl * 1.6 end
    ioports.gpu.region = fr
    ioports.gpu.scaleX = fl
    ioports.gpu.scaleY = fl
    ioports.gpu.angle = rs * ang
    for k = 0, 1 do
        local ox = (k * 2 - 1) * 22 * sc
        local oy = -3 * sc
        ioports.gpu.x = ax + ox * ca - oy * sa
        ioports.gpu.y = cy + ox * sa + oy * ca
        ioports.gpu.draw("rotozoom")
    end

    ioports.gpu.region = REGION_CAR_PLAYER
    ioports.gpu.scaleX = sc
    ioports.gpu.scaleY = sc
    ioports.gpu.angle = rs * ang
    ioports.gpu.x = ax
    ioports.gpu.y = cy
    ioports.gpu.draw("rotozoom")

    -- emotes over the craft: "!" while someone fast closes in behind
    -- (blinking), a star on impact
    if PL_STAR > 0 then
        ioports.gpu.region = REGION_EMO_STAR
        local pul = 1.0 + (PL_STAR % 6) * 0.05
        ioports.gpu.angle = 0
        ioports.gpu.scaleX = sc * 1.3 * pul
        ioports.gpu.scaleY = sc * 1.3 * pul
        ioports.gpu.x = ax
        ioports.gpu.y = cy - 34 * sc
        ioports.gpu.draw("rotozoom")
    elseif PL_ALERT == 1 and (system.frames() // 7) % 2 == 0 then
        ioports.gpu.region = REGION_EMO_EXCL
        ioports.gpu.angle = 0
        ioports.gpu.scaleX = sc * 1.25
        ioports.gpu.scaleY = sc * 1.25
        ioports.gpu.x = ax
        ioports.gpu.y = cy - 62 * sc
        ioports.gpu.draw("rotozoom")
    end
    ioports.gpu.region = REGION_SOLID
end
