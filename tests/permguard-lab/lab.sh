#!/usr/bin/env bash
# Runs INSIDE the sealed lab of scripts/test-nyxus-permguard (/lab/src = the build source read-only,
# /lab/out = scratch). Prints RESULT lines the test checks.
G=/lab/src/bin/nyxus-permguard; O=/lab/out
pipewire -c /lab/src/tests/permguard-lab/pipewire.conf > $O/pw.log 2>&1 & PWP=$!
for _ in {1..50}; do [ -S /run/lab/pipewire-0 ] && break; sleep 0.1; done
mkdir -p $HOME; wireplumber > $O/wp.log 2>&1 & WPP=$!
trap 'kill $GP $WPP $PWP 2>/dev/null' EXIT
sleep 1.5
python3 -I $G deny mic "Denied Recorder"; python3 -I $G deny camera DeniedCam; python3 -I $G deny screen DeniedShare
python3 -I $G run > $O/guard.log 2>&1 & GP=$!
sleep 1
rec() { exec pw-record --rate 48000 --channels 1 --format s16 -P "{ application.name = \"$1\" }" "$2"; }
nz() { python3 -I -c 'import wave,sys,array; w=wave.open(sys.argv[1]); a=array.array("h", w.readframes(w.getnframes())); h=len(a)//2
if sys.argv[2]=="halves": print("first", sum(1 for x in a[:h] if x), "second", sum(1 for x in a[h:] if x), "of", h)
else: print(sys.argv[1].rsplit("/",1)[1], "frames", len(a), "nonzero", sum(1 for x in a if x), "peak", max((abs(x) for x in a), default=0), "first-nonzero-at", next((i for i,x in enumerate(a) if x), -1))' "$@"; }
# 1. an allowed and a denied recorder at the same time; 2. the denied one unmutes itself half-way
rec "Allowed Recorder" $O/allowed.wav & A=$!
rec "Denied Recorder" $O/denied.wav & D=$!
sleep 2
DID=$(python3 -I $G status --json | python3 -I -c 'import json,sys; print([s["id"] for s in json.load(sys.stdin)["streams"] if s["app"]=="Denied Recorder"][0])')
timeout 5 pw-cli set-param "$DID" Props '{ mute: false }' < /dev/null > /dev/null; sleep 1
echo "RESULT self-unmute muted=$(python3 -I $G status --json | python3 -I -c 'import json,sys; print([s["muted"] for s in json.load(sys.stdin)["streams"] if s["app"]=="Denied Recorder"][0])')"
sleep 1; kill -TERM $A $D; wait $A $D 2>/dev/null
echo "RESULT $(nz $O/allowed.wav one)"; echo "RESULT $(nz $O/denied.wav one)"
# 3. allowed again while it records: the second half has sound
rec "Denied Recorder" $O/again.wav & D=$!
sleep 1.5; python3 -I $G allow mic "Denied Recorder" > /dev/null; sleep 1.5
kill -TERM $D; wait $D 2>/dev/null
echo "RESULT allowed-again $(nz $O/again.wav halves)"
# 3b. denied again, then 8 fresh starts of the denied app: not one sample may get through at the start
python3 -I $G deny mic "Denied Recorder" > /dev/null; sleep 0.5
leak=0
for k in 1 2 3 4 5 6 7 8; do
  rec "Denied Recorder" $O/start$k.wav & D=$!
  sleep 0.8; kill -TERM $D; wait $D 2>/dev/null
  n=$(python3 -I -c 'import wave,sys,array; w=wave.open(sys.argv[1]); a=array.array("h", w.readframes(w.getnframes())); print(sum(1 for x in a if x))' $O/start$k.wav)
  leak=$((leak + n))
done
echo "RESULT fresh-starts 8 nonzero-total $leak"
# 4. camera + screen share (linked by hand, as a session manager would)
gst-inspect-1.0 pipewiresrc > /dev/null 2>&1   # builds GStreamer's plugin cache in the fresh HOME (seconds) before timing anything
grab() {   # $1 app, $2 source node, $3 seconds to wait for 30 frames (an allowed app gets them in ~3 s)
  timeout "$3" gst-launch-1.0 -q pipewiresrc autoconnect=false client-name="$1" num-buffers=30 \
     stream-properties="props,application.name=$1,node.name=$1,media.class=Stream/Input/Video" ! fakesink > $O/gst-$1.log 2>&1 &
  local P=$! IN=""
  for _ in {1..150}; do IN=$(timeout 2 pw-link -i < /dev/null | grep -m1 "^$1:") && break; sleep 0.1; done
  timeout 2 pw-link "$2:capture_1" "$IN" < /dev/null; local lrc=$?
  wait $P; local rc=$?
  echo "RESULT video $1 rc=$rc (port ${IN:-none}, link rc $lrc)"
  [ $rc = 0 ] || { echo "   gst: $(head -c 300 $O/gst-$1.log | tr '\n' ' ')"; timeout 2 pw-link -l < /dev/null | grep -A1 "$2" | head -4; }
}
grab AllowedCam fence-camera 20; grab DeniedCam fence-camera 8; grab AllowedShare xdph-streaming-1 20; grab DeniedShare xdph-streaming-1 8
# 5. (D1) switched back ON while the app is NOT running: WirePlumber remembered the guard's mute for it;
#    the guard clears that, so the app's next recording has sound
wpmute() { python3 -I -c 'import sys,re
for ln in open(sys.argv[1]):
    if ln.startswith("Input/Audio:application.name:"+sys.argv[2].replace(" ","\\s")+"="):
        m=re.search(r"\"mute\":(true|false)", ln); print(m.group(1) if m else "?"); break
else: print("none")' $HOME/.local/state/wireplumber/stream-properties "$1"; }
python3 -I $G deny mic "Sticky App" > /dev/null; sleep 0.5
rec "Sticky App" $O/sticky-a.wav & S=$!; sleep 1.5; kill -TERM $S; wait $S 2>/dev/null; sleep 1.5
echo "RESULT sticky remembered-after-deny mute=$(wpmute 'Sticky App')"
python3 -I $G allow mic "Sticky App" > /dev/null; sleep 3
echo "RESULT sticky remembered-after-allow mute=$(wpmute 'Sticky App')"
rec "Sticky App" $O/sticky-b.wav & S=$!; sleep 1.5; kill -TERM $S; wait $S 2>/dev/null
echo "RESULT sticky-denied $(nz $O/sticky-a.wav one)"; echo "RESULT sticky-allowed $(nz $O/sticky-b.wav one)"
# 6. (D1) the same across WirePlumber restarts: deny, record, WirePlumber restarts, allow, WirePlumber restarts, record
python3 -I $G deny mic "Restart App" > /dev/null; sleep 0.5
rec "Restart App" $O/rs-a.wav & S=$!; sleep 1.5; kill -TERM $S; wait $S 2>/dev/null; sleep 1.5
kill -TERM $WPP; wait $WPP 2>/dev/null; wireplumber > $O/wp2.log 2>&1 & WPP=$!; sleep 2
echo "RESULT restart remembered-after-deny mute=$(wpmute 'Restart App')"
python3 -I $G allow mic "Restart App" > /dev/null; sleep 3
kill -TERM $WPP; wait $WPP 2>/dev/null; wireplumber > $O/wp3.log 2>&1 & WPP=$!; sleep 2
echo "RESULT restart remembered-after-allow mute=$(wpmute 'Restart App')"
rec "Restart App" $O/rs-b.wav & S=$!; sleep 1.5; kill -TERM $S; wait $S 2>/dev/null
echo "RESULT restart-denied $(nz $O/rs-a.wav one)"; echo "RESULT restart-allowed $(nz $O/rs-b.wav one)"
# 7. the owner's OWN mute of an app that was never switched off is left alone
rec "Own App" $O/own-a.wav & S=$!; sleep 1
OID=$(python3 -I $G status --json | python3 -I -c 'import json,sys; print([s["id"] for s in json.load(sys.stdin)["streams"] if s["app"]=="Own App"][0])')
timeout 5 pw-cli set-param "$OID" Props '{ mute: true }' < /dev/null > /dev/null; sleep 1; kill -TERM $S; wait $S 2>/dev/null; sleep 1.5
rec "Own App" $O/own-b.wav & S=$!; sleep 1.5; kill -TERM $S; wait $S 2>/dev/null
echo "RESULT own-mute-kept $(nz $O/own-b.wav one) remembered mute=$(wpmute 'Own App')"
# 8. (D1, undo path) the guard is stopped for good: `release` gives every app it muted its sound back
python3 -I $G deny mic "Gone App" > /dev/null; sleep 0.5
rec "Gone App" $O/gone-a.wav & S=$!; sleep 1.5; kill -TERM $S; wait $S 2>/dev/null; sleep 1.5
kill -TERM $GP; wait $GP 2>/dev/null; GP=
python3 -I $G release > $O/release.txt 2>&1; echo "RESULT release rc=$? $(tr '\n' ' ' < $O/release.txt)"
sleep 1.5
echo "RESULT gone remembered-after-release mute=$(wpmute 'Gone App') denied-recorder mute=$(wpmute 'Denied Recorder')"
rec "Gone App" $O/gone-b.wav & S=$!; sleep 1.5; kill -TERM $S; wait $S 2>/dev/null
echo "RESULT gone-denied $(nz $O/gone-a.wav one)"; echo "RESULT gone-after-release $(nz $O/gone-b.wav one)"
# 9. (D2) no child outlives the guard, on SIGTERM and on SIGKILL
for sig in TERM KILL; do
  python3 -I $G run > $O/g-$sig.log 2>&1 & GP=$!; sleep 1.5
  kids=$(for p in /proc/[0-9]*; do [ "$(awk '{print $4}' $p/stat 2>/dev/null)" = "$GP" ] && echo "${p#/proc/}:$(cat $p/comm 2>/dev/null)"; done | tr '\n' ' ')
  kill -$sig $GP; wait $GP 2>/dev/null; GP=; sleep 1
  alive=""; for k in $kids; do [ -d /proc/${k%%:*} ] && alive="$alive $k"; done
  echo "RESULT children SIG$sig before [${kids% }] alive-after [${alive# }]"
done

echo "== guard log"; cat $O/guard.log
