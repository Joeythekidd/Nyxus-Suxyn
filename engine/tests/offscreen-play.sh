#!/usr/bin/env bash
# Sealed launch + play proof for a built nyxus-media-app (M-16).
#
#   offscreen-play.sh <nyxus-media-app> <empty work dir>
#
# Never touches the desktop, the owner's library or any real audio device:
#   * env -i: no WAYLAND_DISPLAY / DISPLAY, QT_QPA_PLATFORM=offscreen
#   * HOME and XDG_RUNTIME_DIR inside <work dir>: no PipeWire / Pulse socket
#     can be found, and the library, settings and caches are throw-away
#   * a private D-Bus session (dbus-run-session): the real session bus, and the
#     owner's running player on it, are never seen
#   * NYXUS_MEDIA_AO=null: mpv's null output (silent, real clock)
# Checks: engine is mpv, a generated 440 Hz tone plays (status Playing,
# position advances), the window renders, a second launch hands over instead
# of starting a second engine, and quitting exits 0 with no QThread abort.
set -euo pipefail
APP="$(readlink -f "${1:?app binary}")"
WORK="${2:?empty work dir}"
mkdir -p "$WORK"
[[ -z "$(ls -A "$WORK")" ]] || { echo "refusing: $WORK is not empty" >&2; exit 2; }
WORK="$(cd "$WORK" && pwd)"
H="$WORK/home"; RT="$WORK/run"
mkdir -p "$H/Music/Test Artist/Test Album" "$H/.config/nyxus" "$RT" "$WORK/shots"
chmod 700 "$RT"
TONE="$H/Music/Test Artist/Test Album/01 Tone.flac"
ffmpeg -nostdin -hide_banner -loglevel error -f lavfi -i "sine=frequency=440:duration=30" \
       -metadata title="Tone 440" -metadata artist="Test Artist" -metadata album="Test Album" \
       -c:a flac "$TONE"

cat > "$WORK/play.script" <<'EOF'
wait 2500
js "A|" + Playback.engine + "|" + Playback.status + "|" + Playback.position + "|" + Playback.duration + "|" + Playback.currentPath
wait 3000
js "B|" + Playback.engine + "|" + Playback.status + "|" + Playback.position + "|" + Playback.duration + "|" + Playback.currentPath
shot window
wait 3000
js Qt.quit()
EOF

run_sealed() {
    env -i PATH="/usr/bin:/bin" LANG=C.UTF-8 HOME="$H" XDG_RUNTIME_DIR="$RT" \
        XDG_CONFIG_HOME="$H/.config" XDG_DATA_HOME="$H/.local/share" XDG_CACHE_HOME="$H/.cache" \
        QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 NYXUS_MEDIA_AO=null "$@"
}

# One private bus for both launches, so the second one can find the first.
# No service directories: nothing on this bus can be auto-started (a
# notification daemon, say) -- only the two copies of the player live on it.
mkdir -p "$WORK/no-services"
cat > "$WORK/bus.conf" <<BUSCONF
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <listen>unix:dir=$RT</listen>
  <servicedir>$WORK/no-services</servicedir>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
BUSCONF
run_sealed dbus-run-session --config-file="$WORK/bus.conf" -- bash -c '
    set -u
    WORK="$1"; APP="$2"; TONE="$3"
    NYXUS_MEDIA_SCRIPT="$WORK/play.script" NYXUS_MEDIA_SHOTS="$WORK/shots" \
        "$APP" "$TONE" > "$WORK/first.log" 2>&1 &
    first=$!
    sleep 1                       # inside the start-up gap: QML still loading
    "$APP" > "$WORK/second.log" 2>&1      # plain re-launch: must only raise the first
    echo "second_exit=$?" > "$WORK/second.exit"
    wait "$first"
    echo "first_exit=$?" > "$WORK/first.exit"
' _ "$WORK" "$APP" "$TONE"

echo "== first launch (plays, then quits)"; cat "$WORK/first.log"
echo "== second launch (must hand over)";  cat "$WORK/second.log"
cat "$WORK/first.exit" "$WORK/second.exit"

fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
A="$(grep -o '=> A|.*' "$WORK/first.log" | head -1 | cut -c4-)"
B="$(grep -o '=> B|.*' "$WORK/first.log" | head -1 | cut -c4-)"
IFS='|' read -r _ engA stA posA durA pathA <<<"$A"
IFS='|' read -r _ engB stB posB durB pathB <<<"$B"
check "sound engine is mpv"                     '[[ "$engA" == mpv ]]'
check "the tone is the current track"           '[[ "$pathA" == "$TONE" ]]'
check "status Playing"                          '[[ "$stA" == Playing && "$stB" == Playing ]]'
check "position advances ~3 s on the null sink" '(( posB - posA >= 2500 && posB - posA <= 3600 ))'
check "duration is the tone (30 s)"             '(( durA >= 29500 && durA <= 30500 ))'
check "window rendered offscreen"               '[[ -s "$WORK/shots/window.png" ]]'
check "second launch handed over"               'grep -q "already running; handed over" "$WORK/second.log"'
check "second launch exit 0"                    'grep -qx "second_exit=0" "$WORK/second.exit"'
check "only one engine started"                 '! grep -q "^Nyxus Media 20" "$WORK/second.log"'
check "quit exits 0"                            'grep -qx "first_exit=0" "$WORK/first.exit"'
check "no QThread abort"                        '! grep -q "QThread: Destroyed" "$WORK/first.log" "$WORK/second.log"'
echo "A: $A"; echo "B: $B"
[[ $fail == 0 ]] && echo PASS || echo FAIL
exit $fail
