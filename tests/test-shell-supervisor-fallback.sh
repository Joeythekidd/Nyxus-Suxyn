#!/usr/bin/env bash
# test-shell-supervisor-fallback.sh — state-machine test for bin/nyxus-shell-supervisor's
# "shell stopped" fallback card (Q-009). No compositor, no real shell, no real card:
#   · a fake shell whose behaviour is read from a control file at every start
#     (crash = exit 139 after 0.2 s, live = stays up until killed);
#   · a fake card that records show/hide and can "be closed by the user" (exit 0);
#   · a fake `qs` on PATH so `qs list --all` reports no other shell;
#   · a private XDG_RUNTIME_DIR holding a stand-in wayland socket.
# Backoffs are shortened through the supervisor's NYXUS_SHELL_* test overrides only.
# Every process it starts is its own child, killed by captured pid. Exit 0 = PASS.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUP="${SUP:-$HERE/../bin/nyxus-shell-supervisor}"
T="$(mktemp -d "${TMPDIR:-/tmp}/q009-sup.XXXXXX")" || exit 2
SUPPID=0
fin() { [[ $SUPPID -gt 0 ]] && kill "$SUPPID" 2>/dev/null; sleep 0.3; rm -rf "$T"; }
trap fin EXIT
PASS=0; FAILN=0
ok()   { echo "ok    $*"; PASS=$((PASS+1)); }
bad()  { echo "FAIL  $*"; FAILN=$((FAILN+1)); }

mkdir -p "$T/bin" "$T/run" "$T/cache" "$T/state"
chmod 700 "$T/run"
python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])' "$T/run/wayland-q009"

cat > "$T/bin/qs" <<'EOF'
#!/bin/sh
exit 0
EOF
cat > "$T/bin/fakeshell" <<EOF
#!/bin/bash
echo \$\$ > "$T/shell.pid"
mode=\$(head -1 "$T/ctl" 2>/dev/null)
echo "\$(date +%s.%N) start \$mode malloc=\${MALLOC_CONF:-unset}" >> "$T/shell.events"
case "\$mode" in
  crash) sleep 0.2; exit 139 ;;
  *) exec sleep 600 ;;
esac
EOF
cat > "$T/bin/fakecard" <<EOF
#!/bin/bash
echo "\$(date +%s.%N) shown \$\$ \$*" >> "$T/card.events"
echo \$\$ > "$T/card.pid"
trap 'echo "\$(date +%s.%N) hidden \$\$" >> "$T/card.events"; exit 3' TERM
while :; do
  [[ -f "$T/dismiss" ]] && { rm -f "$T/dismiss"; echo "\$(date +%s.%N) dismissed \$\$" >> "$T/card.events"; exit 0; }
  sleep 0.1
done
EOF
chmod +x "$T/bin/"*

LOG="$T/cache/nyxus/shell.log"
STATE="$T/run/nyxus-shell-state-wayland-q009.json"
count() { if [[ -f "$2" ]]; then grep -c "$1" "$2"; else echo 0; fi; }
wait_for() {  # pattern file timeout-seconds
  local i=0 lim=$(( $3 * 10 ))
  while (( i < lim )); do grep -q "$1" "$2" 2>/dev/null && return 0; sleep 0.1; i=$((i+1)); done
  return 1
}
wait_count() {  # pattern file n timeout
  local i=0 lim=$(( $4 * 10 ))
  while (( i < lim )); do [[ "$(count "$1" "$2")" -ge "$3" ]] && return 0; sleep 0.1; i=$((i+1)); done
  return 1
}
jget() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get(sys.argv[2]))' "$STATE" "$1" 2>/dev/null; }

start_sup() {
  env -i PATH="$T/bin:/usr/bin:/bin" HOME="$T" XDG_RUNTIME_DIR="$T/run" XDG_CACHE_HOME="$T/cache" \
      XDG_STATE_HOME="$T/state" WAYLAND_DISPLAY=wayland-q009 ${X_MALLOC:+MALLOC_CONF=$X_MALLOC} \
      NYXUS_TRANSLATOR_PLUGIN=/nonexistent NYXUS_SHELL_FALLBACK="$T/bin/fakecard" \
      NYXUS_SHELL_BACKOFF_INITIAL="${B_INIT:-1}" NYXUS_SHELL_BACKOFF_MAX="${B_MAX:-4}" \
      NYXUS_SHELL_HEALTHY_RESET="${B_HEALTHY:-6}" NYXUS_SHELL_FALLBACK_AFTER=2 NYXUS_SHELL_FALLBACK_HIDE_AFTER=2 \
      bash "$SUP" "$T/bin/fakeshell" &
  SUPPID=$!
}

# ── 1. one crash: no card; second quick crash: card ───────────────────────────
echo crash > "$T/ctl"
start_sup
wait_count 'shell exited 139' "$LOG" 1 5 || bad "first crash not seen"
sleep 0.3
[[ "$(count shown "$T/card.events")" == 0 ]] && ok "1 crash -> no card" || bad "card shown after 1 crash"
wait_for 'fallback card shown' "$LOG" 6 && ok "2 quick crashes -> card shown" || bad "no card after 2 crashes"
[[ "$(jget phase)" == waiting && "$(jget rc)" == 139 && "$(jget streak)" -ge 2 && "$(jget sup)" == "$SUPPID" ]] \
  && ok "state file: phase=waiting rc=139 streak>=2 sup=$SUPPID" || bad "state file wrong: $(cat "$STATE" 2>&1)"

# Q-010f + perf-memory-1212: supervised shell gets jemalloc's memory-trimming MALLOC_CONF
# (and an explicit caller MALLOC_CONF is never overridden — checked in 7d below)
grep -q 'malloc=background_thread:true,thp:never,narenas:2,tcache_max:4096,lg_tcache_nslots_mul:-1$' "$T/shell.events" \
  && ok "shell started with default jemalloc MALLOC_CONF" \
  || bad "shell env MALLOC_CONF: $(head -1 "$T/shell.events")"

# ── 2. backoff ladder unchanged (1,2,4,4 capped) and the card is not re-raised ─
wait_count 'shell exited 139' "$LOG" 4 15 || bad "crash loop stalled"
ladder=$(grep -o 'restarting in [0-9]*s' "$LOG" | head -4 | grep -o '[0-9]*' | tr '\n' ' ')
[[ "$ladder" == "1 2 4 4 " ]] && ok "backoff ladder 1 2 4 4 (doubling, capped)" || bad "backoff ladder: $ladder"
[[ "$(count shown "$T/card.events")" == 1 ]] && ok "card raised once during the crash loop" || bad "card shown $(count shown "$T/card.events") times"

# ── 3. SIGUSR1 ("Restart shell") cuts a long backoff wait short ───────────────
kill "$SUPPID"; wait "$SUPPID" 2>/dev/null; SUPPID=0
[[ "$(count hidden "$T/card.events")" -ge 1 ]] && ok "supervisor exit hides the card" || bad "card left up after supervisor exit"
[[ ! -e "$STATE" ]] && ok "state file removed on exit" || bad "state file left behind"
: > "$LOG"; : > "$T/card.events"; : > "$T/shell.events"
B_INIT=30 B_MAX=300 start_sup
wait_for 'restarting in 30s' "$LOG" 5 || bad "first 30 s wait not reached"
wait_for 'card shown (pid [0-9]*, 1 failed' "$LOG" 3 && ok "long wait (30 s >= 10 s) -> card after a single crash" \
  || bad "no card for a long wait"
kill -USR1 "$SUPPID"   # skip the first 30 s nap (also proves a single request)
wait_for 'fallback card shown' "$LOG" 5 || bad "no card before the long wait"
wait_for 'restarting in 60s' "$LOG" 5 || bad "long wait not reached: $(tail -3 "$LOG")"
n0=$(count start "$T/shell.events"); t0=$(date +%s.%N)
kill -USR1 "$SUPPID"
wait_count start "$T/shell.events" $((n0+1)) 5 && ok "SIGUSR1 restarted the shell in $(python3 -c "import time;print(round(time.time()-$t0,2))") s (wait was 60 s)" \
  || bad "SIGUSR1 did not cut the wait short"
grep -q 'backoff wait cut short' "$LOG" && ok "log: backoff wait cut short" || bad "no cut-short log line"

# ── 4. the shell recovers: card hidden after HIDE_AFTER, state healthy ────────
echo live > "$T/ctl"
kill -USR1 "$SUPPID"   # next nap (120 s) cut short too
wait_for 'start live' "$T/shell.events" 8 || bad "live shell did not start"
wait_for 'card hidden (shell up 2s — healthy again)' "$LOG" 5 && ok "card hidden once the shell stayed up 2 s" || bad "card not hidden on recovery"
[[ "$(count hidden "$T/card.events")" -ge 1 ]] && ok "card process told to close" || bad "card never got SIGTERM"
[[ "$(jget phase)" == healthy && "$(jget streak)" == 0 ]] && ok "state: healthy, streak 0" || bad "state after recovery: $(cat "$STATE")"
spid=$(cat "$T/shell.pid")
kill -0 "$spid" 2>/dev/null && ok "live shell left running (pid $spid)" || bad "shell died"

# ── 5. USR1 while a shell runs never kills it; the next exit skips the wait ───
kill -USR1 "$SUPPID"; sleep 0.5
kill -0 "$spid" 2>/dev/null && ok "SIGUSR1 with a running shell did not kill it" || bad "SIGUSR1 killed the running shell"
n0=$(count start "$T/shell.events")
kill -KILL "$spid"
wait_count start "$T/shell.events" $((n0+1)) 3 && grep -q 'skipping the' "$LOG" && ok "pending request skipped the next wait" \
  || bad "pending restart request not honoured"

# ── 6. deliberate SIGTERM restarts never raise the card ──────────────────────
kill "$SUPPID"; wait "$SUPPID" 2>/dev/null; SUPPID=0
: > "$LOG"; : > "$T/card.events"; : > "$T/shell.events"
echo live > "$T/ctl"
start_sup
for i in 1 2 3; do
  wait_count start "$T/shell.events" "$i" 10 || bad "shell $i did not start"
  sleep 0.3; kill -TERM "$(cat "$T/shell.pid")"
done
wait_count start "$T/shell.events" 4 15
[[ "$(count shown "$T/card.events")" == 0 ]] && ok "3 SIGTERM restarts (rc 143) -> no card" || bad "card raised by deliberate restarts"

# ── 7. the user closes the card: it stays closed while the loop continues ────
kill "$SUPPID"; wait "$SUPPID" 2>/dev/null; SUPPID=0
: > "$LOG"; : > "$T/card.events"; : > "$T/shell.events"
echo crash > "$T/ctl"
start_sup
wait_for shown "$T/card.events" 8 || bad "no card"
touch "$T/dismiss"
wait_for dismissed "$T/card.events" 3
wait_count 'shell exited 139' "$LOG" 4 20
[[ "$(count shown "$T/card.events")" == 1 ]] && grep -q 'closed by the user' "$LOG" \
  && ok "closed card stays closed through later crashes" || bad "closed card came back: $(cat "$T/card.events")"
# after a healthy stretch the card may come back on a NEW crash loop
echo live > "$T/ctl"; kill -USR1 "$SUPPID"
wait_for 'start live' "$T/shell.events" 8; sleep 2.6
echo crash > "$T/ctl"; kill -KILL "$(cat "$T/shell.pid")"
wait_count shown "$T/card.events" 2 12 && ok "after recovery a new crash loop raises the card again" || bad "card never re-armed"

# ── 7b. (Gate 2 D1) the user closes the card DURING A WAIT; the shell then stays up
#        past HIDE_AFTER (but under HEALTHY_RESET); a new crash loop must raise it again ─
kill "$SUPPID"; wait "$SUPPID" 2>/dev/null; SUPPID=0
: > "$LOG"; : > "$T/card.events"; : > "$T/shell.events"
echo crash > "$T/ctl"
B_HEALTHY=60 start_sup
wait_for shown "$T/card.events" 8 || bad "7b: no card"
touch "$T/dismiss"; wait_for dismissed "$T/card.events" 3
echo live > "$T/ctl"; wait_for 'start live' "$T/shell.events" 10
sleep 3   # > HIDE_AFTER (2 s), < HEALTHY_RESET (60 s)
grep -q 'closed by the user' "$LOG" && grep -q 'shell up 2s — healthy again; card re-armed' "$LOG" \
  && ok "7b: card closed in a wait is collected at the next start; healthy stretch clears it" \
  || bad "7b: $(grep -E 'fallback|healthy' "$LOG" | tr '\n' '|')"
echo crash > "$T/ctl"; kill -KILL "$(cat "$T/shell.pid")"
wait_count shown "$T/card.events" 2 15 && ok "7b: a new crash loop raises the card again" || bad "7b: card stayed suppressed"

# ── 7c. (Gate 2 D2) SIGTERM with the shell up and the hide timer running: no timer left ─
kids() { cat "/proc/$1/task/$1/children" 2>/dev/null; }
timer_pid() { local c; for c in $(kids "$SUPPID"); do [[ "$(tr '\0' ' ' < /proc/$c/cmdline 2>/dev/null)" == "sleep 2 " ]] && echo "$c"; done; }
echo live > "$T/ctl"; kill -USR1 "$SUPPID"
wait_count 'start live' "$T/shell.events" 2 10
sleep 0.3; tp=$(timer_pid)
[[ -n "$tp" ]] && ok "7c: hide timer running (pid $tp)" || bad "7c: no hide timer found: $(kids "$SUPPID")"
kill "$SUPPID"; wait "$SUPPID" 2>/dev/null; SUPPID=0; sleep 0.3
[[ -n "$tp" ]] && ! kill -0 "$tp" 2>/dev/null && ok "7c: supervisor exit ended the hide timer" || bad "7c: hide timer $tp left running"
# ── 7d. (Q-010f) a MALLOC_CONF set by the caller is passed through untouched ──
echo live > "$T/ctl"; : > "$T/shell.events"
X_MALLOC=narenas:2 start_sup
wait_for 'start live' "$T/shell.events" 5
grep -q 'malloc=narenas:2$' "$T/shell.events" && ok "7d: caller's MALLOC_CONF kept" || bad "7d: MALLOC_CONF overridden: $(head -1 "$T/shell.events")"
kill "$SUPPID"; wait "$SUPPID" 2>/dev/null; SUPPID=0; sleep 0.3
B_HEALTHY=6 start_sup   # back to the section-8 setup
echo crash > "$T/ctl"; wait_for shown "$T/card.events" 8

# ── 8. session over (socket gone): supervisor exits, card hidden ─────────────
rm -f "$T/run/wayland-q009"
wait "$SUPPID" 2>/dev/null; SUPPID=0
grep -qE 'session over|is gone' "$LOG" && ok "socket gone -> supervisor exits" || bad "supervisor kept running"
[[ "$(tail -1 "$T/card.events" | awk '{print $2}')" == hidden ]] && ok "card hidden at session end" || bad "card left at session end"

echo "---- $PASS passed, $FAILN failed"
[[ $FAILN == 0 ]] && echo PASS || { echo "---- log:"; tail -40 "$LOG"; exit 1; }
