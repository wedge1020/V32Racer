-- ============================================================================
-- AUDIO
--
-- Channel plan (see constants.lua): 0 music, 1 engine loop (its playback
-- speed follows the craft's speed), 2.. one-shot effects, one channel each.
-- Sound ids are the resource numbers v32lua assigns to the --#sound hints in
-- V32Racer.lua, in hint order.
-- ============================================================================

Audio = {}

AU_MUSIC_VOL = 0.65
AU_SFX_VOL   = 0.80
AU_ENGINE_GAIN = 0.70      -- scales the player's and the rivals' engines
AU_TRACK     = -1
AU_ENGINE_ON = 0

function Audio.play_music(track)
    if track == AU_TRACK then return end
    AU_TRACK = track
    local v = AU_MUSIC_VOL
    if track == 0 then
        music.play(MUSIC0, 0, true, v)
    elseif track == 1 then
        music.play(MUSIC1, 0, true, v)
    elseif track == 2 then
        music.play(MUSIC2, 0, true, v)
    elseif track == 3 then
        music.play(MUSIC3, 0, true, v)
    elseif track == 5 then
        music.play(MUSIC5, 0, true, v)
    elseif track == 6 then
        music.play(MUSIC6, 0, true, v)
    elseif track == 7 then
        music.play(MUSIC7, 0, true, v)
    elseif track == 8 then
        music.play(MUSIC8, 0, true, v)
    else
        music.play(MUSIC4, 0, true, v)
    end
end

function Audio.stop_music()
    music.stop(0)
    AU_TRACK = -1
end

function Audio.set_music_volume(v)
    if v < 0 then v = 0 end
    if v > 1 then v = 1 end
    AU_MUSIC_VOL = v
    music.volume(v, 0)
end

function Audio.set_sfx_volume(v)
    if v < 0 then v = 0 end
    if v > 1 then v = 1 end
    AU_SFX_VOL = v
end

function Audio.engine_start()
    if AU_ENGINE_ON == 1 then return end
    AU_ENGINE_ON = 1
    music.play(SND_ENGINE, CH_ENGINE, true, 0.0)
    music.play(SND_RENGINE, CH_RIVAL, true, 0.0)
end

function Audio.engine_stop()
    if AU_ENGINE_ON == 0 then return end
    AU_ENGINE_ON = 0
    music.stop(CH_ENGINE)
    music.stop(CH_RIVAL)
end

-- speed fraction 0..1.3 -> pitch and loudness
function Audio.engine_update(sp)
    if AU_ENGINE_ON == 0 then return end
    ioports.spu.channel = CH_ENGINE
    ioports.spu.chanspeed = 0.50 + sp * 1.35
    ioports.spu.chanvolume = (0.18 + sp * 0.22) * AU_SFX_VOL * AU_ENGINE_GAIN
end

function Audio.engine_pause()
    if AU_ENGINE_ON == 1 then music.pause(CH_ENGINE); music.pause(CH_RIVAL) end
end

function Audio.engine_resume()
    if AU_ENGINE_ON == 1 then music.resume(CH_ENGINE); music.resume(CH_RIVAL) end
end

-- The engine of the nearest rival, louder as it gets close, with a doppler
-- shift as it comes up from behind / falls away ahead.
function Audio.rival_update(pz, pv)
    if AU_ENGINE_ON == 0 then return end
    local best = 99999
    local bi = -1
    for i = 0, RIVAL_COUNT - 1 do
        local d = RIV_Z[i] - pz
        if d < 0 then d = -d end
        if d < best then best = d; bi = i end
    end
    local vol = 0
    local spd = 1
    if bi >= 0 and best < 3200 then
        local k = 1 - best / 3200
        vol = k * k * 0.34
        local approach = pv - RIV_V[bi]
        if RIV_Z[bi] < pz then approach = RIV_V[bi] - pv end
        local dop = approach / 150
        if dop > 1 then dop = 1 end
        if dop < -1 then dop = -1 end
        spd = (0.60 + RIV_V[bi] / MAX_SPEED * 0.95) * (1 + 0.22 * dop)
    end
    ioports.spu.channel = CH_RIVAL
    ioports.spu.chanspeed = spd
    ioports.spu.chanvolume = vol * AU_SFX_VOL * AU_ENGINE_GAIN
end

-- A roadside prop whips past (rate-limited).  AU_WHOOSH_GAIN is the one knob
-- for how loud the fly-by sits in the mix (1.0 = the level it had in v0.10).
AU_FLY_LAST = -100
AU_WHOOSH_GAIN = 0.34
function Audio.whoosh(loud)
    local f = system.frames()
    if f - AU_FLY_LAST < 9 then return end
    AU_FLY_LAST = f
    sfx.play(SND_WHOOSH, CH_WHOOSH, loud * AU_WHOOSH_GAIN * AU_SFX_VOL)
end

-- A craft passes a craft.
function Audio.pass(loud)
    sfx.play(SND_PASS, CH_PASS, loud * AU_SFX_VOL)
end

function Audio.beep(high)
    if high == 1 then
        sfx.play(SND_GO, CH_COUNT, 0.9 * AU_SFX_VOL)
    else
        sfx.play(SND_BEEP, CH_COUNT, 0.8 * AU_SFX_VOL)
    end
end

function Audio.boost()    sfx.play(SND_BOOST, CH_BOOST, 0.9 * AU_SFX_VOL) end
function Audio.crash()    sfx.play(SND_CRASH, CH_CRASH, 1.0 * AU_SFX_VOL) end
function Audio.bump()     sfx.play(SND_BUMP, CH_CRASH, 0.8 * AU_SFX_VOL) end
function Audio.lap()      sfx.play(SND_LAP, CH_LAP, 0.9 * AU_SFX_VOL) end
function Audio.finish()   sfx.play(SND_FINISH, CH_LAP, 1.0 * AU_SFX_VOL) end
function Audio.blip()     sfx.play(SND_BLIP, CH_UI, 0.7 * AU_SFX_VOL) end
function Audio.confirm()  sfx.play(SND_SELECT, CH_UI, 0.8 * AU_SFX_VOL) end
function Audio.scrape()   sfx.play(SND_SCRAPE, CH_SCRAPE, 0.5 * AU_SFX_VOL) end
