-- ============================================================================
-- CONSTANTS
--
-- `local` constants with literal initialisers are folded by v32lua (like the
-- ones in nostalgick's constants.lua), so reading them in the hot loops is
-- free.  Anything that is WRITTEN after start-up (quality knobs, the
-- bank-direction switch...) is a plain global instead.
--
-- Names are unique project-wide on purpose: v32lua promotes every top-level
-- `local` to a global shared by all the --#include'd files.
-- ============================================================================

local SCREEN_W      = 640
local SCREEN_H      = 360
local HALF_W        = 320

-- ----------------------------------------------------------------------------
-- Road geometry (world units).  One segment is the unit the track is built
-- from and the road is drawn in; the player's position is a distance in
-- these units along the track.
-- ----------------------------------------------------------------------------
local SEG_LEN       = 200      -- length of one track segment
local ROAD_HALF     = 1000     -- half the road width (the road spans -1000..1000)
local RUMBLE_LEN    = 3        -- segments per rumble-strip / stripe colour
local CAM_H         = 750      -- camera height above the road surface
local FOCAL         = 320      -- pixels per unit of (lateral / depth); 90 degree view
local HORIZON_Y     = 128      -- screen row of the (unrolled) horizon
local CAR_Y         = 322      -- screen row the player's car sits on (also the roll pivot)
local PLAYER_Z      = 1200     -- distance from the camera to the player's car (units)
local Z_VISIBLE     = 1000     -- nearest depth that can still be on screen: skipped before this

-- ----------------------------------------------------------------------------
-- Speeds, in world units per frame (one frame = 1/60 s).
-- ----------------------------------------------------------------------------
local MAX_SPEED     = 280      -- top speed without a boost
local BOOST_SPEED   = 380      -- top speed while boosting
local ACCEL         = 1.25     -- speed gained per frame with A held
local BRAKE         = 5.0      -- speed lost per frame with B held
local COAST         = 0.80     -- speed lost per frame with nothing held
local OFFROAD_DECEL = 2.4      -- extra speed lost per frame on the grass
local OFFROAD_LIMIT = 100      -- speed the grass lets you keep
local BOOST_FRAMES  = 150      -- length of a boost-pad burst
local SPEED_TO_KMH  = 1.19     -- display only

-- ----------------------------------------------------------------------------
-- Handling.  Lateral position PX is in half-road units: -1..1 is the tarmac.
-- ----------------------------------------------------------------------------
local STEER_RATE    = 0.036    -- lateral move per frame at top speed with full steering
local CENTRIFUGAL   = 0.0105   -- curve * speed^2 * this = outward push per frame
local BANK_PULL     = 0.060    -- sin(bank) * this = push toward the LOW side of a banked road
local LEAN_MAX      = 0.40     -- radians the L/R shoulder buttons roll the craft
local LEAN_STEER    = 0.30     -- extra steering authority while leaning into a turn
local LEAN_GRIP     = 0.45     -- fraction of centrifugal force cancelled when leaning INTO a curve
local LEAN_DRAG     = 0.22     -- speed lost per frame while leaning
local LEAN_RATE     = 0.12     -- how quickly the craft rolls to its target
local STEER_ROLL    = 0.22     -- visual roll from steering alone (radians at full lock)
local OFFROAD_X     = 1.0      -- |PX| beyond this is off the road
local MAX_PX        = 2.6      -- hard lateral limit

-- ----------------------------------------------------------------------------
-- Camera roll.  The camera follows the craft's roll by this fraction, so
-- the horizon tilts and the near road looks flatter than the far road.
-- ----------------------------------------------------------------------------
local CAM_ROLL_GAIN = 0.60
local ROLL_SMOOTH   = 0.18     -- per-frame easing of the camera roll

-- ----------------------------------------------------------------------------
-- Rendering knobs.  DRAW is how many segments are drawn; PITCH is the band
-- height in pixels (bigger = faster, chunkier).  Three presets, selected by
-- Road.set_quality(); the auto-governor in Game steps down when frames drop.
-- ----------------------------------------------------------------------------
local REGION_BGWIN  = 60       -- scratch region: a window of the backdrop strip
local REGION_BGWIN_M = 99      -- the same on TEX_MAIN (STAR FRONT's strip; main-sheet ids stay below 99)
local MAX_DRAW      = 130      -- size of the per-frame arrays
local QUALITY_COUNT = 3
local FOG_LAYERS    = 5

-- Bank direction: GPU angles are taken as CLOCKWISE-positive.  If a build
-- shows the road banking the wrong way (the craft leaning out of a turn),
-- flip this in the pause menu (BANK DIRECTION) -- it is saved on the card.
ROT_SIGN = 1

-- ----------------------------------------------------------------------------
-- Race
-- ----------------------------------------------------------------------------
local RACE_LAPS     = 3
local RIVAL_COUNT   = 7
local COUNTDOWN_FR  = 60       -- frames per countdown step
local CAR_WORLD_W   = 380      -- width of a craft in world units
local HIT_Z         = 260      -- fore/aft overlap that counts as a collision (units)
local HIT_X         = 0.30     -- lateral overlap (half-road units)

-- ----------------------------------------------------------------------------
-- Courses and music slots.  Course N plays music track N (assets/music/trackNN.*);
-- track 0 is the title / menu music.
-- ----------------------------------------------------------------------------
local COURSE_COUNT  = 8
local MAX_SEGS      = 5800     -- the arrays are sized for the longest course
local LEN_SCALE     = 2.0      -- every course section is built this many times longer (lap length)

-- ----------------------------------------------------------------------------
-- SPU channels.  0 = music, 1 = engine (looped, pitch follows speed); the
-- rest are one-shot effects, each with its own channel so two sounds that
-- start together never cut each other off.
-- ----------------------------------------------------------------------------
local CH_MUSIC      = 0
local CH_ENGINE     = 1
local CH_UI         = 2
local CH_BOOST      = 3
local CH_CRASH      = 4
local CH_LAP        = 5
local CH_COUNT      = 6
local CH_SCRAPE     = 7
local CH_RIVAL      = 8     -- engine of the nearest rival (looped)
local CH_WHOOSH     = 9     -- roadside fly-bys
local CH_PASS       = 10    -- craft passing craft

-- ----------------------------------------------------------------------------
-- Memory card positions (free data starts at 0; see learnings: the compiler
-- keeps the negative positions for the cart title).
-- ----------------------------------------------------------------------------
local MC_FLAG       = 0
local MC_FLAG_VALUE = 7311
local MC_MUSIC_VOL  = 1
local MC_SFX_VOL    = 2
local MC_ROT_SIGN   = 3
local MC_QUALITY    = 4
local MC_DIFF       = 5
local MC_LANG       = 6       -- language + 1 (0 = never saved -> English); appended, old saves stay valid
local MC_BLUR       = 7       -- boost blur level + 1 (0 = never saved -> STRONG)
local MC_BEST_BASE  = 10       -- 10 + difficulty*8 + course: best race time, in 1/60 s frames
