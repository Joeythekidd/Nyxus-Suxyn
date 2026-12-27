#!/usr/bin/env bash
# undo-m21-look.sh - restore what install-m21-look.sh replaced. RUN AS ROOT BY THE HEAD. Nothing is deleted:
# files that did not exist before are moved into the backup folder. The look file goes back to its old owner/mode.
set -euo pipefail
R="${NYXUS_M21_ROOT:-}"
[ -n "$R" ] || [ "$(id -u)" -eq 0 ] || { echo "run as root (the head runs this)" >&2; exit 1; }
BK="$R/var/lib/nyxus/m21-backup"
[ -e "$BK/APPLIED" ] || [ -e "$BK/STARTED" ] || { echo "m-21 is not applied." >&2; exit 1; }   # STARTED = a partial run
mkdir -p "$BK/archived"
[ -n "$R" ] || systemctl disable --now nyxus-look.socket 2>/dev/null || true
while read -r verb path; do
  case "$verb" in
    replaced) cp -a "$BK/files$path" "$path"; echo "restored $path" ;;
    created)  [ -e "$path" ] && { mkdir -p "$BK/archived$(dirname "$path")"; mv "$path" "$BK/archived$path"; echo "archived $path"; } ;;
  esac
done <"$BK/manifest"
LOOK="$R/var/lib/nyxus/look"
if grep -qxF 'look absent' "$BK/manifest"; then
  # there was no look file before the install: put the one we made aside (byte-identical to before)
  if [ -e "$LOOK" ] || [ -L "$LOOK" ]; then mkdir -p "$BK/archived$(dirname "$LOOK")"; mv "$LOOK" "$BK/archived$LOOK"; echo "archived $LOOK"; fi
else
  read -r _ og om < <(grep '^look ' "$BK/manifest" | head -1) || true
  if [ -n "${om:-}" ]; then
    chmod "$om" "$LOOK"; [ -n "$R" ] || chown "$og" "$LOOK"   # back to the recorded owner:group and mode
  fi
fi
[ -n "$R" ] || systemctl daemon-reload
ts="$(date +%s)"
[ ! -e "$BK/APPLIED" ] || mv "$BK/APPLIED" "$BK/APPLIED.undone-$ts"
[ ! -e "$BK/STARTED" ] || mv "$BK/STARTED" "$BK/STARTED.undone-$ts"
mv "$BK/manifest" "$BK/manifest.undone-$ts"
echo "m-21 undone. look file: $( [ -e "$LOOK" ] && stat -c '%U:%G %a' "$LOOK" || echo absent )"
