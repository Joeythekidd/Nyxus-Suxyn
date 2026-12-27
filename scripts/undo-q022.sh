#!/usr/bin/env bash
# undo-q022.sh - restore what install-q022.sh replaced. Nothing is deleted: files and folders that
# did not exist before are moved into the backup folder (archived), not removed. The files Settings
# > Apps > Browser wrote for this change (the flags file and our two External Extensions entries,
# which point at the crx files archived here) are archived too, so the browser drops the Nyxus theme
# and new tab at its next start.
set -euo pipefail
CFG="${XDG_CONFIG_HOME:-$HOME/.config}"
SHARE="${XDG_DATA_HOME:-$HOME/.local/share}/nyxus"
STATE="$CFG/nyxus/q022-backup"
[ -e "$STATE/APPLIED" ] || { echo "q022 is not applied." >&2; exit 1; }
mkdir -p "$STATE/archived"
archive() {  # archive PATH : move it under $STATE/archived, keeping its full path
  [ -e "$1" ] || return 0
  mkdir -p "$STATE/archived$(dirname "$1")"; mv "$1" "$STATE/archived$1"; echo "archived $1"
}
# our own extension entries, by the ids that were installed (read before those files are archived)
ext=()
for idf in "$SHARE/chromium-theme/theme.id" "$SHARE/chromium-newtab/newtab.id"; do
  [ -r "$idf" ] || continue
  id=$(tr -cd 'a-p' <"$idf")
  [ "${#id}" -eq 32 ] && ext+=("$CFG/chromium/External Extensions/$id.json")
done
dirs=()
while read -r verb path; do
  case "$verb" in
    replaced)   cp -a "$STATE/files$path" "$path"; echo "restored $path" ;;
    created)    archive "$path" ;;
    createddir) dirs+=("$path") ;;
  esac
done < "$STATE/manifest"
for e in "${ext[@]}"; do archive "$e"; done
archive "$CFG/nyxus/browser/flags"
# folders: the ones the install made, Settings' own browser folder and the browser's External
# Extensions folder that held our two entries. Each is archived only when
# find PROVES nothing but empty folders is left in it; when find fails, the folder is kept.
dirs+=("$CFG/nyxus/browser" "$CFG/chromium/External Extensions" "$CFG/chromium")
for d in "${dirs[@]}"; do
  [ -d "$d" ] || continue
  left=$(find "$d" ! -type d -print -quit) || { echo "kept folder $d (could not check what is in it)"; continue; }
  if [ -z "$left" ]; then
    mkdir -p "$STATE/archived-dirs$(dirname "$d")"; mv "$d" "$STATE/archived-dirs$d"; echo "archived folder $d"
  else
    echo "kept folder $d (it holds files that are not from this install)"
  fi
done
mv "$STATE/APPLIED" "$STATE/UNDONE-$(date +%s)"
echo "Undone."
echo
echo "ROOT STEP (policies, run by the head; nothing is deleted, the new file is moved out of managed/):"
echo "  sudo -n test -e /etc/chromium/policies/nyxus-backup/nyxus-theme.json.pre-q022 && sudo -n mv /etc/chromium/policies/nyxus-backup/nyxus-theme.json.pre-q022 /etc/chromium/policies/managed/nyxus-theme.json"
echo "  sudo -n test -e /etc/chromium/policies/managed/nyxus-browser.json && sudo -n mv /etc/chromium/policies/managed/nyxus-browser.json /etc/chromium/policies/nyxus-backup/nyxus-browser.json.q022-undone"
