#!/usr/bin/env bash
set -uo pipefail
# NYXUS easter egg - "comet pulse". No key starts it since T-0208 (it was SUPER+SHIFT+X); run it by hand.
# Spins the window edge a full 3 turns around every window, then
# settles back to the edge as it was.
# Single-instance guarded so mashing the chord can't stack spinners.
LOCK=/tmp/.nyxus-galaxy-pulse.lock
exec 9>"$LOCK"
flock -n 9 || exit 0

# The stops of the edge the shell draws (hyprland.conf, col.active_border): white into black. It was a rose
# sweep until T-0208.
COLORS="rgba(ffffffc2) rgba(ffffff1a) rgba(050407ff)"

notify-send -u low -t 2600 "◤ X ◥ COMET PULSE" "the galaxy turns" 2>/dev/null

# 3 revolutions, 15deg per step, ~24ms per step = ~1.7s of spin
for _ in 1 2 3; do
  for ((deg = 270; deg < 630; deg += 15)); do
    hyprctl --batch "keyword general:col.active_border $COLORS $((deg % 360))deg" >/dev/null
    sleep 0.024
  done
done

hyprctl keyword general:col.active_border "$COLORS 45deg" >/dev/null
