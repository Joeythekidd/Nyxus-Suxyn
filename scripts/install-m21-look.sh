#!/usr/bin/env bash
# install-m21-look.sh - audit m-21: /var/lib/nyxus/look becomes root:root 0644, written only by the
# root helper behind /run/nyxus-look.sock. RUN AS ROOT BY THE HEAD (the builder never does). Undo: undo-m21-look.sh
# Re-runnable after a partial run (BK/STARTED).
# Steps: back up the old file state, install helper + socket/service units + tmpfiles rule, fix owner/mode, start the socket.
# Staging for tests: NYXUS_M21_ROOT=<dir> prefixes every path and skips systemctl/chown.
set -euo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
R="${NYXUS_M21_ROOT:-}"
[ -n "$R" ] || [ "$(id -u)" -eq 0 ] || { echo "run as root (the head runs this)" >&2; exit 1; }
BK="$R/var/lib/nyxus/m21-backup"
[ -e "$BK/APPLIED" ] && { echo "m-21 already applied ($BK). Run undo-m21-look.sh first." >&2; exit 1; }
mkdir -p "$BK/files" "$R/var/lib/nyxus" "$R/usr/local/libexec" "$R/etc/systemd/system" "$R/etc/tmpfiles.d"
manifest="$BK/manifest"
# Safe to re-run after a partial run (e.g. systemctl enable failed): STARTED marks a run that began. A re-run
# KEEPS the manifest and the backups of the ORIGINAL state; it never records our own files as "originals".
if [ -e "$BK/STARTED" ]; then echo "m-21: resuming a partial run ($BK/STARTED); original-state backups are kept"; else date -u +%FT%TZ >"$BK/STARTED"; : >"$manifest"; fi
touch "$manifest"
put() {  # put SRC DEST MODE
  local s="$1" d="$2" m="$3"
  if grep -qxF "replaced $d" "$manifest" || grep -qxF "created $d" "$manifest"; then :   # original already recorded
  elif [ -e "$d" ]; then mkdir -p "$BK/files$(dirname "$d")"; cp -a "$d" "$BK/files$d"; echo "replaced $d" >>"$manifest"
  else echo "created $d" >>"$manifest"; fi
  install -m "$m" "$s" "$d"
}
LOOK="$R/var/lib/nyxus/look"
if ! grep -qE '^look( |$)' "$manifest"; then
  if [ -e "$LOOK" ]; then stat -c 'look %U:%G %a' "$LOOK" >>"$manifest"; cp -a "$LOOK" "$BK/look.orig"; else echo "look absent" >>"$manifest"; fi
fi
put "$SRC/libexec/nyxus-look-helper"        "$R/usr/local/libexec/nyxus-look-helper"   755
put "$SRC/systemd/system/nyxus-look.socket"  "$R/etc/systemd/system/nyxus-look.socket"  644
put "$SRC/systemd/system/nyxus-look@.service" "$R/etc/systemd/system/nyxus-look@.service" 644
tmp="$(mktemp)"; trap 'rm -f "$tmp"' EXIT
printf 'd /var/lib/nyxus      0755 root root  -\nf /var/lib/nyxus/look 0644 root root - ice\n' >"$tmp"
put "$tmp" "$R/etc/tmpfiles.d/nyxus-look.conf" 644
[ -e "$LOOK" ] || printf 'ice\n' >"$LOOK"
if [ -z "$R" ]; then
  chown root:root "$LOOK"; chmod 0644 "$LOOK"
  systemctl daemon-reload
  systemctl enable --now nyxus-look.socket
else
  chmod 0644 "$LOOK"
fi
date -u +%FT%TZ >"$BK/APPLIED"
echo "m-21 applied. look file: $(stat -c '%U:%G %a' "$LOOK"). Backup: $BK"
echo "Check as a normal user:  nyxus-publish-look ice   (must succeed; then 'echo x >> /var/lib/nyxus/look' must be denied)"
