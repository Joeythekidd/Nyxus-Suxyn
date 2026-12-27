#!/usr/bin/env bash
# mail-default-switch.sh status|apply|undo [--dry-run]   (Q-039a2, owner decision #35)
# Makes Nyxus Mail the app for email links (mailto:) and saved messages (.eml), and puts the previous choice back.
#   status   what each type opens now, and what was saved before a switch
#   apply    saves the current handler of each type (first apply only), then sets nyxus-mail.desktop
#   undo     sets each type back to the saved handler (a type that had none gets its nyxus-mail line taken out)
# Only the user's own ~/.config/mimeapps.list changes (xdg-mime); no sudo. Thunderbird itself is never touched.
# The same switch is in Settings ▸ Apps & defaults ▸ Email (settings-io.py role "mail", same three types).
set -u
TYPES=(x-scheme-handler/mailto message/rfc822 application/x-extension-eml)
APP=nyxus-mail.desktop
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/nyxus/mail"
SAVED="$STATE/default-before.txt"
MIMEAPPS="${XDG_CONFIG_HOME:-$HOME/.config}/mimeapps.list"
DRY=0; [ "${2:-}" = "--dry-run" ] && DRY=1
command -v xdg-mime >/dev/null || { echo "xdg-mime is not installed (xdg-utils)." >&2; exit 2; }
run() { if [ "$DRY" = 1 ]; then echo "would run: $*"; else "$@"; fi; }
# the user's own choice as written in mimeapps.list (exactly what undo must put back), else what xdg-mime reports
listed() { [ -f "$MIMEAPPS" ] && awk -F= -v t="$1" '/^\[/ {d = ($0 == "[Default Applications]")} d && $1 == t {sub(/;.*/, "", $2); print $2; exit}' "$MIMEAPPS"; }
now() { local v; v="$(listed "$1")"; [ -n "$v" ] && { echo "$v"; return; }; xdg-mime query default "$1"; }
saved() { [ -f "$SAVED" ] && awk -F'\t' -v t="$1" '$1==t {print $2; f=1} END {exit !f}' "$SAVED"; }

case "${1:-status}" in
  status)
    for t in "${TYPES[@]}"; do
      printf '%-30s now: %-40s' "$t" "$(now "$t")"
      if s="$(saved "$t")"; then printf ' before the switch: %s' "${s:-(none)}"; fi
      echo
    done ;;
  apply)
    if [ ! -f "$SAVED" ]; then
      run mkdir -p "$STATE"
      if [ "$DRY" = 1 ]; then for t in "${TYPES[@]}"; do echo "would save: $t -> $(listed "$t")"; done
      else for t in "${TYPES[@]}"; do printf '%s\t%s\n' "$t" "$(listed "$t")"; done > "$SAVED"; fi
    else
      echo "(the choice from before the first switch is already saved in $SAVED)"
    fi
    for t in "${TYPES[@]}"; do run xdg-mime default "$APP" "$t"; done
    [ "$DRY" = 1 ] || "$0" status ;;
  undo)
    [ -f "$SAVED" ] || { echo "Nothing saved: Mail was never made the default with this script." >&2; exit 1; }
    for t in "${TYPES[@]}"; do
      s="$(saved "$t")" || continue
      if [ -n "$s" ]; then run xdg-mime default "$s" "$t"
      elif [ -f "$MIMEAPPS" ]; then
        # there was no choice before: take only our own line out (a copy of the file is kept next to it)
        if [ "$DRY" = 1 ]; then echo "would remove '$t=$APP' from $MIMEAPPS"
        else cp -p "$MIMEAPPS" "$MIMEAPPS.before-mail-undo"; sed -i "\\|^${t}=${APP}\$|d" "$MIMEAPPS"; fi
      fi
    done
    if [ "$DRY" = 0 ]; then mv "$SAVED" "$SAVED.undone-$(date +%Y%m%d-%H%M%S)"; "$0" status; fi ;;
  *) echo "usage: $0 status|apply|undo [--dry-run]" >&2; exit 2 ;;
esac
