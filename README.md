# V32Racer

A 2.5D banking hover-racer for the Vircon32, written in Lua and built with
`v32lua`.  Think Pole Position / Rad Racer / F-Zero, but the road *rolls*:
corners are banked, a few straights corkscrew, and your craft banks with it.
Three laps, seven AI rivals, seven courses, boost pads, a title/attract mode,
course select, countdown, results with best times on the memory card, and a
pause menu.

> **Status: written and compiled, never run.** It compiles cleanly with
> `v32lua`, and a headless texlua harness (`tools/preview/smoke.lua`) plays
> every state on every course (an autopilot finishes all four).  It has NOT
> been seen on a Vircon32 emulator or console, so look and feel, GPU cost
> and bank direction are untested - see *Things to check first*.

## Build

    make            # bin/V32Racer.v32 (+ bin/V32RacerOpt.v32 if v32opt is installed)
    make debug      # with -g
    make clean / make mrproper

Needs `v32lua`, the Vircon32 tools (png2vircon, wav2vircon, packrom,
assemble or v32as) and `ffmpeg` for the music.  The Makefile is nostalgick's.

## Controls

| | |
|---|---|
| D-pad left/right | steer |
| A | accelerate (and confirm in menus) |
| B | brake (back in menus) |
| L / R | lean onto the left / right shoulder: more grip on a bank, costs speed |
| START | pause menu |
| Y | toggle the CPU/GPU debug readout |

Physics: banked road pulls you toward its low side and centrifugal force
throws you to the outside; leaning and steering fight both.  Steep banks
have rails.  Boost pads give a speed burst.  Rivals rubber-band.

## Things to check first

1. **Bank direction.** The GPU rotation sign is unverified.  If the road
   leans the wrong way out of a turn, pause and flip BANK DIRECTION (stored
   on the memory card), or set `ROT_SIGN` in `src/constants.lua`.
2. **Frame rate.** Roughly 7-9 screens of GPU fill per frame.  The debug
   readout (Y) shows CPU and GPU use; the pause menu has a quality setting
   and an automatic governor lowers it if frames keep doubling.
3. **Handling.** All the numbers are in `src/constants.lua`
   (`BANK_PULL`, `CENTRIFUGAL`, `STEER_RATE`, `MAX_SPEED`, ...).  A 3-lap race
   is about 1.5-2 minutes at full pace.

## Performance

The Vircon32 GPU has a budget of 9 screens of pixels per frame; every draw is
charged its whole scaled region size (capped at one screen, x1.15 if scaled,
+0.25 if rotated) *whether or not it is on screen*, and once the budget is
spent every later draw that frame is silently dropped.  The CPU has about
250,000 cycles per frame.  The first version of the renderer averaged ~11.5
screens and ~650 draws per frame (unplayable); this one averages 3.5-4.3
screens (worst frame about 6) and ~310-390 draws, with about a third of
the Lua work.  How:

* Far segments shorter than a band are merged, so bands are laid by screen
  pitch (6/8/11 px for high/medium/low) rather than per segment; at most
  72/56/42 segments are projected.
* One draw for the rumble strip, one for the asphalt, dashes only on even
  stripes; no per-band ground stripes.
* Nothing is drawn below the lowest row the rolled screen can show; the sky
  is sized to what the roll exposes; the backdrop is a 704 px window of the
  strip (a scratch region), not two 1024 px draws; props that would be off
  the side of the screen are skipped.
* The quality governor steps down when frames double or when the GPU budget
  is nearly spent.  The pause menu can also set it by hand.

Measure it yourself, headless:

    texlua tools/preview/cost.lua COURSE            # GPU screens, draws, Lua ops
    texlua tools/preview/prof.lua COURSE            # Lua ops by function
    texlua tools/preview/cost.lua COURSE 700 f.txt  # dump frame 700's draws, then
    python3 tools/preview/render.py f.txt assets/V32Racer_sprites.png f.png

(The renderer is approximate but uses the real sprite sheet.)  In the game,
Y toggles the CPU % and GPU screens-used readout.

## Memory (important)

v32lua has no garbage collector, and in the version this was built with
`print(x, y, number)` allocates a new string on every call, so a HUD that
prints numbers runs out of memory after a few minutes.  All HUD numbers are
therefore printed from a table of strings built once (`Hud.num`).  The
one-line compiler fix (src/intrinsics/print.c, already applied upstream
should call `__builtin_tostring_scratch_a`).  Never build strings with `..`
per frame in this game.

## Music

`assets/music/track00..07.m4a` are the tracks you supplied (renamed):
00 title/menu, 01-07 courses 1-7 (07 is MOO MEADOWS; 05 and 06 are still placeholders).  Swap any file (m4a, mp3, ogg, flac or wav,
same base name) to change the slot.  The Makefile converts with ffmpeg to
44.1 kHz 16-bit stereo WAV.

## Layout

    V32Racer.lua        cartridge hints, --#include list, init()/game_loop()
    src/constants.lua    all tuning (file-local constants, folded at compile time)
    src/track.lua        course builder + the seven courses
    src/road.lua         pseudo-3D renderer, banked bands, haze, props, player craft
    src/rivals.lua       AI rivals
    src/player.lua       physics, laps, collisions
    src/audio.lua  hud.lua  game.lua  regions.lua
    src/regions_gen.lua  generated by tools/gen_sprites.py
    tools/gen_sprites.py procedural sprite sheet (needs Pillow)
    tools/gen_sounds.py  synthesised sound effects (needs numpy)
    tools/preview/      smoke.lua (headless playthrough), mock.lua, cost.lua, prof.lua, render.py


## v0.4 notes

* Each road band is now ONE draw of a pre-baked strip (rumble, asphalt, lane dashes), per theme and stripe parity.  Draw calls per frame dropped from ~310-390 to ~130-150 plus HUD text; the emulator seems limited by draw count more than fill.
* The camera now rides on the banked road surface (lateral position displaced by cos(bank), lowered by sin(bank)), so the car stays on the road on banks.
* Bank changes along the track are smoothed (`Track.smooth_bank`), and bands overlap where the road twists so tilted bands leave no gaps.
* Night courses use a lighter asphalt; fewer stars and speed-bar blocks.

## v0.5 notes

* Speeds raised ~45% (`MAX_SPEED` 280, `BOOST_SPEED` 380; accel/brake/coast scaled to match; km/h readout rescaled so it still shows ~330 at top speed).  All the numbers are in `src/constants.lua`.
* `Hud.speedlines(sp, boosting)`: anime-style streaks radiating from the vanishing point, up to 20 draws, appearing above 70% of top speed and at full strength with a boost.  Tune `SL_N` and the radius/length in `src/hud.lua`; the colour is per course (`TH_SL_COL` / `TH_SL_COLB`, see v0.11).

## v0.6 notes

* Boost pads: speed lines go to 32 streaks, thicker/longer/brighter, with an extra-long burst for the first ~28 frames.
* Steep banks (SKYLOOP): camera drop on the bank is capped (the road no longer projects above the horizon), bank is clamped to +-0.85 rad, boost no longer scales centrifugal push, and steep banks have a wall on both edges.
* Rivals: top speeds raised (about 88-97% of MAX_SPEED on course 0, up to ~104% on SKYLOOP) and a stronger catch-up when left behind.

## v0.7 notes

* **Barrel rolls** (SKYLOOP, two of them): `Track.barrel(n, dir)` rolls the road a full turn; the camera follows (`TRK_RX`, `PL_RX`, `RD_RX`), the roll pivot slides toward screen centre so the road stays visible, left/right swap while upside down.  The road ahead only partly twists away from the craft's own roll angle (`0.30` in `Road.render`).
* **Anime look, SUNSET COAST first**: `tools/gen_sprites.py` now has `toon()`/`anime()` (posterise + hard alpha + ink outline).  Applied to both cars, PINE/BUSHTREE/PALM/ROCK and the new SAKURA tree; new flat sun, a cloud/peak/ridge backdrop (replaces BG_HILLS) and a pink/violet sky for course 0.  The other courses keep their old palettes.  Backdrop rows now come from `REGION_SY`.
* **Emotes**: sweat drop over a craft you are catching, impact star on a pass / bump, blinking "!" over you when a faster rival closes from behind.  Logic in `Rivals.update`, drawing in `Road.render` / `Road.draw_player`.
* `MAX_SEGS` raised to 2800.
* Preview tools: `tools/preview/barrel.lua`, `tools/preview/emote.lua`.

## v0.8 notes

* Courses are `LEN_SCALE` (2.0, `src/constants.lua`) times longer: every section, pad and the closing straight scale; barrel rolls keep their length.  Four extra boost pads are auto-placed per lap.  `MAX_SEGS` is 5800.
* Sound: rival engine loop on the nearest craft (louder when close, doppler pitch), roadside fly-by whoosh (rate limited), a passing-craft whoosh.  New files `sfx_rengine / sfx_whoosh / sfx_pass` (tools/gen_sounds.py), channels 8-10.
* Handling: sideways forces (curve push + bank slide) can no longer exceed the steering (`lim` in `Player.update`); bank slide fades out as the craft stops (the post-finish drift).
* Barrel roll: the craft is now drawn upright on the road during the roll (its angle included the roll twice before).
* Second cloud type (flat stratus streaks) in the coast backdrop.

## v0.9 notes

* **Barrel roll reworked**: the road and craft stay where they are; only the sky, stars, sun/planet, backdrop and drifting sprites spin (about a pivot near screen centre, `RD_RX`).  Steering is no longer swapped.  The craft's shadow is drawn twice (tighter second pass).
* **Second texture** `assets/V32Racer_bg.png` (TEX_B): all backdrops, sun / planet and the drifting sprites; region ids 100+.  `REGION_BGWIN` (60) is used on it.  The main sheet has room again for props and road strips.
* **Drifting sprites** (`Road.draw_drifters`): 8 sprites in two layers (back = higher / smaller / slower, front = lower / bigger / faster) that overlap and parallax with turning.  Per theme: `TH_DR_N`, `TH_DR_A/B`, `TH_DR_SC`.  Coast: two cloud types.  Reef: fish schools and manta rays.  Orbit: satellites and comets.
* **New courses**: 4 REEF RUSH (underwater: coral, kelp, jellyfish, reef + whale backdrop, light shafts) and 5 ORBIT RUN (deep space: ringed planet, nebula backdrop, asteroids, beacons, two barrel rolls).  Music: `assets/music/track05` and `track06` are PLACEHOLDER copies of tracks 02 / 03 -- replace them with your own.
* Course select has six rows.  Rival skill is capped at the SKYLOOP level.

## v0.10

- Title is now **V32Racer** (logo, memory-card title, header). Project/file names are unchanged.
- **Difficulty** (MEDIUM by default): EASY / MEDIUM / HARD / CHALLENGING, chosen with LEFT/RIGHT on the course
  select screen and saved to the memory card (slot 5). EASY is the previous rival behaviour.
  Higher levels raise rival pace, make them lose less speed in corners, catch up harder and
  lift off less when far ahead, accelerate faster, and from HARD up slide across to block
  your racing line. Best times are kept per difficulty (slots 10 + difficulty*8 + course;
  the old saved times become the EASY ones).
- **Barrel-roll lead-in**: a boost pad, then spiral warning signs on both sides that bunch
  up toward the roll, and the far road starts to twist as the roll comes into view
  (`TRK_HASRX`, `Track.warn_barrels`).
- REEF RUSH and ORBIT RUN lengthened (ORBIT RUN gains a third barrel roll).
- Drifting sprites: fish and comets now face the way they travel; per-type speeds
  (`TH_DR_VA/VB`), bobbing (`TH_DR_BOB`) and a per-theme tint (`TH_DR_MUL`).
- Anime pass on RED MESA RUN (cel-shaded buttes, blimps), NEON SPIRE (big moon, drones),
  SKYLOOP (aurora ribbons, floating islands); remaining props outlined; new HUD panels
  with accent lines; new select-screen layout.
- Tools: `tools/preview/lead.lua` dumps frames just before a barrel roll.

Nothing here has been run on a real emulator yet: smoke test (all six courses, all
difficulties) and the draw-log preview only.


## v0.11

- **Course 7, MOO MEADOWS** (EASY): rolling green pastures, long gentle bends and hills to crest.
  Cartoon cows with big shiny eyes and spots (two coats, plus a calf), a red barn, a windmill,
  hay rolls, white fences and sunflowers, laid out in stretches (cow pasture / orchard / farmyard,
  `Track.decorate_meadow`).  Daytime sun, drifting clouds and hot-air balloons, a patchwork-hills
  backdrop with tiny farms and cows, golden/white rumble strips.  Music is `assets/music/track07.m4a`
  (`MUSIC7`, appended after `MUSIC6`).  Rivals use the MEDIUM-level base pace.  `COURSE_COUNT` is 7;
  best-time slots still fit (`10 + difficulty*8 + course`, course 6 -> 16..40).
- **Select screen** is re-laid out for seven rows (38 px pitch, difficulty panel moved down).
- **Fly-by whoosh quieter**: `AU_WHOOSH_GAIN` (0.55) in `src/audio.lua` scales it; 1.0 is the old level.
- **Speed lines were drawn BLACK, not white, on every course.**  `local col = 0x90FFFFFF` kept a 32-bit
  colour word in a float32 variable, which rounds it to `0x91000000`.  Colours that live in variables
  must come from `rgba()`.  The streaks now take `TH_SL_COL` / `TH_SL_COLB` (cruise / boost) from the
  course: dark ink on the bright courses (as before), WHITE on NEON SPIRE, SKYLOOP and ORBIT RUN
  (`Track.load`).  The start/finish-line colours in `Road.render` had the same bug (`cAsp`) and now use `rgba()`.
- **Sheet packing**: `tools/gen_sprites.py` packs the second sheet with a skyline packer (the shelf
  packer left a 600x256 hole beside the planet and sun, and the sheet was full); `PROPS` entries can
  carry an alias (`PROP_CALF` is COW_B at a smaller world width).  Road strips for set 6 follow set 5
  (the renderer indexes them as `REGION_ROAD_0_0 + set*2 + parity`).
- The main file is now `V32Racer.lua` (the Makefile already expected that name).  Texture file names
  (`V32Racer_*.png`) and the codename in a few comments are unchanged.

## v0.12

- **Speed lines no longer run backwards.** The animation phase was `frames * rate`, so any change in speed shifted the whole pattern (easing off looked like reversing). It is now accumulated (`SL_T`).
- **Road slicing at the edges.** Neighbouring road bands now overlap by the real sideways drift plus the twist between them (`du*tan(tilt)` + half-width * tilt step) instead of a flat cap of 10 px. Measured with `tools/preview/edge2.lua`: worst case fell from ~3,400 stray pixels to ~300. Thin residual gaps may still show on the sharpest banks.
- **Track minimap** above the BANK gauge: outline integrated from the course curvature (closed and fitted automatically), you in yellow/red, rivals in their own colours. `MM_PTS` in `src/hud.lua` (28) is the draw-count knob.
- New tools: `tools/preview/edge.lua`, `edge2.lua` (pin the craft to one side of the road and dump frames for gap analysis).

## v0.12.1

- **Road gaps while boosting:** the auto quality governor drops to coarser road bands when the frame rate dips (it does so during a boost), and coarse bands gapped badly at the sides. Band overlap is now doubled; measured with `edge2.lua` (new 5th argument = quality 0..2) the worst low-quality case fell from ~690 to ~17 stray pixels.
- **MOO MEADOWS:** cows, calves, hay, sunflowers, barns and windmills scatter up to ~3 road half-widths from the road (`PROP_JS` in `src/track.lua`); fences still hug it.
- **Spinning windmills:** the sails are their own sprite (`SAILS`), drawn at the hub with a per-windmill rate (`Road.sails`). One extra draw per visible windmill.
- Minimap: bigger white-ringed player dot, dark-ringed rival dots.

## v0.12.2

- **Sprite sheet changed: delete `assets/V32Racer_sprites.png`** (or `make mrproper`) before building. The Makefile only unzips the PNG when it is missing, so a stale sheet from an earlier version shows the old windmill (sails baked in) and a blank `SAILS` region, i.e. windmills that never turn. `assets/V32Racer_sprites.png.zip` is the current sheet.
- **Minimap:** outlines are now baked per course (`src/minimap_gen.lua`, made by `tools/gen_minimap.py` from `tools/preview/dumpcurve.lua`): closed, never self-crossing, schematic. Rivals are dots in their own colours; the player is a white-ringed yellow/red dot. (The dots had come out black: a colour passed to a function as an argument loses its bits in v32lua, so every `rgba()` is now assigned to `ioports.gpu.multiply` where it is made.)
- **Road gaps:** band overlap now goes toward the near side only (the nearer band paints over it) instead of both ways, so it no longer eats the far segment's stripe colours.
- **Horizon:** the backdrop window is 820 px (was 704) so a hard roll cannot swing its end into view.
- **Title/haze band:** the haze layer's bottom edge is interpolated between segments; it used to jump back a segment every time the camera crossed a segment boundary, which flickered.
- **Audio:** whoosh gain 0.55 -> 0.34, new `AU_ENGINE_GAIN` 0.70 (player and rival engines), default music volume 0.55 -> 0.65 (a saved volume on the memory card wins; use the options screen).

## v0.12.3

- **Far end of the road:** the haze is now four thin layers (`RD_FOG_A` 60 each, at 86/68/50/34% of the draw distance, starting 24 px above the horizon), so the far road dissolves into the fog colour gradually. Also fixed a bug: the haze rect was drawn with whatever texture region was selected last (a stretched road slice or sprite), which made it striped and ~4x costlier than intended; it now always uses the solid region. Cost on course 0: 4.50 GPU screens avg, 5.87 worst (v0.12.3: 4.49 / 5.97). If the far end still looks out of place, send a screenshot of the course and spot.

## v0.12.4

- **Barrel-roll lead-in:** the road ahead now visibly corkscrews into a barrel roll before you reach it. Each far edge is rolled by its barrel angle relative to the craft's (continuous, no wrap jumps), and the angle is sampled `RD_TWK` (3) times further down the track than the edge really is, so the twist shows while the road is still big on screen. Before, the twist was damped (0.55 x sin) and only drawn at true distance, i.e. a few pixels near the horizon. Knobs: `RD_TWK` (1 = true distance) and `RD_TWIST` (scale) at the top of `src/road.lua`. New tool: `tools/preview/barrel.lua COURSE SEGMENTS_BEFORE out.txt`.

## v0.12.5

- **Windmills now live on the horizon and turn.** The roadside windmills are gone (barns take their place in the farmyard stretches; the random sequence is unchanged, so the layout is otherwise the same). The skyline strip now shows three windmill towers without sails, and `Road.draw_background` draws a spinning `SAILS` sprite on each hub (`BG_WIND_X/Y` in `src/regions_gen.lua`, made by `tools/gen_sprites.py`), each at its own rate, only when `TH_WINDMILLS == 1` (MOO MEADOWS). +3 draws per frame on that course.
- **The sprite sheet changed again:** run `make clean` (it removes `assets/*.png`) before `make`, so the fresh `assets/V32Racer_bg.png` and `V32Racer_sprites.png` are unzipped.

## v0.12.6

- **Barrel rolls, from inside:** the lead-in twist is now faded out for the ~8 segments nearest the camera (full strength from segment 24 out), so the craft always rides on level road and only the road ahead corkscrews. v0.12.4 twisted the road under the craft too, which made the car look wrong mid-roll.
- **Far end of the road:** the single haze layer is now five thinner layers (`RD_FOG_A` 58 each, at 32/46/60/74/88% of the draw distance), so the far road dissolves into the fog colour gradually instead of ending in a visible shape. +4 draws per frame. If it still looks out of place, send a screenshot of the course and spot.

## v0.13

- **Road slicing: bands are now sheared, not just overlapped.** A road band used to be a rotated rectangle, but its true shape is a slanted quad: at the road's edge or in a bend the centreline moves ~2.7 px sideways per screen row, so 4 px bands stepped 11 px or more (and the v0.12 overlap made the teeth larger). The GPU cannot shear, so the shear is baked into a third texture, `assets/v32racer_road.png` (`TEX_R`, written by `tools/gen_road.py`): each road strip is stored 64 rows deep, shifted half a texel per row (plus a quarter-scale copy shifted one texel per row for the far road). A band draws a window of `h` rows of it through a scratch region (61), so it is an exact parallelogram and still one draw; negative `scaleX` gives the other direction.
- **Near road: rumble strips and lane dashes are edge-aligned rectangles.** Where the road is wider than `RD_W2` (110/120/140 px half-width for high/medium/low quality) each straight stretch of one stripe is drawn as coarse sheared bands, then one rotated rectangle per rumble edge, a thin asphalt "shoulder" on the inner rumble line, and one rectangle per lane dash. Props, the gantry and rivals inside such a stretch are queued and drawn after it.
- Knobs in `Road.set_quality`: `RD_PITCH` 4/5/6, `RD_TAPER` 4/5/7, `RD_TAPK` 0.03/0.04/0.05, `RD_W2`, `RD_M2T` 0.25/0.30/0.35; `RD_OV` 1.25 is the overlap toward the near side.
- **Headless numbers** (quality 0; course 0 / 1 / 3): draws 199 / 200 / 196 (was 202 / 204 / 202), GPU screens avg 4.95 / 5.44 / 4.65 (was 4.93 / 5.46 / 4.86), worst 6.30 / 7.20 / 5.92 (was 6.30 / 7.45 / 6.36). **Lua work is up about 30%** (about 32-34k ops per frame against 25-26k): watch the CPU readout (Y), and try MEDIUM quality if it runs hot.
- The GPU figures above are higher than earlier notes because the cost model was under-charging the backdrop window by about 0.43 screens; old and new are both measured with the corrected model.
- **New test tools** (`tools/preview/`): `mock.lua` now models per-texture regions and integer draw positions; `raster.py` rasterises a draw log the way the GPU does and scores it against the ideal road outline (`holes`, `spill`, `rough`); `seam.lua` dumps frames with that outline; `sweep.py [--quick]` runs all courses, both road edges, three quality levels, boost on/off. Full sweep, old -> new: uncovered road pixels median 628-1518 -> 106-208, worst 6397 -> 361. `render.py`, `edge.lua` and `edge2.lua` are superseded (the log format changed).
- **Known weak spots:** on SKYLOOP's corkscrews the twisted bands still spill outside the outline and one edge can look toothed; the start/finish line can leave a thin gap beside the rumble; none of this has run on the emulator.

## v0.14

- **Barrel rolls redone as a bank that keeps going.** The corkscrew drawn on the road ahead is gone (`RD_TWIST` 0, twist code removed from `Road.render`; the v0.12.4-v0.12.6 notes above about it are history). Through a barrel section the world outside the track (sky, sun/planet, backdrop, drifters, stars, horizon) turns a full 360 degrees, driven by how far the craft is through the section, while the road and craft stay together. Part of the turn is real road bank (`BARREL_BANK` 0.80 * sin(T/2), steepest upside down), the rest turns the background; the two always sum to the turn angle. Sections are 440 segments (were 100-120): one turn takes about 5.2 s at top speed, 3.9 s boosting (was about 1.3 / 1.0 s). Laps: SKYLOOP +11%, ORBIT RUN +18%. In a roll the bank pulls at 40% and the side rails stay on.
- **Far end of the road:** the six-step cap is removed; the last `RD_FADE` (18) segments fade out by alpha (`RD_BMUL`), and high quality draws 80 segments (was 72).
- **EASY: boost-strip lead-in markers.** On EASY only, bars in the strip's colours are painted in its lane from 96 segments (about 1.1 s at top speed) before each strip, closer together near it (`Track.mark_leadin`, `TRK_PROP` flags 4-6, `Road.mark`).
- **Course select:** panel widened to x 24..615, rows 40 px apart with name and description on separate 16 px lines inside the highlight; `tools/preview/selcheck.lua` fails if a string would overflow (assumes 10x16 px glyphs). Moving the cursor no longer rebuilds the course in the same frame (that cost ~600-720k Lua ops against ~25k for a normal frame): the backdrop loads after the cursor rests `SEL_LOAD_DELAY` (24) frames.
- **Minimap:** near-white outline on a dark backing on every course, in the upper right under the top bar; `MM_CORNER = 0` in `src/hud.lua` puts it back above the BANK gauge.
- **Headless numbers** (quality 0; course 0 / 1 / 3 / 5): draws 195 / 196 / 191 / 200, GPU avg 4.94 / 5.43 / 4.63 / 4.72, worst 6.29 / 7.19 / 5.91 / 6.00, Lua ops 32.6k / 33.1k / 32.3k / 33.2k. Over a 40-second drive in traffic the worst frame on course 1 is 8.28 screens (v0.12.6: 8.49), close to the 9-screen budget.

## v0.15

- **Courses redesigned as closed layouts.** `tools/gen_courses.py` authors each course in plan view as straights and arcs, solves the free straights so the loop closes (gap under 0.09% of its size), and writes `src/courses_gen.lua` (`Track.layout_courseN`, called by the builders in `src/track.lua`; hills, banks, pads, props, themes and barrel sections are layered on as before) plus the minimap outline (`src/minimap_gen.lua`). Shapes: SUNSET COAST kidney bean, RED MESA RUN rounded triangle with a kink, NEON SPIRE city blocks with a chicane, SKYLOOP teardrop with a 160 degree hairpin, REEF RUSH carousel plus slalom tail, ORBIT RUN boot, MOO MEADOWS rounded rectangle with esses. Peak curve values are unchanged and total cornering per lap matches the old courses; laps are within -3% .. +4%. `python3 tools/gen_courses.py --write` regenerates; `texlua tools/preview/mmcheck.lua` checks closure and marker positions. **Saved best times are not comparable with earlier versions.**
- **Minimap** is the true outline (32 points, denser in bends); `Hud.mm_pos` interpolates along it. The outline search is gone.
- **Barrel rolls: roadside props turn with the outside world** (angle `roll + RD_RX`, the same as the backdrop; each prop's offset swings about its road-centre point).
- **"Mirage gap":** the haze slabs are flat bands, so on a banked road they cut across it diagonally and left a tinted strip between clean road below and above. A slab now reaches the lowest corner of the tilted edge and its alpha is scaled by `1 - RD_FOGB * |sin(bank)|` (`RD_FOGB` 1.0), so the haze weakens in banked turns. The far-end fade is now per band (it could make one translucent slab, mostly at medium/low quality).
- **Course select load is spread over about 11 frames** (`Track.load_begin` / `load_step` / `load_cancel`; `Track.load` is the synchronous wrapper). Worst frame during a load: about 270-335k Lua ops, was 600-740k; the course builder is still one step. `SEL_PREVIEW = 0` in `src/game.lua` loads only when the race starts; `SEL_LOAD_DELAY` is 18.
- **EASY markers thinned**: every 4th segment in the last 16 before a strip, every 8th out to 96 (was up to 24 marks, now 14).
- **Headless numbers** (quality 0, courses 0-6): draws 195 / 209 / 221 / 191 / 196 / 198 / 205; GPU avg 4.87 / 5.51 / 5.42 / 4.54 / 4.53 / 4.62 / 4.48; Lua ops 32.4k / 34.4k / 36.8k / 31.8k / 32.5k / 32.5k / 33.8k. 40-second drive in traffic, worst frame: RED MESA RUN 8.55 screens, NEON SPIRE 8.32, ORBIT RUN 6.03 (budget 9; v0.14 RED MESA RUN 8.28, v0.12.6 8.49).

## v0.16

- **Boost strips and EASY markers** are drawn as sheared parallelograms (`Road.pgram`, pad tiles in the road texture) whose ends follow the road's lateral direction. Before, each piece was a square-ended rectangle, and on banked or slanted road the pieces stuck out past each other as spikes (the "triangles pointing the wrong way").
- **Lane dashes near the camera:** near-road underlay on even stripes now uses dash-free tiles (rows 896-1023 of the road texture, plus a dash-free far tile at x 736-911 of each even block), so only the clean dash rectangle shows. The widening hack and `RD_DCOV` are gone. A dash split across two runs is extended to the joint.
- **Roadside props on banked road** stand at the banked outer rumble line and continue outward from there (flat road: unchanged). Before, props were placed straight sideways at centre height, so on the low side of a bank they sat on the road. `RD_OCC` (quality 0 only) also keeps a prop from being painted over road nearer than itself.
- **Props in a barrel roll** are drawn under the road (`Road.props_under`), still turning with the backdrop.
- **CPU:** draw distance back to 72 segments at quality 0 with the haze kept in place (`RD_FOGD`), far edges under 1.5 px skipped (`RD_SKIP`), lookup tables for band windows, cheaper prop and rectangle paths. Lua ops per frame, courses 0-6: 31.4k / 33.4k / 36.1k / 30.4k / 31.7k / 31.3k / 32.8k (v0.15: 32.4k / 34.4k / 36.8k / 31.8k / 32.5k / 32.5k / 33.8k; v0.12.6 was about 25k). Draws 191 / 205 / 216 / 188 / 192 / 195 / 202. 40-second drive in traffic, worst GPU frame: RED MESA RUN 8.52, NEON SPIRE 7.47, ORBIT RUN 6.02 of 9.
- **`tools/rename_rimrunner.sh`** renames the last files and references from the old project name (`-n` for a dry run). This build has it applied: `assets/V32Racer_sprites.png.zip`, `assets/V32Racer_bg.png.zip`.

## v0.17

- **Eighth course: STAR FRONT** ("EXPERT - a space battle and a spiral dive"), music `assets/music/track08.m4a` (`MUSIC8`, appended last in the sound hints). 5261 segments; a 1.5-turn descending spiral (segments ~2115-3099, curve 4.6, falls 9800 units), two sharp drops, one barrel roll, a boost strip about 85 segments before the line. The layout's bends add up to 720 degrees; `tools/gen_courses.py` now accepts 360 x turns and lets road cross itself in plan when the two levels are far apart in height; the minimap shifts the line by height so the spiral reads as a coil.
- **Space battle:** new art from `tools/gen_sprites.py` (cruiser, dreadnought, two beams, four explosion frames, wreck and mine props, shattered moon, fighters, a nebula backdrop with a distant fleet); existing regions keep their ids, positions and pixels. `Road.draw_battle` (STAR FRONT only) stages two ship duels on a 192-frame loop plus flak bursts: about 6 draws, 0.22 GPU screens, ~520 Lua ops per frame. The backdrop's texture and window are now per course (`TH_BGTEX` / `TH_BGWR`).
- **Course select** fits eight entries (rows 37 px apart). Best times: course 7 uses slots that already existed in the save layout, so old saves stay valid.
- **Speed lines:** each course has its own cruise/boost colours (pale on NEON SPIRE, SKYLOOP, REEF RUSH, ORBIT RUN, STAR FRONT; dark on SUNSET COAST, RED MESA RUN, MOO MEADOWS). While boosting they ease (`SL_BE`, ~13 frames) to about 1.75x the old boost length, pushed 80 px outward with a clear centre, and are thinner to keep the GPU level.
- **Thruster flames** are drawn after the craft, anchored at its two rear ports.
- **Sharp drops** added to courses 0, 1, 2, 3, 5 and 6 (`drop=` on a straight in `tools/gen_courses.py`); plan shapes and lap lengths unchanged.
- **Final-stretch boost strip** on every course, 60-102 segments before the line (`padf=`). Rivals do not use strips. Not changed, but relevant: rivals more than 16 segments behind the player get x1.16 speed (`DF_BEHIND`), and on courses 3-5 rivals from the third grid slot back have a base speed above the player's unboosted top speed.
- **Headless numbers** (quality 0, courses 0-7): draws 191 / 200 / 216 / 188 / 192 / 195 / 199 / 210; GPU avg 4.84 / 5.47 / 5.41 / 4.51 / 4.51 / 4.59 / 4.45 / 4.71; Lua ops 31.4k / 33.5k / 36.3k / 30.3k / 31.9k / 31.3k / 32.9k / 34.2k. 40-second drive in traffic, worst GPU frame: RED MESA RUN 8.52, STAR FRONT 5.98 of 9.

## v0.18

- Speed lines: the per-course ink colours never took effect (a packed `rgba()` word kept in a global
  came out black), so every course drew black lines.  The ink is now stored as components and packed
  at the draw.  In turbo the streaks are about 4.2x their cruise length (was 3x) and thicker.
- STAR FRONT: once the spiral has dropped a full turn, the first turn passes overhead -- a dark
  underside along the top of the screen with glowing edge strips, ribs sliding past and a few lamps
  (`Road.overpass`, about 14 draws, fades in and out over 40 segments).

## v0.19

- Turbo speed lines: long streaks were culled because their centres were off screen; the test now uses
  the inner end, and the outward push is 25 px (was 80), so the streaks are visibly long.
- Rivals on EASY and MEDIUM: top speed capped at 0.95x/0.99x of your unboosted top speed (the
  fastest grid slots were 1.0-1.08x); MEDIUM catch-up is x1.08 (was x1.16) and starts 25 segments
  behind (was 16).

## v0.20

- Turbo speed lines: inner ends pulled in 80 px toward the vanishing point and the length boost raised
  to about 7x cruise (up to 8.5x in the first moments after a pad).
- STAR FRONT: every other pair of fighters now flies the other way (mirrored), so the battle has
  traffic in both directions.

## v0.21

- Haze band: the four horizon haze layers now start a few pixels lower one after another (a soft
  fade-in instead of one hard edge across tall buildings), and during barrel rolls the band is laid
  on the sky's roll and pivot, so it turns with the world.
- Language: English / Spanish / French (`src/lang.lua`, `T(id)`), saved in slot 6.  Course names stay
  untranslated.  Accents are Windows-1252 bytes (`\xHH`); if one renders badly, strip it from lang.lua.
- Title screen menu: PLAY, LANGUAGE, DIFFICULTY, SETTINGS (the pause settings panel; B or START
  leaves it).  The select screen's difficulty control is gone; the title bar shows the difficulty.
  COURSE_BLURB (track.lua) and DIFF_NAME (rivals.lua) are now unused - the text lives in lang.lua.
- MOO MEADOWS: a cow stands in the road now and then (first no earlier than 0.30 of a lap, never on
  or near boost pads or barrel rolls).  Hitting it stops you dead; it then slides sideways off the
  road.  Rivals steer around it.  Logic in rivals.lua (`Rivals.cow_update`), drawn in `Road.objects`.

## v0.22

- Title menu: START now confirms the highlighted row like A (it used to jump to course select from
  any row, which made SETTINGS look broken).
- Course select: the difficulty name and pips are gone from the title bar.

## v0.23

- MOO MEADOWS is fenced along both sides (a panel every 3rd segment), with scenery between the panels.
  Four cow crossings per lap (near 21/44/67/90% of the lap, on a gentle straight) leave three panels
  out on each side.
- Cows now use those crossings: about two in three have one, which appears beyond the fence on one side
  ~2 s before you arrive and plods across the road (`COW_WALK`).  Hit it and you stop dead, as before;
  it then slides on away from you.  Cost: ~240 draws average on this course (was ~195), worst GPU 6.1.

## v0.24

- MOO MEADOWS: yellow diamond "cow crossing" warning signs (new sprite COWSIGN, PROP_COWSIGN) on both
  sides, two before each crossing (about 26 and 11 segments ahead of the gap).  The sprite sheet was
  regenerated (`python3 tools/gen_sprites.py`); region ids are unchanged apart from the appended one.

## v0.25

- MOO MEADOWS fences: two white rails (top at post height, one half way down; HIGH quality only has the
  lower one) run just off the edge of the road on both sides (`Road.fenceline`, one thin rotated
  rectangle per rail and side per road stretch, so it follows banks, bends and hills), with a thin
  vertical post every 6th segment under them (`Road.fence_post`).  The four cow crossings leave a gap in
  both (`TRK_FNC`, and two posts per side).  On MEDIUM/LOW quality the rails are skipped on stretches
  under 40 px half-width.
- No more random fences out in the fields: scenery is cows, calves, barns, hay bales and sunflowers.
  The old billboard FENCE sprite is no longer used.
- Cost on MOO MEADOWS (HIGH): ~310 draws average (was ~240), Lua ops ~44k (was ~38k), worst GPU 5.9 of 9.
  The limit that matters is the CPU (Lua ops), not the GPU.
- v0.25b: the two rails are further apart (top at 0.19, lower at 0.07 of the half-width) and every other
  roadside object on MOO MEADOWS stands 0.5 half-widths further back, clear of the fence
  (`PROP_OFF` is now reset on every course load).

## v0.26

- Course select now lists the courses by stated difficulty, SUNSET COAST first: SUNSET COAST, MOO MEADOWS
  (EASY), RED MESA RUN, REEF RUSH (MEDIUM), NEON SPIRE, ORBIT RUN (HARD), SKYLOOP, STAR FRONT (EXPERT).
  Course ids, saves and music are unchanged (`SEL_ORDER` / `SEL_ROW` in game.lua map rows to courses).
- Settings (title and pause): RESET RECORDS wipes every best time on all four difficulties; press A
  once to be asked, again to clear (moving off the row cancels).  QUIT TO MENU moved down a row.
- v0.26b: fix - the fence strips (`TRK_FNC`) were never cleared when another course loaded, so after MOO
  MEADOWS every course showed rails; they are now cleared on every load.

## v0.27

- NEON SPIRE: the white / red shoulder is now a double neon shoulder: cyan inside next to the road, fuchsia outside with a small dark gap between (a
  shade darker on alternate stripes so the speed still reads).  Baked into road set 2 by
  `tools/gen_road.py` (`ROAD_RUM[2]`, `ROAD_RUM2`; new outer-rumble swatch at x1008, TEX_R regions 68/69),
  and drawn as two strips in the near road (`Road.m2_flush`, `TH_ROADSET == 2`).  The road texture
  (assets/v32racer_road.png.zip) was regenerated.  (tools/gen_sprites.py's own copy of the road colour
  tables is only used for the unused REGION_ROAD sprites and was left alone.)

  v0.27b: order flipped (cyan inner).  The gap is baked into the tile rumble and the near road draws
  fuchsia, then a dark `REGION_SOLID` strip, then cyan in `Road.m2_flush` (+~10 draws on NEON SPIRE).

## v0.28

- NEON SPIRE: seven zebra crossings (3 segments long, `Track.crosswalks`, `TRK_XWK`) on the gentle straights,
  clear of boost pads and their EASY lead-in marks.  `Road.crosswalk` draws seven pale bars along the road
  as `Road.pgram` strips (so they follow bends / banks / hills), called per stretch next to the fence / pad
  code and forcing a `Road.m2_flush` first so they sit over the near-road rectangles.
- NEON SPIRE: a single dashed centre line instead of the two lane dividers (road set 2 only; still three
  lanes for the boost pads).  Baked in `tools/gen_road.py` (set 2 dashes) and `Road.m2_flush` (one centre
  `Road.arect` instead of two).  The road texture was regenerated.

## v0.28b

- The sun / planet / broken moon (`TH_SUN_*`) no longer stays fixed on screen: `Road.draw_background` now
  slides it with the turns (`RD_SCROLL`, a third of the backdrop's speed, wrapping at 1100 px like the
  drifters), so it comes round again after a curve or spiral.  Applies to every course with a sun.

## v0.29

- Track select: the course name is cyan, the difficulty word is colour-coded (EASY green, MEDIUM yellow,
  HARD orange, EXPERT red), the description is lavender, the BEST label dim and the record time pale gold.
  The blurbs in `src/lang.lua` no longer start with the difficulty word; `Game.draw_select` draws
  `T(S_DIFF + SEL_DIFF[course])` in its colour and the blurb after it (text is tinted through
  `ioports.gpu.multiply`, which `print()` leaves alone).
- The CPU / GPU readout is off by default (`GM_DEBUG = 0`); Y still toggles it.
- Logo: the streak lines are now 14 interleaved cyan / fuchsia lines (semi-transparent) running behind the whole
  logo and ending in points at both ends; the white line behind the letters is gone.  The LOGO sprite
  is now 640 px wide (was 560) so the lines reach the screen edges.  `tools/gen_sprites.py`:
  `LOGO_STREAKS` ("bold" default, "faint" = the old look, "off"); the sprites were regenerated.

## v0.30 (experiment)

- Boost roadside blur, modelled on witchem_up's translucent-clear streaks.  Button 7 cycles `GM_BLUR`
  (toast shows the mode): 0 off, 1 TRAIL (the clear colour's alpha drops to 105 at full boost, so the ground
  keeps the previous frame and the props smear outward), 2 GHOST (props drawn at alpha ~145), 3 both, 4 STRONG
  (clear alpha 50, props alpha ~105).  Both follow the speed-line envelope `SL_BE`; `RD_CA` / `RD_PAL` in
  `Game.draw_world` / `Road.render` / `Road.props`.  The sky and road are opaque so only the roadside trails.
- tools/preview: mock.lua logs the clear alpha; raster.py takes a previous frame (`render(..., prev=)`) so a
  sequence of frames can be chained to preview the trails (see how /tmp/w/bl.lua / bl.py were used).

- v0.30b: STRONG is the default (`GM_BLUR = 4`; button 7 still cycles).  The effect is strictly boost-only: `be` is
  forced to 0 outside GS_RACE / when not boosting, `SL_BE` is reset at the start of every race (it used to carry
  over into the next course), and with no blur the original opaque clear / `0xFFFFFFFF` prop multiply run
  unchanged.

## v0.31

- BOOST BLUR is now a setting (row 5 of the settings / pause panel, between BANK DIRECTION and RESET RECORDS): OFF / LOW (trail) / MEDIUM (trail + ghosted props) / STRONG, default STRONG, saved on the memory card (slot 7, level + 1; `MC_BLUR`).  Button 7 no longer cycles modes.  RESET RECORDS is now row 6 and QUIT row 7; the panel rows are 26 px apart to fit.  New strings S_BLUR / S_BL_*.
- CPU / GPU readout (still off by default, Y toggles): the numbers now sit against their neighbours (`64%`, `4.8/9 Q1`) instead of in fixed columns.
