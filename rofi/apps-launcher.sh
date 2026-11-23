#!/usr/bin/env bash
# NYXUS · Apps & tools launcher (optional — bind in hyprland if desired)
set -euo pipefail
THEME="${HOME}/.config/rofi/launcher.rasi"
# REPO="${NYXUS_REPO:-$HOME/Nyxus-Core}" was here and was never read by anything
# in this file. ~/Nyxus-Core is NYXUS, the other build, and this repo's first
# hard rule is that nothing reaches into it. Shipping a default that points at
# it — in a file that runs on a user's machine — is how that rule gets broken
# by accident. Removed 2026-08-05.

# 2026-08-10: brought onto the owner's confirmed 18-app roster (WIP-188), so
# this fallback names the same apps the Start Menu and the app grid do.
#   "Home App"    — removed. It had no `case` branch at all, so picking it did
#                   nothing; it was the other build's app and nothing replaced it.
#   "Doctor"      — removed. Folded into Settings (WIP-189), and
#                   nyxus-doctor.desktop is NoDisplay as of today.
#   "File Manager"— renamed "Files", the roster's name for it.
menu() {
  cat <<'EOF'
🌌 NYXUS Desktop
  Start Menu
  Quick Settings
  Task View
  Settings
🖥 Apps
  Terminal
  Files
  Browser
  Launcher (drun)
🔧 Tools
  Wallpaper Studio
  Screenshot (region)
  Key Cheat Sheet
  Power Menu
  Lock Screen
EOF
}

pick=$(menu | rofi -dmenu -i -p "NYXUS Apps" -theme "$THEME" -lines 18)
[[ -n "$pick" ]] || exit 0

# Every branch below was checked against what this build actually ships
# (2026-08-05). Seven of them could not work:
#   Dashboard / Quick Settings / Cheat Sheet ran `eww`, deleted 2026-08-03
#     (363 files) and absent from packages.x86_64. The flyout replaced the
#     first two and is reached over Quickshell IPC; the cheat sheet has its own
#     script next to this one.
#   Mission Control ran `nyxus-mission-control-toggle` and Security Center ran
#     `nyxus-security` — both stripped with the security stack. Task View is
#     this build's overview; Security Center is the other product's feature.
#   `thunar` is not in packages.x86_64, so the File Manager fallback would have
#     left a user with nothing if nyxus-files failed. nautilus is what ships.
#   Doctor and Screenshot ran `python3 ~/.nyxus/…`. ~/.nyxus is only populated
#     by the first-login installer; on the live ISO those paths do not exist.
#     Both have /usr/local/bin shims that resolve ${NYXUS_APP_DIR:-/opt/nyxus},
#     which is the same correction hyprland.conf already made for its own
#     screenshot binds.
case "$pick" in
  *Start\ Menu*)      qs ipc call nyxus launcher & ;;
  *Quick\ Settings*)  qs ipc call nyxus flyout & ;;
  *Task\ View*)       qs ipc call nyxus taskview & ;;
  *Settings*)         nyxus-settings & ;;
  # Ghostty is the Terminal (owner 2026-08-20). Same binary as Super+Return.
  *Terminal*)         ghostty ;;
  *Files*)            nyxus-files 2>/dev/null || nautilus ~ ;;
  *Browser*)          (command -v chromium >/dev/null && chromium) || firefox ;;
  *Launcher*)         rofi -show drun -theme "$THEME" ;;
  *Wallpaper\ Studio*) /usr/local/bin/nyxus wallpaper_studio & ;;
  *Screenshot*)       nyxus-screenshot region ;;
  *Cheat\ Sheet*)     bash ~/.config/rofi/cheatsheet.sh & ;;
  *Power\ Menu*)      bash ~/.config/rofi/power.sh ;;
  *Lock\ Screen*)     loginctl lock-session & ;;
esac
