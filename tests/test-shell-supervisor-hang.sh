#!/usr/bin/env bash
# test-shell-supervisor-hang.sh — the HUNG-shell watchdog (proc-isolation 12-12) in bin/nyxus-shell-supervisor,
# and how it composes with the last-known-good shell (M-3, ship/reliability-1211) after the P0-4b merge.
# Before this test nothing exercised watch_hang: the LKG/fallback tests' fake `qs ipc` never answers "pong".
# No compositor, no real quickshell:
#   · a fake `qs` that is the shell (stays up), `qs list` and `qs ipc`. `qs ipc --pid P call nyxus ping`
#     answers "pong" unless $T/hang exists (then: no answer, like a shell stuck in a loop).
#   · a private XDG_RUNTIME_DIR with a stand-in wayland socket, private XDG_STATE_HOME / XDG_CACHE_HOME.
# Timings are shortened only through the supervisor's NYXUS_SHELL_* overrides. Every process the test starts is its
# own child and is stopped by a pid it captured. Exit 0 = PASS.
# shellcheck disable=SC2015  # `check && ok … || bad …`: ok() always returns 0
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUP="${SUP:-$HERE/../bin/nyxus-shell-supervisor}"
ISO="$HERE/../iso-builder/profile/airootfs/usr/local/bin/nyxus-shell-supervisor"
T="$(mktemp -d "${TMPDIR:-/tmp}/hang-sup.XXXXXX")" || exit 2
SUPPID=0
stop_sup() {
  if [[ $SUPPID -gt 0 ]]; then kill "$SUPPID" 2>/dev/null; wait "$SUPPID" 2>/dev/null; SUPPID=0; fi
  if [[ -f "$T/shell.pid" ]]; then kill -9 "$(cat "$T/shell.pid")" 2>/dev/null; fi
}
fin() { stop_sup; sleep 0.2; chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"; }
trap fin EXIT
PASS=0; FAILN=0
ok()  { echo "ok    $*"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $*"; FAILN=$((FAILN+1)); }

mkdir -p "$T/bin" "$T/run" "$T/cache" "$T/state" "$T/tree"
chmod 700 "$T/run"
python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])' "$T/run/wayland-hang"
echo "GOOD v1" > "$T/tree/shell.qml"

cat > "$T/bin/qs" <<EOF
#!/bin/bash
case "\${1:-}" in
  list) exit 0 ;;
  ipc)  echo "\$(date +%s.%N) ipc \$*" >> "$T/ipc.events"
        if [[ "\$*" == *"call nyxus ping"* ]]; then [[ -e "$T/hang" ]] && exit 1; echo pong; exit 0; fi
        echo pushed; exit 0 ;;
esac
p=""; while [[ \$# -gt 0 ]]; do case "\$1" in -p) p="\$2"; shift 2 ;; *) shift ;; esac; done
f="\$p"; [[ -d "\$f" ]] && f="\$f/shell.qml"
echo \$\$ > "$T/shell.pid"
echo "\$(date +%s.%N) start \$f \$\$" >> "$T/shell.events"
echo "  INFO: Configuration Loaded"; exec sleep 600
EOF
chmod +x "$T/bin/qs"

LOG="$T/cache/nyxus/shell.log"
count() { if [[ -f "$2" ]]; then grep -c -- "$1" "$2"; else echo 0; fi; }
wait_count() {  # pattern file n timeout_s
  local i=0 lim=$(( $4 * 10 ))
  while (( i < lim )); do [[ "$(count "$1" "$2")" -ge "$3" ]] && return 0; sleep 0.1; i=$((i+1)); done
  return 1
}
shellpid() { cat "$T/shell.pid" 2>/dev/null; }
start_sup() {  # HANG_SECS
  rm -f "$T/hang" "$T/ipc.events" "$T/shell.events" "$T/shell.pid" "$LOG"
  env -i PATH="$T/bin:/usr/bin:/bin" HOME="$T" XDG_RUNTIME_DIR="$T/run" XDG_CACHE_HOME="$T/cache" \
      XDG_STATE_HOME="$T/state" XDG_CONFIG_HOME="$T/noconfig" WAYLAND_DISPLAY=wayland-hang \
      NYXUS_TRANSLATOR_PLUGIN=/nonexistent NYXUS_SHELL_FALLBACK=/bin/true \
      NYXUS_SHELL_BACKOFF_INITIAL=1 NYXUS_SHELL_BACKOFF_MAX=4 NYXUS_SHELL_HEALTHY_RESET=6 \
      NYXUS_SHELL_FALLBACK_AFTER=99 NYXUS_SHELL_FALLBACK_LONG_WAIT=99 \
      NYXUS_SHELL_LKG_HEALTHY=2 NYXUS_SHELL_LKG_QUICK=2 NYXUS_SHELL_LKG_AFTER=2 NYXUS_SHELL_LKG_TOAST_AFTER=1 \
      NYXUS_SHELL_HANG_SECS="$1" NYXUS_SHELL_HANG_EVERY=1 \
      bash "$SUP" qs -p "$T/tree" &
  SUPPID=$!
}

# ── 0. the merge kept both feature sets, and the ISO copy is the same file ────────────────────────
for pat in 'watch_hang "${child}" & watcher=$!' 'LKG_DIR=' 'thp:never,narenas:2' 'c ~ /(^|\/)shell\.qml$/' \
           'if (( watcher > 0 )); then kill "${watcher}"' 'lkg_timer=0; toast_timer=0'; do
  grep -qF -- "$pat" "$SUP" && ok "supervisor has: $pat" || bad "supervisor lost: $pat"
done
cmp -s "$SUP" "$ISO" && ok "ISO copy byte-identical to bin/nyxus-shell-supervisor" || bad "ISO copy differs from bin/"

# ── 1. a healthy shell answers: no kill ────────────────────────────────────────────────────────────
start_sup 3
wait_count 'start ' "$T/shell.events" 1 5 || bad "shell never started"
first=$(shellpid)
wait_count 'call nyxus ping' "$T/ipc.events" 3 8 && ok "watcher pings the running shell (qs ipc --pid ... call nyxus ping)" \
  || bad "no pings: $(cat "$T/ipc.events" 2>/dev/null | tail -2)"
grep -q -- "--pid ${first} call nyxus ping" "$T/ipc.events" && ok "pings go to the shell's own pid (${first})" || bad "pings not addressed to ${first}"
sleep 2
[[ "$(count 'HUNG' "$LOG")" -eq 0 ]] && kill -0 "$first" 2>/dev/null && ok "answering shell left alone" || bad "answering shell was killed"

# ── 2. a short silence (< HANG_SECS) is logged, not punished ───────────────────────────────────────
: > "$T/hang"; sleep 1.2; rm -f "$T/hang"
wait_count 'was silent for about' "$LOG" 1 6 && ok "short silence logged ('answers again')" || bad "short silence not logged"
[[ "$(count 'HUNG' "$LOG")" -eq 0 ]] && kill -0 "$first" 2>/dev/null && ok "short silence: shell not killed" || bad "short silence killed the shell"

# ── 3. a hung shell is killed and the NORMAL tree restarts (one hang is not a bad tree) ────────────
: > "$T/hang"
wait_count "shell ${first} HUNG: no answer for" "$LOG" 1 10 && ok "hung shell detected and logged with its state" || bad "hang not detected: $(tail -3 "$LOG")"
i=0; while kill -0 "$first" 2>/dev/null && (( i < 30 )); do sleep 0.1; i=$((i+1)); done
kill -0 "$first" 2>/dev/null && bad "hung shell ${first} still alive" || ok "hung shell ${first} killed"
wait_count "shell exited 137" "$LOG" 1 5 && ok "exit recorded as 137 (SIGKILL)" || bad "no 'exited 137' line: $(tail -3 "$LOG")"
rm -f "$T/hang"
wait_count 'start ' "$T/shell.events" 2 8 && ok "shell restarted after the hang kill" || bad "no restart after the hang kill"
second=$(shellpid)
[[ "$second" != "$first" ]] && grep -q "start $T/tree/shell.qml $second" "$T/shell.events" \
  && ok "restart runs the real tree, not the safe copy" || bad "restart did not run the real tree: $(tail -1 "$T/shell.events")"
[[ "$(count 'SAFE COPY' "$LOG")" -eq 0 && "$(count 'safe copy' "$LOG")" -eq 0 ]] && ok "one hang does not trigger the last-known-good fallback" \
  || bad "LKG fallback after a single hang"
wait_count "--pid ${second} call nyxus ping" "$T/ipc.events" 1 8 && ok "a new watcher follows the restarted shell (${second})" || bad "no watcher for the restarted shell"

# ── 4. on supervisor exit the watcher goes too (no stray children) ─────────────────────────────────
kids=$(ps -o pid= --ppid "$SUPPID" | tr -s ' \n' ' ')
kill "$SUPPID"; wait "$SUPPID" 2>/dev/null; SUPPID=0
sleep 0.5
left=""; for k in $kids; do kill -0 "$k" 2>/dev/null && left="$left $k"; done
[[ -z "$left" ]] && ok "supervisor exit: every child it had (${kids% }) is gone (watcher, shell, timers)" || bad "children still alive after supervisor exit:${left}"

# ── 5. NYXUS_SHELL_HANG_SECS=0 switches the watcher off ────────────────────────────────────────────
start_sup 0
wait_count 'start ' "$T/shell.events" 1 5 || bad "shell never started (HANG_SECS=0)"
sleep 2.5
[[ "$(count 'call nyxus ping' "$T/ipc.events")" -eq 0 ]] && ok "HANG_SECS=0: no pings at all" || bad "HANG_SECS=0 still pings"
stop_sup

echo "---- $PASS passed, $FAILN failed"
[[ $FAILN -eq 0 ]]
