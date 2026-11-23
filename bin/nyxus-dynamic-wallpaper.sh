#!/usr/bin/env bash
# NYXUS Dynamic / time-of-day wallpaper picker.
#
# Reads ~/.config/nyxus/dynamic-wallpaper.conf for the chosen "set"
# and applies the appropriate image based on local time:
#   05:00–09:00 → dawn
#   09:00–17:00 → day
#   17:00–20:00 → dusk
#   20:00–05:00 → night
#
# Config (key=value, # comments):
#   set=alien|custom   (legacy cosmos|darkmirror|watercolor → alien)
#   custom_dawn=/path/to/img.png   (custom set only)
#   custom_day=...
#   custom_dusk=...
#   custom_night=...
#
# Driven by the nyxus-dynamic-wallpaper.timer (hourly + on boot).
# Delegates the actual paint to nyxus-set-wallpaper.sh so every
# backend (swww/swaybg/hyprpaper/feh) is tried.
#
# © 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
set -u
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"

CONF="${CONFIG_HOME}/nyxus/dynamic-wallpaper.conf"
LOG_DIR="${CACHE_HOME}/nyxus"
LOG="$LOG_DIR/dynamic-wallpaper.log"
mkdir -p "$LOG_DIR"
ts() { date '+%Y-%m-%d %H:%M:%S'; }
say() { printf '%s dyn-wp: %s\n' "$(ts)" "$*" >> "$LOG"; }

# Sprint G hardening: timer can fire ~1min after boot, before the user
# has a graphical session. Without WAYLAND_DISPLAY/DISPLAY the wallpaper
# backends (swww/swaybg/hyprpaper/feh) will fail. No-op cleanly so the
# next hourly tick can do the actual work once the session is up.
if [ -z "${WAYLAND_DISPLAY:-}" ] && [ -z "${DISPLAY:-}" ]; then
  say "no graphical session yet — skipping (will retry next tick)"
  exit 0
fi

[ -f "$CONF" ] || { say "no config — exiting"; exit 0; }

set_name="alien"
custom_dawn=""; custom_day=""; custom_dusk=""; custom_night=""
while IFS='=' read -r k v; do
  k="${k%%[[:space:]]*}"; k="${k##[[:space:]]*}"
  v="${v%%[[:space:]]*}"; v="${v##[[:space:]]*}"
  case "$k" in
    ''|\#*) continue;;
    set)           set_name="$v";;
    custom_dawn)   custom_dawn="$v";;
    custom_day)    custom_day="$v";;
    custom_dusk)   custom_dusk="$v";;
    custom_night)  custom_night="$v";;
  esac
done < "$CONF"

hour=$(date +%H)
hour=${hour#0}
if   [ "$hour" -ge 5  ] && [ "$hour" -lt 9  ]; then phase="dawn"
elif [ "$hour" -ge 9  ] && [ "$hour" -lt 17 ]; then phase="day"
elif [ "$hour" -ge 17 ] && [ "$hour" -lt 20 ]; then phase="dusk"
else phase="night"
fi

# Built-in sets — keys are short names matched by nyxus-set-wallpaper.sh
# in $WALL_DIR/nyxus-bg-<name>.png.
case "$set_name" in
  alien|cosmos|darkmirror|watercolor|"")
    # GALAXY only — old set names alias here so stale configs cannot
    # resurrect deleted cinematic / cream walls.
    # 2026-08-08: this map was the previous generation, and [dusk] named
    # "graffiti-space" -- a wallpaper deleted on 2026-07-30. Dusk had been
    # resolving to nothing for over a week: the wallpaper simply did not
    # change at dusk and nothing reported an error.
    #
    # Now the Suxyn set, chosen so the arc reads as a day: the horizon at
    # dawn, the galaxy sky through the day (the owner's 08-09 "one galaxy sky"
    # ruling, WIP-208 — the rose hero is retired from the default arc), the
    # liquid horizon at dusk, the
    # twin moons at night. Every name is in theme/wall-rotation.list, which
    # gate 13c checks against.
    declare -A imgs=(
      [dawn]="suxyn-horizon-sweep" [day]="suxyn-voyage-galaxy"
      [dusk]="suxyn-liquid-horizon" [night]="suxyn-twin-moons")
    ;;
  custom)
    declare -A imgs=(
      [dawn]="$custom_dawn" [day]="$custom_day"
      [dusk]="$custom_dusk" [night]="$custom_night")
    ;;
  *)
    say "ERROR: unknown set '$set_name'"
    exit 1
    ;;
esac

target="${imgs[$phase]:-}"
if [ -z "$target" ]; then
  say "ERROR: no image configured for phase=$phase set=$set_name"
  exit 1
fi

say "phase=$phase set=$set_name target=$target"
exec nyxus-set-wallpaper.sh "$target"
