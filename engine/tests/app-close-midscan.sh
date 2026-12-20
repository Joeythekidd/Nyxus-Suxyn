#!/usr/bin/env bash
# App-level repro of the 12-09 core: the real player, a library of 600 new files,
# the library write lock held by another connection (as the 2nd player did), and
# the window closed ~2.5 s in, mid-scan. Sealed like offscreen-play.sh.
#   app-close-midscan.sh <nyxus-media-app> <empty dir, short path: D-Bus socket names are limited>
# Exit 0 + a fast close = fixed. Before the fix: exit 134, "QThread: Destroyed while thread ...".
set -uo pipefail
APP="$(readlink -f "$1")"; WORK="$2"; mkdir -p "$WORK"; [[ -z "$(ls -A "$WORK")" ]] || exit 2
WORK="$(cd "$WORK" && pwd)"; H="$WORK/home"; RT="$WORK/run"
mkdir -p "$H/Music" "$RT" "$WORK/no-services"; chmod 700 "$RT"
cat > "$WORK/bus.conf" <<BUSCONF
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:dir=$RT</listen><servicedir>$WORK/no-services</servicedir>
<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>
BUSCONF
printf 'wait 1000\njs Qt.quit()\n' > "$WORK/quit.script"
run() { env -i PATH=/usr/bin:/bin LANG=C.UTF-8 HOME="$H" XDG_RUNTIME_DIR="$RT" XDG_CONFIG_HOME="$H/.config" \
        XDG_DATA_HOME="$H/.local/share" XDG_CACHE_HOME="$H/.cache" QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 \
        NYXUS_MEDIA_AO=null NYXUS_MEDIA_NO_LOUDNESS_SCAN=1 NYXUS_MEDIA_SCRIPT="$WORK/quit.script" NYXUS_MEDIA_SCRIPT_START=1500 \
        NYXUS_MEDIA_BENCH=1 NYXUS_MEDIA_EXIT_AFTER=1 \
        dbus-run-session --config-file="$WORK/bus.conf" -- "$APP" > "$1" 2>&1; echo $?; }
# 1. create the library (empty Music), normal close
echo "prepare exit=$(run "$WORK/prepare.log")"
DB="$H/.local/share/nyxus/media/library.db"; [[ -f "$DB" ]] || { echo "no db created"; exit 1; }
# 2. 600 new tracks
python3 -I - "$H/Music/Album" <<'PY'
import sys, os, wave, math, struct
d=sys.argv[1]; os.makedirs(d, exist_ok=True)
for i in range(600):
    w=wave.open(os.path.join(d, "tone-%03d.wav" % i), "wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(8000)
    w.writeframes(b"".join(struct.pack("<h", int(3000*math.sin(2*math.pi*(440+i)*t/8000))) for t in range(2000))); w.close()
PY
# 3. hold the write lock for 40 s, as the second player did
python3 -I - "$DB" > "$WORK/blocker.log" 2>&1 <<'PY' &
import sys, sqlite3, time
c=sqlite3.connect(sys.argv[1], isolation_level=None, timeout=5); c.execute("BEGIN IMMEDIATE")
c.execute("INSERT INTO tracks(path,title,mtime,size) VALUES('/nowhere/x.flac','x',1,1)"); print("locked", flush=True)
time.sleep(40); c.execute("ROLLBACK")
PY
blk=$!
sleep 1; cat "$WORK/blocker.log"
# 4. open the player, close it a few s in (scan blocked on the lock). New builds quit from
#    the script (2.5 s); the 12-07 build has no script driver, so it quits when its
#    start-up bench finishes (NYXUS_MEDIA_BENCH + EXIT_AFTER), also mid-scan.
t0=$(date +%s%N); rc=$(run "$WORK/close.log"); t1=$(date +%s%N)
echo "close-midscan exit=$rc  wall=$(( (t1-t0)/1000000 )) ms"
grep -E 'QThread|scan did not stop|Nyxus Media 20|Nyxus Media [0-9]' "$WORK/close.log"
kill "$blk" 2>&1; wait "$blk" 2>/dev/null
