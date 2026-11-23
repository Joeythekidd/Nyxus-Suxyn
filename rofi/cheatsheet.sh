#!/usr/bin/env bash
# NYXUS · keyboard shortcut cheat sheet.
#
# 2026-08-05 (ship audit). This script used to be three lines:
#
#     exec eww open --toggle hotkey-cheatsheet
#
# eww was deleted from this build on 2026-08-03, so the one surface that told
# a new user what any key does had been a dead end since then — and the tour
# (`nyxus-tour`) still points people at it. On a build whose hard rule is that
# a non-technical user never opens a terminal, "how do I find out what the
# keys do" cannot answer with nothing.
#
# It reads the shortcuts out of the live Hyprland config instead of carrying a
# hand-written copy, because a hand-written list is wrong the first time
# somebody edits a bind and nobody notices for a month. The bind lines and
# their preceding comments are the source of truth; this only formats them.
set -euo pipefail

CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/hypr"
THEME="${XDG_CONFIG_HOME:-$HOME/.config}/rofi/launcher.rasi"

# hyprland.conf plus every shard it sources. nyxus-safemode.conf is skipped on
# purpose: it is a standalone recovery profile that is never sourced into this
# session, so listing its keys here would promise chords that do nothing.
readarray -t FILES < <(
  printf '%s\n' "${CONF_DIR}/hyprland.conf"
  find "${CONF_DIR}/conf.d" -name '*.conf' ! -name 'nyxus-safemode.conf' \
    2>/dev/null | sort
)

rows() {
  # The ACTION is what a bind actually does, so that is what is shown. An
  # earlier draft of this used the comment above each bind as the description
  # and it was wrong on a third of them — comments drift, section headers got
  # picked up as descriptions, and several binds have no comment at all. The
  # dispatcher and its argument cannot drift from the bind, because they are
  # the bind.
  awk '
    /^[[:space:]]*bind[a-z]*[[:space:]]*=/ {
      line = $0
      sub(/^[[:space:]]*bind[a-z]*[[:space:]]*=[[:space:]]*/, "", line)
      n = split(line, f, ",")
      if (n < 3) next
      mods = f[1]; key = f[2]; dispatch = f[3]
      for (i = 1; i <= 3; i++) gsub(/^[[:space:]]+|[[:space:]]+$/, "", f[i])
      mods = f[1]; key = f[2]; dispatch = f[3]
      gsub(/\$mod/, "Super", mods)
      combo = (mods == "") ? key : mods " + " key

      if (dispatch == "exec") {
        # Everything after the third comma is the command line.
        cmd = line
        sub(/^([^,]*,){3}[[:space:]]*/, "", cmd)
        # A wrapper adds nothing a reader wants; show what it runs.
        sub(/^sh -c ./, "", cmd)
        sub(/^\/usr\/local\/bin\//, "", cmd)
        action = cmd
      } else if (n > 3) {
        arg = f[4]
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", arg)
        action = dispatch " " arg
      } else {
        action = dispatch
      }
      if (length(action) > 64) action = substr(action, 1, 61) "..."
      printf "%-26s %s\n", combo, action
    }
  ' "$@"
}

LIST="$(rows "${FILES[@]}" | grep -v '^[[:space:]]*$' | sort -u)"

if [[ -z "${LIST}" ]]; then
  notify-send "NYXUS Shortcuts" \
    "No keybinds found under ${CONF_DIR} — the config may not be installed." \
    2>/dev/null || true
  exit 1
fi

# -dmenu with no action: this is a reference, not a launcher. Selecting a row
# copies the chord, which is the only thing anyone wants to do with it.
PICK="$(printf '%s\n' "${LIST}" \
  | rofi -dmenu -i -p "Shortcuts" -theme "${THEME}" -lines 20 || true)"

if [[ -n "${PICK}" ]] && command -v wl-copy >/dev/null 2>&1; then
  printf '%s' "${PICK%% *}" | wl-copy
fi
