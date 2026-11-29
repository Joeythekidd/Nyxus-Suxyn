#!/bin/sh
# discfit.sh <tree>: recompute SetIcons.DISC_FIT (round 4) from the tree's own SetDiscArt.js / SetIcons.js / NyxIcons.js.
# Needs node, python3 (numpy, PIL) and rsvg-convert. Prints two JS lines on stdout (var DISC_FIT = ...; and, round 5,
# var DISC_SLASH = ...;), one FIT line per drawing on stderr;
# paste both lines between the DISC_FIT BEGIN / END markers of SetIcons.js (in place of the two there).
d="$(cd "$(dirname "$0")" && pwd)"; t="${1:-.}"
node "$d/discfit-gen.js" "$t" > "$d/.discfit-gen.json" && python3 "$d/discfit.py" "$t/SetDiscArt.js" "$d/.discfit-gen.json"
