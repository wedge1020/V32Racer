#!/usr/bin/env bash
# rename_rimrunner.sh -- retire the old "rimrunner" name in favour of "V32Racer".
#
#   tools/rename_rimrunner.sh          do it
#   tools/rename_rimrunner.sh -n       dry run: only print what would change
#
# Run from anywhere inside the project.  It does three things:
#   1. renames every file or directory whose NAME contains rimrunner
#      (`git mv` for tracked files so history follows, plain `mv` otherwise);
#   2. repacks any .zip whose MEMBER names contain rimrunner (the Makefile
#      unzips assets/NAME.png.zip and expects NAME.png inside);
#   3. rewrites the text of every non-binary file that mentions rimrunner.
# Case is preserved in spirit: rimrunner/Rimrunner/RimRunner -> V32Racer,
# RIMRUNNER -> V32RACER.  Build outputs (obj/, bin/, *.v32, *.vtex, *.vsnd,
# *.vbin, *.asm, *.xml) and .git are left alone: run `make clean` first, or
# after, so they are regenerated under the new names.
# Works with the stock macOS tools (bash 3.2, perl, zip, unzip).

set -eu

DRY=0
[ "${1:-}" = "-n" ] && DRY=1

# -- go to the project root ---------------------------------------------------
if git rev-parse --show-toplevel >/dev/null 2>&1; then
    cd "$(git rev-parse --show-toplevel)"
    IN_GIT=1
else
    cd "$(dirname "$0")/.."
    IN_GIT=0
fi
SELF="./tools/rename_rimrunner.sh"

newname() {    # newname STRING -> STRING with the old name replaced
    printf '%s' "$1" | perl -pe 's/RIMRUNNER/V32RACER/g; s/rimrunner/V32Racer/gi'
}

say() { printf '%s\n' "$*"; }

move() {       # move OLD NEW
    if [ "$DRY" = 1 ]; then say "rename  $1 -> $2"; return; fi
    if [ "$IN_GIT" = 1 ] && git ls-files --error-unmatch -- "$1" >/dev/null 2>&1; then
        git mv -- "$1" "$2"
    else
        mv -- "$1" "$2"
    fi
    say "renamed $1 -> $2"
}

# Everything we never touch.
PRUNE='-path ./.git -o -path ./obj -o -path ./bin'
SKIPEXT='\.(v32|vtex|vsnd|vbin|asm|xml|o)$'

# -- 1. rename files and directories (deepest first, so parents move last) ----
find . \( $PRUNE \) -prune -o -iname '*rimrunner*' -print | grep -Ev "$SKIPEXT" |
    awk '{ print length($0) "\t" $0 }' | sort -rn | cut -f2- |
while IFS= read -r old; do
    [ "$old" = "$SELF" ] && continue
    dir=$(dirname "$old"); base=$(basename "$old")
    new="$dir/$(newname "$base")"
    [ "$old" = "$new" ] && continue
    if [ -e "$new" ]; then say "SKIP    $old: $new already exists" >&2; continue; fi
    move "$old" "$new"
done

# -- 2. repack zips whose members carry the old name --------------------------
find . \( $PRUNE \) -prune -o -type f -name '*.zip' -print |
while IFS= read -r z; do
    unzip -Z1 "$z" 2>/dev/null | grep -qi rimrunner || continue
    if [ "$DRY" = 1 ]; then say "repack  $z (members: $(unzip -Z1 "$z" | tr '\n' ' '))"; continue; fi
    tmp=$(mktemp -d)
    unzip -q "$z" -d "$tmp"
    # rename members, deepest first
    (cd "$tmp" && find . -iname '*rimrunner*' | awk '{ print length($0) "\t" $0 }' | sort -rn | cut -f2- |
        while IFS= read -r m; do
            mv -- "$m" "$(dirname "$m")/$(newname "$(basename "$m")")"
        done)
    abs="$(cd "$(dirname "$z")" && pwd)/$(basename "$z")"
    rm -f "$abs"
    (cd "$tmp" && zip -q -r -X "$abs" .)
    rm -rf "$tmp"
    say "repacked $z"
done

# -- 3. rewrite references inside text files ----------------------------------
find . \( $PRUNE \) -prune -o -type f -print | grep -Ev "$SKIPEXT" |
while IFS= read -r f; do
    [ "$f" = "$SELF" ] && continue
    # -I: skip binaries; -i: any case
    grep -Iqi rimrunner "$f" 2>/dev/null || continue
    if [ "$DRY" = 1 ]; then
        say "edit    $f ($(grep -Iic rimrunner "$f") lines)"
    else
        perl -pi -e 's/RIMRUNNER/V32RACER/g; s/rimrunner/V32Racer/gi' "$f"
        say "edited  $f"
    fi
done

# -- report --------------------------------------------------------------------
if [ "$DRY" = 1 ]; then
    say "(dry run: nothing changed)"
else
    left=$( { find . \( $PRUNE \) -prune -o -iname '*rimrunner*' -print | grep -v "^$SELF\$" | grep -Ev "$SKIPEXT" || true; } | wc -l | tr -d ' ')
    refs=$( { grep -rIli rimrunner . --exclude-dir=.git --exclude-dir=obj --exclude-dir=bin 2>/dev/null | grep -v "^$SELF\$" | grep -Ev "$SKIPEXT" || true; } | wc -l | tr -d ' ')
    say "done: $left names and $refs files still mention the old name."
    say "next: make clean && make   (then review with: git status; git diff)"
fi
