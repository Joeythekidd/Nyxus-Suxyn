#!/usr/bin/env bash
# test-p1-a11y1.sh — P1-A11y1 (T-0019) part 3: the colour-vision filter comes back at every sign-in.
#
# bin/nyxus-session-start makes ~/.config/nyxus/shader.state agree with settings.json
# (colour_vision_filter / colour_vision_severity) BEFORE Hyprland starts, and the existing
# `exec-once = nyxus-shader restore` applies it. Every case runs the REAL nyxus-session-start inside
# bubblewrap (read-only /, empty /run and /tmp, no network, throwaway HOME whose ~/.local/bin holds log-only
# stand-ins; start-hyprland records that it was started instead of starting anything), then checks the
# state file. The last cases run the REAL bin/nyxus-shader restore against a stand-in hyprctl, so the line
# written here is shown to be one restore turns into the colour-vision shader.
# Needs: bwrap, python3. Exit 0 = all pass.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SS="${NYXUS_SESSION_START:-$HERE/bin/nyxus-session-start}"
SHADER="$HERE/bin/nyxus-shader"
command -v bwrap >/dev/null || { echo "SKIP: bwrap not installed"; exit 0; }
SB="$(mktemp -d "${TMPDIR:-/tmp}/p1a11y1.XXXXXX")"
trap 'chmod -R u+w "$SB"; rm -rf "$SB"' EXIT
pass=0; fail=0
ok()  { echo "PASS  $*"; pass=$((pass+1)); }
bad() { echo "FAIL  $*"; fail=$((fail+1)); }

CFG="$SB/hm/.config/nyxus"
setup() {     # setup SETTINGS_JSON_OR_- STATE_OR_-
  if [ -d "$SB/hm" ]; then chmod -R u+w "$SB/hm"; fi
  rm -rf "$SB/hm"
  mkdir -p "$SB/hm/.local/bin" "$SB/hm/.local/state/nyxus" "$SB/hm/.cache" "$CFG"
  local b="$SB/hm/.local/bin"
  for t in dbus-update-activation-environment gsettings nyxus-publish-look nyxus-gpu-probe lspci nyxus-hypr-launch \
           nyxus-safe-keycheck nyxus-compositor-gpu nyxus-resolve-home-paths; do
    printf '#!/bin/sh\necho "%s $*" >> "$HOME/stub.log"\nexit 1\n' "$t" > "$b/$t"; chmod +x "$b/$t"
  done
  printf '#!/bin/sh\necho started > "$HOME/started"\nexit 0\n' > "$b/start-hyprland"; chmod +x "$b/start-hyprland"
  [ "$1" = - ] || printf '%s\n' "$1" > "$CFG/settings.json"
  [ "$2" = - ] || printf '%s\n' "$2" > "$CFG/shader.state"
}
run() {   # run [K=V ...]
  local envs=(); while [ $# -gt 0 ]; do envs+=(--setenv "${1%%=*}" "${1#*=}"); shift; done
  rm -f "$SB/hm/started"
  bwrap --ro-bind / / --dev /dev --proc /proc --tmpfs /run --tmpfs /tmp --bind "$SB" "$SB" \
        --unshare-net --unshare-ipc --die-with-parent --clearenv \
        --setenv HOME "$SB/hm" --setenv PATH "/usr/bin" --setenv USER tester \
        --setenv NYXUS_SAFE_KEYCHECK 0 \
        --setenv DBUS_SESSION_BUS_ADDRESS unix:path=/nonexistent "${envs[@]}" \
        bash "$SS" </dev/null >"$SB/out" 2>"$SB/err"
  echo $?
}
state() { cat "$CFG/shader.state" 2>&1; }
started() { [ -f "$SB/hm/started" ]; }
check() {   # check NAME SETTINGS STATE WANT_STATE [ENV...]
  local name="$1" set="$2" st="$3" want="$4"; shift 4
  setup "$set" "$st"
  local rc; rc=$(run "$@")
  if [ "$rc" = 0 ] && started && [ "$(state)" = "$want" ]; then ok "$name -> '$want'"
  else bad "$name: rc=$rc started=$(started && echo y || echo n) state='$(state)' want='$want' err=$(head -c 400 "$SB/err")"; fi
}

check "filter on, no state file (settings restored from a backup)" \
      '{"colour_vision_filter":"protanopia","colour_vision_severity":0.5}' - "colorblind:protanopia:0.50"
check "filter on, state says off (Super+Shift+O)" \
      '{"colour_vision_filter":"deuteranopia","colour_vision_severity":0.85}' off "colorblind:deuteranopia:0.85"
check "filter on, strength changed since the state was written" \
      '{"colour_vision_filter":"tritanopia","colour_vision_severity":1}' "colorblind:tritanopia:0.40" "colorblind:tritanopia:1.00"
check "filter on beats an artistic look at sign-in" \
      '{"colour_vision_filter":"protanopia"}' ember "colorblind:protanopia:0.70"
check "strength absent -> the page default 0.70" \
      '{"colour_vision_filter":"protanopia"}' - "colorblind:protanopia:0.70"
check "strength out of range is clamped" \
      '{"colour_vision_filter":"protanopia","colour_vision_severity":7}' - "colorblind:protanopia:1.00"
check "strength not a number -> 0.70" \
      '{"colour_vision_filter":"protanopia","colour_vision_severity":"lots"}' - "colorblind:protanopia:0.70"
check "strength true (a bool) -> 0.70" \
      '{"colour_vision_filter":"protanopia","colour_vision_severity":true}' - "colorblind:protanopia:0.70"
check "filter off, colorblind left-over in the state -> off" \
      '{"colour_vision_filter":"off"}' "colorblind:deuteranopia:0.70" "off"
check "filter key absent: a terminal-set correction is kept (VER-0059)" \
      '{"reduced_motion":true}' "colorblind:protanopia:0.70" "colorblind:protanopia:0.70"
check "filter key null: same as absent" \
      '{"colour_vision_filter":null}' "colorblind:deuteranopia:0.40" "colorblind:deuteranopia:0.40"
check "filter key absent, strength set: nothing to apply" \
      '{"colour_vision_severity":0.9}' off "off"
check "strength 0 is off (nyxus-shader treats 0.00 as off)" \
      '{"colour_vision_filter":"protanopia","colour_vision_severity":0}' "colorblind:protanopia:0.70" "off"
check "filter off leaves an artistic look alone" \
      '{"colour_vision_filter":"off"}' noir "noir"
check "unknown mode is off" \
      '{"colour_vision_filter":"rainbow; rm -rf /"}' "colorblind:protanopia:0.70" "off"
check "no settings file: state untouched" - ember "ember"
check "settings not JSON: state untouched, sign-in goes on" '{"colour_vision_filter": "protan' "colorblind:protanopia:0.30" "colorblind:protanopia:0.30"
check "settings is a JSON list: state untouched" '["colour_vision_filter"]' crt "crt"
check "NYXUS_COLOUR_VISION_SYNC=0 turns it off" \
      '{"colour_vision_filter":"protanopia"}' off "off" NYXUS_COLOUR_VISION_SYNC=0

# a write that cannot happen must not stop the sign-in
setup '{"colour_vision_filter":"protanopia"}' off
chmod 0555 "$CFG"
rc=$(run)
chmod 0755 "$CFG"
[ "$rc" = 0 ] && started && [ "$(state)" = off ] && ok "unwritable config dir: Hyprland still starts, state unchanged" \
  || bad "unwritable: rc=$rc state='$(state)' err=$(head -c 300 "$SB/err")"
left=$(find "$CFG" -maxdepth 1 -name '.shader.state.*' | wc -l)
[ "$left" = 0 ] && ok "no temp file left behind" || bad "a temp file was left behind ($left)"

# shader.state is a directory: nothing replaced, sign-in goes on
setup '{"colour_vision_filter":"protanopia"}' -
mkdir "$CFG/shader.state"
rc=$(run)
[ "$rc" = 0 ] && started && [ -d "$CFG/shader.state" ] && ok "state path is a directory: left alone, Hyprland starts" \
  || bad "state dir: rc=$rc"

# the write is logged to the session log, not the tty
setup '{"colour_vision_filter":"protanopia","colour_vision_severity":0.5}' off
rc=$(run)
grep -q 'colour vision state -> colorblind:protanopia:0.50 (was off)' "$SB/hm/.cache/nyxus/hyprland-session.log" \
  && ok "the change is recorded in hyprland-session.log" || bad "no log line: $(cat "$SB/hm/.cache/nyxus/hyprland-session.log" 2>&1 | head -5)"
[ ! -s "$SB/out" ] && ok "nothing printed on the VT" || bad "stdout: $(head -c 200 "$SB/out")"
mode=$(stat -c %a "$CFG/shader.state"); [ "$mode" = 644 ] && ok "state file mode 644" || bad "state mode $mode"

# nothing to do: the file is not rewritten (same inode)
setup '{"colour_vision_filter":"protanopia","colour_vision_severity":0.5}' "colorblind:protanopia:0.50"
ino1=$(stat -c %i "$CFG/shader.state"); run >/dev/null; ino2=$(stat -c %i "$CFG/shader.state")
[ "$ino1" = "$ino2" ] && ok "already in step: file not rewritten" || bad "rewritten although equal"

# ── end to end: the real nyxus-shader restore turns the written line into the colour-vision shader ──
e2e() {   # e2e SETTINGS STATE -> prints the screen_shader hyprctl was handed
  setup "$1" "$2"; run >/dev/null
  local b="$SB/e2e-bin"; rm -rf "$b"; mkdir -p "$b"
  printf '#!/bin/sh\necho "$*" >> "%s/hyprctl.log"\n' "$SB" > "$b/hyprctl"
  printf '#!/bin/sh\nexit 0\n' > "$b/notify-send"
  chmod +x "$b/hyprctl" "$b/notify-send"; rm -f "$SB/hyprctl.log"
  HOME="$SB/hm" XDG_CONFIG_HOME="$SB/hm/.config" PATH="$b:/usr/bin" bash "$SHADER" restore >/dev/null
  cat "$SB/hyprctl.log"
}
got=$(e2e '{"colour_vision_filter":"deuteranopia","colour_vision_severity":0.6}' off)
glsl="$SB/hm/.config/hypr/shaders/nyxus-colour-vision.glsl"
[ "$got" = "keyword decoration:screen_shader $glsl" ] && ok "restore applies the colour-vision shader" || bad "restore handed hyprctl: $got"
grep -q 'const float severity = 0.60;' "$glsl" && grep -q '0.9513092' "$glsl" \
  && ok "the shader is deuteranopia at 60 %" || bad "shader body: $(grep -n 'severity\|0.95' "$glsl" 2>&1 | head -3)"
got=$(e2e '{"colour_vision_filter":"off"}' "colorblind:protanopia:0.70")
[ "$got" = "keyword decoration:screen_shader [[EMPTY]]" ] && ok "filter switched off: restore clears the screen shader" || bad "off restore: $got"

echo "── test-p1-a11y1: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
