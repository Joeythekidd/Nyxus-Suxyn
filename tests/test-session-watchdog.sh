#!/usr/bin/env bash
# test-session-watchdog.sh — sandbox test for bin/nyxus-session-watchdog (audit M-2).
# Everything runs inside a bubblewrap PID NAMESPACE with its own /proc: the watchdog can see and
# signal only the fakes this test starts, never the real compositor, shell or session.
#   · a fake `start-hyprland` that runs a fake `Hyprland` and, like the real one, relaunches it
#     with --safe-mode after an unclean exit; when it ends, the session ends (as greetd does);
#   · a fake `Hyprland` (comm "Hyprland") with Hyprland's lock file and IPC socket; it answers
#     j/version, logs every request (the on-screen notice), exits 0 on SIGTERM, and in "hang"
#     mode stops answering and ignores SIGTERM; SIGSEGV kills it for real;
#   · a fake `qs` shell, a fake shell supervisor, and a fake `loginctl` that reads/writes a
#     session table and records terminate-session. The watchdog's PATH is the stub dir only.
# Timings are shortened through NYXUS_WD_* test overrides only. Exit 0 = PASS.
# shellcheck disable=SC2015  # `check && ok … || bad …`: ok() always returns 0
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WD="${WD:-$HERE/../bin/nyxus-session-watchdog}"
if [[ "${1:-}" != --inside ]]; then
  command -v bwrap >/dev/null || { echo "SKIP: bwrap not installed"; exit 0; }
  exec bwrap --unshare-pid --die-with-parent --dev-bind / / --proc /proc \
    /usr/bin/env WD="$(readlink -f "$WD")" TMPDIR="${TMPDIR:-/tmp}" bash "$(readlink -f "${BASH_SOURCE[0]}")" --inside
fi

T="$(mktemp -d "${TMPDIR:-/tmp}/wd-test.XXXXXX")" || exit 2
export WDT="$T"
PASS=0; FAILN=0
ok()  { echo "ok    $*"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $*"; FAILN=$((FAILN+1)); }
WDPID=0
SID="$(cat /proc/self/sessionid)"
mkdir -p "$T/bin" "$T/run"; chmod 700 "$T/run"

cat > "$T/bin/Hyprland" <<'EOF'
#!/usr/bin/python3
import os, sys, socket, signal, time, subprocess, ctypes
# not dumpable: the SIGSEGV below must not leave a core dump (or a "crashed" notice) on the real machine
ctypes.CDLL(None).prctl(4, 0, 0, 0, 0)   # PR_SET_DUMPABLE = 0
T = os.environ["WDT"]; RUN = os.environ["XDG_RUNTIME_DIR"]
safe = "--safe-mode" in sys.argv
sig = "fake%d" % os.getpid(); wl = os.environ.get("FAKE_WL", "wayland-9")
d = "%s/hypr/%s" % (RUN, sig); os.makedirs(d)
with open(d + "/hyprland.lock", "w") as f: f.write("%d\n%s\n" % (os.getpid(), wl))
with open(T + "/comp.pids", "a") as f: f.write("%d\n" % os.getpid())
def ev(m):
    with open(T + "/comp.events", "a") as f: f.write("%.2f %d %s %s %s\n" % (time.time(), os.getpid(), wl, "safe" if safe else "normal", m))
def hung(): return os.path.exists(T + "/hang")
def onterm(*a):
    if hung(): ev("TERM ignored (hung)"); return
    ev("TERM -> exit 0")
    for n in (".socket.sock", "hyprland.lock"):
        try: os.unlink(d + "/" + n)
        except OSError: pass
    os._exit(0)
signal.signal(signal.SIGTERM, onterm)
srv = socket.socket(socket.AF_UNIX); srv.bind(d + "/.socket.sock"); srv.listen(16)
ev("start")
if "nest" in sys.argv:
    subprocess.Popen([sys.argv[0], "--safe-mode"], env=dict(os.environ, FAKE_WL="wayland-nest"))
held = []
while True:
    c, _ = srv.accept()
    c.settimeout(2)
    try: data = c.recv(4096).decode()
    except OSError: data = ""
    ev("req " + data)
    if hung(): held.append(c); continue
    try: c.sendall(b'{"version":"fake"}')
    except OSError: pass
    c.close()
EOF
cat > "$T/bin/start-hyprland" <<'EOF'
#!/bin/bash
echo $$ > "$WDT/starter.pid"
"$WDT/bin/Hyprland" "$@"; rc=$?
echo "$(/usr/bin/date +%s.%N) start-hyprland: Hyprland exited $rc" >> "$WDT/comp.events"
if [ "$rc" -ne 0 ]; then
  echo "$(/usr/bin/date +%s.%N) start-hyprland: Hyprland exit not-cleanly, restarting (safe mode)" >> "$WDT/comp.events"
  "$WDT/bin/Hyprland" --safe-mode; rc=$?
  echo "$(/usr/bin/date +%s.%N) start-hyprland: safe-mode Hyprland exited $rc" >> "$WDT/comp.events"
fi
echo "$(/usr/bin/date +%s.%N) start-hyprland: done — session over" >> "$WDT/comp.events"
/usr/bin/sed -i "/^$(cat /proc/self/sessionid) /d" "$WDT/sessions"
EOF
cat > "$T/bin/qs" <<'EOF'
#!/bin/bash
echo $$ > "$WDT/qs${QS_TAG:-}.pid"
while :; do /usr/bin/sleep 1; done
EOF
cat > "$T/bin/nyxus-shell-supervisor" <<'EOF'
#!/bin/bash
echo "$(/usr/bin/date +%s.%N) supervisor $$ WAYLAND_DISPLAY=$WAYLAND_DISPLAY HIS=$HYPRLAND_INSTANCE_SIGNATURE PRIME=${__NV_PRIME_RENDER_OFFLOAD:-unset} args=$*" >> "$WDT/sup.events"
echo $$ > "$WDT/sup.pid"
printf '{"phase":"running","sup":%s}\n' $$ > "$XDG_RUNTIME_DIR/nyxus-shell-state-$WAYLAND_DISPLAY.json"
trap '/usr/bin/rm -f "$XDG_RUNTIME_DIR/nyxus-shell-state-$WAYLAND_DISPLAY.json"; exit 0' TERM
while :; do /usr/bin/sleep 1; done
EOF
cat > "$T/bin/loginctl" <<'EOF'
#!/bin/bash
S="$WDT/sessions"; a=("$@"); [[ "${a[0]}" == --no-pager ]] && a=("${a[@]:1}")
case "${a[0]}" in
  list-sessions) while read -r id st; do echo "$id $(/usr/bin/id -u) user seat0 1 user tty1 no -"; done < "$S" ;;
  show-session)
    line="$(/usr/bin/grep "^${a[1]} " "$S")" || exit 1
    printf 'Id=%s\nUser=%s\nType=wayland\nClass=user\nState=%s\nRemote=no\nLeader=1\nActive=yes\n' \
      "${a[1]}" "$(/usr/bin/id -u)" "${line#* }" ;;
  terminate-session)
    echo "$(/usr/bin/date +%s.%N) terminate-session ${a[1]}" >> "$WDT/loginctl.events"
    [[ -f "$WDT/starter.pid" ]] && kill -KILL "$(/usr/bin/cat "$WDT/starter.pid")" 2>/dev/null
    while read -r p; do kill -KILL "$p" 2>/dev/null; done < "$WDT/comp.pids"
    /usr/bin/sed -i "/^${a[1]} /d" "$S" ;;
  *) echo "loginctl stub: refused ${a[*]}" >> "$WDT/refused.events"; exit 1 ;;
esac
EOF
for x in sudo pkexec systemctl run0 doas; do
  # shellcheck disable=SC2016  # the $ signs belong to the stub
  printf '#!/bin/bash\necho "%s $*" >> "$WDT/refused.events"; exit 1\n' "$x" > "$T/bin/$x"
done
chmod +x "$T/bin/"*

count() { if [[ -f "$2" ]]; then grep -c -- "$1" "$2"; else echo 0; fi; }
wait_count() { local i=0 lim=$(( $4 * 10 ))
  while (( i < lim )); do [[ "$(count "$1" "$2")" -ge "$3" ]] && return 0; sleep 0.1; i=$((i+1)); done; return 1; }
reset() {   # fresh session table, logs, state; nothing of ours left running
  stop_all
  rm -rf "$T/run/hypr" "$T/state" "$T/cache"; rm -f "$T"/*.events "$T"/*.pid "$T/hang" "$T/run/"nyxus-shell-state-*
  echo "$SID active" > "$T/sessions"
}
stop_all() {
  [[ $WDPID -gt 0 ]] && { kill "$WDPID" 2>/dev/null; wait "$WDPID" 2>/dev/null; WDPID=0; }
  # the starter first (so it cannot relaunch a compositor), then every compositor it ever started
  for f in starter qs qs-lock qs-polkit sup; do [[ -f "$T/$f.pid" ]] && kill -KILL "$(cat "$T/$f.pid")" 2>/dev/null; done
  sleep 0.3
  if [[ -f "$T/comp.pids" ]]; then while read -r p; do kill -KILL "$p" 2>/dev/null; done < "$T/comp.pids"; fi
  rm -f "$T/comp.pids"; sleep 0.3
}
trap 'stop_all; rm -rf "$T"' EXIT
start_wd() {
  env -i WDT="$T" PATH="$T/bin" HOME="$T" XDG_RUNTIME_DIR="$T/run" XDG_CACHE_HOME="$T/cache" XDG_STATE_HOME="$T/state" \
    NYXUS_WD_LOGINCTL="$T/bin/loginctl" NYXUS_WD_SUPERVISOR="$T/bin/nyxus-shell-supervisor" \
    NYXUS_WD_KCMDLINE="${KCMD:-/proc/cmdline}" \
    NYXUS_WD_POLL=1 NYXUS_WD_SAFE_GRACE=3 NYXUS_WD_GONE_GRACE=3 NYXUS_WD_HANG_GRACE=3 NYXUS_WD_HANG_PROBES=3 \
    NYXUS_WD_PROBE_TIMEOUT=1 NYXUS_WD_ORPHAN_GRACE=3 NYXUS_WD_STARTUP_GRACE=2 NYXUS_WD_RESPAWN_GAP=4 \
    NYXUS_WD_RESPAWN_MAX=2 NYXUS_WD_TERM_WAIT=3 ${WD_ONCE:+NYXUS_WD_ONCE=1} \
    /usr/bin/python3 "$WD" >> "$T/wd.out" 2>&1 &
  WDPID=$!
}
start_session() {   # [hyprland args…] — the compositor, plus a running shell on its display
  env WDT="$T" XDG_RUNTIME_DIR="$T/run" "$T/bin/start-hyprland" "$@" &
  wait_count 'normal start' "$T/comp.events" 1 5
  env WDT="$T" WAYLAND_DISPLAY=wayland-9 "$T/bin/qs" &
  sleep 0.3
}
WLOG="$T/cache/nyxus/session-watchdog.log"
np=0; for _ in /proc/[0-9]*; do np=$((np+1)); done
echo "sandbox: ${np} processes visible (pid namespace), session id $SID"

# ── 1. healthy session for 8 s (incl. a nested safe-mode Hyprland): no action ─────────────────
reset; start_session nest; start_wd; sleep 8
[[ "$(count RECOVERING "$WLOG")" -eq 0 && ! -f "$T/loginctl.events" && ! -f "$T/sup.events" ]] \
  && ok "healthy session (compositor answering, shell up, nested safe-mode compositor): no action" \
  || bad "action on a healthy session: $(cat "$WLOG")"
[[ "$(count 'req j/version' "$T/comp.events")" -ge 4 ]] && ok "compositor probed over its IPC socket ($(count 'req j/version' "$T/comp.events") probes)" \
  || bad "no probes"
[[ "$(grep -c 'wayland-nest.*req' "$T/comp.events")" -eq 0 ]] && ok "nested compositor never probed or touched" || bad "nested compositor touched"

# ── 2. clean logout: compositor exits 0, session ends — no action ─────────────────────────────
kill -TERM "$(head -1 "$T/comp.pids")"; kill -KILL "$(cat "$T/qs.pid")"
wait_count 'session over' "$T/comp.events" 1 5; sleep 6
[[ "$(count RECOVERING "$WLOG")" -eq 0 && ! -f "$T/loginctl.events" ]] && ok "clean logout: no action" \
  || bad "action on logout: $(tail -3 "$WLOG")"

# ── 3. kill -SEGV the compositor → safe mode → notice → back to the sign-in screen ────────────
reset; start_session; start_wd; sleep 3
t0=$(date +%s.%N)
kill -SEGV "$(head -1 "$T/comp.pids")"; kill -KILL "$(cat "$T/qs.pid")"   # the shell dies with its compositor
wait_count 'safe start' "$T/comp.events" 1 5 && ok "fake start-hyprland relaunched the compositor in safe mode" || bad "no safe-mode relaunch"
wait_count "crash safe mode with no Nyxus shell" "$WLOG" 1 5 && ok "watchdog saw the crash safe mode" || bad "safe mode not seen"
wait_count 'req /notify' "$T/comp.events" 1 5 && ok "on-screen notice sent to the safe-mode compositor" || bad "no notice"
wait_count 'session over' "$T/comp.events" 1 15 && ok "session ended (greetd would show the sign-in screen)" || bad "session not ended"
t1=$(grep 'session over' "$T/comp.events" | head -1 | cut -d' ' -f1)
el=$(python3 -c "print(round($t1-$t0,1))")
python3 -c "import sys; sys.exit(0 if $t1-$t0 < 10 else 1)" && ok "SEGV → sign-in screen in ${el}s (grace 3 s in the test; 15 s by default)" || bad "took ${el}s"
grep -q 'safe TERM -> exit 0' "$T/comp.events" && ok "recovered by SIGTERM to the safe-mode compositor (a clean exit)" || bad "no SIGTERM"
[[ ! -f "$T/loginctl.events" ]] && ok "terminate-session not needed" || bad "terminate-session used: $(cat "$T/loginctl.events")"
wait_count "session $SID: ended" "$WLOG" 1 5 && ok "logged the end of the session" || bad "end not logged"

# ── 4. the same session id again (crash at the next sign-in too): budget, never a loop ────────
echo "$SID active" > "$T/sessions"; rm -f "$T/comp.pids" "$T/comp.events"
env WDT="$T" XDG_RUNTIME_DIR="$T/run" "$T/bin/start-hyprland" --safe-mode &
sleep 7
[[ "$(count RECOVERING "$WLOG")" -eq 1 ]] && grep -q 'already recovered once' "$WLOG" \
  && ok "a second recovery of the same session is refused (logged, no signal)" || bad "budget: $(grep -c RECOVERING "$WLOG")"
[[ "$(count 'TERM' "$T/comp.events")" -eq 0 ]] && ok "no signal sent the second time" || bad "signalled again"

# ── 5. hung compositor: no answers, SIGTERM ignored → terminate-session ───────────────────────
reset; start_session; start_wd; sleep 3
touch "$T/hang"
wait_count 'did not answer its IPC socket' "$WLOG" 1 6 && ok "hang noticed" || bad "hang not noticed"
wait_count 'terminate-session' "$T/loginctl.events" 1 20 && ok "hung compositor → loginctl terminate-session" || bad "no terminate-session"
grep -q 'TERM ignored (hung)' "$T/comp.events" && ok "SIGTERM was tried first (the fake ignored it, as a hung main loop does)" || bad "no SIGTERM first"
grep -q "compositor .* has not answered for" "$WLOG" && ok "reason logged" || bad "reason not logged"

# ── 6. a slow answer that recovers inside the grace: no action ────────────────────────────────
reset; start_session; start_wd; sleep 3
touch "$T/hang"; sleep 1.5; rm -f "$T/hang"; sleep 6
[[ "$(count RECOVERING "$WLOG")" -eq 0 ]] && grep -q 'answers again' "$WLOG" && ok "a brief stall (1.5 s) is forgiven" || bad "brief stall punished"

# ── 7. no shell supervisor and no shell: start one, bounded ───────────────────────────────────
reset; env WDT="$T" XDG_RUNTIME_DIR="$T/run" "$T/bin/start-hyprland" & wait_count 'normal start' "$T/comp.events" 1 5
start_wd
wait_count 'supervisor ' "$T/sup.events" 1 12 && ok "orphaned display → a shell supervisor was started" || bad "no supervisor started"
grep -q 'WAYLAND_DISPLAY=wayland-9 HIS=fake' "$T/sup.events" && ok "it got the session's WAYLAND_DISPLAY and HYPRLAND_INSTANCE_SIGNATURE" \
  || bad "env: $(cat "$T/sup.events")"
sleep 6
[[ "$(count 'supervisor ' "$T/sup.events")" -eq 1 ]] && ok "no second supervisor while the first lives (never fights it)" || bad "duplicate supervisors"
kill -TERM "$(cat "$T/sup.pid")"; sleep 1
wait_count 'supervisor ' "$T/sup.events" 2 15 && ok "supervisor gone again → one more start (after the gap)" || bad "no second start"
kill -TERM "$(cat "$T/sup.pid")"; sleep 10
[[ "$(count 'supervisor ' "$T/sup.events")" -eq 2 ]] && grep -q 'standing down' "$WLOG" \
  && ok "after RESPAWN_MAX (2) starts: stands down, logged" || bad "respawn not bounded: $(count 'supervisor ' "$T/sup.events")"
[[ "$(count RECOVERING "$WLOG")" -eq 0 ]] && ok "an orphaned display never ends the session" || bad "ended the session for a missing shell"

# ── 7b. only the LOCK and the POLKIT AGENT are running (helper qs instances): still no shell ─────
# (Stage-1 VER-0004: shell_present() counted any qs on the display, so a running lock-shell.qml hid Case D.)
# The compositor also runs with NVIDIA PRIME offload in its environment, which the new supervisor must not get.
reset; env WDT="$T" XDG_RUNTIME_DIR="$T/run" __NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia "$T/bin/start-hyprland" &
wait_count 'normal start' "$T/comp.events" 1 5
env WDT="$T" QS_TAG=-lock WAYLAND_DISPLAY=wayland-9 "$T/bin/qs" --log-rules 'x=false' -p "$T/quickshell/lock-shell.qml" &
env WDT="$T" QS_TAG=-polkit WAYLAND_DISPLAY=wayland-9 "$T/bin/qs" -p "$T/quickshell/polkit-agent.qml" &
sleep 0.3
start_wd
wait_count 'supervisor ' "$T/sup.events" 1 12 && ok "lock-shell.qml + polkit-agent.qml running, no shell → a shell supervisor was started" \
  || bad "helper qs instances hid the missing shell: $(tail -3 "$WLOG")"
grep -q 'PRIME=unset' "$T/sup.events" && ok "the started supervisor does not inherit the compositor's NVIDIA PRIME offload" || bad "PRIME env leaked: $(cat "$T/sup.events")"
kill -0 "$(cat "$T/qs-lock.pid")" 2>/dev/null && ok "the lock instance is left running (never touched)" || bad "lock instance gone"

# ── 8. session still active but no compositor at all: terminate it ────────────────────────────
reset; start_wd
wait_count 'terminate-session' "$T/loginctl.events" 1 12 && ok "active session with no compositor → terminate-session" || bad "lingering session left"
grep -q 'no compositor for 3s' "$WLOG" && ok "reason logged" || bad "reason missing"

# ── 9. a session that is closing is never touched ─────────────────────────────────────────────
reset; echo "$SID closing" > "$T/sessions"; start_wd; sleep 6
[[ ! -f "$T/loginctl.events" && "$(count RECOVERING "$WLOG")" -eq 0 ]] && ok "closing session: no action" || bad "acted on a closing session"

# ── 10. the recovery boot (nyxus.safemode=1): idle ────────────────────────────────────────────
reset; echo "BOOT_IMAGE=/vmlinuz quiet nyxus.safemode=1" > "$T/kcmd"
KCMD="$T/kcmd" WD_ONCE=1 start_wd; wait "$WDPID"; WDPID=0
grep -q 'booted with nyxus.safemode=1' "$WLOG" && ok "recovery boot: idles" || bad "recovery boot not detected"

# ── sealed PATH: nothing privileged was ever reached ──────────────────────────────────────────
[[ ! -s "$T/refused.events" ]] && ok "no sudo/pkexec/systemctl/other loginctl verbs were called" || bad "refused calls: $(cat "$T/refused.events")"

(( FAILN == 0 )) || { echo "---- watchdog output (tail)"; tail -n 40 "$T/wd.out"; }
echo "PASS=$PASS FAIL=$FAILN"
(( FAILN == 0 ))
