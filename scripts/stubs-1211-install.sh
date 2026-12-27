#!/usr/bin/env bash
# stubs-1211-install.sh {install|undo|status} [--root]
#
# Puts the 12-11 stub fixes into the LIVE copies, from this repo. The head runs it (nothing here runs by itself).
# Never deletes: every file it replaces or renames is copied/renamed into the backup dir first, and `undo`
# puts it back. `--root` also installs the two /usr/local/bin copies the Super+Alt+F/G binds call (needs
# `sudo -n`; without --root those two commands are printed instead).
#
#   m-2   nyxus-focusmode / nyxus-gamemode      -> ~/.local/bin (+ /usr/local/bin with --root)
#   m-1   nyxus-notify-activate                 -> ~/.local/bin
#         ~/.local/share/dbus-1/services/org.knopwob.dunst.service (the /bin/false blocker) is OVERWRITTEN in
#         place (original backed up first) by the waiting activator under the SAME file name, so it still
#         overrides the packaged dunst activator exactly (dunst can never be D-Bus-activated) and keeps
#         Name=org.freedesktop.Notifications. Takes effect at the next login (the running bus keeps its table).
#   Safe to run twice: the first install records the original of every file (or that there was none); a second
#   install never re-backs-up our own copies, so `install; install; undo` leaves the machine as it was.
#   m-11  ghostty/nyxus-ghostty-theme           -> ~/.config/ghostty/ (+ writes nyxus-look.conf once)
#
# The shell side of m-2/m-3/m-4/m-11/m-43 ships with the quickshell tree (aw/stubs-1211), not here.
set -u
VERB="${1:-status}"; ROOT=0; [ "${2:-}" = "--root" ] && ROOT=1
SRC="$(cd "$(dirname "$0")/.." && pwd)"
BK="${HOME}/.local/share/nyxus/backup/stubs-1211"
LB="${HOME}/.local/bin"
SVC="${HOME}/.local/share/dbus-1/services"
GH="${HOME}/.config/ghostty"
say() { printf '%s\n' "$*"; }

backup() {   # $1 = file; records its ORIGINAL once: a copy, or a `.had-none` flag when it did not exist.
  mkdir -p "${BK}"
  local b
  b="${BK}/$(echo "$1" | tr '/' '_')"
  [ -e "${b}" ] || [ -e "${b}.had-none" ] && return 0   # already recorded by the first install: never record our own copy
  if [ -e "$1" ]; then cp -p "$1" "${b}"; else : > "${b}.had-none"; fi
}
put() {      # $1 = source, $2 = destination (mode kept)
  backup "$2"; mkdir -p "$(dirname "$2")"; install -m "$(stat -c %a "$1")" "$1" "$2"; say "installed $2"
}
restore() {  # $1 = destination; puts the backup back, or removes our copy when there was none
  local b
  b="${BK}/$(echo "$1" | tr '/' '_')"
  if [ -e "${b}" ]; then cp -p "${b}" "$1"; say "restored $1"
  elif [ -e "${b}.had-none" ] && [ -e "$1" ]; then mv "$1" "$1.removed-by-undo-stubs-1211"; say "moved aside $1 (there was none before)"; fi
}

case "${VERB}" in
  install)
    put "${SRC}/bin/nyxus-focusmode" "${LB}/nyxus-focusmode"
    put "${SRC}/bin/nyxus-gamemode"  "${LB}/nyxus-gamemode"
    put "${SRC}/bin/nyxus-notify-activate" "${LB}/nyxus-notify-activate"
    put "${SRC}/ghostty/nyxus-ghostty-theme" "${GH}/nyxus-ghostty-theme"
    backup "${GH}/nyxus-look.conf"
    python3 "${GH}/nyxus-ghostty-theme" ice && say "wrote ${GH}/nyxus-look.conf"
    # m-1: the waiting activator goes under the OLD blocker's file name (exact override of the packaged dunst one)
    mkdir -p "${SVC}" "${BK}"
    backup "${SVC}/org.knopwob.dunst.service"
    cat > "${SVC}/org.knopwob.dunst.service" <<SV
# NYXUS: Quickshell is the notification daemon (m-1, 12-11). This file keeps the name of the old /bin/false
# blocker so it still overrides the packaged dunst activator exactly: dunst can never be D-Bus-activated.
# Instead of failing, the activator keeps a notification that arrives before the shell owns the name QUEUED on
# the bus (it waits for the shell). It never starts dunst/mako/swaync. Undo: scripts/stubs-1211-install.sh undo
[D-BUS Service]
Name=org.freedesktop.Notifications
Exec=${LB}/nyxus-notify-activate
SV
    say "wrote ${SVC}/org.knopwob.dunst.service"
    # root copies: the Hyprland binds call /usr/local/bin/nyxus-{focus,game}mode
    if [ "${ROOT}" = 1 ]; then
      for f in nyxus-focusmode nyxus-gamemode; do
        [ -e "/usr/local/bin/${f}" ] && [ ! -e "${BK}/usr-local-bin-${f}" ] && sudo -n cp -p "/usr/local/bin/${f}" "${BK}/usr-local-bin-${f}"
        sudo -n install -m 755 -o root -g root "${SRC}/bin/${f}" "/usr/local/bin/${f}" && say "installed /usr/local/bin/${f}"
      done
    else
      say "NOT DONE (needs root): sudo install -m 755 ${SRC}/bin/nyxus-focusmode ${SRC}/bin/nyxus-gamemode /usr/local/bin/   (or re-run: $0 install --root)"
    fi
    ;;
  undo)
    restore "${LB}/nyxus-focusmode"; restore "${LB}/nyxus-gamemode"
    restore "${LB}/nyxus-notify-activate"; restore "${GH}/nyxus-ghostty-theme"
    restore "${GH}/nyxus-look.conf"
    restore "${SVC}/org.knopwob.dunst.service"
    if [ "${ROOT}" = 1 ]; then
      for f in nyxus-focusmode nyxus-gamemode; do
        [ -e "${BK}/usr-local-bin-${f}" ] && sudo -n install -m 755 -o root -g root "${BK}/usr-local-bin-${f}" "/usr/local/bin/${f}" && say "restored /usr/local/bin/${f}"
      done
    fi
    ;;
  status)
    for f in "${LB}/nyxus-focusmode" "${LB}/nyxus-gamemode" "${LB}/nyxus-notify-activate" "${GH}/nyxus-ghostty-theme" "${SVC}/org.knopwob.dunst.service"; do
      [ -e "$f" ] && say "present  $f" || say "missing  $f"
    done
    ;;
  *) say "usage: $0 {install|undo|status} [--root]"; exit 2 ;;
esac
