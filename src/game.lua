-- ============================================================================
-- GAME
--
-- Top-level state machine and the per-frame update / draw.
--
--   TITLE      attract mode: the camera drives course 1 by itself; a menu on top
--              (PLAY / LANGUAGE / DIFFICULTY / SETTINGS)
--   SELECT     pick a course; the road behind it is that course
--   COUNTDOWN  grid, 3-2-1-GO
--   RACE       three laps against seven rivals
--   FINISH     the craft coasts; results panel
--
-- Pause (START) can open over COUNTDOWN / RACE / FINISH.  The same panel is the
-- SETTINGS screen of the title menu (GM_SETFROM = 1: no QUIT row, BACK for RESUME).
-- ============================================================================

Game = {}

local GS_TITLE     = 0
local GS_SELECT    = 1
local GS_COUNTDOWN = 2
local GS_RACE      = 3
local GS_FINISH    = 4

GM_STATE    = 0
GM_TIMER    = 0           -- frames spent in the current state
GM_SEL      = 0           -- course highlighted on the select screen (a course id, not a row)
-- the select list runs by stated difficulty (EASY, MEDIUM, HARD, EXPERT), SUNSET COAST first:
SEL_DIFF  = {}                -- course id -> difficulty word (0 EASY .. 3 EXPERT), as in the blurbs
SEL_DIFF[0] = 0; SEL_DIFF[1] = 1; SEL_DIFF[2] = 2; SEL_DIFF[3] = 3
SEL_DIFF[4] = 1; SEL_DIFF[5] = 2; SEL_DIFF[6] = 0; SEL_DIFF[7] = 3
SEL_ORDER = {}                -- row -> course id
SEL_ROW   = {}                -- course id -> row
SEL_ORDER[0] = 0; SEL_ORDER[1] = 6; SEL_ORDER[2] = 1; SEL_ORDER[3] = 4
SEL_ORDER[4] = 2; SEL_ORDER[5] = 5; SEL_ORDER[6] = 3; SEL_ORDER[7] = 7
for r = 0, 7 do SEL_ROW[SEL_ORDER[r]] = r end
-- Course-select geometry (pixels; BIOS font cells are 10 x 16).  Plain globals so
-- tools/preview/selcheck.lua can verify that every string fits.
SEL_FONT_W = 10
SEL_FONT_H = 16
SEL_BAR_H  = 21           -- title bar 0..SEL_BAR_H
SEL_Y0     = 23           -- top of the first course box (8 boxes: rows 23..318)
SEL_PITCH  = 37           -- box top to next box top
SEL_BOX_H  = 36           -- box height (1 px gap between boxes)
SEL_BORD   = 2            -- highlight border thickness
SEL_X0     = 24           -- box left edge
SEL_X1     = 615          -- box right edge (inclusive)
SEL_ARROW_X = 34          -- ">" marker
SEL_TXT_X  = 56           -- name / description left edge
SEL_NAME_DY = 2           -- name line top, from box top (just inside the 2 px highlight border)
SEL_DESC_DY = 18          -- description line top, from box top
SEL_BEST_X = 455          -- "BEST" label (EN; ES MEJOR, FR RECORD); the time follows one cell after the label
SEL_BEST_W = 120          -- "BEST " + "M:SS.cc" = 12 chars (EN); up to 13 in ES / FR
-- The difficulty is chosen on the title screen; the select bar only shows it
-- (name at SEL_IND_X, then 4 pips 14 px apart, 10 wide, SEL_IND_PIP_W / SEL_IND_PIP_DX)
SEL_IND_X  = 440          -- difficulty name (up to 11 cells), top-bar text row
SEL_IND_Y  = 4
SEL_IND_PIP_X  = 566
SEL_IND_PIP_Y  = 7        -- pips 7..16
SEL_IND_PIP_DX = 14
SEL_IND_PIP_W  = 10
SEL_HELP_Y = 332          -- help line (rows end at 318; the screen at 359)
-- Title menu geometry (rows of text; BIOS font cells are 10 x 16)
TM_ROWS    = 4
TM_PANEL_X0 = 140
TM_PANEL_X1 = 499
TM_Y0      = 200          -- first row's text top
TM_PITCH   = 26
TM_CUR_X   = 172          -- ">" cursor
TM_LABEL_X = 192
TM_LT_X    = 312          -- "<" before the value
TM_VAL_X   = 332          -- value (language name / difficulty name, up to 11 cells)
TM_HINT_Y  = 312
GM_LOADT    = 0           -- frames until the highlighted course's backdrop is loaded
SEL_PREVIEW = 1           -- 1 = the select backdrop follows the cursor; 0 = never load on the select
                          -- screen (the old course stays behind it; the race start loads the course)
SEL_LOAD_DELAY = 18       -- cursor must rest this long before the phased load starts
GM_LOADPH   = 0           -- 1 while the select screen is stepping a phased Track.load (one phase per frame)
GM_SELKEY   = -1          -- GM_SEL / DIFFICULTY of the last select frame drawn
GM_COURSE   = 0           -- course being raced
GM_LAST     = 0           -- system.frames() at the previous update
GM_DT       = 1
GM_PAUSED   = 0
GM_MENU     = 0           -- highlighted pause-menu row
GM_SETFROM  = 0           -- 1 = the pause panel was opened from the title (SETTINGS)
GM_TMENU    = 0           -- highlighted title-menu row
GM_BLURI    = 2           -- boost roadside blur level 0 OFF / 1 LOW / 2 MEDIUM / 3 STRONG (settings; saved)
BL_MODE     = {}          -- level -> effect: 0 none, 1 trail, 3 trail + ghost, 4 strong
BL_MODE[0] = 0; BL_MODE[1] = 1; BL_MODE[2] = 3; BL_MODE[3] = 4
GM_DEBUG    = 0           -- the CPU / GPU readout (toggled with Y)
GM_SLOW     = 0           -- frames in this window that took 2+ frames
GM_HOT      = 0           -- frames in this window that left the GPU under 1.5 screens of budget
GM_GOV      = 0
GM_NEWBEST  = 0
GM_RESULT_PLACE = 0
GM_BEST     = {}          -- best race time per course, in frames (0 = none)
GM_RSTCONF  = 0           -- settings: RESET RECORDS row, 0 idle / 1 asked to confirm / 2 done
GM_CPU      = 0
GM_GPU      = 0

-- ----------------------------------------------------------------------------
-- Settings and best times on the memory card
-- ----------------------------------------------------------------------------
function Game.save_settings()
    memcard.save(AU_MUSIC_VOL, MC_MUSIC_VOL)
    memcard.save(AU_SFX_VOL, MC_SFX_VOL)
    memcard.save(ROT_SIGN, MC_ROT_SIGN)
    memcard.save(RD_QUALITY, MC_QUALITY)
    memcard.save(DIFFICULTY + 1, MC_DIFF)      -- stored +1 so an empty slot (0) means 'unset'
    memcard.save(LANG + 1, MC_LANG)            -- same: 0 = never saved = English
    memcard.save(GM_BLURI + 1, MC_BLUR)        -- same: 0 = never saved = STRONG
    memcard.save(MC_FLAG_VALUE, MC_FLAG)
    memcard.title("V32Racer")
end

function Game.save_best(course, frames)
    memcard.save(frames, MC_BEST_BASE + DIFFICULTY * 8 + course)
    memcard.save(MC_FLAG_VALUE, MC_FLAG)
    memcard.title("V32Racer")
end

function Game.load_bests()
    for i = 0, COURSE_COUNT - 1 do
        GM_BEST[i] = 0
        local b = memcard.load(MC_BEST_BASE + DIFFICULTY * 8 + i)
        if b ~= nil and b > 0 then GM_BEST[i] = b end
    end
end

function Game.load_settings()
    for i = 0, COURSE_COUNT - 1 do GM_BEST[i] = 0 end
    if memcard.load(MC_FLAG) ~= MC_FLAG_VALUE then
        Game.save_settings()
        return
    end
    local d = memcard.load(MC_DIFF)
    if d ~= nil and d >= 1 and d <= 4 then Rivals.set_difficulty(d - 1) end
    local lg = memcard.load(MC_LANG)
    if lg ~= nil and lg >= 1 and lg <= LANG_COUNT then LANG = lg - 1 end
    local bq = memcard.load(MC_BLUR)
    if bq ~= nil and bq >= 1 and bq <= 4 then GM_BLURI = bq - 1 end
    AU_MUSIC_VOL = memcard.load(MC_MUSIC_VOL)
    AU_SFX_VOL = memcard.load(MC_SFX_VOL)
    local rs = memcard.load(MC_ROT_SIGN)
    if rs == 1 or rs == -1 then ROT_SIGN = rs end
    local q = memcard.load(MC_QUALITY)
    if q ~= nil then Road.set_quality(q) end
    Game.load_bests()
end

-- ----------------------------------------------------------------------------
-- Setup
-- ----------------------------------------------------------------------------
function Game.init()
    ioports.gpu.blending("alpha")
    Regions.define_all(TEX_MAIN, TEX_B)
    Hud.init()
    Track.init()
    Road.init()
    Rivals.init()
    Game.load_settings()
    Track.load(0)
    GM_LAST = system.frames()
    Game.enter_title()
end

function Game.enter_title()
    GM_STATE = GS_TITLE
    GM_TIMER = 0
    GM_TMENU = 0
    GM_SETFROM = 0
    Game.attract_reset(0)
    Audio.engine_stop()
    Audio.play_music(0)
    Audio.set_music_volume(AU_MUSIC_VOL)
end

function Game.enter_select()
    GM_STATE = GS_SELECT
    GM_TIMER = 0
    GM_LOADT = 0
    GM_LOADPH = 0
    if SEL_PREVIEW == 1 then
        Game.attract_reset(GM_SEL)
    else
        Game.attract_reset(TRK_LOADED)
    end
end

-- Attract mode: the camera drives the loaded course on its own.
function Game.attract_reset(course)
    GM_LOADPH = 0
    if TRK_LOADED ~= course then Track.load(course) end
    Game.attract_finish(course)
end

function Game.attract_finish(course)
    Player.reset(PLAYER_Z + 400, 0)
    PL_V = 120
    RD_SCROLL = 0
    Rivals.reset(course)
    RV_CNT = 0
end

function Game.attract_update(dt)
    PL_V = 118
    PL_Z = PL_Z + PL_V * dt
    if PL_Z > TRK_LEN * 4 then PL_Z = PL_Z - TRK_LEN * 4 end
    local bank = Track.bank_at(PL_Z)
    local curve = Track.curve_at(PL_Z)
    PL_BANK = bank
    PL_RX = Track.rollx_at(PL_Z)       -- barrel rolls turn the world in attract mode too
    PL_X = 0.35 * math.sin(system.frames() / 70) - curve * 0.05
    PL_ROLL = PL_ROLL + (bank + math.sin(system.frames() / 70) * 0.05 - PL_ROLL) * 0.15
    PL_CAMROLL = PL_CAMROLL + (CAM_ROLL_GAIN * PL_ROLL - PL_CAMROLL) * ROLL_SMOOTH
    RD_SCROLL = RD_SCROLL + curve * PL_V * 0.012 * dt
    PL_BOB = 0
end

function Game.start_race(course)
    GM_COURSE = course
    GM_LOADPH = 0
    if TRK_LOADED ~= course then Track.load(course) end      -- finishes a phased load of this course in flight
    Rivals.reset(course)
    Player.reset(Rivals.player_start_z(), Rivals.player_start_x())
    RD_SCROLL = 0
    GM_STATE = GS_COUNTDOWN
    SL_BE = 0
    GM_TIMER = 0
    GM_PAUSED = 0
    GM_SLOW = 0
    GM_HOT = 0
    GM_GOV = 0
    GM_NEWBEST = 0
    HUD_TOAST_T = 0
    Audio.play_music(1 + course)
    Audio.set_music_volume(AU_MUSIC_VOL)
    Audio.engine_start()
end

-- ----------------------------------------------------------------------------
-- Per-frame update
-- ----------------------------------------------------------------------------
function Game.update()
    local f = system.frames()
    local dt = f - GM_LAST
    GM_LAST = f
    if dt < 1 then dt = 1 end
    if dt > 3 then dt = 3 end
    GM_DT = dt
    GM_TIMER = GM_TIMER + 1

    if GM_PAUSED == 1 then
        Game.update_pause()
        return
    end

    if GM_STATE == GS_TITLE then
        Game.attract_update(dt)
        Game.update_title()

    elseif GM_STATE == GS_SELECT then
        if TRK_LOADED >= 0 then Game.attract_update(dt) end      -- (not on half-built arrays)
        local old = GM_SEL
        local row = SEL_ROW[GM_SEL]
        if btnp(2) then row = row - 1 end
        if btnp(3) then row = row + 1 end
        if row < 0 then row = COURSE_COUNT - 1 end
        if row >= COURSE_COUNT then row = 0 end
        GM_SEL = SEL_ORDER[row]
        if GM_SEL ~= old then
            Audio.blip()
            if GM_LOADPH == 1 and TRK_PC ~= GM_SEL then
                Track.load_cancel()         -- arrays stay half-built, TRK_LOADED stays -1
                GM_LOADPH = 0
            end
            -- the backdrop follows once the cursor rests (nothing to do when it is already there)
            if SEL_PREVIEW == 1 and TRK_LOADED ~= GM_SEL then GM_LOADT = SEL_LOAD_DELAY else GM_LOADT = 0 end
        end
        if GM_LOADT > 0 then
            GM_LOADT = GM_LOADT - 1
            if GM_LOADT == 0 and TRK_LOADED ~= GM_SEL then
                Track.load_begin(GM_SEL)
                GM_LOADPH = 1
            end
        elseif GM_LOADPH == 1 then
            -- one load phase per frame; the last one also resets the camera / rivals
            if Track.load_step() == 0 then
                GM_LOADPH = 0
                Game.attract_finish(GM_SEL)
            end
        end
        if btnp(5) or btnp(4) then
            Audio.confirm()
            Game.start_race(GM_SEL)
        elseif btnp(6) then
            Game.enter_title()
        end

    elseif GM_STATE == GS_COUNTDOWN then
        Player.update(dt, 0)
        Rivals.update(dt, PL_Z, PL_X, 0)
        Audio.engine_update(0.15)
        local step = GM_TIMER // COUNTDOWN_FR
        if GM_TIMER % COUNTDOWN_FR == 1 and step < 3 then Audio.beep(0) end
        if GM_TIMER >= COUNTDOWN_FR * 3 + 1 then
            Audio.beep(1)
            GM_STATE = GS_RACE
            GM_TIMER = 0
            PL_TIME = 0
        end
        if btnp(4) then Game.pause() end

    elseif GM_STATE == GS_RACE then
        Game.update_race(dt)
        if btnp(4) then Game.pause() end

    elseif GM_STATE == GS_FINISH then
        Player.update(dt, 2)
        Rivals.update(dt, PL_Z, PL_X, 1)
        Audio.engine_update(PL_V / MAX_SPEED)
        Game.scroll(dt)
        if GM_TIMER > 150 and btnp(5) then
            Audio.confirm()
            Audio.engine_stop()
            Game.enter_select()
            Audio.play_music(0)
        end
        if btnp(4) then Game.pause() end
    end
    if HUD_TOAST_T > 0 then HUD_TOAST_T = HUD_TOAST_T - dt end
end

function Game.scroll(dt)
    RD_SCROLL = RD_SCROLL + PL_CURVE * PL_V * 0.012 * dt
end

function Game.update_race(dt)
    PL_EVENT = 0
    Player.update(dt, 1)
    Player.laps(dt)
    Rivals.update(dt, PL_Z, PL_X, 1)
    Player.rival_contacts()
    PL_PLACE = Rivals.count_ahead(PL_Z) + 1
    Audio.engine_update(PL_V / MAX_SPEED)
    Audio.rival_update(PL_Z, PL_V)
    if PL_FLY > 0 then
        Audio.whoosh(PL_FLY)
        PL_FLY = 0
    end
    Game.scroll(dt)

    local ev = PL_EVENT
    if ev == 1 then
        Audio.lap()
        if PL_LAP <= RACE_LAPS then
            Hud.toast(T(S_LAP), 90)
        end
    elseif ev == 2 then
        Audio.boost()
        Hud.toast(T(S_BOOST), 60)
    elseif ev == 3 then
        Audio.crash()
        Hud.toast(T(S_CRASH), 60)
    elseif ev == 4 then
        Audio.bump()
    elseif ev == 5 then
        Game.finish_race()
    end

    -- governor: if the frame rate keeps halving, step the quality down
    if dt >= 2 then GM_SLOW = GM_SLOW + 1 end
    GM_GOV = GM_GOV + 1
    if GM_GOV >= 120 then
        if (GM_SLOW >= 24 or GM_HOT >= 12) and RD_QUALITY < QUALITY_COUNT - 1 then
            Road.set_quality(RD_QUALITY + 1)
            Hud.toast(T(S_AUTOQ), 90)
        end
        GM_SLOW = 0
        GM_HOT = 0
        GM_GOV = 0
    end
    if btnp(8) then GM_DEBUG = 1 - GM_DEBUG end
end

function Game.finish_race()
    GM_STATE = GS_FINISH
    GM_TIMER = 0
    GM_RESULT_PLACE = Rivals.count_ahead(PL_Z)
    if GM_RESULT_PLACE > 7 then GM_RESULT_PLACE = 7 end
    Audio.finish()
    GM_NEWBEST = 0
    if GM_BEST[GM_COURSE] == 0 or PL_TIME < GM_BEST[GM_COURSE] then
        GM_BEST[GM_COURSE] = PL_TIME
        GM_NEWBEST = 1
        Game.save_best(GM_COURSE, PL_TIME)
    end
end

-- ----------------------------------------------------------------------------
-- Title menu.  D-pad up/down moves; left/right changes LANGUAGE / DIFFICULTY;
-- A confirms the row (PLAY, SETTINGS, or cycles the value); START starts from
-- any row (the old "PRESS START").
-- ----------------------------------------------------------------------------
function Game.set_language(l)
    LANG = (l + LANG_COUNT) % LANG_COUNT
    Audio.blip()
    Game.save_settings()
end

-- d is clamped to 0..3 by Rivals.set_difficulty (which also re-marks the EASY lead-ins)
function Game.set_difficulty(d)
    local od = DIFFICULTY
    Rivals.set_difficulty(d)
    if DIFFICULTY ~= od then
        Audio.blip()
        Game.load_bests()
        Game.save_settings()
    end
end

function Game.update_title()
    local old = GM_TMENU
    if btnp(2) then GM_TMENU = GM_TMENU - 1 end
    if btnp(3) then GM_TMENU = GM_TMENU + 1 end
    if GM_TMENU < 0 then GM_TMENU = TM_ROWS - 1 end
    if GM_TMENU >= TM_ROWS then GM_TMENU = 0 end
    if GM_TMENU ~= old then Audio.blip() end
    local go = btnp(5) or btnp(4)       -- A or START confirms the highlighted row
    local adj = 0
    if btnp(0) then adj = -1 end
    if btnp(1) then adj = 1 end
    if GM_TMENU == 0 then
        if go then
            Audio.confirm()
            Game.enter_select()
        end
    elseif GM_TMENU == 1 then
        if adj == 0 and go then adj = 1 end
        if adj ~= 0 then Game.set_language(LANG + adj) end
    elseif GM_TMENU == 2 then
        if adj ~= 0 then
            Game.set_difficulty(DIFFICULTY + adj)
        elseif go then
            if DIFFICULTY >= 3 then Game.set_difficulty(0) else Game.set_difficulty(DIFFICULTY + 1) end
        end
    else
        if go then Game.open_settings() end
    end
end

-- ----------------------------------------------------------------------------
-- Pause menu (also the title's SETTINGS screen)
-- ----------------------------------------------------------------------------
function Game.open_settings()
    GM_PAUSED = 1
    GM_SETFROM = 1
    GM_MENU = 0
    Audio.confirm()
end

function Game.close_settings()
    GM_PAUSED = 0
    GM_SETFROM = 0
    Game.save_settings()
    GM_LAST = system.frames()
    Audio.blip()
end

function Game.pause()
    GM_PAUSED = 1
    GM_SETFROM = 0
    GM_MENU = 0
    Audio.engine_pause()
    Audio.blip()
end

function Game.unpause()
    GM_PAUSED = 0
    Audio.engine_resume()
    Game.save_settings()
    GM_LAST = system.frames()
end

function Game.update_pause()
    local last = 7                  -- rows 0..7; from the title there is no QUIT row
    if GM_SETFROM == 1 then last = 6 end
    if btnp(2) then GM_MENU = GM_MENU - 1; Audio.blip() end
    if btnp(3) then GM_MENU = GM_MENU + 1; Audio.blip() end
    if GM_MENU < 0 then GM_MENU = last end
    if GM_MENU > last then GM_MENU = 0 end
    local adj = 0
    if btnp(0) then adj = -1 end
    if btnp(1) then adj = 1 end
    if GM_MENU == 0 then
        if btnp(5) or btnp(4) then Game.leave_pause() end
    elseif GM_MENU == 1 and adj ~= 0 then
        Audio.set_music_volume(AU_MUSIC_VOL + adj * 0.1)
        Audio.blip()
    elseif GM_MENU == 2 and adj ~= 0 then
        Audio.set_sfx_volume(AU_SFX_VOL + adj * 0.1)
        Audio.blip()
    elseif GM_MENU == 3 and adj ~= 0 then
        Road.set_quality(RD_QUALITY + adj)
        Audio.blip()
    elseif GM_MENU == 4 and (adj ~= 0 or btnp(5)) then
        ROT_SIGN = -ROT_SIGN
        Audio.blip()
    elseif GM_MENU == 5 and adj ~= 0 then
        GM_BLURI = GM_BLURI + adj
        if GM_BLURI < 0 then GM_BLURI = 0 end
        if GM_BLURI > 3 then GM_BLURI = 3 end
        Audio.blip()
    elseif GM_MENU == 6 and btnp(5) then
        if GM_RSTCONF == 0 then
            GM_RSTCONF = 1
            Audio.blip()
        else
            Game.reset_records()
            GM_RSTCONF = 2
            Audio.confirm()
        end
    elseif GM_MENU == 7 and btnp(5) then
        Game.unpause()
        Audio.engine_stop()
        Game.enter_select()
        Audio.play_music(0)
    end
    if GM_MENU ~= 6 then GM_RSTCONF = 0 end
    if btnp(4) and GM_MENU ~= 0 then Game.leave_pause() end
    if GM_SETFROM == 1 and btnp(6) and GM_PAUSED == 1 then Game.leave_pause() end      -- B backs out of SETTINGS
end

-- Wipe every best time (all four difficulties) from the card and the screen.
function Game.reset_records()
    for d = 0, 3 do
        for c = 0, 7 do memcard.save(0, MC_BEST_BASE + d * 8 + c) end
    end
    for i = 0, COURSE_COUNT - 1 do GM_BEST[i] = 0 end
    memcard.save(MC_FLAG_VALUE, MC_FLAG)
    memcard.title("V32Racer")
end

function Game.leave_pause()
    if GM_SETFROM == 1 then Game.close_settings() else Game.unpause() end
end

-- ----------------------------------------------------------------------------
-- Drawing
-- ----------------------------------------------------------------------------
function Game.draw_world()
    local L = TRK_LEN
    local pos = (PL_Z - PLAYER_Z + 4 * L) % L
    local base = math.floor(pos / SEG_LEN)
    ioports.gpu.texture = TEX_MAIN
    if GM_STATE == GS_TITLE or GM_STATE == GS_SELECT then
        RV_CNT = 0
    else
        Rivals.prepare(base)
    end
    local cr = PL_CAMROLL
    if cr > 0.36 then cr = 0.36 end
    if cr < -0.36 then cr = -0.36 end
    RD_RX = PL_RX
    -- boost blur experiment: translucent clear (the ground keeps the last frame: the props smear)
    -- and / or translucent props, both eased in with the speed-line envelope
    local be = SL_BE
    local bm = BL_MODE[GM_BLURI]
    if GM_STATE ~= GS_RACE or PL_BOOST <= 0 and be <= 0 then be = 0 end
    RD_CA = 255
    RD_PAL = 255
    if bm == 1 or bm == 3 then RD_CA = 255 - 150 * be end
    if bm == 2 or bm == 3 then RD_PAL = 255 - 110 * be end
    if bm == 4 then RD_CA = 255 - 205 * be; RD_PAL = 255 - 150 * be end
    Road.render(pos, PL_X, cr)
    local boosting = 0
    if PL_BOOST > 0 then boosting = 1 end
    local sp = PL_V / MAX_SPEED
    if sp > 1 then sp = 1 end
    if GM_STATE == GS_RACE then Road.overpass(pos) end
    Road.draw_player(PL_ROLL, PL_BANK, cr, PL_BOB, boosting, sp)
    if GM_STATE == GS_RACE then Hud.speedlines(sp, boosting) end
end

function Game.sprite(region, x, y, scale)
    ioports.gpu.texture = TEX_MAIN
    ioports.gpu.region = region
    ioports.gpu.x = x
    ioports.gpu.y = y
    ioports.gpu.scaleX = scale
    ioports.gpu.scaleY = scale
    ioports.gpu.multiply = 0xFFFFFFFF
    ioports.gpu.draw("zoom")
end

function Game.draw()
    -- Paused: the world is not redrawn (the last frame is still on screen);
    -- an opaque menu panel is drawn over it.  That keeps a paused frame cheap.
    if GM_PAUSED == 1 then
        Game.draw_pause()
        return
    end
    if GM_STATE == GS_SELECT and TRK_LOADED < 0 then
        -- the track is half-built (a phased load): no world.  Nothing changed on the
        -- panel -> keep the last frame on screen; otherwise an opaque backdrop + panel.
        if GM_SELKEY ~= GM_SEL * 8 + DIFFICULTY then
            GM_SELKEY = GM_SEL * 8 + DIFFICULTY
            rectfill(0, 0, SCREEN_W - 1, SCREEN_H - 1, rgba(16, 10, 30, 255))
            ioports.gpu.multiply = 0xFFFFFFFF
            Game.draw_select()
        end
        return
    end
    GM_SELKEY = GM_SEL * 8 + DIFFICULTY
    Game.draw_world()
    ioports.gpu.multiply = 0xFFFFFFFF
    if ioports.gpu.pixels < 345600 then GM_HOT = GM_HOT + 1 end

    if GM_STATE == GS_TITLE then
        Game.sprite(REGION_LOGO, HALF_W, 92, 1.0)
        Hud.center(HALF_W, 168, T(S_TAGLINE))
        Game.draw_title_menu()
        Hud.center(HALF_W, TM_HINT_Y, T(S_TITLE_HELP))
        Hud.center(HALF_W, SCREEN_H - 24, T(S_CONTROLS))

    elseif GM_STATE == GS_SELECT then
        Game.draw_select()

    elseif GM_STATE == GS_COUNTDOWN then
        Hud.draw_race()
        local step = GM_TIMER // COUNTDOWN_FR
        if step == 0 then
            Game.sprite(REGION_BIG_3, HALF_W, 120, 1.0)
        elseif step == 1 then
            Game.sprite(REGION_BIG_2, HALF_W, 120, 1.0)
        else
            Game.sprite(REGION_BIG_1, HALF_W, 120, 1.0)
        end

    elseif GM_STATE == GS_RACE then
        Hud.draw_race()
        if GM_TIMER < 50 then Game.sprite(REGION_BIG_GO, HALF_W, 120, 1.0) end

    elseif GM_STATE == GS_FINISH then
        Hud.draw_race()
        Game.draw_results()
    end

    if GM_PAUSED == 1 then Game.draw_pause() end

    if GM_DEBUG == 1 and (GM_STATE == GS_RACE or GM_STATE == GS_COUNTDOWN) then
        Hud.draw_debug(system.cycles(), ioports.gpu.pixels)
    end
end

function Game.draw_select()
    rectfill(0, 0, SCREEN_W - 1, SCREEN_H - 1, rgba(24, 12, 40, 150))
    Hud.panel(0, 0, SCREEN_W - 1, SEL_BAR_H)
    Hud.center(HALF_W, SEL_IND_Y, T(S_SELECT))
    local bl = T(S_BEST)
    local bx = SEL_BEST_X + #bl * 10 + 10
    for r = 0, COURSE_COUNT - 1 do
        local i = SEL_ORDER[r]
        local y = SEL_Y0 + r * SEL_PITCH
        if i == GM_SEL then
            rectfill(SEL_X0, y, SEL_X1, y + SEL_BOX_H - 1, rgba(255, 150, 200, 235))
            rectfill(SEL_X0 + SEL_BORD, y + SEL_BORD, SEL_X1 - SEL_BORD, y + SEL_BOX_H - 1 - SEL_BORD, rgba(40, 24, 70, 240))
            print(SEL_ARROW_X, y + SEL_NAME_DY, ">")
        else
            rectfill(SEL_X0, y, SEL_X1, y + SEL_BOX_H - 1, rgba(30, 18, 52, 190))
        end
        -- text is tinted through the multiply colour (assigned right where rgba() is, per the usual rule)
        ioports.gpu.multiply = rgba(130, 236, 255)             -- course name
        print(SEL_TXT_X, y + SEL_NAME_DY, COURSE_NAME[i])
        local d = SEL_DIFF[i]
        local dw = T(S_DIFF + d)
        if d == 0 then
            ioports.gpu.multiply = rgba(110, 240, 130)         -- EASY
        elseif d == 1 then
            ioports.gpu.multiply = rgba(255, 224, 80)          -- MEDIUM
        elseif d == 2 then
            ioports.gpu.multiply = rgba(255, 150, 60)          -- HARD
        else
            ioports.gpu.multiply = rgba(255, 80, 120)          -- EXPERT
        end
        print(SEL_TXT_X, y + SEL_DESC_DY, dw)
        ioports.gpu.multiply = rgba(196, 186, 226)             -- the description
        print(SEL_TXT_X + #dw * 10 + 10, y + SEL_DESC_DY, T(S_BLURB + i))
        ioports.gpu.multiply = rgba(160, 150, 190)             -- BEST label
        print(SEL_BEST_X, y + SEL_NAME_DY, bl)
        ioports.gpu.multiply = rgba(255, 236, 160)             -- record time
        if GM_BEST[i] > 0 then
            Hud.time(bx, y + SEL_NAME_DY, GM_BEST[i])
        else
            print(bx, y + SEL_NAME_DY, "-:--.--")
        end
        ioports.gpu.multiply = 0xFFFFFFFF
    end
    Hud.center(HALF_W, SEL_HELP_Y, T(S_SEL_HELP))
end

function Game.draw_results()
    rectfill(150, 90, SCREEN_W - 151, 270, rgba(8, 10, 24, 220))
    rectfill(150, 90, SCREEN_W - 151, 94, rgba(255, 200, 60))
    Hud.center(HALF_W, 106, T(S_COMPLETE))
    local dn = T(S_DIFF + DIFFICULTY)
    print(SCREEN_W - 160 - #dn * 10, 140, dn)          -- right-aligned to x = 480
    Hud.center(HALF_W, 140, T(S_PLACE + GM_RESULT_PLACE))
    print(170, 176, T(S_TIME))
    Hud.time(330, 176, PL_TIME)
    print(170, 198, T(S_RBESTLAP))
    if PL_BEST_LAP > 0 then Hud.time(330, 198, PL_BEST_LAP) end
    if GM_NEWBEST == 1 then Hud.center(HALF_W, 226, T(S_RECORD)) end
    if GM_TIMER > 150 and (GM_TIMER // 30) % 2 == 0 then
        Hud.center(HALF_W, 250, T(S_PRESS_A))
    end
end

function Game.draw_title_menu()
    rectfill(TM_PANEL_X0, TM_Y0 - 10, TM_PANEL_X1, TM_Y0 + (TM_ROWS - 1) * TM_PITCH + 26, rgba(24, 12, 40, 190))
    local y = TM_Y0 + GM_TMENU * TM_PITCH
    rectfill(TM_PANEL_X0 + 6, y - 3, TM_PANEL_X1 - 6, y + 18, rgba(70, 36, 110, 235))
    print(TM_CUR_X, y, ">")
    y = TM_Y0
    print(TM_LABEL_X, y, T(S_PLAY))
    y = y + TM_PITCH
    print(TM_LABEL_X, y, T(S_LANGUAGE))
    local v = LANG_NAME[LANG]
    print(TM_LT_X, y, "<")
    print(TM_VAL_X, y, v)
    print(TM_VAL_X + #v * 10 + 10, y, ">")
    y = y + TM_PITCH
    print(TM_LABEL_X, y, T(S_DIFFICULTY))
    v = T(S_DIFF + DIFFICULTY)
    print(TM_LT_X, y, "<")
    print(TM_VAL_X, y, v)
    print(TM_VAL_X + #v * 10 + 10, y, ">")
    y = y + TM_PITCH
    print(TM_LABEL_X, y, T(S_SETTINGS))
end

function Game.draw_pause()
    rectfill(40, 30, SCREEN_W - 41, SCREEN_H - 31, rgba(12, 14, 30, 255))
    rectfill(40, 30, SCREEN_W - 41, 34, rgba(255, 200, 60, 255))
    if GM_SETFROM == 1 then
        Hud.center(HALF_W, 50, T(S_SETTINGS))
    else
        Hud.center(HALF_W, 50, T(S_PAUSED))
    end
    local y = 88
    local p = 26                    -- row pitch
    if GM_MENU == 0 then print(180, y, ">") end
    if GM_SETFROM == 1 then
        print(200, y, T(S_BACK))
    else
        print(200, y, T(S_RESUME))
    end
    if GM_MENU == 1 then print(180, y + p, ">") end
    print(200, y + p, T(S_MUSICVOL))
    Game.draw_dots(430, y + p, AU_MUSIC_VOL)
    if GM_MENU == 2 then print(180, y + 2 * p, ">") end
    print(200, y + 2 * p, T(S_SFXVOL))
    Game.draw_dots(430, y + 2 * p, AU_SFX_VOL)
    if GM_MENU == 3 then print(180, y + 3 * p, ">") end
    print(200, y + 3 * p, T(S_QUALITY))
    if RD_QUALITY == 0 then
        print(430, y + 3 * p, T(S_Q_HIGH))
    elseif RD_QUALITY == 1 then
        print(430, y + 3 * p, T(S_Q_MED))
    else
        print(430, y + 3 * p, T(S_Q_LOW))
    end
    if GM_MENU == 4 then print(180, y + 4 * p, ">") end
    print(200, y + 4 * p, T(S_BANKDIR))
    if ROT_SIGN == 1 then
        print(430, y + 4 * p, T(S_NORMAL))
    else
        print(430, y + 4 * p, T(S_FLIPPED))
    end
    if GM_MENU == 5 then print(180, y + 5 * p, ">") end
    print(200, y + 5 * p, T(S_BLUR))
    if GM_BLURI == 0 then
        print(430, y + 5 * p, T(S_BL_OFF))
    elseif GM_BLURI == 1 then
        print(430, y + 5 * p, T(S_BL_LOW))
    elseif GM_BLURI == 2 then
        print(430, y + 5 * p, T(S_BL_MED))
    else
        print(430, y + 5 * p, T(S_BL_HIGH))
    end
    if GM_MENU == 6 then print(180, y + 6 * p, ">") end
    print(200, y + 6 * p, T(S_RESET))
    if GM_RSTCONF == 1 then
        print(430, y + 6 * p, T(S_RESET_SURE))
    elseif GM_RSTCONF == 2 then
        print(430, y + 6 * p, T(S_RESET_DONE))
    end
    if GM_SETFROM == 0 then
        if GM_MENU == 7 then print(180, y + 7 * p, ">") end
        print(200, y + 7 * p, T(S_QUIT))
    end
    Hud.center(HALF_W, SCREEN_H - 50, T(S_BANK_HELP))
end

function Game.draw_dots(x, y, v)
    local lit = math.floor(v * 10 + 0.5)
    for i = 0, 9 do
        if i < lit then
            rectfill(x + i * 10, y + 2, x + i * 10 + 7, y + 12, rgba(255, 220, 90))
        else
            rectfill(x + i * 10, y + 2, x + i * 10 + 7, y + 12, rgba(70, 70, 90))
        end
    end
end
