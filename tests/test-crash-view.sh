#!/usr/bin/env bash
# test-crash-view.sh — Q-035: nyxus-crash-view falls back to the readable report in a terminal when no shell
# answers. Runs in bubblewrap (read-only /, empty /run, no network, cleared env); terminals and qs are
# log-only stand-ins, so no window can open. Needs bwrap and the shell's recovery-io.py (NYXUS_RECOVERY_IO,
# default: ../quickshell/recovery-io.py of this tree). Exit 0 = pass.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IO="${NYXUS_RECOVERY_IO:-$HERE/quickshell/recovery-io.py}"
command -v bwrap >/dev/null || { echo "SKIP: bwrap not installed"; exit 0; }
[ -f "$IO" ] || { echo "SKIP: no recovery-io.py at $IO"; exit 0; }
grep -q '"crash-report"' "$IO" || { echo "SKIP: $IO predates Q-035 (no crash-report verb); set NYXUS_RECOVERY_IO to the shell's copy"; exit 0; }
SB="$(mktemp -d "${TMPDIR:-/tmp}/q035-cv.XXXXXX")"; trap 'rm -rf "$SB"' EXIT
mkdir -p "$SB/hm/c" "$SB/bin"
printf '{"timestamp":"%s","comm":"demo","pid":"4242","signal":"SIGSEGV"}\n' "$(date +%s)000000" > "$SB/hm/c/20261204-090000-demo.json"
for t in qs xdg-terminal-exec; do printf '#!/bin/sh\necho "%s $*" >> "%s/calls"\n[ "%s" = qs ] && exit 1\nexit 0\n' "$t" "$SB" "$t" > "$SB/bin/$t"; done
printf '#!/bin/sh\necho "   #0  0x1 boom (libdemo.so + 0x1)"\n' > "$SB/bin/coredumpctl"
printf '#!/bin/sh\necho "log line"\n' > "$SB/bin/journalctl"
chmod +x "$SB/bin/"*
bwrap --ro-bind / / --dev /dev --proc /proc --tmpfs /run --tmpfs /tmp --bind "$SB" "$SB" --unshare-net --die-with-parent \
  --clearenv --setenv HOME "$SB/hm" --setenv PATH "$SB/bin:/usr/bin" --setenv USER tester \
  --setenv NYXUS_CRASH_DIR "$SB/hm/c" --setenv NYXUS_RECOVERY_IO "$IO" \
  --setenv NYXUS_COREDUMPCTL "$SB/bin/coredumpctl" --setenv NYXUS_JOURNALCTL "$SB/bin/journalctl" \
  bash "$HERE/bin/nyxus-crash-view" 4242 >/dev/null 2>"$SB/err"
rc=$?; f=0
grep -q "^qs ipc call recovery crash $SB/hm/c/20261204-090000-demo.json" "$SB/calls" && echo "PASS  asked the desktop first (pid -> digest)" || { echo "FAIL  no ipc try: $(cat "$SB/calls")"; f=1; }
grep -q "^xdg-terminal-exec less -R $SB/hm/c/report-" "$SB/calls" && echo "PASS  fell back to a terminal with the report" || { echo "FAIL  no terminal: $(cat "$SB/calls")"; f=1; }
r="$(ls "$SB"/hm/c/report-*-view.txt 2>/dev/null | head -1)"
[ -n "$r" ] && grep -q "boom" "$r" && grep -q "log line" "$r" && echo "PASS  report has the stack and the log" || { echo "FAIL  report: $(cat "$r" 2>&1 | head -5)"; f=1; }
[ -n "$r" ] && [ "$(stat -c %a "$r")" = 600 ] && echo "PASS  report is private (600)" || { echo "FAIL  report mode"; f=1; }
[ $rc = 0 ] && echo "PASS  exit 0" || { echo "FAIL  rc=$rc $(cat "$SB/err")"; f=1; }
exit $f
