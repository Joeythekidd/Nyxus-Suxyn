#!/usr/bin/env bash
# install-phone-link-gate.sh (Q-014) -- make Phone link (KDE Connect) start only when its switch is on.
#   bash scripts/install-phone-link-gate.sh            # install (user files only, no root)
#   bash scripts/install-phone-link-gate.sh --check    # show what would change, write nothing
#   bash scripts/install-phone-link-gate.sh --undo     # one step back (renames, deletes nothing)
# What it does:
# 1. ~/.local/bin/nyxus-phone-link and nyxus-phone (an existing different copy is backed up as .bak-phonelink-<ts>)   the gate / on-off helper, and the phone backend that
#    answers "Phone link is off" without any D-Bus call (a D-Bus call would start kdeconnectd by itself)
# 2. ~/.config/autostart/org.kde.kdeconnect.daemon.desktop  Hidden=true  (dex would otherwise start the daemon
#    from /etc/xdg/autostart whatever the switch says); an existing file there is copied to .bak-phonelink-<ts> first
# 3. ~/.config/hypr/hyprland.conf: a minimal in-place patch of the two unconditional exec-once lines ->
#    `nyxus-phone-link start` (backup first; the file is never replaced by the build-source copy).
#    The anchor is checked BEFORE anything is written; if the two lines are not found as a pair it exits 1 and
#    changes nothing at all.
# Hyprland re-reads its conf when the file changes; exec-once lines only run at the next login, so nothing that
# is running is started or stopped by this script.
# --undo: puts the two original exec-once lines back IN PLACE (other edits to the file, e.g. new binds, stay; a copy
# of the gated file is kept as .gated-<ts>),
# moves the two helper files and the Hidden=true entry aside (.undone-<ts>), and puts back any helper or autostart
# file that was backed up (.bak-phonelink-<ts>, newest). Nothing is removed.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
mode=install
case "${1:-}" in --check) mode=check ;; --undo) mode=undo ;; "") ;; *) echo "usage: $0 [--check|--undo]" >&2; exit 2 ;; esac
bind="$HOME/.local/bin"; au="$HOME/.config/autostart/org.kde.kdeconnect.daemon.desktop"
hc="$HOME/.config/hypr/hyprland.conf"; ts=$(date +%Y%m%d%H%M%S)
HID=$'[Desktop Entry]\nType=Application\nName=KDE Connect\nHidden=true\n'

if [ $mode = undo ]; then
  if grep -q '^exec-once = nyxus-phone-link start' "$hc"; then
    cp -p "$hc" "$hc.gated-$ts"
    python3 - "$hc" <<'PY'
import os, sys
p = sys.argv[1]; s = open(p).read()
g = "# Q-014: only when Phone link is on (settings.json phone_link_enabled)\nexec-once = nyxus-phone-link start\n"
o = "exec-once = /usr/bin/kdeconnectd\nexec-once = kdeconnect-indicator\n"
s = s.replace(g, o, 1) if g in s else s.replace("exec-once = nyxus-phone-link start\n", o, 1)
open(p + ".tmp", "w").write(s); os.replace(p + ".tmp", p)
PY
    echo "hypr: the two original exec-once lines are back (only those lines changed; copy of the gated file: $hc.gated-$ts)"
  else echo "hypr: nothing to undo"; fi
  for f in nyxus-phone-link nyxus-phone; do
    [ -e "$bind/$f" ] && { mv "$bind/$f" "$bind/$f.undone-$ts"; echo "bin: $f moved to $f.undone-$ts"; } || true
    bb=$(ls -1 "$bind/$f".bak-phonelink-* 2>/dev/null | tail -n 1 || true)
    [ -n "$bb" ] && { cp -p "$bb" "$bind/$f"; echo "bin: restored $bb"; } || true
  done
  if grep -qs '^Hidden=true' "$au"; then
    mv "$au" "$au.undone-$ts"; echo "autostart: hidden entry moved to $au.undone-$ts"
    ab=$(ls -1 "$au".bak-phonelink-* 2>/dev/null | tail -n 1 || true)
    [ -n "$ab" ] && { cp -p "$ab" "$au"; echo "autostart: restored $ab"; } || true
  else echo "autostart: nothing to undo"; fi
  exit 0
fi

# ---- plan and pre-flight: nothing is written until every check has passed ----
gated=0; anchor=0
if grep -q '^exec-once = nyxus-phone-link start' "$hc"; then gated=1
elif python3 - "$hc" <<'PY'
import sys
sys.exit(0 if "exec-once = /usr/bin/kdeconnectd\nexec-once = kdeconnect-indicator\n" in open(sys.argv[1]).read() else 1)
PY
then anchor=1
else
  echo "hypr: ANCHOR NOT FOUND (the two kdeconnect exec-once lines are not there as a pair): changing nothing" >&2; exit 1
fi
for f in nyxus-phone-link nyxus-phone; do
  cmp -s "$here/bin/$f" "$bind/$f" 2>/dev/null && echo "bin: $f up to date" || echo "bin: would install $f"
done
if grep -qs '^Hidden=true' "$au"; then echo "autostart: already hidden"
elif [ -e "$au" ]; then echo "autostart: would hide kdeconnectd (existing file backed up first)"
else echo "autostart: would hide kdeconnectd"; fi
if [ $gated = 1 ]; then echo "hypr: already gated"; else echo "hypr: anchor found, would replace those 2 lines only (rest of the file untouched)"; fi
[ $mode = check ] && exit 0

# ---- apply ----
for f in nyxus-phone-link nyxus-phone; do
  if ! cmp -s "$here/bin/$f" "$bind/$f" 2>/dev/null; then
    [ -e "$bind/$f" ] && cp -p "$bind/$f" "$bind/$f.bak-phonelink-$ts"
    install -Dm755 "$here/bin/$f" "$bind/$f"
  fi
done
if ! grep -qs '^Hidden=true' "$au"; then
  mkdir -p "$(dirname "$au")"
  [ -e "$au" ] && cp -p "$au" "$au.bak-phonelink-$ts"
  printf '%s' "$HID" > "$au"
fi
if [ $anchor = 1 ]; then
  cp -p "$hc" "$hc.bak-phonelink-$ts"
  python3 - "$hc" <<'PY'
import os, sys
p = sys.argv[1]; s = open(p).read()
a = "exec-once = /usr/bin/kdeconnectd\nexec-once = kdeconnect-indicator\n"
assert s.count(a) == 1
s = s.replace(a, "# Q-014: only when Phone link is on (settings.json phone_link_enabled)\nexec-once = nyxus-phone-link start\n", 1)
open(p + ".tmp", "w").write(s); os.replace(p + ".tmp", p)
PY
fi
echo "done. Undo with: bash $0 --undo"
