#!/bin/bash
# test-mono-audio.sh [WORKDIR] — measures nyxus-mono-audio (repo bin/) on a PRIVATE PipeWire (m-42, verify D2).
#
# Never touches the real session's audio: its own HOME, XDG_* and runtime dir under WORKDIR, D-Bus pointed at
# nothing, every WirePlumber device monitor (ALSA, Bluetooth, ...) disabled, and only null sinks. Before a single
# sample is played it checks that the server it talks to lives in WORKDIR and that every sink is one of its own
# null sinks; anything else aborts. It stops only the PIDs it started.
#
# Checks: a LEFT-only and a RIGHT-only stereo tone played into the Mono-audio sink both come out on BOTH channels
# of the sink behind it (a fake "easyeffects_sink"), at equal level (RMS within 10 %); `off` restores the default
# sink and ends the loopback. Exit 0 = pass, 1 = fail, 77 = skipped (PipeWire tools missing).
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# T-0049 / F-D3-07: the helper ships from the repo's bin/. In the repo that is two folders up; a shell tree on its
# own (~/.config/quickshell) has no bin/ beside it, so there the installed command is measured.
MONO="${NYXUS_MONO_AUDIO:-$HERE/../../bin/nyxus-mono-audio}"
[ -x "$MONO" ] || MONO="$(command -v nyxus-mono-audio 2>/dev/null || true)"
[ -n "$MONO" ] && [ -x "$MONO" ] || { echo "SKIP: nyxus-mono-audio not found (repo bin/ or PATH)"; exit 77; }
for t in pipewire wireplumber pipewire-pulse pw-loopback pw-cat pw-record pactl python3; do
    command -v "$t" >/dev/null || { echo "SKIP: $t missing"; exit 77; }
done
W="${1:-$(mktemp -d "${TMPDIR:-$HOME/.cache}/test-mono.XXXXXX")}"; mkdir -p "$W"; W="$(cd "$W" && pwd)"
export HOME="$W/home" XDG_RUNTIME_DIR="$W/rt" XDG_CONFIG_HOME="$W/cfg" XDG_STATE_HOME="$W/state" XDG_DATA_HOME="$W/data"
export DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent DISPLAY='' WAYLAND_DISPLAY=''
unset PIPEWIRE_REMOTE PULSE_SERVER PIPEWIRE_RUNTIME_DIR PULSE_RUNTIME_PATH
mkdir -p "$HOME" "$XDG_RUNTIME_DIR" "$XDG_STATE_HOME" "$XDG_DATA_HOME" "$XDG_CONFIG_HOME/wireplumber/wireplumber.conf.d"
chmod 700 "$XDG_RUNTIME_DIR"
cat > "$XDG_CONFIG_HOME/wireplumber/wireplumber.conf.d/10-no-hardware.conf" <<'C'
wireplumber.profiles = {
  main = {
    monitor.alsa = disabled
    monitor.alsa-midi = disabled
    monitor.bluez = disabled
    monitor.bluez-midi = disabled
    monitor.libcamera = disabled
    monitor.v4l2 = disabled
  }
}
C
PIDS=()
cleanup() { local p; for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null; done; "$MONO" off >/dev/null 2>&1; }
trap cleanup EXIT
pipewire >"$W/pw.log" 2>&1 & PIDS+=($!); sleep 0.6
wireplumber >"$W/wp.log" 2>&1 & PIDS+=($!)
pipewire-pulse >"$W/pp.log" 2>&1 & PIDS+=($!); sleep 1.5
FAIL=0; ok(){ echo "PASS $*"; }; bad(){ echo "FAIL $*"; FAIL=1; }

# --- sandbox proof before any sound ---
srv=$(pactl info 2>&1 | sed -n 's/^Server String: //p')
case "$srv" in "$XDG_RUNTIME_DIR"/*) ok "pactl talks to the private server ($srv)";;
    *) echo "ABORT: pactl server is '$srv', not inside $XDG_RUNTIME_DIR"; exit 1;; esac
pactl load-module module-null-sink sink_name=easyeffects_sink channel_map=front-left,front-right >/dev/null
pactl set-default-sink easyeffects_sink; sleep 0.3
others=$(pactl list short sinks | awk '{print $2}' | grep -vxE 'easyeffects_sink|nyxus_mono_sink' || true)
[ -z "$others" ] || { echo "ABORT: a sink that is not ours exists: $others"; exit 1; }
ok "only private null sinks exist"

python3 -I - "$W" <<'P'
import math, struct, sys, wave
for name, side in (("left", 0), ("right", 1)):
    w = wave.open("%s/%s.wav" % (sys.argv[1], name), "wb"); w.setnchannels(2); w.setsampwidth(2); w.setframerate(48000)
    fr = bytearray()
    for i in range(48000 * 2):
        v = int(8000 * math.sin(2 * math.pi * 440 * i / 48000))
        fr += struct.pack("<hh", v if side == 0 else 0, v if side == 1 else 0)
    w.writeframes(bytes(fr)); w.close()
P

"$MONO" on || bad "nyxus-mono-audio on failed"
[ "$(pactl get-default-sink)" = nyxus_mono_sink ] && ok "on: Mono-audio is the default output" || bad "on: default is $(pactl get-default-sink)"
measure() {  # $1 = left|right -> prints "L R"
    timeout 4 pw-record -P stream.capture.sink=true --target easyeffects_sink --rate 48000 --channels 2 --format s16 "$W/rec-$1.wav" &
    local rp=$!; sleep 0.7
    timeout 3 pw-cat --playback --target nyxus_mono_sink "$W/$1.wav"; wait "$rp"
    python3 -I - "$W/rec-$1.wav" <<'P'
import math, struct, sys
d = open(sys.argv[1], "rb").read()[44:]; n = len(d) // 4; v = struct.unpack("<%dh" % (n * 2), d[:n * 4])
L, R = v[0::2], v[1::2]
rms = lambda x: math.sqrt(sum(a * a for a in x) / max(1, len(x)))
print("%.0f %.0f" % (rms(L), rms(R)))
P
}
for side in left right; do
    read -r L R < <(measure "$side")
    echo "   $side-only tone through Mono audio: RMS L=$L R=$R"
    python3 -I -c "import sys; L,R=$L,$R; sys.exit(0 if min(L,R) > 500 and abs(L-R) <= 0.1*max(L,R) else 1)" \
        && ok "$side-only tone comes out on BOTH channels at equal level" || bad "$side-only tone: L=$L R=$R"
done
"$MONO" off
[ "$(pactl get-default-sink)" = easyeffects_sink ] && ok "off: the previous default is back" || bad "off: default is $(pactl get-default-sink)"
sleep 0.3; pactl list short sinks | grep -q nyxus_mono_sink && bad "off: the mono sink is still there" || ok "off: the loopback is gone"
[ $FAIL = 0 ] && echo "MONO AUDIO: PASS" || echo "MONO AUDIO: FAIL"
exit $FAIL
