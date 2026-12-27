#!/usr/bin/env bash
# install-q022.sh - put the Terminal + Browser config on THIS machine (user level only).
# Backs up everything it replaces first, refuses if already applied. Undo: undo-q022.sh
# Root step (policies) is printed at the end as exact sudo -n commands; this script never uses sudo.
set -euo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
CFG="${XDG_CONFIG_HOME:-$HOME/.config}"
BIN="$HOME/.local/bin"
SHARE="${XDG_DATA_HOME:-$HOME/.local/share}/nyxus"
STATE="$CFG/nyxus/q022-backup"
MARK="$STATE/APPLIED"
[ -e "$MARK" ] && { echo "q022 is already applied (backup in $STATE). Run undo-q022.sh first." >&2; exit 1; }
mkdir -p "$STATE/files"
manifest="$STATE/manifest"; : > "$manifest"
mkdirs() {  # mkdirs DIR : make DIR, noting the topmost folder that did not exist (undo archives it)
  local d="$1" top=""
  while [ ! -e "$d" ]; do top="$d"; d="$(dirname "$d")"; done
  [ -n "$top" ] && echo "createddir $top" >>"$manifest"
  mkdir -p "$1"
}
put() {  # put SRC DEST MODE : back up DEST (or note it was absent), then install
  local s="$1" d="$2" m="$3"
  if [ -e "$d" ]; then mkdir -p "$STATE/files$(dirname "$d")"; cp -a "$d" "$STATE/files$d"; echo "replaced $d" >>"$manifest"
  else echo "created $d" >>"$manifest"; fi
  mkdirs "$(dirname "$d")"; install -m "$m" "$s" "$d"
}
put "$SRC/ghostty/config"               "$CFG/ghostty/config"               644
put "$SRC/ghostty/nyxus-terminal.css"   "$CFG/ghostty/nyxus-terminal.css"   644
put "$SRC/bin/nyxus-terminal"           "$BIN/nyxus-terminal"               755
put "$SRC/bin/nyxus-chromium"           "$BIN/nyxus-chromium"               755
for f in manifest.json nyxus-theme.crx theme.id; do
  put "$SRC/chromium/theme/$f" "$SHARE/chromium-theme/$f" 644
done
for f in manifest.json nyxus-newtab.crx newtab.id; do
  put "$SRC/chromium/newtab/$f" "$SHARE/chromium-newtab/$f" 644
done
date -u +%FT%TZ > "$MARK"
echo "Installed. Backup: $STATE"
echo "TODO after Q-003 (title bars) lands: re-check the terminal window title bar (no duplicate bar, tabs sit below it)."
echo "Next: open Settings > Apps > Terminal / Browser once (it writes the generated files)."
echo
# ── ROOT STEP (policies), printed for the head; this script never runs sudo ─────────────────────
# Chromium reads EVERY file in policies/managed, so backups never go in there: they go to
# policies/nyxus-backup. Each step is guarded by the sha256 of the live file this change was built
# against; when the live file is different, the step is NOT printed (STOP, check by hand).
PDIR="${NYXUS_CHROMIUM_POLICY_DIR:-/etc/chromium/policies/managed}"
BDIR="$(dirname "$PDIR")/nyxus-backup"
declare -A EXPECT=(  # live file -> sha256 it must have before it is replaced ("absent" = must not exist)
  [nyxus-theme.json]=640fcaf15b9e97a0df74c0ea0e0e37664f2b4978db02464e8f416a431bc19366
  [nyxus-browser.json]=absent
  [nyxus-trust.json]=0262e5eea8a501a7e7154746cd1f71f37da5c0e4bc05592d123b2d5b388fe3f7
  [nyxus-streaming.json]=e9abad3a2eceef6985f463ccbd28abdf3d4c0508173f83bf0de53d58c1bdc72e
)
echo
echo "ROOT STEP (policies, run by the head):"
steps=0
for f in "$SRC"/chromium/policies/*.json; do
  n=$(basename "$f"); live="$PDIR/$n"; want="${EXPECT[$n]:-}"
  if [ -e "$live" ] && cmp -s "$f" "$live"; then echo "  # $n: already identical to the live file, nothing to do"; continue; fi
  if [ -z "$want" ]; then echo "  # STOP $n: no expected live version recorded; not printed"; continue; fi
  if [ "$want" = absent ]; then
    if [ -e "$live" ]; then echo "  # STOP $n: expected to be new, but $live exists; not printed"; continue; fi
    echo "  sudo -n test ! -e $live && sudo -n install -m 644 $f $live"
  else
    have=$(sha256sum "$live" 2>&1 | cut -c1-64)
    if [ "$have" != "$want" ]; then echo "  # STOP $n: live sha256 $have is not the expected $want; not printed"; continue; fi
    echo "  sudo -n install -d -m 755 $BDIR"
    echo "  echo '$want  $live' | sha256sum -c --quiet && sudo -n cp -a $live $BDIR/$n.pre-q022 && sudo -n install -m 644 $f $live"
  fi
  steps=$((steps + 1))
done
if [ "$steps" -eq 0 ]; then echo "  (none)"; fi
exit 0
