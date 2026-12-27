#!/usr/bin/env bash
# gtk-picture-path.sh GTK.CSS… : name the one picture gtk-4.0/gtk.css takes from the desktop's folder where a new
# account has it (T-0159).
#
# The source says ../quickshell/…, which is ~/.config/quickshell: right for an account with its own copy of the
# desktop, and missing in every account made from the 2.0 image. Four folders up is / from /home/NAME/.config/gtk-4.0
# and from the skeleton alike, so scripts/check-gtk-css.py still finds out whether the picture is there.
#
# Run by build-iso.sh on the image's skeleton and by packaging/nyxus-desktop-defaults on its own. Both have to put the
# very same bytes there: a file that differs is "edited by an admin" to pacman, and no later version would reach it.
set -euo pipefail
sed -i 's|url("\.\./quickshell/|url("../../../../usr/share/nyxus/quickshell/|' -- "$@"
