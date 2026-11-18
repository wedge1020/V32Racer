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
RD_OCC     = 1
RD_FOGD    = 100       -- the haze layers are placed as for this many segments drawn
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
RD_PROP_H = {}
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
local RD_REG_SW2  = 68     -- TEX_R: 68 / 69 outer-rumble swatch (parity 0 / 1; NEON SPIRE's fuchsia)
local RD_REG_SW   = 62     -- TEX_R: 62..64 rumble / asphalt / lane swatch, parity 0; 65..67 parity 1
RD_TAPER   = 3.0
RD_TAPK    = 0.02
RD_W2      = 80
RD_M2K     = 0.10
RD_OV      = 1.25      -- each band reaches this many pixels past its near edge (no seams)
RD_M2M     = 0.7       -- near bands stop this far (px) inside the outer rumble line
RD_SKIP    = 1.5       -- far field: a segment under this many px tall lets the next edge be passed over
RD_STR     = 0.5       -- a run of aligned rectangles is straight to within this (px)
RD_SWSET   = -1        -- road set the swatch regions are defined for
RD_YLIM    = 0
-- the run of near road whose aligned rectangles are still to be drawn
RD_RON = 0; RD_RPAR = 0; RD_RNI = 0; RD_RCONT = 0
RD_Q1X = 0; RD_Q1Y = 0; RD_Q2X = 0; RD_Q2Y = 0
RD_PBX = 0; RD_PBY = 0; RD_PHW = 0; RD_PHT = 0
RD_SPLIT = 0           -- (parity + 1) of a run just ended at a prop: the next one continues it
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
RD_NXB = {}
RD_NPX = {}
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
        RD_PROP_H[i] = REGION_H[PROP_REGION[i]]
        RD_PROP_M[i] = RD_PROP_W[i] * 0.5
        if REGION_H[PROP_REGION[i]] > RD_PROP_M[i] then RD_PROP_M[i] = REGION_H[PROP_REGION[i]] end
    end
    -- the near tile's window end and pivot (the cross-section's centre
    -- averaged over the rows) for a window of h rows (Road.bands)
    for h = 1, 64 do
        RD_NXB[h] = 447 + (h - 1) // 2
        local hm = h // 2
        if h == hm * 2 then RD_NPX[h] = 223.5 + hm * 0.5 else RD_NPX[h] = 224 + hm * hm / h end
    end
    for i = 0, 7 do
        RD_QN[i] = 0; RD_QI[i] = 0; RD_QU[i] = 0; RD_QV[i] = 0; RD_QW[i] = 0; RD_QA[i] = 0
        RD_QPK[i] = 0; RD_QPU[i] = 0; RD_QPV[i] = 0; RD_QPW[i] = 0; RD_QPA[i] = 0
    end
    Road.init_drifters()
    Road.set_quality(0)
end

-- 0 = high, 1 = medium, 2 = low.
--   RD_DRAW   segments drawn (high: 72 again since v0.16 -- the last segments
--             are under 2 px tall and fade out anyway)
--   RD_FOGD   the haze layers are placed as if this many were drawn
--   RD_OCC    1 = test each prop in a near-road run against the run's nearer
--             road (Road.hides; about 0.6-1.1k Lua ops a frame), 0 = trust the
--             queue (props stand at the banked rumble line, so it rarely matters)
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
        RD_DRAW = 72; RD_FOGD = 80; RD_OCC = 1; RD_PITCH = 4; RD_TAPER = 4.0; RD_TAPK = 0.03; RD_W2 = 110; RD_M2K = 0.25
    elseif q == 1 then
        RD_DRAW = 56; RD_FOGD = 56; RD_OCC = 0; RD_PITCH = 5; RD_TAPER = 5.0; RD_TAPK = 0.04; RD_W2 = 120; RD_M2K = 0.30
    else
        RD_DRAW = 42; RD_FOGD = 42; RD_OCC = 0; RD_PITCH = 6; RD_TAPER = 7.0; RD_TAPK = 0.05; RD_W2 = 140; RD_M2K = 0.35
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
        -- STAR FRONT: every other pair flies the other way, so it reads as a battle
        local dir = 1
        if TH_BATTLE == 1 and (i // 2) % 2 == 1 then dir = -1 end
        local x = DR_X[i] - dir * fr * DR_V[i] * vm - RD_SCROLL * DR_P[i]
        x = x - 1100 * math.floor(x / 1100) - 230
        local sc = DR_S[i] * TH_DR_SC
        local cu = x - HALF_W
        local sv = hy - DR_Y[i] - RD_PV
        if TH_DR_BOB > 0 then sv = sv + TH_DR_BOB * math.sin(fr * 0.045 + i * 1.7) end
        ioports.gpu.scaleX = sc * dir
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
    if RD_CA < 255 then
        ioports.gpu.clear(TH_GR1_R, TH_GR1_G, TH_GR1_B, RD_CA)   -- (only while boosting: the roadside trails)
    else
        ioports.gpu.clear(TH_GR1_R, TH_GR1_G, TH_GR1_B)
    end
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
        -- (Road.rrect's work, once for all eight)
        ioports.gpu.scaleX = 0.25
        ioports.gpu.scaleY = 0.25
        ioports.gpu.angle = -ROT_SIGN * RD_ROLL
        ioports.gpu.multiply = rgba(255, 255, 255, 200)
        for i = 0, 7 do
            local cu = RD_STAR_U[i]
            local sv = hy + RD_STAR_V[i] * 0.55 - 30 - RD_PV
            ioports.gpu.x = HALF_W + cu * cosR + sv * sinR
            ioports.gpu.y = RD_PV - cu * sinR + sv * cosR
            ioports.gpu.draw("rotozoom")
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
        -- it sits far behind the backdrop: it slides with the turns at a third of its speed and
        -- comes round again from the other side
        local su = TH_SUN_U - RD_SCROLL * 0.35 + 550
        su = su - 1100 * math.floor(su / 1100) - 550
        ioports.gpu.x = HALF_W + su * cosR + sv * sinR
        ioports.gpu.y = RD_PV - su * sinR + sv * cosR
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
    ioports.gpu.texture = TH_BGTEX         -- (TEX_B; STAR FRONT's strip lives on TEX_MAIN)
    ioports.gpu.region = TH_BGWR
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

    ioports.gpu.texture = TEX_B
    if TH_BATTLE == 1 then Road.draw_battle(off0, sv) end

    if TH_DR_N > 0 then Road.draw_drifters(1) end

    ioports.gpu.texture = TEX_MAIN
    ioports.gpu.region = REGION_SOLID
    RD_ROLL = oR
    RD_SIN  = oS
    RD_COS  = oC
    RD_PV   = oP
end

-- ----------------------------------------------------------------------------
-- STAR FRONT's staged space battle (TH_BATTLE == 1), drawn over the backdrop
-- strip and scrolled with it (anchors are strip texels, like the windmills;
-- y is from the strip's top row, negative = higher in the sky).  Two set-pieces,
-- each an allied cruiser and an enemy dreadnought trading beam shots on a
-- BT_CYC-frame loop: beam, explosion frames (REGION_EXPL0 + 0..3) on the target,
-- a second blast, then the return shot.  A few flak bursts pop on their own
-- loops, and the allied fighters (drifters) flash their guns.  About 4-9 draws
-- a frame (none when the set-pieces are outside the 820 px window); nothing
-- here runs on other courses.
-- ----------------------------------------------------------------------------
BT_CYC = 192
BT_N = 2
BT_AX = {}; BT_AY = {}; BT_AF = {}     -- cruiser anchor, facing (+1 bow right, -1 mirrored)
BT_EX = {}; BT_EY = {}; BT_EF = {}     -- dreadnought anchor, facing (+1 bow left as drawn, -1 mirrored)
BT_PH = {}                             -- loop offset (frames)
BT_SX = {}; BT_SY = {}; BT_SA = {}; BT_SL = {}    -- allied beam: muzzle, angle, length (texels)
BT_RX = {}; BT_RY = {}; BT_RA = {}; BT_RL = {}    -- return beam
BT_HX = {}; BT_HY = {}                 -- hit point on the dreadnought
BT_GX = {}; BT_GY = {}                 -- hit point on the cruiser
BT_FN = 4
BT_FX = {}; BT_FY = {}; BT_FP = {}     -- flak bursts: anchor, loop offset
BT_OFF = 0
BT_SV = 0
BT_U = 0                               -- Road.bt_u: window u of the last anchor tested

function Road.init_battle()
    BT_AX[0] = 150; BT_AY[0] = 34;  BT_AF[0] = 1
    BT_EX[0] = 410; BT_EY[0] = 14;  BT_EF[0] = 1;  BT_PH[0] = 0
    BT_AX[1] = 990; BT_AY[1] = 22;  BT_AF[1] = -1
    BT_EX[1] = 770; BT_EY[1] = 38;  BT_EF[1] = -1; BT_PH[1] = 96
    for g = 0, BT_N - 1 do
        local af = BT_AF[g]
        local ef = BT_EF[g]
        BT_SX[g] = BT_AX[g] + af * 30; BT_SY[g] = BT_AY[g] - 14       -- forward turret
        BT_HX[g] = BT_EX[g] + ef * 6;  BT_HY[g] = BT_EY[g] + 2
        BT_RX[g] = BT_EX[g] - ef * 62; BT_RY[g] = BT_EY[g] - 2        -- the dreadnought's eye
        BT_GX[g] = BT_AX[g] + af * 20; BT_GY[g] = BT_AY[g] + 2
        local dx = BT_HX[g] - BT_SX[g]
        local dy = BT_HY[g] - BT_SY[g]
        BT_SA[g] = math.atan2(dy, dx); BT_SL[g] = math.sqrt(dx * dx + dy * dy)
        dx = BT_GX[g] - BT_RX[g]
        dy = BT_GY[g] - BT_RY[g]
        BT_RA[g] = math.atan2(dy, dx); BT_RL[g] = math.sqrt(dx * dx + dy * dy)
    end
    BT_FX[0] = 290; BT_FY[0] = 2;   BT_FP[0] = 0
    BT_FX[1] = 560; BT_FY[1] = 30;  BT_FP[1] = 23
    BT_FX[2] = 880; BT_FY[2] = -4;  BT_FP[2] = 41
    BT_FX[3] = 40;  BT_FY[3] = 12;  BT_FP[3] = 57
end

-- window u of strip texel x (BT_U), 1 if within `m` px of the 820 px window, else 0
function Road.bt_u(x, m)
    local d = (x - BT_OFF) % 1024
    if d > 1024 - m then d = d - 1024 end
    if d > 820 + m then return 0 end
    BT_U = d - 410
    return 1
end

-- draw the current region at strip texel (x, y)
function Road.bt_put(y)
    local v = BT_SV + y - 96
    ioports.gpu.x = HALF_W + BT_U * RD_COS + v * RD_SIN
    ioports.gpu.y = RD_PV - BT_U * RD_SIN + v * RD_COS
    ioports.gpu.draw("rotozoom")
end

function Road.draw_battle(off0, sv)
    local fr = system.frames()
    local rs = ROT_SIGN
    local wa = -rs * RD_ROLL
    BT_OFF = off0
    BT_SV = sv
    -- the allied fighters' guns flash (drifter type A)
    if (fr // 4) % 3 == 0 then TH_DR_A = REGION_FIGHTER_A1 else TH_DR_A = REGION_FIGHTER_A0 end
    ioports.gpu.texture = TEX_MAIN
    ioports.gpu.multiply = 0xFFFFFFFF
    for g = 0, BT_N - 1 do
        local t = (fr + BT_PH[g]) % BT_CYC
        local bob = 2 * math.sin(fr * 0.03 + g * 2.1)
        -- ships
        ioports.gpu.angle = wa
        ioports.gpu.scaleY = 1
        if Road.bt_u(BT_EX[g], 100) == 1 then
            ioports.gpu.region = REGION_DREAD
            ioports.gpu.scaleX = BT_EF[g]
            Road.bt_put(BT_EY[g] - bob)
        end
        if Road.bt_u(BT_AX[g], 100) == 1 then
            ioports.gpu.region = REGION_CRUISER
            ioports.gpu.scaleX = BT_AF[g]
            Road.bt_put(BT_AY[g] + bob)
        end
        -- beams: grow over 4 frames, flicker, 14 frames long
        if t < 14 then
            if Road.bt_u(BT_SX[g], 280) == 1 then
                local k = (t + 1) * 0.25
                if k > 1 then k = 1 end
                ioports.gpu.region = REGION_BEAM_A
                ioports.gpu.scaleX = BT_SL[g] * k / 96
                if (t // 2) % 2 == 0 then ioports.gpu.scaleY = 1 else ioports.gpu.scaleY = 0.6 end
                ioports.gpu.angle = rs * (BT_SA[g] - RD_ROLL)
                Road.bt_put(BT_SY[g] + bob)
            end
        elseif t >= 96 and t < 110 then
            if Road.bt_u(BT_RX[g], 280) == 1 then
                local k = (t - 95) * 0.25
                if k > 1 then k = 1 end
                ioports.gpu.region = REGION_BEAM_E
                ioports.gpu.scaleX = BT_RL[g] * k / 96
                if (t // 2) % 2 == 0 then ioports.gpu.scaleY = 1 else ioports.gpu.scaleY = 0.6 end
                ioports.gpu.angle = rs * (BT_RA[g] - RD_ROLL)
                Road.bt_put(BT_RY[g] - bob)
            end
        end
        -- explosions: four frames of 5
        ioports.gpu.angle = wa
        if t >= 8 and t < 28 then
            if Road.bt_u(BT_HX[g], 60) == 1 then
                ioports.gpu.region = REGION_EXPL0 + (t - 8) // 5
                ioports.gpu.scaleX = 0.9; ioports.gpu.scaleY = 0.9
                Road.bt_put(BT_HY[g] - bob)
            end
        end
        if t >= 20 and t < 40 then
            if Road.bt_u(BT_HX[g] + BT_EF[g] * 40, 60) == 1 then
                ioports.gpu.region = REGION_EXPL0 + (t - 20) // 5
                ioports.gpu.scaleX = 0.6; ioports.gpu.scaleY = 0.6
                Road.bt_put(BT_HY[g] + 8 - bob)
            end
        end
        if t >= 104 and t < 124 then
            if Road.bt_u(BT_GX[g], 60) == 1 then
                ioports.gpu.region = REGION_EXPL0 + (t - 104) // 5
                ioports.gpu.scaleX = 0.75; ioports.gpu.scaleY = 0.75
                Road.bt_put(BT_GY[g] + bob)
            end
        end
    end
    -- flak: 16-frame bursts on 64-frame loops
    ioports.gpu.scaleX = 0.45
    ioports.gpu.scaleY = 0.45
    for i = 0, BT_FN - 1 do
        local t = (fr + BT_FP[i]) % 64
        if t < 16 then
            if Road.bt_u(BT_FX[i], 30) == 1 then
                ioports.gpu.region = REGION_EXPL0 + t // 4
                Road.bt_put(BT_FY[i])
            end
        end
    end
    ioports.gpu.texture = TEX_B
end

-- One haze layer: from just above the horizon (or higher, vtop, where a banked or
-- climbing road reaches above it) down to screen row `vbot`.
function Road.fog(vtop, vbot, alpha, dtop)
    -- (this used to draw with whatever region was selected last, i.e. a stretched
    -- slice of the road texture or a sprite: a striped slab, and ~4x the fill cost)
    ioports.gpu.region = REGION_SOLID
    local top = HORIZON_Y - 24
    if vtop < top then
        top = vtop
        if top < HORIZON_Y - 48 then top = HORIZON_Y - 48 end
    end
    -- the layers start a few px lower one after another, so the haze fades in
    -- over the backdrop instead of starting at one hard edge
    top = top + dtop
    if RD_RX ~= 0 then
        -- barrel roll: the horizon (and the backdrop's own haze) turns with the
        -- world, not with the banked road, so the band is laid on the sky's roll
        -- and pivot instead of following the road's edge
        local oR = RD_ROLL
        local oS = RD_SIN
        local oC = RD_COS
        local oP = RD_PV
        RD_ROLL = oR + RD_RX
        RD_SIN  = math.sin(RD_ROLL)
        RD_COS  = math.cos(RD_ROLL)
        RD_PV   = CAR_Y + (180 - CAR_Y) * (1 - math.cos(RD_RX)) * 0.5
        local t2 = HORIZON_Y - 24 + dtop
        Road.rrect(0, (t2 + HORIZON_Y + 12) * 0.5, 900, HORIZON_Y + 12 - t2, TH_FOG_R, TH_FOG_G, TH_FOG_B, alpha)
        RD_ROLL = oR
        RD_SIN  = oS
        RD_COS  = oC
        RD_PV   = oP
        return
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
        Regions.define(TEX_R, RD_REG_SW2 + p, 1008, y0, 1015, y0 + 7, 4, 4)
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
    if RD_RCONT == 1 and qs == 0 then
        -- (lane dash, and the run continues one of the same stripe: its far end lies on the
        -- same strip of the run before, so instead of being pulled in, which
        -- left a notch at the joint, it is pushed out until both far corners
        -- reach the boundary)
        s0 = (k1 < 0 and k1 or -k1) * 0.5
        if s0 < -pw then s0 = -pw end
        s1 = s1 + (k0 < 0 and -k0 or k0) * 0.5
    elseif qs == 0 then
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
    elseif ax < -m or ax > SCREEN_W + m then
        s1 = s0
    end
    if hy > 0.001 then
        q = (-m - ay) / hy; if q > s0 then s0 = q end
        q = (SCREEN_H + m - ay) / hy; if q < s1 then s1 = q end
    elseif hy < -0.001 then
        q = (SCREEN_H + m - ay) / hy; if q > s0 then s0 = q end
        q = (-m - ay) / hy; if q < s1 then s1 = q end
    elseif ay < -m or ay > SCREEN_H + m then
        s1 = s0
    end
    if s1 > s0 then
        local mid = (s0 + s1) * 0.5
        local cx = ax + hx * mid
        local cy = ay + hy * mid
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
    local nd = 0
    if m2 == 1 and par == 0 then nd = 1 end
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
            local yb = y0
            if nd == 1 then
                -- near-road underlay on an even stripe: the tiles without lane
                -- dashes (the run draws clean dash rectangles over it)
                h = math.floor(ash / sx + 0.5)
                if h <= 32 then
                    if h < 1 then h = 1 end
                    xa = (TH_ROADSET % 2) * 512
                    yb = 896 + (TH_ROADSET // 2) * 32
                    xb = xa + 446 + h
                    pxv = xa + 223.5 + h * 0.5
                else
                    sx = f * 0.02
                    h = math.floor(ash / sx + 0.5)
                    if h > 64 then h = 64 end
                    xa = 736
                    xb = 846 + h
                    pxv = 791.5 + h * 0.5
                end
                ioports.gpu.minY = yb
            elseif h <= 64 then
                if h < 1 then h = 1 end
                -- (window end and pivot for h rows: see Road.init)
                xb = RD_NXB[h]
                pxv = RD_NPX[h]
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
            ioports.gpu.maxY = yb + h - 1
            ioports.gpu.hotX = hx
            ioports.gpu.hotY = yb + hy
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
    -- (the GPU is left on TEX_R, the band region and maybe a faded tint:
    -- every later draw sets its own; Road.fog's caller sets the texture)
end

-- Does a roadside prop standing at this edge (pk, idx, its road-centre point
-- bx, by, half-road w) reach over the open run's road?  The run is drawn when
-- it ends, before the props queued in it; a prop reaching over its road NEARER
-- than the edge must not wait for it.  Returns 0: clear of the nearer road;
-- 1: over the nearer road only (draw it now, before the run); 2: over both
-- the nearer and the farther road (the run must end here).  The run is
-- straight: its nearer road lies past the edge's lateral line, between the
-- two outer rumble lines extended; its farther road is the quad from its far
-- end to the edge.  A prop is its sprite's box, base on the hot spot (a
-- little wider than the sprite: the hot spot is not always in the middle).
function Road.hides(bx, by, w, a, pk, idx)
    local cx = RD_RNX
    local cy = RD_RNY
    local k = 1.12 * RD_RNW
    -- the four corners of the run so far (far left / right, near left / right)
    local lx = cx - k * RD_RNC
    local ly = cy - k * RD_RNS
    local rx = cx + k * RD_RNC
    local ry = cy + k * RD_RNS
    k = 1.12 * RD_RFW
    RD_Q1X = RD_RFX - k * RD_RFC; RD_Q1Y = RD_RFY - k * RD_RFS
    RD_Q2X = RD_RFX + k * RD_RFC; RD_Q2Y = RD_RFY + k * RD_RFS
    -- the nearer road: from the edge on, the rumble lines carried on 1000 px
    local t = 1000 / ((lx > RD_Q1X and lx - RD_Q1X or RD_Q1X - lx) + (ly > RD_Q1Y and ly - RD_Q1Y or RD_Q1Y - ly) + 0.01)
    local l2x = lx + (lx - RD_Q1X) * t
    local l2y = ly + (ly - RD_Q1Y) * t
    t = 1000 / ((rx > RD_Q2X and rx - RD_Q2X or RD_Q2X - rx) + (ry > RD_Q2Y and ry - RD_Q2Y or RD_Q2Y - ry) + 0.01)
    local r2x = rx + (rx - RD_Q2X) * t
    local r2y = ry + (ry - RD_Q2Y) * t
    local pc = RD_PC
    local ps = RD_PS
    local pl = math.floor((pk % 4096) / 64)
    local pr = pk % 64
    local res = 0
    -- (anchored as in Road.objects)
    k = 1.12 * w
    local ex = k * math.cos(a) - k * pc
    local ey = k * math.sin(a) + k * ps
    for side = -1, 1, 2 do
        local q = pl
        if side == 1 then q = pr end
        if q > 0 then
            local off
            if side == 1 then
                off = (PROP_OFF[q] + (idx * 7 % 5) * PROP_JS[q]) * w
            else
                off = -(PROP_OFF[q] + (idx * 13 % 5) * PROP_JS[q]) * w
            end
            local sc = PROP_K[q] * w / ROAD_HALF
            local hw = RD_PROP_W[q] * sc * 0.7
            -- the box: lateral axis (pc, -ps), up axis (-ps, -pc)
            RD_PBX = bx + side * ex + off * pc
            RD_PBY = by + side * ey - off * ps
            RD_PHW = hw
            RD_PHT = RD_PROP_H[q] * sc
            if Road.qsat(lx, ly, rx, ry, r2x, r2y, l2x, l2y) == 1 then
                if Road.qsat(RD_Q1X, RD_Q1Y, RD_Q2X, RD_Q2Y, rx, ry, lx, ly) == 1 then return 2 end
                res = 1
            end
        end
    end
    return res
end

-- Separating-axis test of the prop box (RD_PBX/PBY base, RD_PHW half-width,
-- RD_PHT height, axes from RD_PC/PS) against the convex quad 1-2-3-4: 1 = overlap.
function Road.qsat(x1, y1, x2, y2, x3, y3, x4, y4)
    local pc = RD_PC
    local ps = RD_PS
    local px = RD_PBX
    local py = RD_PBY
    local ax = RD_PHW * pc
    local ay = -RD_PHW * ps
    local ux = -RD_PHT * ps
    local uy = -RD_PHT * pc
    -- the box's up axis first (it clears most props: road nearer than
    -- their base lies below it)
    local b = -px * ps - py * pc
    local c = -x1 * ps - y1 * pc
    local lo = c
    local hi = c
    c = -x2 * ps - y2 * pc
    if c < lo then lo = c end
    if c > hi then hi = c end
    c = -x3 * ps - y3 * pc
    if c < lo then lo = c end
    if c > hi then hi = c end
    c = -x4 * ps - y4 * pc
    if c < lo then lo = c end
    if c > hi then hi = c end
    if hi <= b or lo >= b + RD_PHT then return 0 end
    local mx = (x1 + x2 + x3 + x4) * 0.25
    local my = (y1 + y2 + y3 + y4) * 0.25
    -- the quad's four edges: the box's corners all outside one of them?
    for e = 1, 4 do
        local sx = x1
        local sy = y1
        local tx = x2
        local ty = y2
        if e == 2 then sx = x2; sy = y2; tx = x3; ty = y3
        elseif e == 3 then sx = x3; sy = y3; tx = x4; ty = y4
        elseif e == 4 then sx = x4; sy = y4; tx = x1; ty = y1 end
        local nx = sy - ty
        local ny = tx - sx
        if nx * (mx - sx) + ny * (my - sy) < 0 then nx = -nx; ny = -ny end
        local da = nx * ax + ny * ay
        if da < 0 then da = -da end
        local du = nx * ux + ny * uy
        if du < 0 then du = 0 end
        if nx * (px - sx) + ny * (py - sy) + da + du <= 0 then return 0 end
    end
    -- the box's two axes: the quad all to one side?
    b = px * pc - py * ps
    c = x1 * pc - y1 * ps
    lo = c
    hi = c
    c = x2 * pc - y2 * ps
    if c < lo then lo = c end
    if c > hi then hi = c end
    c = x3 * pc - y3 * ps
    if c < lo then lo = c end
    if c > hi then hi = c end
    c = x4 * pc - y4 * ps
    if c < lo then lo = c end
    if c > hi then hi = c end
    if hi <= b - RD_PHW or lo >= b + RD_PHW then return 0 end
    return 1
end

-- Road.bands for one band of far road (nb = 1, m2 = 0, which is most of the
-- far field): the same band, without the per-stretch set-up of the loop.
function Road.band1(cxF, cyF, wF, aF, cxN, cyN, wN, aN, par)
    local rs  = ROT_SIGN
    local DX  = cxN - cxF
    local DY  = cyN - cyF
    local dab = aF - aN
    if dab < 0 then dab = -dab end
    if dab * wN < 0.25 then dab = 0 end
    local ov0 = RD_OV
    local y0  = (TH_ROADSET * 2 + par) * 64
    local cx = cxN - DX * 0.5
    local cy = cyN - DY * 0.5
    local ca = (aF + aN) * 0.5
    local f  = wN + (wF - wN) * 0.5
    local cc = math.cos(ca)
    local ss = math.sin(ca)
    local th = DY * cc - DX * ss
    local sh = DX * cc + DY * ss
    if th < 0.5 then th = 0.5 end
    local r = sh / th
    if r > 4 then r = 4 end
    if r < -4 then r = -4 end
    local ov = f * 1.12 * dab
    local bx = cx + ((r * cc - ss) * ov0 - ss * ov) * 0.5
    local by = cy + ((r * ss + cc) * ov0 + cc * ov) * 0.5
    sh = sh + r * ov0
    th = th + ov0 + ov
    ioports.gpu.texture = TEX_R
    ioports.gpu.region = RD_REG_BAND
    ioports.gpu.multiply = 0xFFFFFFFF
    ioports.gpu.minY = y0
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
        if RD_FD == 1 then
            -- far end: this band's own alpha, from its distance (distance is
            -- linear in 1/z along the stretch): 0 at the end of the road
            -- rising to 255 RD_FADE segments in.  (One alpha for a whole
            -- merged stretch made a flat translucent slab with hard edges.)
            local fa = RD_FA0 - 1 / ((RD_FS0 + (RD_FS1 - RD_FS0) * 0.5) * RD_FADE)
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
            -- (window end and pivot for h rows: see Road.init)
            xb = RD_NXB[h]
            pxv = RD_NPX[h]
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
    -- (the GPU is left on TEX_R, the band region and maybe a faded tint:
    -- every later draw sets its own; Road.fog's caller sets the texture)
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
--   * lane dashes (even stripes): the bands come from the dash-free tiles
--     (tools/gen_road.py NEAR0 / FAR0); one clean dash rectangle per line.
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
        if TH_ROADSET == 2 then
            -- NEON SPIRE: a double shoulder, the outer half fuchsia, the inner half cyan, with a small gap between
            k = 1.15
            pw = 0.06 * nw + dwb
            ioports.gpu.region = RD_REG_SW2 + RD_RPAR
            Road.arect(fx - k * ax, fy - k * ay, nx - k * bx, ny - k * by, pw, -1)
            Road.arect(fx + k * ax, fy + k * ay, nx + k * bx, ny + k * by, pw, 1)
            -- the gap: a dark strip over the middle of the two
            k = 1.095
            pw = 0.03 * nw + dwb
            ioports.gpu.texture = TEX_MAIN
            ioports.gpu.region = REGION_SOLID
            ioports.gpu.multiply = rgba(30, 22, 70, 255)
            Road.arect(fx - k * ax, fy - k * ay, nx - k * bx, ny - k * by, pw, -1)
            Road.arect(fx + k * ax, fy + k * ay, nx + k * bx, ny + k * by, pw, 1)
            ioports.gpu.texture = TEX_R
            ioports.gpu.multiply = 0xFFFFFFFF
            k = 1.06
            pw = 0.06 * nw + dwb
            ioports.gpu.region = rg
            Road.arect(fx - k * ax, fy - k * ay, nx - k * bx, ny - k * by, pw, -1)
            Road.arect(fx + k * ax, fy + k * ay, nx + k * bx, ny + k * by, pw, 1)
        else
            Road.arect(fx - k * ax, fy - k * ay, nx - k * bx, ny - k * by, pw, -1)
            Road.arect(fx + k * ax, fy + k * ay, nx + k * bx, ny + k * by, pw, 1)
        end
        ioports.gpu.region = rg + 1
        pw = 0.12 * (nw - fw) + dwb + 1.5
        Road.arect(fx - ax, fy - ay, nx - bx, ny - by, pw, -1)
        Road.arect(fx + ax, fy + ay, nx + bx, ny + by, pw, 1)
        if RD_RPAR == 0 then
            -- (the bands under an even stripe come from the dash-free tiles)
            pw = 0.04 * (fw + nw)
            local kf = 0.335
            local kn = 0.335
            ioports.gpu.region = rg + 2
            if TH_ROADSET == 2 then
                -- NEON SPIRE: a single centre line
                Road.arect(fx, fy, nx, ny, pw, 0)
            else
                Road.arect(fx - kf * ax, fy - kf * ay, nx - kn * bx, ny - kn * by, pw, 0)
                Road.arect(fx + kf * ax, fy + kf * ay, nx + kn * bx, ny + kn * by, pw, 0)
            end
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

-- A parallelogram in the selected tint: centre line from (ax, ay) (far) to
-- (bx, by) (near), its far and near sides along the lateral direction ca and
-- pw px wide along it.  One draw of a window of a white sheared tile of TEX_R
-- (tools/gen_road.py PADF / PADC), like a road band, so the pieces of a boost
-- pad tile edge to edge on a bank or in a bend.  (They used to be rectangles
-- along the centre line with square ends: on a slanted stretch each piece
-- poked out past its neighbour as a sawtooth of "triangles".)
function Road.pgram(ax, ay, bx, by, ca, pw)
    local cc = math.cos(ca)
    local ss = math.sin(ca)
    local DX = bx - ax
    local DY = by - ay
    local th = DY * cc - DX * ss
    if th < 0.5 then th = 0.5 end
    local sh = DX * cc + DY * ss
    local r = sh / th
    if r > 6 then r = 6 end
    if r < -6 then r = -6 end
    -- reach 1 px past the near side (the next piece / nearer road paints over it)
    sh = sh + r
    th = th + 1
    local mx = (ax + bx + r * cc - ss) * 0.5
    local my = (ay + by + r * ss + cc) * 0.5
    local ash = sh
    if ash < 0 then ash = -ash end
    -- fine tile (128 texels, 1/2 texel per row) unless the pad is narrow or
    -- the slant too long for it; then the coarse one (32, 1 texel per row),
    -- split into pieces if even that cannot shear far enough
    local sx = pw * 0.0078125
    local h = math.floor(ash / sx * 2 + 0.5)
    local fine = 1
    if pw < 64 or h > 64 then
        fine = 0
        sx = pw * 0.03125
        h = math.floor(ash / sx + 0.5)
    end
    local np = 1
    if h > 64 then
        np = h // 64 + 1
        h = math.floor(ash / (sx * np) + 0.5)
        th = th / np
    end
    if h < 1 then h = 1 end
    local pxv = 0
    local xb = 0
    local xa = 896
    if fine == 1 then
        xa = 736
        xb = 863 + (h - 1) // 2
        local hm = h // 2
        if h == hm * 2 then pxv = 799.5 + hm * 0.5 else pxv = 800 + hm * hm / h end
    else
        xb = 926 + h
        pxv = 911.5 + h * 0.5
    end
    if sh < 0 then sx = -sx end
    local sy = th / h
    local hx = math.floor(pxv)
    local hy = h // 2
    ioports.gpu.texture = TEX_R
    ioports.gpu.region = RD_REG_BAND
    ioports.gpu.minX = xa
    ioports.gpu.maxX = xb
    ioports.gpu.minY = 64
    ioports.gpu.maxY = 63 + h
    ioports.gpu.hotX = hx
    ioports.gpu.hotY = 64 + hy
    ioports.gpu.scaleX = sx
    ioports.gpu.scaleY = sy
    ioports.gpu.angle = ROT_SIGN * ca
    local rx = (pxv - hx) * sx
    local ry = (h * 0.5 - hy) * sy
    mx = mx - rx * cc + ry * ss
    my = my - rx * ss - ry * cc
    if np > 1 then
        -- pieces along the centre line, far to near
        DX = (bx - ax) / np
        DY = (by - ay) / np
        mx = mx - DX * (np - 1) * 0.5
        my = my - DY * (np - 1) * 0.5
    end
    for k = 1, np do
        ioports.gpu.x = math.floor(mx + 0.5)
        ioports.gpu.y = math.floor(my + 0.5)
        ioports.gpu.draw("rotozoom")
        mx = mx + DX
        my = my + DY
    end
    ioports.gpu.texture = TEX_MAIN
    ioports.gpu.region = REGION_SOLID
end

-- Boost pad over a stretch: one parallelogram from its far to its near end.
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
    local lF = (flag - 2) * 0.62 * wF
    local lN = (flag - 2) * 0.62 * wN
    if idx % 2 == 0 then
        ioports.gpu.multiply = 0xFF28E2FF
    else
        ioports.gpu.multiply = 0xFF1482FF
    end
    Road.pgram(cxF + lF * math.cos(aF), cyF + lF * math.sin(aF), cxN + lN * math.cos(aN), cyN + lN * math.sin(aN), (aF + aN) * 0.5, 0.26 * (wF + wN))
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
    local wa = wF + (wN - wF) * 0.2
    local wb = wF + (wN - wF) * 0.8
    local la = (lane - 2) * 0.62 * wa
    local lb = (lane - 2) * 0.62 * wb
    if (math.floor(idx / 3) + RD_MPH) % 2 == 0 then
        ioports.gpu.multiply = 0xFF28E2FF
    else
        ioports.gpu.multiply = 0xFF1482FF
    end
    Road.pgram(cxF + (cxN - cxF) * 0.2 + la * math.cos(aa), cyF + (cyN - cyF) * 0.2 + la * math.sin(aa),
               cxF + (cxN - cxF) * 0.8 + lb * math.cos(ab), cyF + (cyN - cyF) * 0.8 + lb * math.sin(ab), (aa + ab) * 0.5, 0.18 * (wa + wb))
    ioports.gpu.multiply = 0xFFFFFFFF
end

-- NEON SPIRE zebra crossing over a stretch (TRK_XWK): seven pale bars along the road, one pgram each
-- (like a boost pad, so they follow bends, banks and hills).
function Road.crosswalk(cxF, cyF, wF, aF, vF, cxN, cyN, wN, aN, vN)
    if vN > RD_YLIM then
        if vN - vF < 0.5 then return end
        local t = (RD_YLIM - vF) / (vN - vF)
        if t <= 0 then return end
        cxN = cxF + (cxN - cxF) * t
        cyN = cyF + (cyN - cyF) * t
        wN = wF + (wN - wF) * t
        aN = aF + (aN - aF) * t
    end
    ioports.gpu.multiply = rgba(196, 214, 238)
    local ca = (aF + aN) * 0.5
    local pw = 0.07 * (wF + wN)
    local cf = math.cos(aF)
    local sf = math.sin(aF)
    local cn = math.cos(aN)
    local sn = math.sin(aN)
    for i = -3, 3 do
        local lF = i * 0.27 * wF
        local lN = i * 0.27 * wN
        Road.pgram(cxF + lF * cf, cyF + lF * sf, cxN + lN * cn, cyN + lN * sn, ca, pw)
    end
    ioports.gpu.multiply = 0xFFFFFFFF
end

-- Roadside props standing at edge idx (a separate function so the far road,
-- with no gantry or rival at the edge, can call it directly).
-- MOO MEADOWS fences.  A second white shoulder strip runs just off the edge of the
-- road (Road.fenceline, drawn per stretch like a boost pad so it follows banks,
-- bends and hills exactly like the road), and a thin vertical post stands in it
-- every 6th segment (Road.fence_post, from Road.props).
function Road.fenceline(cxF, cyF, wF, aF, vF, cxN, cyN, wN, aN, vN)
    if vN > RD_YLIM then
        if vN - vF < 0.5 then return end
        local t = (RD_YLIM - vF) / (vN - vF)
        if t <= 0 then return end
        cxN = cxF + (cxN - cxF) * t
        cyN = cyF + (cyN - cyF) * t
        wN = wF + (wN - wF) * t
        aN = aF + (aN - aF) * t
    end
    ioports.gpu.multiply = rgba(250, 246, 236)
    local ca = (aF + aN) * 0.5
    local pw = 0.05 * (wF + wN)
    local cf = math.cos(aF)
    local sf = math.sin(aF)
    local cn = math.cos(aN)
    local sn = math.sin(aN)
    local lF = 1.36 * wF
    local lN = 1.36 * wN
    -- the rails ride on the posts: the top one at post height, a lower one half way
    -- down (HIGH quality only), raised along the outside world's up direction
    local ups = RD_PS
    local upc = RD_PC
    local nr = 1
    if RD_QUALITY == 0 then nr = 2 end
    local hk = 0.19
    -- (one thin rotated rectangle per rail and side: much cheaper than a sheared strip,
    -- and at this thickness nobody can tell)
    ioports.gpu.texture = TEX_MAIN
    ioports.gpu.region = REGION_SOLID
    local th = pw * 0.0625
    ioports.gpu.scaleY = th
    for k = 1, nr do
        local hF = hk * wF
        local hN = hk * wN
        local fx = cxF - hF * ups
        local fy = cyF - hF * upc
        local nx = cxN - hN * ups
        local ny = cyN - hN * upc
        for side = -1, 1, 2 do
            local ax = fx + side * lF * cf
            local ay = fy + side * lF * sf
            local dx = nx + side * lN * cn - ax
            local dy = ny + side * lN * sn - ay
            local len = math.sqrt(dx * dx + dy * dy) + 1
            ioports.gpu.scaleX = len * 0.125
            ioports.gpu.angle = ROT_SIGN * math.atan2(dy, dx)
            ioports.gpu.x = ax + dx * 0.5
            ioports.gpu.y = ay + dy * 0.5
            ioports.gpu.draw("rotozoom")
        end
        hk = 0.07
    end
    ioports.gpu.multiply = 0xFFFFFFFF
end

function Road.fence_post(idx, uN, vN, wN, aN)
    if wN < 5 then return end
    local sv = vN - RD_PV
    local cx = HALF_W + uN * RD_COS + sv * RD_SIN
    local cy = RD_PV - uN * RD_SIN + sv * RD_COS
    local ex = 1.36 * wN * math.cos(aN)
    local ey = 1.36 * wN * math.sin(aN)
    local h = 0.19 * wN
    local pw = wN * 0.05
    if pw < 1.5 then pw = 1.5 end
    ioports.gpu.region = REGION_SOLID
    ioports.gpu.multiply = rgba(238, 232, 220)
    ioports.gpu.scaleX = pw * 0.125
    ioports.gpu.scaleY = h * 0.125
    ioports.gpu.angle = -ROT_SIGN * RD_ROLL
    for side = -1, 1, 2 do
        local gx = cx + side * ex
        local gy = cy + side * ey
        if gx > -40 and gx < SCREEN_W + 40 then
            ioports.gpu.x = gx - 0.5 * h * RD_PS
            ioports.gpu.y = gy - 0.5 * h * RD_PC
            ioports.gpu.draw("rotozoom")
        end
    end
    ioports.gpu.multiply = 0xFFFFFFFF
end

function Road.props(idx, uN, vN, wN, aN, pk)
    local rs = ROT_SIGN
    local roll = RD_ROLL
    local cosR = RD_COS
    local sinR = RD_SIN
    ioports.gpu.texture = TEX_MAIN
    -- -------------------------------------------------------------
    -- Roadside props standing at this edge (skipped when they would be
    -- far off the screen: they still cost fill there).  A prop stands
    -- upright in the frame of the outside world (RD_PC / RD_PS / RD_PA:
    -- the camera's, and in a barrel roll that frame turned by RD_RX, so
    -- props swing round the road with the horizon), beside the road's
    -- outer rumble line: from the edge's road-centre point out along the
    -- road's own (banked) lateral direction to the rumble line, then on
    -- along the outside world's.  (Placing them straight out from the
    -- road's centre left them at the centre's height: on a banked road a
    -- prop on the low side floated above its edge, over the road beyond.)
    -- In a barrel roll they swing round the road-centre point instead.
    -- Off the roll they can only be off to the left (left props) or the
    -- right, which is all that is tested; in a roll they can be anywhere.
    -- -------------------------------------------------------------
    local pl = math.floor((pk % 4096) / 64)
    local pr = pk % 64
    local sv = vN - RD_PV
    local pc = RD_PC
    local ps = RD_PS
    local bx = HALF_W + uN * cosR + sv * sinR
    local by = RD_PV - uN * sinR + sv * cosR
    local lx = bx
    local ly = by
    if aN + roll ~= 0 and RD_RX == 0 then
        -- (banked) the rumble line's points, less the 1.12 half-widths
        -- the offset then adds along the outside world's lateral direction
        local k = 1.12 * wN
        local ex = k * math.cos(aN) - k * pc
        local ey = k * math.sin(aN) + k * ps
        lx = bx - ex
        ly = by - ey
        bx = bx + ex
        by = by + ey
    end
    if RD_PAL < 255 then
        ioports.gpu.multiply = rgba(255, 255, 255, RD_PAL)
    else
        ioports.gpu.multiply = 0xFFFFFFFF
    end
    if RD_RX == 0 then
        ioports.gpu.angle = -rs * roll
        if pl > 0 then
            local off = -(PROP_OFF[pl] + (idx * 13 % 5) * PROP_JS[pl]) * wN
            local px0 = lx + off * pc
            local sc = PROP_K[pl] * wN / ROAD_HALF
            if pl == PROP_FENCE then
                -- (the post is drawn once for both sides, below)
            elseif px0 > -90 - 0.5 * RD_PROP_W[pl] * sc then
                ioports.gpu.region = PROP_REGION[pl]
                ioports.gpu.scaleX = sc
                ioports.gpu.scaleY = sc
                ioports.gpu.x = px0
                ioports.gpu.y = ly - off * ps
                ioports.gpu.draw("rotozoom")
            end
        end
        if pr > 0 then
            local off = (PROP_OFF[pr] + (idx * 7 % 5) * PROP_JS[pr]) * wN
            local px0 = bx + off * pc
            local sc = PROP_K[pr] * wN / ROAD_HALF
            if pr == PROP_FENCE then
                Road.fence_post(idx, uN, vN, wN, aN)
                ioports.gpu.angle = -rs * roll
            elseif px0 < SCREEN_W + 90 + 0.5 * RD_PROP_W[pr] * sc then
                ioports.gpu.region = PROP_REGION[pr]
                ioports.gpu.scaleX = sc
                ioports.gpu.scaleY = sc
                ioports.gpu.x = px0
                ioports.gpu.y = by - off * ps
                ioports.gpu.draw("rotozoom")
            end
        end
    else
        -- barrel roll: the offset turns with the outside world about the
        -- road-centre point (no anchoring: the world turns round the road)
        ioports.gpu.angle = RD_PA
        for side = -1, 1, 2 do
            local q = pl
            if side == 1 then q = pr end
            if q > 0 then
                local off
                local px0
                local py0
                if side == 1 then
                    off = (PROP_OFF[q] + (idx * 7 % 5) * PROP_JS[q]) * wN
                    px0 = bx + off * pc
                    py0 = by - off * ps
                else
                    off = -(PROP_OFF[q] + (idx * 13 % 5) * PROP_JS[q]) * wN
                    px0 = lx + off * pc
                    py0 = ly - off * ps
                end
                local sc = PROP_K[q] * wN / ROAD_HALF
                local m = 90 + RD_PROP_M[q] * sc
                if px0 > -m and px0 < SCREEN_W + m and py0 > -m and py0 < SCREEN_H + m then
                    ioports.gpu.region = PROP_REGION[q]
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

    if pk % 4096 ~= 0 and wN > 1.6 and wN < 300 then Road.props(idx, uN, vN, wN, aN, pk) end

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
        local ek = RV_E[RD_RVI]
        if RV_K[RD_RVI] == 1 then
            -- the cow standing on the road (hot spot = its feet)
            local cs = 3.6 * rw / ROAD_HALF
            ioports.gpu.scaleX = cs
            ioports.gpu.scaleY = cs
            ioports.gpu.region = REGION_COW_A
            ioports.gpu.draw("rotozoom")
        else
            ioports.gpu.region = REGION_CAR_RIVAL
            ioports.gpu.multiply = rgba(RV_R[RD_RVI], RV_G[RD_RVI], RV_B[RD_RVI])
            ioports.gpu.draw("rotozoom")
            ioports.gpu.multiply = 0xFFFFFFFF
        end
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

-- The roadside props of the drawn road, far to near, before the road (barrel
-- rolls).  x / dx: the road's sideways swing at the far edge, from Road.render.
function Road.props_under(base, pct, x, dx, camX, camY)
    local N = TRK_N
    local DRAW = RD_DRAW
    local idx = (base + DRAW) % N
    for n = DRAW, 4, -1 do
        if n < DRAW then
            idx = idx - 1
            if idx < 0 then idx = N - 1 end
            dx = dx - TRK_CURVE[idx]
            x  = x - dx
        end
        local pk = TRK_PROP[idx] % 4096
        if pk ~= 0 then
            local s = FOCAL / ((n - pct) * SEG_LEN)
            local wN = s * ROAD_HALF
            if wN > 1.6 and wN < 300 then
                Road.props(idx, (x - camX) * s, HORIZON_Y - s * (TRK_HILL[idx] - camY), wN, TRK_BANK[idx] - RD_ROLL, pk)
            end
        end
    end
end

-- ----------------------------------------------------------------------------
-- The road itself.
--   pos   distance of the CAMERA along the track (units); the car is
--         PLAYER_Z ahead of it
--   px    lateral position of the car, -1..1 = the tarmac
--   roll  camera roll, radians, clockwise-positive
-- Rival craft come from Rivals.prepare() (RV_* arrays, sorted far to near).
-- ----------------------------------------------------------------------------
RD_CA = 255          -- the clear colour's alpha (255 normally; lower = the last frame shows through)
RD_PAL = 255         -- the roadside props' alpha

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
    local idx = base % N
    local dx = -TRK_CURVE[idx] * pct
    for n = 0, DRAW - 1 do
        x  = x + dx
        dx = dx + TRK_CURVE[idx]
        idx = idx + 1
        if idx == N then idx = 0 end
    end

    -- Barrel roll: the roadside props swing round the road with the outside
    -- world and would pass in front of it; drawn first, under the road.
    local pkr = 0
    if RD_RX ~= 0 then
        pkr = 1
        Road.props_under(base, pct, x, dx, camX, camY)
    end

    -- Haze layers go in after these segment numbers (far to near).
    -- four thin layers instead of one thick one: the far road dissolves into
    -- the haze gradually instead of ending in a visible shape
    local fog1 = math.floor(RD_FOGD * 0.86)
    local fog2 = math.floor(RD_FOGD * 0.68)
    local fog3 = math.floor(RD_FOGD * 0.50)
    local fog4 = math.floor(RD_FOGD * 0.34)
    local fogn = fog1           -- the next haze layer's segment
    local sk = RD_SKIP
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

    -- (idx: TRK index of edge n, from the forward pass: base + DRAW)
    local n = DRAW
    while n >= 4 do
        if n < DRAW then
            idx = idx - 1
            if idx < 0 then idx = N - 1 end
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
                    local cont = 0
                    if RD_SPLIT == par + 1 then cont = 1 end
                    RD_SPLIT = 0
                    if RD_RON == 1 then
                        if RD_RPAR ~= par or RD_RNI >= 6 or Road.m2_ok(cxN, cyN, wN, ecN, esN) == 0 then
                            if RD_RPAR == par then cont = 1 end
                            Road.m2_flush()
                        end
                    end
                    if RD_RON == 1 then
                        -- extend the run through this stretch
                        RD_RNI = RD_RNI + 1
                        RD_RNA = RD_RNA - dw
                    else
                        RD_RON = 1; RD_RPAR = par; RD_RNI = 0; RD_RCONT = cont
                        RD_RFX = cxF; RD_RFY = cyF; RD_RFW = wF; RD_RFA = aF; RD_RFV = vF
                        RD_RFC = math.cos(aF); RD_RFS = math.sin(aF)
                        RD_RNA = aN
                    end
                    RD_RNX = cxN; RD_RNY = cyN; RD_RNW = wN; RD_RNC = ecN; RD_RNS = esN; RD_RNV = vN
                    -- the start line and boost pads go over the rectangles
                    if idx <= 1 or flag > 0 or TRK_XWK[idx] == 1 then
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
                    if RD_RON == 1 then Road.m2_flush() end
                    RD_SPLIT = 0
                    if nF > fade0 then
                        RD_FD = 1
                        RD_FS0 = 1 / (nF - pct)
                        RD_FS1 = 1 / (n - pct)
                        RD_FA0 = (DRAW - pct) / RD_FADE
                    end
                    if nb == 1 and vN <= ylim then
                        Road.band1(cxF, cyF, wF, aF, cxN, cyN, wN, aN, par)
                    else
                        Road.bands(cxF, cyF, wF, aF, vF, cxN, cyN, wN, aN, vN, nb, par, 0)
                    end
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
                if TRK_FNC[idx] == 1 and wN > 4 and (RD_QUALITY == 0 or wN > 40) then
                    Road.fenceline(cxF, cyF, wF, aF, vF, cxN, cyN, wN, aN, vN)
                end
                if TRK_XWK[idx] == 1 and wN > 8 then
                    Road.crosswalk(cxF, cyF, wF, aF, vF, cxN, cyN, wN, aN, vN)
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
                if RD_RON == 1 then Road.m2_flush() end
                RD_SPLIT = 0
                uF = uN; vF = vN; wF = wN; aF = aN; nF = n
                local svr = vN - RD_PV
                cxF = HALF_W + uN * cosR + svr * sinR
                cyF = RD_PV - uN * sinR + svr * cosR
            end
        end

        -- Gantry, props and rivals at this edge.  While a run of near-road
        -- rectangles is open they wait for it (they stand on top of it).
        -- (in a barrel roll the props were drawn under the road, by Road.props_under)
        if pkr == 1 then pk = pk - pk % 4096 end
        if (pk ~= 0 and pk % 4096 ~= 0 and wN > 1.6 and wN < 300) or (RD_NRN == n and n < DRAW) or (idx == 2 and n < DRAW and wN > 8) then
            local qok = 0
            if RD_RON == 1 and RD_QCNT < 8 then
                qok = 1
                if RD_OCC == 1 and pk % 4096 ~= 0 and wN > 1.6 and wN < 300 then
                    -- a prop reaching over the run's nearer road cannot wait
                    -- for the run (see Road.hides)
                    local sv = vN - RD_PV
                    local hd = Road.hides(HALF_W + uN * cosR + sv * sinR, RD_PV - uN * sinR + sv * cosR, wN, aN, pk, idx)
                    if hd == 2 or (hd == 1 and RD_QCNT > 0) then
                        -- over the run's farther road too (or with objects
                        -- waiting that it must stay in front of): the run ends here
                        qok = 0
                        RD_SPLIT = RD_RPAR + 1
                    elseif hd == 1 then
                        -- over its nearer road only: drawn now, under the run
                        qok = 2
                    end
                end
            end
            if qok == 2 then
                -- (the props alone; a gantry or rival waits)
                Road.props(idx, uN, vN, wN, aN, pk)
                pk = pk - pk % 4096
                if (idx == 2 and n < DRAW and wN > 8) or (RD_NRN == n and n < DRAW) then qok = 1 end
            end
            if qok == 0 and RD_RON == 0 and RD_NRN ~= n and idx ~= 2 then
                -- (far road, props only)
                qok = 3
                Road.props(idx, uN, vN, wN, aN, pk)
            end
            if qok == 1 then
                local q = RD_QCNT
                RD_QN[q] = n; RD_QI[q] = idx; RD_QU[q] = uN; RD_QV[q] = vN; RD_QW[q] = wN; RD_QA[q] = aN
                RD_QPK[q] = pk; RD_QPU[q] = pU; RD_QPV[q] = pV; RD_QPW[q] = pW; RD_QPA[q] = pA
                RD_QCNT = q + 1
            elseif qok == 0 then
                if RD_RON == 1 then Road.m2_flush() end
                Road.objects(n, idx, uN, vN, wN, aN, pk, pU, pV, pW, pA)
            end
        end

        -- Haze layers
        if n == fogn then
            local fk = 3
            if fogn == fog1 then fogn = fog2; fk = 0 elseif fogn == fog2 then fogn = fog3; fk = 1 elseif fogn == fog3 then fogn = fog4; fk = 2 else fogn = -1 end
            if RD_RON == 1 then Road.m2_flush() end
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
            ioports.gpu.texture = TEX_MAIN
            Road.fog(vt - 3, vN + (pV - vN) * pct + tb, fa, fk * 6)
            ioports.gpu.region = REGION_SOLID
        end

        -- Far field: where a segment is under RD_SKIP px tall, the next edge
        -- (when nothing stands or starts there) is passed over -- the stretch
        -- merging above would only have merged it -- and only the sideways
        -- swing is carried through it.
        local hl = vN - pV
        pU = uN; pV = vN; pW = wN; pA = aN
        n = n - 1
        if hl < sk and hl > -sk and n > fogn + 1 and n > 5 and (n > RD_NRN + 1 or RD_NRN > n) then
            local i2 = idx - 1
            if i2 < 0 then i2 = N - 1 end
            if TRK_PROP[i2] == 0 and i2 > 2 then
                idx = i2
                dx = dx - TRK_CURVE[i2]
                x  = x - dx
                n = n - 1
            end
        end
    end
    if RD_RON == 1 then Road.m2_flush() end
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

    ioports.gpu.region = REGION_CAR_PLAYER
    ioports.gpu.scaleX = sc
    ioports.gpu.scaleY = sc
    ioports.gpu.angle = rs * ang
    ioports.gpu.x = ax
    ioports.gpu.y = cy
    ioports.gpu.draw("rotozoom")

    -- thrusters, drawn over the hull so the exhaust comes OUT of the two rear
    -- ports (their centres are 22 px out and 11 px above the craft's pivot) and
    -- licks down over the lower rear edge; flickers on the frame counter
    local fr = REGION_FLAME0 + (system.frames() // 3) % 2
    local fl = sc * (0.55 + speedfrac * 0.75)
    if boosting == 1 then fl = fl * 1.6 end
    ioports.gpu.region = fr
    ioports.gpu.scaleX = fl * 0.8
    ioports.gpu.scaleY = fl
    ioports.gpu.angle = rs * ang
    for k = 0, 1 do
        local ox = (k * 2 - 1) * 22 * sc
        local oy = -10 * sc
        ioports.gpu.x = ax + ox * ca - oy * sa
        ioports.gpu.y = cy + ox * sa + oy * ca
        ioports.gpu.draw("rotozoom")
    end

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

-- ----------------------------------------------------------------------------
-- STAR FRONT's spiral: after one full turn down, the road you were on passes
-- overhead.  A mild hint, a handful of draws along the top of the screen: a
-- dark underside, glowing edge strips, ribs sliding past and a few lamps.
-- ----------------------------------------------------------------------------
function Road.overpass(pos)
    if TRK_OV0 < 0 then return end
    local sg = pos / SEG_LEN
    local k = 1.0
    if sg < TRK_OV0 or sg > TRK_OV1 then return end
    if sg < TRK_OV0 + 40 then k = (sg - TRK_OV0) / 40 end
    if sg > TRK_OV1 - 40 then k = (TRK_OV1 - sg) / 40 end
    local fr = system.frames()
    local wa = -ROT_SIGN * RD_ROLL
    local sx = 320 - RD_ROLL * 160
    local h = 22 + 26 * k
    ioports.gpu.texture = TEX_MAIN
    ioports.gpu.region = REGION_SOLID
    ioports.gpu.angle = wa
    ioports.gpu.scaleX = 130
    -- soft underside: two nested slabs, darker toward the top edge
    ioports.gpu.multiply = rgba(6, 3, 16, 120 * k)
    ioports.gpu.scaleY = h / 8
    ioports.gpu.x = sx; ioports.gpu.y = h * 0.5 - 6
    ioports.gpu.draw("rotozoom")
    ioports.gpu.multiply = rgba(4, 2, 12, 150 * k)
    ioports.gpu.scaleY = h * 0.5 / 8
    ioports.gpu.y = h * 0.25 - 6
    ioports.gpu.draw("rotozoom")
    -- glowing lower edge and a thin rail above it
    ioports.gpu.multiply = rgba(255, 120, 200, 190 * k)
    ioports.gpu.scaleY = 0.5
    ioports.gpu.y = h - 6
    ioports.gpu.draw("rotozoom")
    ioports.gpu.multiply = rgba(120, 200, 255, 130 * k)
    ioports.gpu.scaleY = 0.25
    ioports.gpu.y = h - 11
    ioports.gpu.draw("rotozoom")
    -- ribs sliding by, and lamps between them
    local ph = (pos * 0.18) % 120
    for i = 0, 5 do
        local x = ph + i * 120 - 40
        ioports.gpu.multiply = rgba(40, 24, 70, 150 * k)
        ioports.gpu.scaleX = 3
        ioports.gpu.scaleY = h * 0.8 / 8
        ioports.gpu.x = x
        ioports.gpu.y = h * 0.4 - 6
        ioports.gpu.angle = 0
        ioports.gpu.draw("rotozoom")
        if (fr // 8 + i) % 3 ~= 0 then
            ioports.gpu.multiply = rgba(255, 210, 120, 200 * k)
            ioports.gpu.scaleX = 0.7
            ioports.gpu.scaleY = 0.7
            ioports.gpu.x = x + 60
            ioports.gpu.y = h - 14
            ioports.gpu.draw("rotozoom")
        end
    end
    ioports.gpu.multiply = 0xFFFFFFFF
    ioports.gpu.angle = 0
end
