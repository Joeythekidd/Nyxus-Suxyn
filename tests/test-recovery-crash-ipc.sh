#!/usr/bin/env bash
# test-recovery-crash-ipc.sh — T-0039 / PRP-0050: a crash notification's "View report" opens Settings ▸ Recovery on
# that report, never a terminal.
#
# bin/nyxus-crash-view asks the running shell `qs ipc call recovery crash DIGEST.json` and falls back to a terminal
# unless the answer is "showing". Before T-0039 the "recovery" IpcHandler had no crash() at all.
#
# This runs the REAL shell (quickshell/shell.qml) headless, exactly like tests/qs-loadtest.sh: cage with the pixman
# renderer, a scratch HOME and XDG_RUNTIME_DIR, env -i, no system bus, no live IPC socket, nothing on any screen.
# coredumpctl / journalctl are stubbed (NYXUS_COREDUMPCTL / NYXUS_JOURNALCTL), so the host journal is not read.
# Then, against that instance:
#   1. `recovery state` answers (the door exists and the shell is up);
#   2. `recovery crash <planted digest>` answers "showing";
#   3. the whole chain ran: Settings opened Recovery, the page took the digest and recovery-io.py crash-report saved
#      report-*.txt beside it (the report the page shows), with the planted program's name in it;
#   4. `recovery crash relative.json` and `recovery crash ""` are refused (not "showing"), so nyxus-crash-view falls
#      back instead of believing a report is on screen;
#   5. the shell log has no QML error (ReferenceError / TypeError / not a type …), read after the shell stops.
# Needs cage + qs: exits 77 (SKIP) without them. Never touches the live session.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TREE="$ROOT/quickshell"
QS=${QS_BIN:-$(command -v qs || true)}
command -v cage >/dev/null 2>&1 || { echo "SKIP: needs cage (headless compositor)"; exit 77; }
[ -n "$QS" ] && [ -x "$QS" ] || { echo "SKIP: needs qs (quickshell)"; exit 77; }
# scripts/run-tests.sh puts a TRIPWIRE `qs` first on PATH on purpose: running the whole shell is opt-in there, like
# tests/qs-loadtest.sh (--qml). Respect it (never hunt for the real binary behind it): skip, and say how to run this.
if ! qv=$("$QS" --version 2>&1) || printf '%s' "$qv" | grep -q TRIPWIRE; then
  echo "SKIP: qs is the run-tests tripwire (the whole shell is opt-in): run tests/test-recovery-crash-ipc.sh directly, or set QS_BIN"
  exit 77
fi

PASS=0; FAIL=0
ok()   { echo "ok    $*"; PASS=$((PASS + 1)); }
fail() { echo "FAIL  $*"; FAIL=$((FAIL + 1)); }

# short path: the qs IPC socket must fit in sun_path (108 bytes)
WORK=${QS_LOADTEST_WORK:-$HOME/.nyxus/agent-state/scratch/qs-loadtest}
mkdir -p "$WORK"
RUN=$(mktemp -d "$WORK/c.XXXX")
H="$RUN/h"; R="$RUN/x"; LOG="$RUN/shell.log"; STUB="$RUN/stub"
mkdir -p "$H/.config/nyxus" "$H/.local/share" "$H/.cache/nyxus/crashes" "$R" "$STUB"; chmod 700 "$R"
echo '{"schema_version":5,"look_set":"ice"}' > "$H/.config/nyxus/settings.json"
printf '#!/bin/sh\nexit 0\n' > "$STUB/true"; chmod +x "$STUB/true"

CRASHES="$H/.cache/nyxus/crashes"
DIGEST="$CRASHES/20261218-120000-nyxtestcrasher.json"
printf '{"comm": "nyxtestcrasher", "exe": "/usr/bin/nyxtestcrasher", "pid": "4242", "signal": "SIGSEGV", "timestamp": "1766059200"}\n' > "$DIGEST"

ENV=(env -i LANG=C.UTF-8 QML_XHR_ALLOW_FILE_READ=1 PATH="$PATH" HOME="$H" XDG_RUNTIME_DIR="$R"
     PYTHONDONTWRITEBYTECODE=1 DBUS_SYSTEM_BUS_ADDRESS=unix:path=/nonexistent/qs-crash-ipc-system-bus
     NYXUS_COREDUMPCTL="$STUB/true" NYXUS_JOURNALCTL="$STUB/true" NYXUS_LOOK=ice)
# the scratch runtime dir holds only this instance; the CLI has no WAYLAND_DISPLAY, so do not filter by display
ipc() { "${ENV[@]}" timeout 10 "$QS" ipc --any-display -p "$TREE/shell.qml" call recovery "$@"; }

"${ENV[@]}" WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman QT_QPA_PLATFORM=wayland \
    timeout -k 5 150 cage -- "$QS" -p "$TREE/shell.qml" > "$LOG" 2>&1 &
CAGE=$!
cleanup() {
  kill "$CAGE" 2>/dev/null; wait "$CAGE" 2>/dev/null
  if [ "$FAIL" -eq 0 ]; then rm -rf "$RUN"; else echo "      kept for a look: $RUN"; fi
}
trap cleanup EXIT

# 1. the shell is up and the recovery door answers
st=""
for _ in $(seq 1 90); do
  kill -0 "$CAGE" 2>/dev/null || break
  st=$(ipc state 2>&1) && [ -n "$st" ] && break
  st=""; sleep 1
done
if [ -n "$st" ]; then ok "the headless shell answers \`qs ipc call recovery state\` ($st)"
else fail "the headless shell never answered \`recovery state\`"; sed 's/\x1b\[[0-9;]*m//g' "$LOG" | tail -20 | sed 's/^/      /'; exit 1; fi

# 2. the door nyxus-crash-view knocks on
r=$(ipc crash "$DIGEST" 2>&1)
[ "$r" = "showing" ] && ok "\`recovery crash DIGEST\` answers \"showing\"" || fail "\`recovery crash DIGEST\` answered: $r"

# 3. the whole chain ran: Settings ▸ Recovery took the digest and crash-report saved the report beside it
rep=""
for _ in $(seq 1 60); do
  rep=$(find "$CRASHES" -maxdepth 1 -name 'report-*.txt' -print -quit)
  [ -n "$rep" ] && break
  sleep 1
done
if [ -n "$rep" ]; then
  ok "Settings ▸ Recovery opened the report (recovery-io.py crash-report saved $(basename "$rep"))"
  grep -q nyxtestcrasher "$rep" && ok "the saved report is the planted crash (nyxtestcrasher)" \
    || fail "the saved report does not name the planted program"
else
  fail "no report-*.txt appeared in 60 s: Settings ▸ Recovery never opened the digest"
fi

# 4. a request that is not an absolute .json path is refused, so the caller falls back
for bad in "relative.json" "" "/tmp/not-a-digest.txt"; do
  r=$(ipc crash "$bad" 2>&1)
  [ "$r" != "showing" ] && ok "\`recovery crash '$bad'\` is refused ($r)" || fail "\`recovery crash '$bad'\` claimed \"showing\""
done

# 5. no QML error while doing it
FATAL='is not a type|Type [A-Za-z0-9_.]+ unavailable|Failed to load configuration|ReferenceError|TypeError|is not defined|Cannot assign|Non-existent attached object|is ambiguous|Invalid property assignment'
kill -0 "$CAGE" 2>/dev/null && ok "the shell is still running" || fail "the shell died during the test"
# qs writes its log through a pipe (block-buffered): stop the shell first so every line is in the file, then read it.
# LIMIT: in the full shell a binding error inside a Settings page did not reach this log in testing (a null read in
# the report panel's caption was caught only by tests/qs-loadtest.sh --mode pages, which loads every page on its own).
# Keep running qs-loadtest's pages mode for page-level binding errors; this check covers the shell itself.
kill "$CAGE" 2>/dev/null; wait "$CAGE" 2>/dev/null
errs=$(sed 's/\x1b\[[0-9;]*m//g' "$LOG" | grep -E "$FATAL" | grep -v 'HyprCompat: could not read hyprctl version' | head -5)
[ -z "$errs" ] && ok "the shell log has no QML error" || { fail "QML errors in the shell log"; printf '%s\n' "$errs" | sed 's/^/      /'; }

echo "test-recovery-crash-ipc: $([ $FAIL -eq 0 ] && echo PASS || echo "FAIL ($FAIL)") ($PASS ok)"
[ "$FAIL" -eq 0 ]
