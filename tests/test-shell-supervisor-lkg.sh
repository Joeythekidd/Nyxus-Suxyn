#!/usr/bin/env bash
# test-shell-supervisor-lkg.sh — state-machine test for the last-known-good shell tree in
# bin/nyxus-shell-supervisor (M-3). No compositor and no real quickshell:
#   · a fake `qs` that is the shell, `qs list` and `qs ipc` at once. As the shell it reads the
#     tree it was given with -p: a shell.qml holding BROKEN prints quickshell's load-failure lines
#     and exits 255 after 0.3 s (what a bad edit does); GOOD prints "Configuration Loaded" and
#     stays up; GOODERR loads, then prints a QML "Type ... unavailable" line. A control file can
#     make every start of the safe copy crash too.
#   · a private XDG_RUNTIME_DIR with a stand-in wayland socket, private XDG_STATE_HOME/CACHE.
# Timings are shortened through the supervisor's NYXUS_SHELL_* test overrides only.
# Every process it starts is its own child, killed by captured pid. Exit 0 = PASS.
# shellcheck disable=SC2015  # `check && ok … || bad …`: ok() always returns 0
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUP="${SUP:-$HERE/../bin/nyxus-shell-supervisor}"
T="$(mktemp -d "${TMPDIR:-/tmp}/lkg-sup.XXXXXX")" || exit 2
SUPPID=0
stop_sup() {
  if [[ $SUPPID -gt 0 ]]; then
    kill "$SUPPID" 2>/dev/null; wait "$SUPPID" 2>/dev/null; SUPPID=0
  fi
  if [[ -f "$T/shell.pid" ]]; then kill -9 "$(cat "$T/shell.pid")" 2>/dev/null; fi
}
fin() { stop_sup; sleep 0.2; chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"; }
trap fin EXIT
PASS=0; FAILN=0
ok()  { echo "ok    $*"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $*"; FAILN=$((FAILN+1)); }

mkdir -p "$T/bin" "$T/run" "$T/cache" "$T/state" "$T/tree/sub"
chmod 700 "$T/run"
python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])' "$T/run/wayland-lkg"
echo "GOOD v1" > "$T/tree/shell.qml"
echo "// part" > "$T/tree/sub/Part.qml"
mkdir -p "$T/tree/.git" && echo "not copied" > "$T/tree/.git/HEAD"

cat > "$T/bin/qs" <<EOF
#!/bin/bash
case "\${1:-}" in
  list) exit 0 ;;
  ipc)  echo "\$(date +%s.%N) ipc \$*" >> "$T/ipc.events"; echo pushed; exit 0 ;;
esac
p=""; while [[ \$# -gt 0 ]]; do case "\$1" in -p) p="\$2"; shift 2 ;; *) shift ;; esac; done
f="\$p"; [[ -d "\$f" ]] && f="\$f/shell.qml"
echo \$\$ > "$T/shell.pid"
body="\$(grep -v '^//@ pragma' "\$f" 2>/dev/null | head -1)"
echo "\$(date +%s.%N) start \$f \$body" >> "$T/shell.events"
case "\$f" in *shell-lkg/*) [[ -f "$T/lkgcrash" ]] && body="BROKEN" ;; esac
case "\$body" in
  BROKEN*) echo "  INFO: Launching config: \"\$f\""
           sleep 0.3
           echo " ERROR: Failed to load configuration"
           echo " ERROR:   caused by @shell.qml[1:1]: Type Bar unavailable"
           exit 255 ;;
  GOODERR*) echo "  INFO: Configuration Loaded"; sleep 0.5
           echo "  WARN scene: @Apps.qml[3:1]: Type Thing unavailable"; exec sleep 600 ;;
  *)       echo "  INFO: Configuration Loaded"; exec sleep 600 ;;
esac
EOF
chmod +x "$T/bin/qs"

LOG="$T/cache/nyxus/shell.log"
LKG="$T/state/nyxus/shell-lkg"
STATE="$T/run/nyxus-shell-state-wayland-lkg.json"
count() { if [[ -f "$2" ]]; then grep -c -- "$1" "$2"; else echo 0; fi; }
wait_count() {  # pattern file n timeout
  local i=0 lim=$(( $4 * 10 ))
  while (( i < lim )); do [[ "$(count "$1" "$2")" -ge "$3" ]] && return 0; sleep 0.1; i=$((i+1)); done
  return 1
}
jget() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get(sys.argv[2]))' "$STATE" "$1" 2>/dev/null; }
shellpid() { cat "$T/shell.pid" 2>/dev/null; }

start_sup() {
  env -i PATH="$T/bin:/usr/bin:/bin" HOME="$T" XDG_RUNTIME_DIR="$T/run" XDG_CACHE_HOME="$T/cache" \
      XDG_STATE_HOME="$T/state" XDG_CONFIG_HOME="$T/noconfig" WAYLAND_DISPLAY=wayland-lkg \
      NYXUS_TRANSLATOR_PLUGIN=/nonexistent NYXUS_SHELL_FALLBACK=/bin/true \
      NYXUS_SHELL_BACKOFF_INITIAL=1 NYXUS_SHELL_BACKOFF_MAX=4 NYXUS_SHELL_HEALTHY_RESET=6 \
      NYXUS_SHELL_FALLBACK_AFTER=99 NYXUS_SHELL_FALLBACK_LONG_WAIT=99 \
      NYXUS_SHELL_LKG_HEALTHY=3 NYXUS_SHELL_LKG_QUICK=2 NYXUS_SHELL_LKG_AFTER=3 NYXUS_SHELL_LKG_TOAST_AFTER=1 \
      bash "$SUP" qs -p "$T/tree" --log-rules 'x=false' &
  SUPPID=$!
}

# ── 1. a good tree: snapshot after the healthy window, read-only, shell id stamped ────────────
start_sup
wait_count 'last-known-good: saved' "$LOG" 1 8 && ok "good tree snapshotted after the healthy window" \
  || bad "no snapshot of a good tree"
if [[ -f "$LKG/shell.qml" && -f "$LKG/sub/Part.qml" && ! -e "$LKG/.git" ]]; then ok "copy holds the tree, not .git"
else bad "copy contents wrong: $(find "$LKG" 2>/dev/null | head)"; fi
[[ ! -w "$LKG/shell.qml" && ! -w "$LKG/sub" ]] && ok "copy is read-only" || bad "copy is writable"
want_id="$(printf '%s' "$(readlink -f "$T/tree")/shell.qml" | md5sum | cut -c1-32)"
[[ "$(head -1 "$LKG/shell.qml")" == "//@ pragma ShellId ${want_id}" ]] && ok "copy keeps the real shell id (${want_id})" \
  || bad "shell id line: $(head -1 "$LKG/shell.qml") want ${want_id}"
[[ "$(count 'safe copy' "$LOG")" -eq 0 && "$(count 'SAFE COPY' "$LOG")" -eq 0 ]] && ok "good tree: no fallback" || bad "fallback on a good tree"

# ── 2. N-5: a deliberate SIGTERM of a loaded shell restarts after the INITIAL wait, ladder kept ─
sleep 0.5
kill -TERM "$(shellpid)"
wait_count 'shell exited 143 after .* restarting in 1s' "$LOG" 1 5 && ok "N-5: SIGTERM of a loaded shell → restart in 1s" \
  || bad "N-5: $(grep 'exited 143' "$LOG" | tail -1)"
wait_count 'start .*tree/shell.qml GOOD' "$T/shell.events" 2 5 || bad "no restart after SIGTERM"
kill -TERM "$(shellpid)"; sleep 0.2
wait_count 'shell exited 143' "$LOG" 2 5
[[ "$(grep 'exited 143' "$LOG" | tail -1)" == *"restarting in 1s"* ]] && ok "N-5: a second SIGTERM still waits only 1s" \
  || bad "N-5 second: $(grep 'exited 143' "$LOG" | tail -1)"
wait_count 'start .*tree/shell.qml GOOD' "$T/shell.events" 3 5
sleep 0.3
[[ "$(count 'safe copy' "$LOG")" -eq 0 ]] && ok "deliberate restarts: no fallback" || bad "fallback after deliberate restarts"

# ── 3. the tree goes bad: three quick failures, then the safe copy, a toast, bounded time ─────
echo "BROKEN v2" > "$T/tree/shell.qml"
t_break=$(date +%s.%N)
kill -9 "$(shellpid)"
wait_count 'start .*shell-lkg/shell.qml' "$T/shell.events" 1 30 && ok "fell back to the safe copy" || bad "no fallback after the tree broke"
t_lkg=$(grep -m1 'shell-lkg/shell.qml' "$T/shell.events" | cut -d' ' -f1)
nbroken=$(count 'tree/shell.qml BROKEN' "$T/shell.events")
el=$(python3 -c "print(round($t_lkg-$t_break,1))")
[[ "$nbroken" -eq 3 ]] && ok "exactly 3 failed starts of the bad tree before the copy" || bad "bad-tree starts before copy: $nbroken"
python3 -c "import sys; sys.exit(0 if $t_lkg-$t_break < 15 else 1)" && ok "copy started ${el}s after the break (bound 15s with test ladder 1→2→4)" \
  || bad "copy took ${el}s"
grep -q 'last-known-good: the shell tree (.*) failed 3 quick starts in a row — next start runs the safe copy' "$LOG" \
  && ok "the switch is logged" || bad "switch not logged"
grep -q 'shell started FROM THE SAFE COPY' "$LOG" && ok "start from the copy is logged" || bad "copy start not logged"
wait_count 'call toasts system' "$T/ipc.events" 1 5 && ok "toast pushed into the running copy (qs ipc --pid … toasts system)" \
  || bad "no toast"
grep -q -- "--pid $(shellpid) call toasts system Desktop started from a safe copy" "$T/ipc.events" && ok "toast went to the copy's own pid" \
  || bad "toast target: $(cat "$T/ipc.events" 2>/dev/null)"
[[ "$(jget mode)" == "last-known-good" ]] && ok "state file says mode=last-known-good" || bad "state mode: $(jget mode)"
sleep 4
[[ "$(count 'tree/shell.qml BROKEN' "$T/shell.events")" -eq 3 ]] && ok "copy stays up; the bad tree is not retried by itself" \
  || bad "bad tree retried while the copy is up"

# ── 4. the owner asks to retry: back to the (still bad) tree, then the copy again — bounded ───
touch "$T/run/nyxus-shell-lkg-retry-wayland-lkg"
kill -TERM "$(shellpid)"
wait_count 'retry requested — starting the normal shell tree again' "$LOG" 1 5 && ok "retry flag honoured" || bad "retry flag ignored"
wait_count 'start .*shell-lkg/shell.qml' "$T/shell.events" 2 30 && ok "after the retry failed 3 times: the copy again" \
  || bad "no second fallback"
[[ "$(count 'tree/shell.qml BROKEN' "$T/shell.events")" -eq 6 ]] && ok "retry cost exactly 3 more failed starts" \
  || bad "bad-tree starts after retry: $(count 'tree/shell.qml BROKEN' "$T/shell.events")"
[[ ! -e "$T/run/nyxus-shell-lkg-retry-wayland-lkg" ]] && ok "retry flag consumed" || bad "retry flag left behind"

# ── 5. a fix lands while the copy runs: the next exit goes back to the fixed tree ─────────────
echo "GOOD v3 fixed" > "$T/tree/shell.qml"
kill -9 "$(shellpid)"
wait_count 'the shell tree changed since it failed' "$LOG" 1 8 && ok "fixed tree noticed at the next exit" || bad "fix not noticed"
wait_count 'start .*tree/shell.qml GOOD v3' "$T/shell.events" 1 8 && ok "fixed tree started" || bad "fixed tree not started"
wait_count 'last-known-good: saved' "$LOG" 2 8 && ok "fixed tree became the new safe copy after its healthy window" \
  || bad "fixed tree not snapshotted"
[[ -d "$T/state/nyxus/shell-lkg.prev" ]] && ok "previous copy kept as shell-lkg.prev" || bad "no .prev"
grep -q 'GOOD v3 fixed' "$LKG/shell.qml" && ok "new copy holds the fixed tree" || bad "new copy content: $(cat "$LKG/shell.qml")"

# ── 6. the copy fails too: tried once, then never again; the normal ladder caps the rate ──────
echo "BROKEN v4" > "$T/tree/shell.qml"; touch "$T/lkgcrash"
kill -9 "$(shellpid)"
wait_count 'the safe copy failed 3 quick starts too' "$LOG" 1 40 && ok "a failing copy is abandoned after 3 quick failures" \
  || bad "failing copy not abandoned"
n_lkg_before=$(count 'shell-lkg/shell.qml' "$T/shell.events")
n0=$(count 'start ' "$T/shell.events")
sleep 14
n1=$(count 'start ' "$T/shell.events")
[[ "$(count 'shell-lkg/shell.qml' "$T/shell.events")" -eq "$n_lkg_before" ]] && ok "the dead copy is never tried again" \
  || bad "dead copy retried"
rate=$(( n1 - n0 ))
(( rate <= 5 )) && ok "no storm: ${rate} starts in 14 s with the ladder capped at 4 s" || bad "storm: ${rate} starts in 14 s"
grep -q 'the safe copy already failed in this session — not trying it again' "$LOG" && ok "logged why the copy is not used" \
  || bad "no 'already failed' log"
stop_sup; rm -f "$T/lkgcrash"

# ── 7. a load that logs a QML type failure is never taken as the safe copy ───────────────────
chmod -R u+w "$T/state"; rm -rf "$T/state/nyxus"; : > "$LOG"
echo "GOODERR v5" > "$T/tree/shell.qml"
start_sup
wait_count 'not a snapshot' "$LOG" 1 8 && ok "a run with 'Type … unavailable' is not snapshotted" || bad "fatal-line run not refused"
[[ ! -e "$LKG" ]] && ok "no copy exists" || bad "copy made from a run with a fatal line"
stop_sup

# ── 8. no copy yet + a bad tree: plain ladder, logged once, no crash of the supervisor ─────────
: > "$LOG"; : > "$T/shell.events"
echo "BROKEN v6" > "$T/tree/shell.qml"
start_sup
wait_count 'there is no safe copy yet' "$LOG" 1 15 && ok "no copy: says so" || bad "no-copy case not logged"
sleep 6
[[ "$(count 'there is no safe copy yet' "$LOG")" -eq 1 ]] && ok "said once, not every exit" || bad "no-copy line repeated"
kill -0 "$SUPPID" 2>/dev/null && ok "supervisor alive" || bad "supervisor died"
stop_sup

# ── 9. NYXUS_SHELL_LKG=0 and a -c config: feature off ─────────────────────────────────────────
: > "$LOG"
env -i PATH="$T/bin:/usr/bin:/bin" HOME="$T" XDG_RUNTIME_DIR="$T/run" XDG_CACHE_HOME="$T/cache" XDG_STATE_HOME="$T/state" \
    WAYLAND_DISPLAY=wayland-lkg NYXUS_TRANSLATOR_PLUGIN=/nonexistent NYXUS_SHELL_FALLBACK=/bin/true \
    bash "$SUP" qs -c other & SUPPID=$!
wait_count 'last-known-good: off' "$LOG" 1 5 && ok "qs -c <name>: LKG off, logged" || bad "-c not handled"
stop_sup

# ── 10. a plain `qs` (no -p): the default config is resolved like quickshell does it ──────────
: > "$LOG"; mkdir -p "$T/cfg/quickshell"; echo "GOOD dflt" > "$T/cfg/quickshell/shell.qml"
env -i PATH="$T/bin:/usr/bin:/bin" HOME="$T" XDG_RUNTIME_DIR="$T/run" XDG_CACHE_HOME="$T/cache" XDG_STATE_HOME="$T/state" \
    XDG_CONFIG_HOME="$T/cfg" WAYLAND_DISPLAY=wayland-lkg NYXUS_TRANSLATOR_PLUGIN=/nonexistent NYXUS_SHELL_FALLBACK=/bin/true \
    bash "$SUP" qs --log-rules 'x=false' & SUPPID=$!
wait_count "last-known-good: watching $(readlink -f "$T/cfg/quickshell")/shell.qml" "$LOG" 1 5 \
  && ok "plain qs: watches \$XDG_CONFIG_HOME/quickshell/shell.qml" || bad "default tree: $(grep 'last-known-good' "$LOG" | head -1)"
stop_sup

echo "PASS=$PASS FAIL=$FAILN"
(( FAILN == 0 ))
