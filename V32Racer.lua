-- V32Racer (project: V32Racer) -- a 2.5D banking hover-racer for Vircon32, written in Lua
-- (v32lua).  Pole Position / Rad Racer / F-Zero by way of Stunt Runner: the
-- road is classic pseudo-3D, but it ROLLS -- corners are banked, some
-- straights corkscrew -- and the craft banks with it.
--
-- Layout follows nostalgick: this file holds the cartridge hints, the
-- --#include list and the two entry points; everything else is under src/.
--
-- ============================================================================
-- CARTRIDGE METADATA
-- ============================================================================

--#version "0.1"
--#title "V32Racer"

-- One texture: every sprite, backdrop and bit of big text (see tools/gen_sprites.py).
--#texture TEX_MAIN "assets/V32Racer_sprites.png"
-- A second one for the backdrops, sun / planet and drifting sprites.
--#texture TEX_B "assets/V32Racer_bg.png"
-- A third one for the road: pre-sheared strips (see tools/gen_road.py).
--#texture TEX_R "assets/v32racer_road.png"

-- Music.  MUSIC0 is the title / menu track, MUSIC1..8 are courses 1..8.  The
-- Makefile builds each from assets/music/trackNN.* (m4a, mp3, ogg, flac or
-- wav) with ffmpeg; a missing track becomes a second of silence, so the cart
-- always builds.  Hint ORDER is resource order -- append, never reorder.
--#sound MUSIC0 "assets/music/track00.wav"
--#sound MUSIC1 "assets/music/track01.wav"
--#sound MUSIC2 "assets/music/track02.wav"
--#sound MUSIC3 "assets/music/track03.wav"
--#sound MUSIC4 "assets/music/track04.wav"
-- Synthesised effects (tools/gen_sounds.py).
--#sound SND_ENGINE "assets/sfx_engine.wav"
--#sound SND_BOOST  "assets/sfx_boost.wav"
--#sound SND_CRASH  "assets/sfx_crash.wav"
--#sound SND_BUMP   "assets/sfx_bump.wav"
--#sound SND_SCRAPE "assets/sfx_scrape.wav"
--#sound SND_BEEP   "assets/sfx_beep.wav"
--#sound SND_GO     "assets/sfx_go.wav"
--#sound SND_LAP    "assets/sfx_lap.wav"
--#sound SND_FINISH "assets/sfx_finish.wav"
--#sound SND_BLIP   "assets/sfx_blip.wav"
--#sound SND_SELECT "assets/sfx_select.wav"
--#sound SND_RENGINE "assets/sfx_rengine.wav"
--#sound SND_WHOOSH "assets/sfx_whoosh.wav"
--#sound SND_PASS   "assets/sfx_pass.wav"
-- Courses 5 and 6 (REEF RUSH, ORBIT RUN).
--#sound MUSIC5 "assets/music/track05.wav"
--#sound MUSIC6 "assets/music/track06.wav"
-- Course 7 (MOO MEADOWS).
--#sound MUSIC7 "assets/music/track07.wav"
-- Course 8 (STAR FRONT).
--#sound MUSIC8 "assets/music/track08.wav"

-- ============================================================================
-- MULTIFILE: PREPROCESSOR --#include's
--
-- Order matters: it is a textual splice.  constants.lua first (its `local`
-- constants are folded into every later file), then the generated region
-- table, then the modules.  The modules only reach each other through
-- globals, so after that the order is free.
-- ============================================================================
--#include "src/constants.lua"
--#include "src/lang.lua"
--#include "src/regions.lua"
--#include "src/regions_gen.lua"
--#include "src/minimap_gen.lua"
--#include "src/track.lua"
--#include "src/courses_gen.lua"
--#include "src/road.lua"
--#include "src/rivals.lua"
--#include "src/player.lua"
--#include "src/audio.lua"
--#include "src/hud.lua"
--#include "src/game.lua"

-- ============================================================================
-- GAME LIFECYCLE
-- ============================================================================

function init()
    Game.init()
end

function game_loop()
    Game.update()
    Game.draw()
    -- No ioports.gpu.sync(): a game_loop() entry point gets its WAIT for free.
end
