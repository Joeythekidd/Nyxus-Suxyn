#!/usr/bin/env bash
# NYXUS desktop context menu.
# Usage:
#   nyxus-context-menu.sh act <action> [arg]
#                                    -> DO a thing. Draws nothing at all.
#   nyxus-context-menu.sh main       -> top-level right-click menu
#   nyxus-context-menu.sh wallpaper  -> wallpaper picker submenu
#   nyxus-context-menu.sh display    -> display-arrange submenu
#   nyxus-context-menu.sh sort       -> icon sort submenu (used by T2+)
#   nyxus-context-menu.sh icon PATH  -> the menu for one desktop icon
#   nyxus-context-menu.sh dismiss    -> close any open menus / launcher
#
# Front-end: rofi -dmenu, in the colours set below. Falls back to wofi
# if rofi is missing. Falls back to a notify-send error if neither.
# Files in-app right-click IS this file in `icon` mode — nyxus_files.py
# `_spawn_icon_menu` execs it with no GTK Popover. The old "bigger tab" was
# rofi's inputbar (prompt + search entry) in galaxy violet.
#
# ── THIS FILE IS THE FALLBACK, NOT THE DESKTOP'S MENU ──────────
#
# rofi is a different toolkit drawing a different menu, and no amount of
# -theme-str makes it Nyxus Glass. The owner said so repeatedly -- "the odd
# one that didnt belong and wasnt themed" -- and he was right every time.
# WIP-126 built shell/ContextMenu.qml to replace it and recorded that this
# script would stay only "as the fallback for when the shell is not
# running". That is now true, and until 2026-08-12 it was not: nothing ever
# asked the QML surface for a desktop menu, so `main` below was the ONLY
# thing a right-click on the wallpaper ever reached.
#
# nyxus_desktop.py now pre-flights `qs ipc call menu ready` and only spawns
# this script when the shell does not answer. So:
#
#   * `act` is the action layer. BOTH front ends call it, which is why the
#     QML menu does not reimplement "New Folder 2" or the IPC poke -- one
#     answer to each question, in one place.
#   * The interactive modes below are what you get with no shell. Do not
#     wire a new caller straight to them; call `act`, or ask the shell.
set -euo pipefail
export CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"

MODE="${1:-main}"
LOG="${CACHE_HOME}/nyxus/context-menu.log"
mkdir -p "$(dirname "$LOG")"
exec 2>>"$LOG"
echo "--- $(date -Iseconds) mode=$MODE ---" >&2

# The colours of the rofi menus below (T-0212, 2026-12-24): black glass, white, a little dark wine. They are drawn in
# everyday use too: "Open with…" and "Previous versions" always, the others when the shell does not answer.
INK="rgba(5, 4, 7, 0.94)"
INK2="rgba(11, 9, 13, 0.94)"
TXT="#f4f1f6"
DIM="#a8a4ac"
SEAM="rgba(244, 241, 246, 0.18)"
WINE="#9d3a6f"
PICKED="rgba(112, 24, 72, 0.45)"

_have() { command -v "$1" >/dev/null 2>&1; }

# ---------- where the menu opens ----------
# A context menu belongs AT THE POINTER. rofi centres its window by default,
# which is why this read as "its own separate window" rather than as a menu
# belonging to the click that summoned it (owner, 2026-08-06). rofi has no
# native at-cursor mode, so anchor it by hand: take the pointer from the
# compositor, pin the window's north-west corner to the screen's north-west,
# and offset by the pointer position.
#
# Clamping matters. Right-click near the right or bottom edge and an unclamped
# menu opens half off-screen, which is worse than centred. MENU_W/MENU_H below
# must stay in agreement with `window { width }` and the listview line count.
MENU_W=280
MENU_H=380
MENU_LINES=12

_cursor_theme_str() {
  local pos x y sw sh
  # hyprctl cursorpos prints "x, y". If it is unavailable (no compositor, a
  # different session) fall back to centring rather than guessing a corner.
  pos=$(hyprctl cursorpos 2>/dev/null) || { printf 'window { location: center; }'; return; }
  x=${pos%%,*}; y=${pos##*, }
  [[ "$x" =~ ^[0-9]+$ && "$y" =~ ^[0-9]+$ ]] || { printf 'window { location: center; }'; return; }

  # Focused monitor's logical size, so this is correct on a scaled or
  # multi-head setup instead of assuming 1920x1080.
  read -r sw sh < <(hyprctl -j monitors 2>/dev/null \
    | python3 -c 'import json,sys
try:
    ms = json.load(sys.stdin)
    m = next((m for m in ms if m.get("focused")), ms[0])
    print(int(m["width"] / (m.get("scale") or 1)), int(m["height"] / (m.get("scale") or 1)))
except Exception:
    print(1920, 1080)' 2>/dev/null) || { sw=1920; sh=1080; }

  (( x + MENU_W > sw )) && x=$(( sw - MENU_W - 8 ))
  (( y + MENU_H > sh )) && y=$(( sh - MENU_H - 8 ))
  (( x < 0 )) && x=0
  (( y < 0 )) && y=0
  printf 'window { location: north west; anchor: north west; x-offset: %dpx; y-offset: %dpx; }' "$x" "$y"
}

# ---------- frontend ----------
_menu() {
  # $1 = prompt, $2 = pick (default, no search entry) or search.
  # pick is a context menu: hiding `entry` is what removes the "bigger tab".
  local prompt="$1" kind="${2:-pick}" bar
  if [[ "${kind}" == "search" ]]; then
    bar="
        inputbar { padding: 6px 10px; children: [ prompt, entry ];
                   background-color: ${INK2}; border-radius: 6px;
                   border: 1px; border-color: ${SEAM};
                   margin: 0 0 6px 0; }
        prompt { text-color: ${DIM}; padding: 0 6px 0 0; }
        entry { placeholder-color: ${DIM}; text-color: ${TXT}; }"
  else
    bar="
        inputbar { padding: 4px 10px; children: [ prompt ];
                   background-color: ${INK2}; border-radius: 6px;
                   border: 1px; border-color: ${SEAM};
                   margin: 0 0 6px 0; }
        prompt { text-color: ${DIM}; padding: 0; }"
  fi
  if _have rofi; then
    rofi -dmenu -i -no-custom -p "$prompt" \
      -theme-str "
        * { background-color: ${INK}; text-color: ${TXT};
            font: \"Inter 11\"; }
        window { background-color: ${INK}; width: ${MENU_W}px; padding: 6px; border: 1px;
                 border-color: ${SEAM}; border-radius: 10px; }
        mainbox { children: [ inputbar, listview ]; }
        ${bar}
        listview { lines: ${MENU_LINES}; spacing: 1px; scrollbar: false; }
        mainbox, listview { background-color: transparent; }
        element, element normal.normal, element alternate.normal {
            padding: 7px 10px; border-radius: 5px;
            background-color: transparent; text-color: ${TXT}; }
        element selected, element selected.normal {
            background-color: ${PICKED};
            border: 0 0 0 2px; border-color: ${WINE};
            text-color: ${TXT}; }
        element-text, element-text selected { background-color: transparent; text-color: inherit; }
        element-icon { background-color: transparent; }
      " -theme-str "$(_cursor_theme_str)" 2>>"$LOG"
  elif _have wofi; then
    wofi --dmenu --prompt "$prompt" --width 280 --height 360
  else
    notify-send -u critical "Nyxus Files" \
      "Install 'rofi' or 'wofi' to use the right-click menu."
    return 127
  fi
}

# ---------- helpers ----------
_term() {
  # The user's default terminal (Settings > Apps & defaults, Q-011) through nyxus-default-app;
  # its fallback is Ghostty ONLY (TRK-953 / never kitty). Skip leftover
  # nyxus-terminal.py — it still exists on PATH and would swallow this row.
  if _have nyxus-default-app; then nyxus-default-app terminal "$@" & return; fi
  if _have ghostty; then ghostty "$@" & return; fi
  notify-send "Nyxus" "No terminal found"
}

_term_in() {
  # Open a terminal whose cwd is $1: the default terminal (Q-011), Ghostty when the helper
  # is missing (TRK-3001: never kitty). The helper passes --working-directory / --directory
  # for the terminals that have it and starts the rest in that cwd.
  local dir="$1"
  [[ -n "$dir" && -d "$dir" ]] || { notify-send "NYXUS" "No directory for the terminal"; return 1; }
  if _have nyxus-default-app; then
    nyxus-default-app terminal --cwd "$dir" &
    return
  fi
  if _have ghostty; then
    ghostty --working-directory="$dir" &
    return
  fi
  notify-send "Nyxus" "Ghostty is not installed"
}

_files_app() {
  # nautilus was dropped from packages 08-20 (PKG-6). Do not exec it.
  if _have nyxus-files; then nyxus-files "$@" &
  elif _have thunar; then thunar "$@" &
  elif _have dolphin; then dolphin "$@" &
  else _term -- "$(command -v lf || command -v ranger || echo bash)" "$@"; fi
}

_settings() {
  # 08-19: QML Settings.qml is THE Settings (WIP-599 superseded). PATH
  # `nyxus-settings` on this host is NYXUS Panel. Deep-link through qs.
  local key; key="$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')"
  if _have qs; then
    if [[ -n "$key" ]]; then qs ipc call qmlsettings at "$key" &
    else qs ipc call qmlsettings engage &
    fi
    return
  fi
  notify-send "Nyxus" "Settings (qs) is not running"
}

_uniq_path() {
  # Suggest "name", "name 2", "name 3"... in $1 dir for base $2
  local dir="$1" base="$2" i=1 candidate
  candidate="$dir/$base"
  while [[ -e "$candidate" ]]; do
    i=$((i+1)); candidate="$dir/$base $i"
  done
  printf '%s' "$candidate"
}

_dismiss() {
  pkill -x rofi 2>/dev/null || true
  pkill -x wofi 2>/dev/null || true
  exit 0
}

# ---------- actions (no UI: `act` mode, and the menus below) -------------
# Everything the menu can DO lives here, so the rofi rows and the Quickshell
# rows perform the identical thing. A row that only launches a program is not
# here -- the QML menu launches those directly, because wrapping `exec
# nyxus-settings display` in a shell round-trip would be ceremony, not reuse.
# Lock, wait until the compositor says it is locked, then sleep: the same as Sys.sleepCmd in the shell. A bare
# `systemctl suspend` leaves the lock to hypridle, and when that is not running the computer wakes up open (W1-11).
_lock_then_suspend() {
  local guard end
  nyxus-lock-guard --now & guard=$!
  end=$(( $(date +%s) + 6 ))
  while [ "$(timeout 2 hyprctl locked)" != true ] && kill -0 "$guard" 2>/dev/null && [ "$(date +%s)" -lt "$end" ]; do
    sleep 0.1
  done
  systemctl suspend
}

# nyxus-hibernate checks first whether the saved session could be opened again, and says why when it could not.
_hibernate() {
  local why
  why="$(nyxus-hibernate now 2>&1)" && return 0
  why="${why##*nyxus-hibernate: }"
  notify-send -u critical "Hibernate" "${why:-Hibernate did not start}"
}

_act_new_folder() {
  local desk="${HOME}/Desktop"; mkdir -p "$desk"
  local p; p="$(_uniq_path "$desk" "New Folder")"
  mkdir -p "$p" && _ipc_send "REFRESH"
}

_act_new_text_file() {
  local desk="${HOME}/Desktop"; mkdir -p "$desk"
  local p; p="$(_uniq_path "$desk" "New Text Document.txt")"
  : > "$p" && _ipc_send "REFRESH"
}

_act_open_terminal() {
  # No arg → Desktop (wallpaper menu / QML `act open-terminal`). A path →
  # that directory, or the file's parent (GAP-910, Files icon menu).
  local dir="${1:-}"
  if [[ -z "$dir" ]]; then
    dir="${HOME}/Desktop"; mkdir -p "$dir"
  elif [[ -d "$dir" ]]; then
    :
  elif [[ -e "$dir" ]]; then
    dir="$(dirname -- "$dir")"
  else
    notify-send "NYXUS" "Nothing to open a terminal in"; return 1
  fi
  _term_in "$dir"
}

_act_open_files() {
  local desk="${HOME}/Desktop"; mkdir -p "$desk"
  _files_app "$desk"
}

_desktop_py() {
  if [[ -f /opt/nyxus/desktop/nyxus_desktop.py ]]; then
    printf '%s' /opt/nyxus/desktop/nyxus_desktop.py
  else
    printf '%s' "$(cd "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/nyxus_desktop.py"
  fi
}

# Audit 2026-09-17: nyxus_desktop.py ships in NEITHER of the two places
# _desktop_py looks. It is part of the app suite that is distributed
# separately, like every other /opt/nyxus payload.
#
# Both callers below ran it as `python3 "$(_desktop_py)" ... &`. The `&`
# throws away the exit code and sends the interpreter's "No such file"
# to a stderr nobody is reading, so picking Recents or USB from the
# desktop menu did exactly nothing, with no error anywhere. Every other
# failure in this file raises a toast; these two were the exception.
#
# The IPC path above is the normal one and is unaffected - this only
# runs when the desktop daemon is not listening.
_desktop_py_or_toast() {
  local py; py="$(_desktop_py)"
  [[ -f "$py" ]] && { printf '%s' "$py"; return 0; }
  notify-send "NYXUS Desktop" \
    "The desktop applet is not installed on this system, so this action is unavailable." \
    2>/dev/null || true
  return 1
}

_act_recents() {
  local sock="${XDG_RUNTIME_DIR:-/tmp}/nyxus-desktop.sock"
  if [[ -S "$sock" ]]; then
    _ipc_send "RECENTS"
    return 0
  fi
  local py; py="$(_desktop_py_or_toast)" || return 1
  python3 "$py" recents &
}

_act_usb() {
  local sock="${XDG_RUNTIME_DIR:-/tmp}/nyxus-desktop.sock"
  if [[ -S "$sock" ]]; then
    _ipc_send "USB"
    return 0
  fi
  local py; py="$(_desktop_py_or_toast)" || return 1
  python3 "$py" usb &
}

# GAP-910 · Open as root. Confirmation first (Delete uses zenity --question;
# Previous versions uses a pick). Never pkexec a raw shell — gvfs `admin://`
# elevates through polkit (gvfsd-admin is in the `gvfs` package we already
# ship). gio is the same binary Files uses for trash.
_act_open_root() {
  local target="${1:-}"
  if [[ -z "$target" || ! -e "$target" ]]; then
    notify-send "NYXUS" "Nothing to open as root"; return 1
  fi
  local confirm
  if _have zenity; then
    confirm=$(zenity --question --title="Open as root" \
                --text="Open $(basename -- "$target") as root?" \
                && echo yes || echo no)
  else
    confirm=$(_menu "Open as root" <<'EOF'
 Open as root
 Cancel
EOF
    )
    case "$confirm" in *"Cancel"*|"") confirm=no ;; *) confirm=yes ;; esac
  fi
  [[ "$confirm" == "yes" ]] || { notify-send "NYXUS" "Cancelled"; return 0; }
  if ! _have gio; then
    notify-send "NYXUS" "gio is missing; will not open a raw root shell."
    return 1
  fi
  local uri
  uri=$(python3 -c 'import pathlib,sys
u = pathlib.Path(sys.argv[1]).resolve().as_uri()
print("admin" + u[4:] if u.startswith("file") else u)' "$target") || true
  if [[ -z "${uri:-}" ]]; then
    notify-send "NYXUS" "Could not open as root"; return 1
  fi
  gio open "$uri" >/dev/null 2>&1 &
}

# GAP-910 · Copy file (the file itself, not the path string — that is Copy
# path). One MIME on the Wayland clipboard: GTK's copied-files protocol.
# Files Ctrl+V reads this MIME (GDK, then wl-paste). In-app clipboard_paths
# is only the fallback when that clipboard is empty.
_act_copy_file() {
  local target="${1:-}"
  if [[ -z "$target" || ! -e "$target" ]]; then
    notify-send "NYXUS" "Nothing to copy"; return 1
  fi
  local uri
  uri=$(python3 -c 'import pathlib,sys
print(pathlib.Path(sys.argv[1]).resolve().as_uri())' "$target") || true
  if [[ -z "${uri:-}" ]]; then
    notify-send "NYXUS" "Could not copy"; return 1
  fi
  if _have wl-copy; then
    printf 'copy\n%s\n' "$uri" | wl-copy --type x-special/gnome-copied-files
  elif _have xclip; then
    printf 'copy\n%s\n' "$uri" | xclip -selection clipboard \
      -t x-special/gnome-copied-files
  else
    notify-send "NYXUS" "No clipboard tool"; return 1
  fi
  notify-send "NYXUS" "File copied"
}

# $1 = one of name|kind|mtime|size|grid|auto. Writes the icon state the
# desktop layer reads, then asks it to re-lay-out.
_act_sort() {
  local key="${1:-name}"
  case "$key" in
    name|kind|mtime|size|grid|auto) : ;;
    *) notify-send "NYXUS" "Unknown sort: $key"; return 2 ;;
  esac
  python3 - "$key" <<'PY' 2>/dev/null || true
import json,sys,os,pathlib
p=pathlib.Path(os.environ["CONFIG_HOME"]) / "nyxus" / "desktop-icons.json"
p.parent.mkdir(parents=True, exist_ok=True)
data={}
if p.exists():
    try: data=json.loads(p.read_text())
    except Exception: data={}
key = sys.argv[1]
if key == "grid":
    data["snap_to_grid"] = not bool(data.get("snap_to_grid", False))
elif key == "auto":
    data.pop("positions", None)
    data["sort"] = data.get("sort", "name")
else:
    data["sort"] = key
    data.pop("positions", None)
p.write_text(json.dumps(data, indent=2))
PY
  _ipc_send "REFRESH"
  notify-send "NYXUS" "Sort: $key"
}

# The dispatcher for `act`. Unknown actions EXIT NON-ZERO rather than
# shrugging: the QML menu is the main caller now, and a row that silently
# does nothing is the defect class this whole item is about.
# "Scan with Hemera" — the right-click half of the scan suite.
#
# It goes through the ONE engine that also runs the weekly timer scan, so
# the answer to "what does a scan do to my file" never depends on which door
# was used: a finding is ISOLATED into the locked vault with its exec bits
# stripped, and then the machine stops and asks. This menu entry can no more
# delete a file than the timer can — see nyxus-hemera's own header and gate
# 13q29.
_act_scan() {
  local target="${1:-}"
  if [[ -z "$target" || ! -e "$target" ]]; then
    notify-send "NYXUS" "Nothing to scan"; return 1
  fi
  if ! _have nyxus-hemera; then
    notify-send "NYXUS" "Hemera scan engine is not installed"; return 1
  fi
  # The engine sends its own three volumes of notification (quiet on start,
  # normal on a clean finish, CRITICAL on a finding, with a Review button
  # that opens Settings ▸ Security), so nothing is said here and the menu
  # gets out of the way immediately.
  nyxus-hemera scan path "$target" >/dev/null 2>&1 &
}

# GAP-937 · "Set as wallpaper" from a file's right-click menu.
#
# ⚠ WHICH MENU, 2026-08-22: the DESKTOP ICON surface now has a
# QML mode (`ContextMenu.qml` `iconEntries`) that calls THIS action through
# `act wallpaper`. The empty-desktop menu (`desktopEntries`) still must not
# grow the row — that would put "Set as wallpaper" on a click that has no
# file. Files still execs this script in `icon` mode with no shell
# pre-flight (`nyxus_files.py:_spawn_icon_menu`).
#
# ⚠ AND IT DOES NOT BUILD A SECOND WALLPAPER PATH. `_set_wallpaper` below is
# the route the wallpaper submenu already uses — persist through the shared
# setter `nyxus-set-wallpaper.sh`, then hot-swap the live desktop over the
# IPC socket. It is called through `act`, per this file's own header rule:
# one answer to each question, in one place.
_act_wallpaper() {
  local target="${1:-}"
  if [[ -z "$target" || ! -f "$target" ]]; then
    notify-send "NYXUS" "Nothing to set as wallpaper"; return 1
  fi
  # An image, or nothing. Handing a PDF to the wallpaper setter would
  # persist a path the compositor cannot draw, and the desktop would come
  # back after the next login with no wallpaper at all — which reads as
  # "the wallpaper system is broken" rather than "that was not a picture".
  local mime; mime="$(file -b --mime-type -- "$target" 2>/dev/null || echo "")"
  case "$mime" in
    image/*) : ;;
    *) notify-send "NYXUS" "Not an image: $(basename "$target")"; return 1 ;;
  esac
  _set_wallpaper "$target"
}

# icon rows that used to live only inside `_icon_menu`. The QML
# icon menu calls these through `act`; the rofi fallback does too. One
# answer each, in one place.
_act_open() {
  local target="${1:-}"
  if [[ -z "$target" || ! -e "$target" ]]; then
    notify-send "NYXUS" "Nothing to open"; return 1
  fi
  # An app's icon starts the app, as a double-click on it does. xdg-open takes the file for text (T-0160). Only an icon
  # that lies on the desktop itself: a launcher from anywhere else is a file to look at.
  if [[ "$target" == *.desktop && -f "$target" && "$(dirname -- "$target")" -ef "$HOME/Desktop" ]] && _have nyxus-desktop; then
    nyxus-desktop --open "$target" >/dev/null 2>&1 \
      || notify-send "NYXUS" "Could not start $(basename -- "$target" .desktop)"
    return
  fi
  xdg-open "$target" >/dev/null 2>&1 &
}

_act_open_with() {
  local target="${1:-}"
  if [[ -z "$target" || ! -e "$target" ]]; then
    notify-send "NYXUS" "Nothing to open"; return 1
  fi
  local app uri
  shopt -s nullglob
  local files=( /usr/share/applications/*.desktop \
                "$HOME"/.local/share/applications/*.desktop )
  shopt -u nullglob
  if (( ${#files[@]} == 0 )); then
    notify-send "NYXUS" "No applications found"; return 0
  fi
  app=$(printf '%s\n' "${files[@]}" \
        | xargs -n1 basename \
        | sed 's/\.desktop$//' \
        | sort -u | _menu "Open with" search) || true
  [[ -z "${app:-}" ]] && return 0
  uri="file://$(realpath -- "$target" | sed 's| |%20|g')"
  if _have gio; then
    gio launch "/usr/share/applications/${app}.desktop" "$uri" \
      >/dev/null 2>&1 \
      || gio launch "${DATA_HOME}/applications/${app}.desktop" "$uri" \
      >/dev/null 2>&1 \
      || gtk-launch "$app" "$uri" >/dev/null 2>&1 &
  else
    gtk-launch "$app" "$uri" >/dev/null 2>&1 &
  fi
}

_act_open_folder() {
  local target="${1:-}"
  if [[ -z "$target" ]]; then
    notify-send "NYXUS" "Nothing to open"; return 1
  fi
  _files_app "$(dirname -- "$target")"
}

_act_copy_path() {
  local target="${1:-}"
  if [[ -z "$target" ]]; then
    notify-send "NYXUS" "Nothing to copy"; return 1
  fi
  if _have wl-copy; then printf '%s' "$target" | wl-copy
  elif _have xclip; then printf '%s' "$target" | xclip -selection clipboard
  else notify-send "NYXUS" "No clipboard tool"; return 1; fi
  notify-send "NYXUS" "Path copied"
}

_archive_tool() {
  # Release item 51 (2026-09-17): iso-builder/packages.x86_64 explicitly
  # ships libarchive because `bsdtar` is NYXUS Archive's one backend. Context
  # rows use the same backend instead of depending on File Roller or a second
  # format matrix.
  command -v bsdtar 2>/dev/null || true
}

_is_archive_path() {
  local name="${1,,}"
  case "$name" in
    *.zip|*.tar|*.tar.gz|*.tgz|*.tar.bz2|*.tbz2|*.tar.xz|*.txz|*.tar.zst|*.tzst|*.7z|*.rar|*.gz|*.bz2|*.xz|*.zst) return 0 ;;
    *) return 1 ;;
  esac
}

_archive_stem() {
  local name; name="$(basename -- "$1")"
  python3 - "$name" <<'PY'
import sys
name = sys.argv[1]
low = name.lower()
for suf in (".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst", ".tgz",
            ".tbz2", ".txz", ".tzst"):
    if low.endswith(suf):
        print(name[:-len(suf)] or "archive")
        raise SystemExit
if "." in name:
    print(name.rsplit(".", 1)[0] or "archive")
else:
    print(name or "archive")
PY
}

_uniq_dir() {
  local candidate="$1" i=1
  while [[ -e "$candidate" ]]; do
    i=$((i+1)); candidate="${1} ${i}"
  done
  printf '%s' "$candidate"
}

_uniq_archive_out() {
  local dir="$1" base="$2" i=1 candidate
  candidate="${dir}/${base}.tar.gz"
  while [[ -e "$candidate" ]]; do
    i=$((i+1)); candidate="${dir}/${base} ${i}.tar.gz"
  done
  printf '%s' "$candidate"
}

_act_extract_here() {
  local target="${1:-}" tar_bin parent
  if [[ -z "$target" || ! -f "$target" ]] || ! _is_archive_path "$target"; then
    notify-send "NYXUS" "Not an archive"; return 1
  fi
  tar_bin="$(_archive_tool)"
  [[ -n "$tar_bin" ]] || { notify-send "NYXUS" "bsdtar is not installed"; return 1; }
  parent="$(dirname -- "$target")"
  # Count what is already there first: `-k` keeps existing files (never
  # overwrites), so the message must say how many were left alone instead of
  # claiming everything was extracted (fix-files 2026-11-27).
  local kept=0 total=0 member
  while IFS= read -r member; do
    [[ -z "$member" || "$member" == */ ]] && continue
    total=$((total+1))
    [[ -e "$parent/$member" || -L "$parent/$member" ]] && kept=$((kept+1))
  done < <("$tar_bin" -tf "$target" 2>/dev/null)
  if "$tar_bin" -k -xf "$target" -C "$parent"; then
    if (( kept > 0 )); then
      notify-send "NYXUS" "Extracted $((total-kept)) of $total files beside $(basename -- "$target"); $kept already there $( ((kept==1)) && echo was || echo were ) kept, not replaced"
    else
      notify-send "NYXUS" "Extracted $total files beside $(basename -- "$target")"
    fi
  else
    notify-send "NYXUS" "Extract failed"
  fi
}

_act_extract_to_folder() {
  local target="${1:-}" tar_bin parent dest stem
  if [[ -z "$target" || ! -f "$target" ]] || ! _is_archive_path "$target"; then
    notify-send "NYXUS" "Not an archive"; return 1
  fi
  tar_bin="$(_archive_tool)"
  [[ -n "$tar_bin" ]] || { notify-send "NYXUS" "bsdtar is not installed"; return 1; }
  parent="$(dirname -- "$target")"
  stem="$(_archive_stem "$target")"
  dest="$(_uniq_dir "${parent}/${stem}")"
  mkdir -p -- "$dest"
  "$tar_bin" -k -xf "$target" -C "$dest" \
    && notify-send "NYXUS" "Extracted to $(basename -- "$dest")" \
    || notify-send "NYXUS" "Extract failed"
}

_act_create_archive() {
  local target="${1:-}" tar_bin parent base out
  if [[ -z "$target" || ! -e "$target" ]]; then
    notify-send "NYXUS" "Nothing to archive"; return 1
  fi
  tar_bin="$(_archive_tool)"
  [[ -n "$tar_bin" ]] || { notify-send "NYXUS" "bsdtar is not installed"; return 1; }
  parent="$(dirname -- "$target")"
  base="$(basename -- "$target")"
  out="$(_uniq_archive_out "$parent" "$base")"
  (cd "$parent" && "$tar_bin" -czf "$out" -- "$base") \
    && notify-send "NYXUS" "Archive created: $(basename -- "$out")" \
    || notify-send "NYXUS" "Archive failed"
}

_act_rename() {
  local target="${1:-}"
  if [[ -z "$target" || ! -e "$target" ]]; then
    notify-send "NYXUS" "Nothing to rename"; return 1
  fi
  local newname
  newname=$(_have zenity && zenity --entry --title="Rename" \
              --text="New name for $(basename "$target"):" \
              --entry-text="$(basename "$target")" 2>/dev/null \
            || printf '')
  [[ -z "$newname" || "$newname" == "$(basename "$target")" ]] && return 0
  mv -n -- "$target" "$(dirname "$target")/$newname" \
    && notify-send "NYXUS" "Renamed to $newname" \
    || notify-send "NYXUS" "Rename failed"
}

_act_trash() {
  local target="${1:-}"
  if [[ -z "$target" || ! -e "$target" ]]; then
    notify-send "NYXUS" "Nothing to trash"; return 1
  fi
  # Ask first (the owner's standing rule: anything that removes a thing asks). Nothing is
  # deleted: the file goes to the Trash and can be restored from there.
  if _have zenity; then
    zenity --question --title="Move to Trash" --ok-label="Move to Trash" \
           --cancel-label="Cancel" \
           --text="Move $(basename -- "$target") to the Trash?" 2>/dev/null || return 0
  fi
  if _have gio; then gio trash -- "$target" \
    && notify-send "NYXUS" "Moved to Trash" \
    || notify-send "NYXUS" "Trash failed"
  else
    notify-send "NYXUS" "gio not installed; cannot trash safely"
    return 1
  fi
}

_act_delete() {
  local target="${1:-}"
  if [[ -z "$target" || ! -e "$target" ]]; then
    notify-send "NYXUS" "Nothing to delete"; return 1
  fi
  local confirm
  confirm=$(_have zenity && zenity --question --title="Delete" \
              --text="Permanently delete $(basename "$target")?" \
              && echo yes || echo no)
  [[ "$confirm" == "yes" ]] && rm -rf -- "$target" \
    && notify-send "NYXUS" "Deleted" \
    || notify-send "NYXUS" "Delete cancelled or failed"
}

_act_properties() {
  local target="${1:-}"
  if [[ -z "$target" || ! -e "$target" ]]; then
    notify-send "NYXUS" "Nothing to inspect"; return 1
  fi
  _settings Storage
  notify-send "NYXUS" "$(basename "$target")
$(stat -c 'Size: %s bytes
Modified: %y
Owner: %U:%G
Mode: %A' "$target" 2>/dev/null)"
}

_act() {
  local action="${1:-}"; shift || true
  case "$action" in
    new-folder)     _act_new_folder ;;
    new-text-file)  _act_new_text_file ;;
    open-terminal)  _act_open_terminal "${1:-}" ;;
    open-files)     _act_open_files ;;
    open-root)      _act_open_root "${1:-}" ;;
    copy-file)      _act_copy_file "${1:-}" ;;
    refresh)        _ipc_send "RELOAD" ;;
    recents)        _act_recents ;;
    usb)            _act_usb ;;
    scan)           _act_scan "${1:-}" ;;
    wallpaper)      _act_wallpaper "${1:-}" ;;
    sort)           _act_sort "${1:-name}" ;;
    open)           _act_open "${1:-}" ;;
    open-with)      _act_open_with "${1:-}" ;;
    open-folder)    _act_open_folder "${1:-}" ;;
    copy-path)      _act_copy_path "${1:-}" ;;
    extract-here)   _act_extract_here "${1:-}" ;;
    extract-to)     _act_extract_to_folder "${1:-}" ;;
    create-archive) _act_create_archive "${1:-}" ;;
    prev-versions)  _prev_versions "${1:-}" ;;
    rename)         _act_rename "${1:-}" ;;
    trash)          _act_trash "${1:-}" ;;
    delete)         _act_delete "${1:-}" ;;
    properties)     _act_properties "${1:-}" ;;
    *)              echo "unknown action: ${action:-<empty>}" >&2
                    notify-send "NYXUS" "Unknown desktop action: ${action:-<empty>}"
                    exit 2 ;;
  esac
}

# ---------- menus ----------
_main_menu() {
  local choice
  MENU_LINES=14
  MENU_H=440
  choice=$(_menu "Desktop" <<'EOF'
 New folder
 New text file
 Open in terminal
 Open Files
 Recents
 Eject USB
 Change wallpaper…
 Display settings
 Personalize…
 Sort icons…
 Refresh desktop
 System info
 Lock screen
 Power…
EOF
)
  [[ -z "${choice:-}" ]] && exit 0

  local desk="${HOME}/Desktop"; mkdir -p "$desk"
  case "$choice" in
    *"New folder")
      _act_new_folder
      ;;
    *"New text file")
      _act_new_text_file
      ;;
    *"Open in terminal")
      _act_open_terminal
      ;;
    *"Open Files")
      _act_open_files
      ;;
    *"Recents")
      _act_recents
      ;;
    *"Eject USB")
      _act_usb
      ;;
    *"Change wallpaper"*)
      exec "$0" wallpaper
      ;;
    *"Display settings")
      _settings Display
      ;;
    *"Personalize"*)
      _settings Appearance
      ;;
    *"Sort icons"*)
      exec "$0" sort
      ;;
    *"Refresh desktop")
      _ipc_send "RELOAD"
      ;;
    *"System info")
      _settings About
      ;;
    *"Lock screen")
      # never lock an account with no password -- the guard checks
      # and explains instead of trapping the owner outside his own session.
      if _have nyxus-lock-guard; then nyxus-lock-guard &
      elif _have hyprlock; then hyprlock &
      elif _have swaylock; then swaylock &
      else loginctl lock-session; fi
      ;;
    *"Power"*)
      # The power menu. The GTK nyxus_powermenu.py it used to prefer was archived in T-0037, so this
      # inline menu is the only one (T-0041 removed the dead branch).
      {
        local p
        p=$(_menu "Power" <<'PEOF'
 Suspend
 Hibernate
 Reboot
 Shutdown
 Log out
PEOF
)
        case "$p" in
          *Suspend)   _lock_then_suspend ;;
          # Not `systemctl hibernate`: after a kernel update the saved session could not be opened again (PRP-0233).
          *Hibernate) _hibernate ;;
          *Reboot)    systemctl reboot ;;
          *Shutdown)  systemctl poweroff ;;
          *"Log out") hyprctl dispatch exit 2>/dev/null || hyprctl dispatch 'hl.dsp.exit()' 2>/dev/null || loginctl terminate-session "${XDG_SESSION_ID:-}" ;;  # 0.56 form, then 0.57 Lua form
        esac
      }
      ;;
  esac
}

# The picker's helper (Settings > Wallpaper): the copy beside this script first, then PATH.
_wallctl() {
  local here
  here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
  if [[ -x "$here/nyxus-wallpaper-ctl" ]]; then "$here/nyxus-wallpaper-ctl" "$@"
  else nyxus-wallpaper-ctl "$@"; fi
}

_wallpaper_menu() {
  # The pictures are the ones Settings > Wallpaper offers: `nyxus-wallpaper-ctl list` (name TAB path ...),
  # the wallpaper set plus the user's own. Until T-0052 this listed every file in ~/.config/hypr/walls,
  # so the menu also offered the sign-in wall, the tiles and the cut-out layer halves.
  local rows list
  rows=$(_wallctl list || true)
  list=$(printf '%s\n' "$rows" | cut -f1 | sed '/^$/d')
  list=$'Browse files…\nOpen Appearance settings…\n'"$list"
  list=$'Open Wallpaper settings…\n'"$list"
  local pick
  pick=$(printf '%s' "$list" | _menu "Wallpaper" search)
  [[ -z "${pick:-}" ]] && exit 0
  case "$pick" in
    "Open Wallpaper settings"*)
      if _have nyxus-settings; then
        nyxus-settings wallpaper &
      else
        _settings Appearance
      fi
      ;;
    "Browse files"*)
      local f
      f=$(_have zenity && zenity --file-selection --title="Pick wallpaper" \
            --file-filter='Images | *.png *.jpg *.jpeg *.webp' 2>/dev/null || true)
      [[ -z "$f" ]] && exit 0
      _set_wallpaper "$f"
      ;;
    "Open Appearance"*)
      _settings Appearance
      ;;
    *)
      local path
      path=$(printf '%s\n' "$rows" | awk -F'\t' -v n="$pick" '$1 == n { print $2; exit }')
      [[ -n "$path" ]] || exit 0
      _set_wallpaper "$path"
      ;;
  esac
}

# Send a line over the desktop IPC socket. $1 = command, $2 = optional arg.
# Path is passed via env var to a python helper so filenames with quotes,
# spaces, or non-ASCII characters cannot break the call or inject code.
_ipc_send() {
  local cmd="$1" arg="${2:-}"
  local sock="${XDG_RUNTIME_DIR:-/tmp}/nyxus-desktop.sock"
  [[ -S "$sock" ]] || return 0
  if _have ncat; then
    if [[ -n "$arg" ]]; then printf '%s %s\n' "$cmd" "$arg"; else printf '%s\n' "$cmd"; fi \
      | ncat -U "$sock" >/dev/null 2>&1 || true
  elif _have socat; then
    if [[ -n "$arg" ]]; then printf '%s %s\n' "$cmd" "$arg"; else printf '%s\n' "$cmd"; fi \
      | socat - "UNIX-CONNECT:$sock" >/dev/null 2>&1 || true
  else
    NYXUS_IPC_SOCK="$sock" NYXUS_IPC_CMD="$cmd" NYXUS_IPC_ARG="$arg" \
      python3 -c '
import os, socket
sock = os.environ["NYXUS_IPC_SOCK"]
cmd  = os.environ["NYXUS_IPC_CMD"]
arg  = os.environ.get("NYXUS_IPC_ARG", "")
payload = (cmd + (" " + arg if arg else "") + "\n").encode("utf-8")
s = socket.socket(socket.AF_UNIX)
s.connect(sock)
s.sendall(payload)
s.close()
' >/dev/null 2>&1 || true
  fi
}

_set_wallpaper() {
  local path="$1"
  [[ -f "$path" ]] || { notify-send "NYXUS" "Not a file: $path"; exit 1; }
  # 1. Persist via shared setter (single source of truth on disk)
  if _have nyxus-set-wallpaper.sh; then
    nyxus-set-wallpaper.sh "$path" >/dev/null 2>&1 || true
  fi
  # 2. Hot-swap on the live desktop via safe IPC (no shell interpolation)
  _ipc_send "WALLPAPER" "$path"
  notify-send -i preferences-desktop-wallpaper "NYXUS" "Wallpaper updated"
}

_sort_menu() {
  local choice
  choice=$(_menu "Sort" <<'EOF'
 By name
 By kind
 By date modified
 By size
 Snap to grid
 Auto-arrange
EOF
)
  [[ -z "${choice:-}" ]] && exit 0
  # T2 will read this state from ~/.config/nyxus/desktop-icons.json
  local key="name"
  case "$choice" in
    *kind) key="kind" ;;
    *date*) key="mtime" ;;
    *size) key="size" ;;
    *"Snap to grid") key="grid" ;;
    *"Auto-arrange") key="auto" ;;
  esac
  _act_sort "$key"
}

# Ask snapper something. True when it answered: SNAP_OUT holds the answer. Otherwise SNAP_WHY holds the reason in
# snapper's own words, which may come with exit code 0. The words stay English (they are compared), the dates do not.
SNAP_OUT="" SNAP_WHY=""
_snapper() {
  local rc=0
  SNAP_WHY=""
  SNAP_OUT=$(LC_ALL='' LC_MESSAGES=C timeout 20 snapper "$@" 2>&1) || rc=$?
  if (( rc == 124 )); then
    SNAP_WHY="Snapper did not answer within 20 seconds."
  elif (( rc != 0 )) || [[ $'\n'"$SNAP_OUT"$'\n' == *$'\nNo permissions.\n'* ]]; then
    SNAP_WHY=$(awk 'NF { last = $0 } END { print last }' <<<"$SNAP_OUT")
    [[ -n "$SNAP_WHY" ]] || SNAP_WHY="Snapper stopped with error ${rc}."
  fi
  [[ -z "$SNAP_WHY" ]]
}

# "Not there" and "not allowed to look" are the same answer for -e. This tells them apart: true when the last folder
# that can be seen on the way to $1 is one this account may not enter.
_shut_out() {
  local dir="${1%/*}"
  while [[ -n "$dir" && ! -e "$dir" ]]; do dir="${dir%/*}"; done
  [[ -d "${dir:-/}" && ! -x "${dir:-/}" ]]
}

# The versions of $1 could not be looked up, because of $2. That is not the same as "there are none" (audit A12), so it
# says what went wrong and offers the page that can look: it asks for a password where this menu cannot.
_prev_unknown() {
  local choice
  notify-send "Could not check for previous versions" "$2
$1 may still have earlier versions. Settings ▸ Recovery can look for them; it asks for your password."
  choice=$(_menu "Previous versions" <<'ROWS'
 Look in Settings ▸ Recovery…
 Cancel
ROWS
) || true
  case "${choice:-}" in *"Recovery"*) _settings recovery ;; esac
}

# GAP-915 — restore a file from a snapper snapshot. Lists versions in pick
# mode (no search entry — that is the "bigger tab" ice already hid). Restores
# beside the live file as `<name>.restored-<num>` so the current copy is never
# overwritten by a silent click.
_prev_versions() {
  local target="${1:-}" name real cfg="" sub="" rel snapdir line num date snap rows="" n=0 total=0 shut=0 c s choice dest err
  if [[ -z "$target" ]]; then
    notify-send "NYXUS" "Nothing to look up"; return 1
  fi
  if ! _have snapper; then
    notify-send "NYXUS" "Previous versions need Snapper, which is not on this machine."
    return 0
  fi
  name=$(basename -- "$target")
  real=$(realpath -- "$target" 2>/dev/null) || real="$target"
  # Which folders have snapshots. Snapper is asked, and it tells everybody. The files in /etc/snapper/configs, read
  # until 2026-12-22, are root's alone on a default install, and a copy left there (root.bak-…) is not a config.
  if ! _snapper --csvout --no-headers list-configs; then
    _prev_unknown "$name" "Snapper could not say which folders have snapshots: ${SNAP_WHY}"
    return 0
  fi
  while IFS=, read -r c s; do
    [[ -n "$c" && "$s" == /* ]] || continue
    s="${s%/}"                                   # "/" covers everything: an empty prefix
    [[ "$real" == "$s" || "$real" == "$s"/* ]] || continue
    [[ -z "$cfg" ]] || (( ${#s} > ${#sub} )) || continue
    cfg="$c"; sub="$s"
  done <<<"$SNAP_OUT"
  if [[ -z "$cfg" ]]; then
    notify-send "NYXUS" "No snapshot covers this file."
    return 0
  fi
  rel="${real#"$sub"}"
  [[ "$rel" == /* ]] || rel="/$rel"
  if ! _snapper --no-headers -c "$cfg" list; then
    if [[ "$SNAP_WHY" == "No permissions." ]]; then
      _prev_unknown "$name" "This account is not allowed to read the snapshots (Snapper: No permissions)."
    else
      _prev_unknown "$name" "Snapper could not list the snapshots: ${SNAP_WHY}"
    fi
    return 0
  fi
  snapdir="$sub/.snapshots"
  [[ -d "$snapdir" ]] || snapdir="/.snapshots"
  while IFS= read -r line; do
    num=$(awk '{print $1}' <<<"$line")
    [[ "$num" =~ ^[0-9]+$ ]] || continue
    [[ "$num" == "0" ]] && continue
    total=$((total+1))
    snap="$snapdir/$num/snapshot$rel"
    if [[ ! -e "$snap" ]]; then
      if _shut_out "$snap"; then shut=$((shut+1)); fi
      continue
    fi
    date=$(awk '{for(i=2;i<=NF;i++) printf (i>2?" ":"") $i}' <<<"$line")
    rows+=" ${num}  ${date}"$'\n'
    n=$((n+1))
  done <<<"$SNAP_OUT"
  if (( n == 0 && shut > 0 )); then
    _prev_unknown "$name" "This account is not allowed to open ${shut} of the ${total} snapshots in ${snapdir}."
    return 0
  fi
  if (( n == 0 )); then
    notify-send "NYXUS" "No previous versions of ${name}: $( ((total==0)) && echo "there are no snapshots yet" || echo "it is in none of the ${total} snapshots" )."
    return 0
  fi
  choice=$(printf '%s' "$rows" | _menu "Previous versions") || true
  [[ -z "${choice:-}" ]] && return 0
  num=$(awk '{print $1}' <<<"$choice")
  [[ "$num" =~ ^[0-9]+$ ]] || return 0
  snap="$snapdir/$num/snapshot$rel"
  dest="${real}.restored-${num}"
  [[ -e "$dest" ]] && dest="${real}.restored-${num}-$$"
  if err=$(LC_ALL=C cp -a -- "$snap" "$dest" 2>&1); then
    notify-send "NYXUS" "Restored to $(basename -- "$dest")"
  else
    notify-send "NYXUS" "Restore failed: ${err##*: }"
  fi
}

_icon_menu() {
  # $1 = path of the icon that was right-clicked
  local target="${1:-}"
  if [[ -z "$target" || ! -e "$target" ]]; then
    notify-send "NYXUS" "Icon path missing: ${target:-<empty>}"
    exit 1
  fi
  # GAP-937: "Set as wallpaper" appears only for an image, and it is built
  # here rather than shown-and-refused because an entry that is always
  # visible and works on one file in ten teaches people it is broken.
  # GAP-910 adds three rows (Open in terminal / Open as root / Copy file).
  # `_menu` default is 12 lines; this surface raises MENU_LINES so the extra
  # rows are not clipped (scrollbar is off).
  local rows extra="" archive_rows=""
  if [[ "$(file -b --mime-type -- "$target" 2>/dev/null || echo "")" == image/* ]]; then
    extra=$' Set as wallpaper\n'
  fi
  if [[ -f "$target" ]] && _is_archive_path "$target"; then
    archive_rows=$' Extract here\n Extract to folder\n'
  fi
  rows=$' Open\n Open with…\n Open containing folder\n Open in terminal\n Open as root\n Copy path\n Copy file\n Previous versions\n'
  rows+="$archive_rows"
  rows+=$' Create archive\n'
  rows+="$extra"
  rows+=$' Rename…\n Scan with Hemera\n Move to Trash\n Delete permanently\n Properties'

  local choice
  MENU_H=560
  MENU_LINES=16
  choice=$(printf '%s\n' "$rows" | _menu "$(basename "$target")")
  [[ -z "${choice:-}" ]] && exit 0
  case "$choice" in
    *"Open with"*)
      _act open-with "$target"
      ;;
    *"Open containing folder")
      _act open-folder "$target"
      ;;
    *"Open in terminal")
      _act open-terminal "$target"
      ;;
    *"Open as root")
      _act open-root "$target"
      ;;
    *"Open"$'\n'*|*"Open")
      _act open "$target"
      ;;
    *"Copy path")
      _act copy-path "$target"
      ;;
    *"Copy file")
      _act copy-file "$target"
      ;;
    *"Previous versions"*)
      _act prev-versions "$target"
      ;;
    *"Extract here")
      _act extract-here "$target"
      ;;
    *"Extract to folder")
      _act extract-to "$target"
      ;;
    *"Create archive")
      _act create-archive "$target"
      ;;
    *"Rename"*)
      _act rename "$target"
      ;;
    *"Set as wallpaper")
      _act wallpaper "$target"
      ;;
    *"Scan with Hemera")
      _act scan "$target"
      ;;
    *"Move to Trash")
      _act trash "$target"
      ;;
    *"Delete permanently")
      _act delete "$target"
      ;;
    *"Properties")
      _act properties "$target"
      ;;
  esac
}

case "$MODE" in
  act)       _act "${2:-}" "${3:-}" ;;
  main)      _main_menu ;;
  wallpaper) _wallpaper_menu ;;
  sort)      _sort_menu ;;
  display)   _settings Display ;;
  icon)      _icon_menu "${2:-}" ;;
  dismiss)   _dismiss ;;
  *)         echo "unknown mode: $MODE" >&2; exit 2 ;;
esac
