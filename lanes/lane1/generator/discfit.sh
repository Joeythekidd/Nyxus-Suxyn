#!/bin/sh
# discfit.sh <tree>: recompute SetIcons.DISC_FIT (round 4) from the tree's own SetDiscArt.js / SetIcons.js / NyxIcons.js.
# Needs node, python3 (numpy, PIL) and rsvg-convert. Prints the table (JSON) on stdout, one FIT line per drawing on stderr;
# paste the table between the DISC_FIT BEGIN / END markers of SetIcons.js.
d="$(cd "$(dirname "$0")" && pwd)"; t="${1:-.}"
node "$d/discfit-gen.js" "$t" > "$d/.discfit-gen.json" && python3 "$d/discfit.py" "$t/SetDiscArt.js" "$d/.discfit-gen.json"
