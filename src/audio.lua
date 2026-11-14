-- ============================================================================
-- AUDIO
--
-- Channel plan (see constants.lua): 0 music, 1 engine loop (its playback
-- speed follows the craft's speed), 2.. one-shot effects, one channel each.
-- Sound ids are the resource numbers v32lua assigns to the --#sound hints in
-- rimrunner.lua, in hint order.
-- ============================================================================

Audio = {}

AU_MUSIC_VOL = 0.55
AU_SFX_VOL   = 0.80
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
end

function Audio.engine_stop()
    if AU_ENGINE_ON == 0 then return end
    AU_ENGINE_ON = 0
    music.stop(CH_ENGINE)
end

-- speed fraction 0..1.3 -> pitch and loudness
function Audio.engine_update(sp)
    if AU_ENGINE_ON == 0 then return end
    ioports.spu.channel = CH_ENGINE
    ioports.spu.chanspeed = 0.50 + sp * 1.35
    ioports.spu.chanvolume = (0.18 + sp * 0.22) * AU_SFX_VOL
end

function Audio.engine_pause()
    if AU_ENGINE_ON == 1 then music.pause(CH_ENGINE) end
end

function Audio.engine_resume()
    if AU_ENGINE_ON == 1 then music.resume(CH_ENGINE) end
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
