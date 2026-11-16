#!/usr/bin/env python3
"""gen_minimap.py -- SUPERSEDED.  The minimap outlines (src/minimap_gen.lua) are now written by
tools/gen_courses.py from the designed course layouts themselves (the true shape, no closed-loop
search).  This wrapper just runs it:

    python3 tools/gen_minimap.py [--write]      ==  python3 tools/gen_courses.py [--write]
"""
import os, sys, subprocess
here = os.path.dirname(os.path.abspath(__file__))
sys.exit(subprocess.call([sys.executable, os.path.join(here, "gen_courses.py")] + sys.argv[1:]))
