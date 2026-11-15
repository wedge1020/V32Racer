# V32Racer -- build with `make` (or `make debug`).
#
# The work is done by the Make.sh that v32lua writes when it compiles the
# game:  it  converts  the  textures and  sounds,  assembles,  packs  the
# cartridge, and  (when v32opt  is installed)  builds the  optimized one,
# bin/V32RacerOpt.v32.  This Makefile  only prepares  the assets  Make.sh
# expects, runs  it, and  tidies up.  (The generated  script and  the XML
# files are rewritten on every compile; `make clean` removes them.)
#
#   make            build bin/V32Racer.v32 and bin/V32RacerOpt.v32
#   make debug      the same with -g: source line and variable maps for v32sim
#   make stats      compile and show what each optimizer pass did (v32opt -v)
#   make clean      remove the build products
#   make mrproper   clean, plus the PNG/WAV files unzipped from assets/*.zip
#
# Tools:  v32lua,  v32opt  (optional),   v32as  or  the  stock  assemble,
# png2vircon,   wav2vircon,   packrom,   and   ffmpeg   for   the   music
# (assets/music/*.m4a).
#
DEMO          = V32Racer
LUA_COMPILER  = v32lua
V32OPT        = v32opt
FFMPEG        = ffmpeg

# v32as assembles the same VBIN as the stock `assemble` (byte for byte on
# this game),  about eight times faster,  and with -g it  also writes the
# variable map (.vars)  from the compiler's ;@var  records. The generated
# Make.sh says  `assemble`, so  a one-line  stand-in in  obj/tools/ calls
# v32as instead (only while Make.sh runs).  Use the stock tool with `make
# ASSEMBLER=assemble`.
#
ASSEMBLER    ?= $(if $(shell command -v v32as 2>/dev/null),v32as,assemble)

# This  variable is empty  by default,  but is set  to -g during  a debug
# build
#
DEBUG_FLAGS   =

SOURCES       = $(DEMO).lua $(wildcard src/*.lua)

# The  textures and sounds  the game names  in its --#texture  / --#sound
# hints (paths without spaces)
#
HINT_PATHS   := $(shell sed -n -E 's/^--\#(texture|sound)[[:space:]]+[A-Za-z_0-9]+[[:space:]]+"([^"]*)".*/\2/p' $(DEMO).lua)
TEXTURE_PNGS := $(filter %.png,$(HINT_PATHS))
SOUND_WAVS   := $(filter %.wav,$(HINT_PATHS))

# --- Phony Targets ---
.PHONY: all debug build assets stats clean mrproper

all: build

debug: DEBUG_FLAGS = -g
debug: build

# --- Assets ---
#
# A texture or  sound that is not on disk is made  from what is stored in
# assets/:
#
#   X.png.zip / X.wav.zip   unzipped (kept until `make mrproper`)
#   a music file            assets/X.m4a gives assets/X.wav.   The WAV is
#                           44100Hz 16-bit stereo, what wav2vircon takes,
#                           and is deleted again after the build.
#
assets:
	@mkdir -p obj
	@: > obj/.transient-assets
	@for png in $(TEXTURE_PNGS); do \
	    [ -f "$$png" ] && continue; \
	    if [ -f "$$png.zip" ]; then \
	        unzip -o -j "$$png.zip" -d "$$(dirname "$$png")" > /dev/null && echo "Extracted $$png"; \
	    else \
	        echo "note: $$png (and $$png.zip) not found"; \
	    fi; \
	done
	@for wav in $(SOUND_WAVS); do \
	    [ -f "$$wav" ] && continue; \
	    if [ -f "$$wav.zip" ]; then \
	        unzip -o -j "$$wav.zip" -d "$$(dirname "$$wav")" > /dev/null && echo "Extracted $$wav"; \
	        continue; \
	    fi; \
	    base=$$(basename "$$wav" .wav); src=; \
	    for m in "$$(dirname "$$wav")"/*.m4a; do \
	        [ -f "$$m" ] || continue; \
	        [ "$$(basename "$$m" .m4a | tr 'A-Z' 'a-z' | tr -d ' ')" = "$$base" ] && { src="$$m"; break; }; \
	    done; \
	    if [ -z "$$src" ]; then \
	        echo "note: $$wav (no .wav.zip or matching .m4a) not found"; \
	    elif ! command -v $(FFMPEG) > /dev/null 2>&1; then \
	        echo "ERROR: $(FFMPEG) is needed to convert $$src"; exit 1; \
	    else \
	        $(FFMPEG) -nostdin -loglevel error -y -i "$$src" -ar 44100 -ac 2 -c:a pcm_s16le "$$wav" || exit 1; \
	        echo "$$wav" >> obj/.transient-assets; \
	        echo "Converted $$src -> $$wav (removed after the build)"; \
	    fi; \
	done

# --- Build ---
#
# v32lua compiles the game and writes Make.sh with the options given here
# (-g);  Make.sh  then  does  the  rest,  and  compiles  once  more  with
# --no-build-scripts.
#
build: assets
	@mkdir -p bin obj
	@rm -rf obj/tools bin/$(DEMO).v32 bin/$(DEMO)Opt.v32
ifneq ($(ASSEMBLER),assemble)
	@command -v $(ASSEMBLER) > /dev/null 2>&1 || { echo "ERROR: $(ASSEMBLER) not found (make ASSEMBLER=assemble uses the stock one)"; exit 1; }
	@mkdir -p obj/tools
	@printf '#!/bin/sh\nexec $(ASSEMBLER) "$$@"\n' > obj/tools/assemble
	@chmod +x obj/tools/assemble
endif
	$(LUA_COMPILER) $(DEBUG_FLAGS) -o obj/$(DEMO).asm $(DEMO).lua
	@PATH="$(CURDIR)/obj/tools:$$PATH"; export PATH; ./Make.sh; rc=$$?; \
	while IFS= read -r f; do rm -f "$$f"; done < obj/.transient-assets; : > obj/.transient-assets; \
	[ $$rc -eq 0 ] || exit $$rc; \
	if command -v $(V32OPT) > /dev/null 2>&1 && [ ! -f bin/$(DEMO)Opt.v32 ]; then \
	    echo "warning: bin/$(DEMO)Opt.v32 was not built (see the messages above)"; \
	fi

# What the  optimizer did: compile, then  run it by itself  with the pass
# statistics
#
stats:
	@mkdir -p obj
	$(LUA_COMPILER) --no-build-scripts -o obj/$(DEMO).asm $(DEMO).lua
	$(V32OPT) -L lua -O3 -v -o obj/$(DEMO)Opt.asm obj/$(DEMO).asm

# --- Clean Up ---
clean:
	@if [ -f obj/.transient-assets ]; then while IFS= read -r f; do rm -f "$$f"; done < obj/.transient-assets; fi
	rm -rf bin obj Make.* *.xml assets/*.vtex assets/*.vsnd assets/*.wav assets/*.png
	rm -f ../V32Racer-project.zip *.zip *.patch

# Remove everything clean does, plus the assets unzipped from assets/*.zip
mrproper: clean
	rm -f assets/*.png assets/*.wav

archive: clean
	@zip -r ../V32Racer-project.zip *
