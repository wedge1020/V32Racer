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
RD_TWIST   = 1.0   -- scale of the twist the road ahead shows
RD_TWK     = 3     -- ...and how many times nearer it is pulled (1 = true distance)
RD_COS     = 1
RD_ROLL    = 0
RD_SCROLL  = 0         -- backdrop scroll, pixels (Game advances it with the curve)
RD_FOG_A   = 60        -- alpha of each of the four haze layers
RD_PROP_W = {}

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
    for i = 1, PROP_COUNT do RD_PROP_W[i] = REGION_W[PROP_REGION[i]] end
    Road.init_drifters()
    Road.set_quality(0)
end

-- 0 = high, 1 = medium, 2 = low.
function Road.set_quality(q)
    if q < 0 then q = 0 end
    if q > QUALITY_COUNT - 1 then q = QUALITY_COUNT - 1 end
    RD_QUALITY = q
    if q == 0 then
        RD_DRAW = 72; RD_PITCH = 4
    elseif q == 1 then
        RD_DRAW = 56; RD_PITCH = 6
    else
        RD_DRAW = 42; RD_PITCH = 9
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

-- One haze layer: from just above the horizon down to screen row `vbot`.
function Road.fog(vbot)
    -- (this used to draw with whatever region was selected last, i.e. a stretched
    -- slice of the road texture or a sprite: a striped slab, and ~4x the fill cost)
    ioports.gpu.region = REGION_SOLID
    local top = HORIZON_Y - 24
    if vbot > HORIZON_Y + 34 then vbot = HORIZON_Y + 34 end    -- (a haze slab reaching far down a dip costs a lot of fill)
    if vbot > top + 2 then
        Road.rrect(0, (top + vbot) * 0.5, 760, vbot - top, TH_FOG_R, TH_FOG_G, TH_FOG_B, RD_FOG_A)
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
    local rxrel = 0
    local rxprev = 0

    -- Rivals, sorted far to near by Rivals.prepare().
    local rvi     = 0
    local rv_cnt  = RV_CNT
    local next_rn = -1
    if rv_cnt > 0 then next_rn = RV_N[0] end

    -- Far edge of the stretch still to be filled (the last edge a band was
    -- drawn up to).  Segments shorter than a band are merged into the next.
    local uF = 0
    local vF = 0
    local wF = 0
    local aF = 0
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
        if TRK_HASRX then
            -- The road ahead visibly corkscrews into a barrel roll: each edge is
            -- rolled by its barrel angle relative to the craft's.  The relative
            -- angle is kept continuous (unwrapped) from the far end down, so
            -- neighbouring edges never jump by a whole turn.
            -- (sampled RD_TWK times further down the road than the edge really is,
            -- so the twist shows up while the road is still big on screen)
            local rxs = TRK_RX[(base + RD_TWK * n) % N]
            if n == DRAW then
                rxrel = rxs - RD_RX
                if rxrel > 3.14159265 then rxrel = rxrel - 6.2831853 end
                if rxrel < -3.14159265 then rxrel = rxrel + 6.2831853 end
            else
                local d = rxs - rxprev
                if d > 3.14159265 then d = d - 6.2831853 end
                if d < -3.14159265 then d = d + 6.2831853 end
                rxrel = rxrel + d
            end
            rxprev = rxs
            -- no twist under or just ahead of the craft (it sits ~6 segments out):
            -- fade it in beyond that, so the car always rides on level road
            local tw = (n - 8) / 16
            if tw < 0 then tw = 0 end
            if tw > 1 then tw = 1 end
            aN = aN - RD_TWIST * tw * tw * (3 - 2 * tw) * rxrel
        end
        local pk = TRK_PROP[idx]

        if n == DRAW then
            -- far cap: a sliver of asphalt up to the horizon.  It used to be one
            -- opaque rectangle in the FOG colour, which stood out against the
            -- road and the scenery on most courses.  Now it is asphalt grey,
            -- narrowing to the vanishing point (the haze tints it later).
            -- (a triangle toward the vanishing point, as six steps; a flat road
            -- narrows in proportion to its height above the near edge)
            local hh = vN - HORIZON_Y + 2
            if hh > 0 then
                local ch = hh / 6
                local cg = TH_RD2
                for k = 0, 5 do
                    Road.rrect(uN, vN + 1 - (k + 0.5) * ch, (wN * 2.2 + 2) * (1 - (k + 0.5) / 6.5) + 1, ch + 1, cg, cg, cg + 6, 255)
                end
            end
            uF = uN; vF = vN; wF = wN; aF = aN
        else
            local hseg = vN - vF
            if hseg >= P or (n == 4 and hseg > 0.5) then
                -- ---------------------------------------------------------
                -- Fill from the last drawn edge down to this one with bands,
                -- each a rotated rectangle.
                -- ---------------------------------------------------------
                local par = math.floor(idx / RUMBLE_LEN) % 2
                local nb = math.floor(hseg / P + 0.5)
                -- a road that twists quickly needs thinner bands, or each
                -- one sticks out of the road as a tilted slab
                local dw = aF - aN
                if dw > 3.14159265 then dw = dw - 6.2831853 end
                if dw < -3.14159265 then dw = dw + 6.2831853 end
                aF = aN + dw
                local da = dw
                if da < 0 then da = -da end
                local nt = math.floor(da / 0.14) + 1
                if nt > 6 then nt = 6 end
                if nt > nb then nb = nt end
                if nb < 1 then nb = 1 end
                local pb = hseg / nb
                local k0 = 0
                if vN > ylim then k0 = math.floor((vN - ylim) / pb) end

                local flag = 0
                if pk >= 4096 then flag = math.floor(pk / 4096) end
                local rreg = REGION_ROAD_0_0 + TH_ROADSET * 2 + par
                local cAsp = 0
                if idx == 0 then
                    cAsp = rgba(240, 240, 240)
                elseif idx == 1 then
                    cAsp = rgba(28, 24, 24)
                end

                ioports.gpu.region = rreg
                ioports.gpu.multiply = 0xFFFFFFFF
                local du = uF - uN
                if du < 0 then du = -du end
                du = du / nb
                -- angle step between neighbouring bands (the twist), for the overlap below
                local dab = dw / nb
                if dab < 0 then dab = -dab end
                for k = k0, nb - 1 do
                    local t  = (k + 0.5) / nb
                    local ym = vN - (k + 0.5) * pb
                    local cu = uN + (uF - uN) * t
                    local cw = wN + (wF - wN) * t
                    local ca = aN + (aF - aN) * t
                    local sv = ym - RD_PV
                    local cx = HALF_W + cu * cosR + sv * sinR
                    local cy = RD_PV - cu * sinR + sv * cosR

                    -- Neighbouring bands are shifted sideways by du and differ in
                    -- tilt by dab, so a tilted band's far end drifts off its
                    -- neighbour's by du * tan(tilt) + halfwidth * dab.  Make each
                    -- band that much thicker or the road shows as separate slices
                    -- (worst when the craft is far to one side: du is large then).
                    local cc = math.cos(ca)
                    local ss = math.sin(ca)
                    local ov = (du * (ss < 0 and -ss or ss) / (cc < 0.3 and 0.3 or cc) + cw * 1.12 * dab) * 2.0
                    if ov > 96 then ov = 96 end
                    -- Overlap toward the NEAR side only: the nearer band is drawn
                    -- later and paints over it, so the overlap closes the seam
                    -- without eating into the farther segment's stripe colour.
                    cx = cx + ov * 0.5 * sinR
                    cy = cy + ov * 0.5 * cosR

                    -- screen-space extent of the band, to skip bands that lie
                    -- wholly off screen (they would still cost fill)
                    local ex = cw * 1.12 * cc + pb + ov
                    local ey = cw * 1.12 * ss + pb + ov
                    if ex < 0 then ex = -ex end
                    if ey < 0 then ey = -ey end
                    if cy + ey > 0 and cy - ey < SCREEN_H and cx + ex > 0 and cx - ex < SCREEN_W then
                        -- the whole cross-section (rumble, asphalt, lane
                        -- dashes) is ONE draw of a baked strip
                        ioports.gpu.scaleY = (pb + 2.0 + ov) / 8
                        ioports.gpu.angle = rs * ca
                        ioports.gpu.x = cx
                        ioports.gpu.y = cy
                        ioports.gpu.scaleX = cw * 0.0050
                        ioports.gpu.draw("rotozoom")

                        if cAsp ~= 0 then
                            -- start / finish line: a solid band over the asphalt
                            ioports.gpu.region = REGION_SOLID
                            ioports.gpu.scaleX = cw * 0.2500
                            ioports.gpu.multiply = cAsp
                            ioports.gpu.draw("rotozoom")
                            ioports.gpu.multiply = 0xFFFFFFFF
                            ioports.gpu.region = rreg
                        end

                        -- boost pad
                        if flag > 0 and cw > 5 then
                            local lx = (flag - 2) * cw * 0.6200
                            ioports.gpu.region = REGION_SOLID
                            ioports.gpu.scaleX = cw * 0.0650
                            if idx % 2 == 0 then
                                ioports.gpu.multiply = 0xFF28E2FF
                            else
                                ioports.gpu.multiply = 0xFF1482FF
                            end
                            ioports.gpu.x = cx + lx * cc
                            ioports.gpu.y = cy + lx * ss
                            ioports.gpu.draw("rotozoom")
                            ioports.gpu.multiply = 0xFFFFFFFF
                            ioports.gpu.region = rreg
                        end
                    end
                end
                uF = uN; vF = vN; wF = wN; aF = aN
            elseif hseg <= 0 then
                -- hidden behind a crest: start again from this edge
                uF = uN; vF = vN; wF = wN; aF = aN
            end
        end

        -- -------------------------------------------------------------
        -- Start / finish gantry over segment 2
        -- -------------------------------------------------------------
        if idx == 2 and n < DRAW and wN > 8 then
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
        -- far off the side of the screen: they still cost fill there)
        -- -------------------------------------------------------------
        if pk % 4096 ~= 0 and wN > 1.6 and wN < 300 then
            local pl = math.floor((pk % 4096) / 64)
            local pr = pk % 64
            local sv = vN - RD_PV
            local bx = HALF_W + uN * cosR + sv * sinR
            local by = RD_PV - uN * sinR + sv * cosR
            ioports.gpu.angle = -rs * roll
            ioports.gpu.multiply = 0xFFFFFFFF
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
            ioports.gpu.region = REGION_SOLID
        end

        -- -------------------------------------------------------------
        -- Rival craft whose position lies in segment n (between edge n
        -- and edge n+1).  These use the true neighbouring edge, so keep the
        -- previous edge values in step (see below).
        -- -------------------------------------------------------------
        while next_rn == n and n < DRAW do
            local t   = RV_T[rvi]
            local ru  = uN + (pU - uN) * t
            local rv  = vN + (pV - vN) * t
            local rw  = wN + (pW - wN) * t
            local pw  = pA - aN
            if pw > 3.14159265 then pw = pw - 6.2831853 end
            if pw < -3.14159265 then pw = pw + 6.2831853 end
            local ra  = aN + pw * t
            local sv  = rv - RD_PV
            local lat = RV_X[rvi] * rw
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
            ioports.gpu.multiply = rgba(RV_R[rvi], RV_G[rvi], RV_B[rvi])
            ioports.gpu.draw("rotozoom")
            ioports.gpu.multiply = 0xFFFFFFFF
            local ek = RV_E[rvi]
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
            rvi = rvi + 1
            if rvi < rv_cnt then next_rn = RV_N[rvi] else next_rn = -1 end
        end

        -- Haze layers
        if n == fog1 or n == fog2 or n == fog3 or n == fog4 then
            -- (interpolated by pct: the bare edge row jumps back a segment every
            -- time the camera crosses a boundary, which made the haze band flicker)
            Road.fog(vN + (pV - vN) * pct)
            ioports.gpu.region = REGION_SOLID
        end

        pU = uN; pV = vN; pW = wN; pA = aN
    end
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
