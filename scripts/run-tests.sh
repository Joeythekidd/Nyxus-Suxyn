#!/usr/bin/env bash
# run-tests.sh — the ONE test runner for the Nyxus-Suxyn build tree (audit M-36).
#
# Discovers every test in the tree and runs it, each in its own scratch HOME with the
# session bus/display cleared and a tripwire PATH (sudo/pkexec/... stand-ins that fail
# loudly, so a test can never silently reach a real root tool). Prints one PASS/FAIL/SKIP
# line per test and a summary; exit 0 only when nothing FAILed.
#
# What is discovered (archive/, .preview-home/, REDESIGN/, .git/ are never searched):
#   py   quickshell/tests/test_*.py  tests/test_*.py  tests/test-*.py  opt/*/*/tests/test_*.py  personal/*/tests/test_*.py
#   js   quickshell/tests/test_*.js                      (run with node)
#   sh   scripts/test-*  tests/test-*.sh  quickshell/tests/test-*.sh  machines/*/sbin/test-*  machines/*/owner-steps/*/tests/test-*.sh
#        (quickshell/tests/test-*.sh get a fresh WORKDIR as their one argument)
#   cpp  engine/tests/*_test.cpp                         (needs a C++ compiler + Qt headers; SKIP if absent)
#   qml  tests/qs-loadtest.sh  (cold-loads the WHOLE shell in a headless cage, lock/greeter
#        included; slow) — only with --qml. Default: reported as SKIP (opt-in).
#
# Sandbox root (audit R4, 12-11): the runner picks ONE short root itself and ignores the caller's TMPDIR, so results do not
# depend on where the caller's TMPDIR or HOME point. Default <account home>/.nyx-test (account home from passwd, not $HOME),
# override NYX_TEST_ROOT=<dir> (old name NYX_TEST_BASE). The root is refused (exit 2) when it is too long for AF_UNIX
# socket paths (> 30 chars), under /run /var /dev /proc /sys /usr /etc /opt ... (the Store refuses system folders), or under
# the account's ~/.cache ~/.config ~/.local ~/.ssh ~/.gnupg (Store keep list) or ~/.nyxus/agent-state (owner deny list).
# Layout: HOME = <root>/XXXXXX/scratch/hNNNNN (data tests refuse a HOME without /scratch/ in it); TMPDIR = <root>/XXXXXX/tNNNNN
# and XDG_RUNTIME_DIR = <root>/XXXXXX/xNNNNN sit OUTSIDE the HOME so they stay short: the deepest socket a test makes today
# (the installer-awake supervisor: TMPDIR/nyxus-installer-test-XXXXXXXX/nyxus-installer-XXXXXXXX/awake.sock) needs
# TMPDIR <= ~42 chars, i.e. root <= 30.
# A test that exits 77 (the automake "skipped" code) is counted as SKIP.
#
# Known load-sensitive tests are listed in scripts/run-tests.load-sensitive.txt: one that FAILs in the full run is
# re-run alone once, and PASS alone is reported as FLAKY (counted as passed, named in the summary), never hidden.
# Use -j 2 or lower for gate runs.
#
# Usage: scripts/run-tests.sh [--list] [--qml] [--keep] [-k SUBSTR]... [-j N] [--timeout SEC] [ROOT]
#   --list     print what would run, run nothing
#   -k SUBSTR  only tests whose path contains SUBSTR (repeatable)
#   --skip SUBSTR  leave out tests whose path contains SUBSTR (repeatable)
#   -j N       run N tests at once (default 1)
#   --keep     keep the scratch dir and per-test logs (path printed); default: logs of FAILs are shown, dir removed
#   --print-root  print the sandbox root that would be used (after its checks) and exit
# scripts/run-tests.known-failures.txt lists tests that are red today for a documented reason (XFAIL: reported, not fatal).
# Exit: 0 all PASS (SKIPs allowed), 1 any FAIL, 2 usage/setup error.
# A test that exits 0, prints a line starting "SKIP" and no PASS/ok line is counted as SKIP (e.g. "needs the commit history").
set -u
LIST=0; PRINT_ROOT=0; QML=0; KEEP=0; JOBS=1; TMO=180; FILTERS=(); SKIPS=(); ROOT_ARG=""
while [ $# -gt 0 ]; do
  case "$1" in
    --list) LIST=1;; --print-root) PRINT_ROOT=1;; --qml) QML=1;; --keep) KEEP=1;;
    -k) FILTERS+=("${2:?-k needs a value}"); shift;;
    --skip) SKIPS+=("${2:?--skip needs a value}"); shift;;
    -j) JOBS="${2:?-j needs a number}"; shift;;
    --timeout) TMO="${2:?}"; shift;;
    -h|--help) sed -n 2,36p "${BASH_SOURCE[0]}"; exit 0;;
    -*) echo "run-tests: unknown option $1" >&2; exit 2;;
    *) ROOT_ARG="$1";;
  esac; shift
done
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${ROOT_ARG:-$HERE/..}" && pwd)" || exit 2
cd "$ROOT" || exit 2
QS=quickshell; [ -d "$QS/tests" ] || QS=.   # the shell tree itself

# ---- discovery ------------------------------------------------------------
PRUNE=( -path ./.git -o -path ./archive -o -path ./.preview-home -o -path ./REDESIGN -o -path '*/node_modules' -o -path '*/fixtures' -o -path '*/__pycache__' )
found() { find . \( "${PRUNE[@]}" \) -prune -o -type f "$@" -print | sed 's|^\./||' | sort; }
TESTS=(); DISC=()
add() { local kind="$1" f; shift; while IFS= read -r f; do [ -n "$f" ] || continue
  DISC+=("$f")   # remember everything discovery covers, before -k / --skip narrow the run (used by the coverage guard)
  local s; for s in "${SKIPS[@]}"; do [[ "$f" == *"$s"* ]] && continue 2; done
  if [ ${#FILTERS[@]} -gt 0 ]; then local ok=0 k; for k in "${FILTERS[@]}"; do [[ "$f" == *"$k"* ]] && ok=1; done; [ $ok = 1 ] || continue; fi
  TESTS+=("$kind $f"); done; }
add py  < <(found \( -path './quickshell/tests/*' -o -path './tests/*' -o -path './opt/*/*/tests/*' -o -path './personal/*/tests/*' \) \( -name 'test_*.py' -o -name 'test-*.py' \))
add js  < <(found -path './quickshell/tests/*' -name 'test_*.js')
add sh  < <(found \( -path './scripts/test-*' -o -path './tests/test-*.sh' -o -path './quickshell/tests/test-*.sh' -o -path './machines/*/sbin/test-*' -o -path './machines/*/owner-steps/*/tests/test-*.sh' \) ! -name '*.py')
add cpp < <(found -path './engine/tests/*' -name '*_test.cpp')
[ "$QML" = 1 ] && add qml < <(found -path './tests/qs-loadtest.sh')
# coverage guard: any test_*.py / test-*.py / test-*.sh / test_*.js anywhere in the repo (outside .git, archive/, legacy/, fixtures)
# that discovery above does not cover is a test that would silently never run: count it and warn loudly (it is also a FAIL, so
# it cannot be missed). Cover it by adding a discovery path above, or move it under archive/ or legacy/.
UNCOVERED=()
while IFS= read -r f; do
  [ -n "$f" ] || continue
  c=0; for d in "${DISC[@]}"; do [ "$d" = "$f" ] && { c=1; break; }; done
  [ $c = 1 ] || UNCOVERED+=("$f")
done < <(find . \( -path ./.git -o -path ./archive -o -path ./legacy -o -path ./.preview-home -o -path ./REDESIGN -o -path '*/node_modules' -o -path '*/fixtures' -o -path '*/__pycache__' \) -prune -o -type f \( -name 'test_*.py' -o -name 'test-*.py' -o -name 'test-*.sh' -o -name 'test_*.js' \) -print | sed 's|^\./||' | sort)
# scripts/test-* written in python (shebang) run as py
for i in "${!TESTS[@]}"; do
  read -r k f <<<"${TESTS[$i]}"
  if [ "$k" = sh ] && head -c 80 "$f" | head -1 | grep -q 'python'; then TESTS[$i]="py $f"; fi
done

if [ ${#UNCOVERED[@]} -gt 0 ]; then
  echo "WARNING: ${#UNCOVERED[@]} test file(s) exist in the repo but are NOT covered by test discovery (they would never run):" >&2
  printf '   %s\n' "${UNCOVERED[@]}" >&2
fi
if [ "$LIST" = 1 ]; then printf '%s\n' "${TESTS[@]}"; echo "${#TESTS[@]} tests discovered$([ $QML = 0 ] && echo ' (+1 qml loadtest, opt-in with --qml)')"; exit 0; fi
[ ${#TESTS[@]} -gt 0 ] || { echo "run-tests: no tests found under $ROOT" >&2; exit 2; }

# ---- sandbox ----------------------------------------------------------------
# ONE short root, chosen here (see the header): never the caller's TMPDIR, never a path that depends on the caller's HOME.
ACCT_HOME="$(getent passwd "$(id -u)" 2>/dev/null | cut -d: -f6)"; [ -n "$ACCT_HOME" ] || ACCT_HOME="$HOME"
ROOT_DEFAULT=0; TROOT="${NYX_TEST_ROOT:-${NYX_TEST_BASE:-}}"
[ -n "$TROOT" ] || { TROOT="$ACCT_HOME/.nyx-test"; ROOT_DEFAULT=1; }
case "$TROOT" in /*) ;; *) echo "run-tests: sandbox root must be absolute: $TROOT" >&2; exit 2;; esac
TROOT="$(realpath -m "$TROOT")"
root_bad() {   # why the root is unusable, or nothing
  local r="$1/" d
  [ ${#1} -le 30 ] || { echo "too long (${#1} chars > 30: socket paths under it would pass the 108-byte AF_UNIX limit)"; return; }
  for d in /run /var /dev /proc /sys /usr /etc /opt /boot /srv /root /snap /bin /sbin /lib /lib64; do
    case "$r" in "$d"/*) echo "under $d (a system folder: the Store refuses it as a stand-in)"; return;; esac; done
  for d in .cache .config .local .ssh .gnupg .nyxus/agent-state; do
    case "$r" in "$ACCT_HOME/$d"/*) echo "under ~/$d (the Store keep list / the owner overlay deny list)"; return;; esac; done
}
WHY="$(root_bad "$TROOT")"
[ -z "$WHY" ] || { echo "run-tests: sandbox root $TROOT is $WHY; set NYX_TEST_ROOT to a short private dir (default ~/.nyx-test)" >&2; exit 2; }
if [ "$PRINT_ROOT" = 1 ]; then echo "$TROOT"; exit 0; fi
mkdir -p "$TROOT" && chmod 700 "$TROOT" || exit 2
# a test that needs lots of disk (the restic backup test wants 16 GB spare) gets its TMPDIR on $NYX_TEST_BIG_BASE
# (default ~/.cache of the account) when the root has under 20 GB free.
BIG=""; if [ "$(df -Pk "$TROOT" | awk 'NR==2{print int($4/1048576)}')" -lt 20 ]; then
  BIG="${NYX_TEST_BIG_BASE:-$ACCT_HOME/.cache}/nt-big.$$"; fi   # path only: created lazily, when the restic test is about to run
RUN="$(mktemp -d "$TROOT/XXXXXX")" || exit 2
BASE="$RUN/scratch"
mkdir -p "$BASE/logs" "$BASE/trip"
SB="$(dirname "$BASE")"
declare -A PRE_PYC=() PRE_PYCACHE=()
while IFS= read -r -d '' p; do PRE_PYC["$p"]=1; done < <(find "$ROOT" -name .git -prune -o -type f -name '*.pyc' -print0)
while IFS= read -r -d '' p; do PRE_PYCACHE["$p"]=1; done < <(find "$ROOT" -name .git -prune -o -type d -name '__pycache__' -print0)
cleanup_new_bytecode() {
  [ -d "$ROOT" ] || return 0
  local p
  while IFS= read -r -d '' p; do
    [[ -n "${PRE_PYC[$p]:-}" ]] || rm -f -- "$p"
  done < <(find "$ROOT" -name .git -prune -o -type f -name '*.pyc' -print0 2>/dev/null)
  while IFS= read -r -d '' p; do
    [[ -n "${PRE_PYCACHE[$p]:-}" ]] || rm -rf -- "$p"
  done < <(find "$ROOT" -name .git -prune -o -type d -name '__pycache__' -print0 2>/dev/null)
}
on_exit() {
  cleanup_new_bytecode
  if [ "$KEEP" = 1 ]; then
    if [ -n "$BIG" ]; then rmdir "$BIG" 2>/dev/null || true; fi   # --keep keeps data, but never an empty big dir
  else
    rm -rf "$SB"
    if [ -n "$BIG" ]; then rm -rf "$BIG"; fi
    if [ "$ROOT_DEFAULT" = 1 ]; then rmdir "$TROOT" 2>/dev/null || true; fi
  fi
}
trap on_exit EXIT
# the whole-shell load test (--qml) is the one test that may run the real qs: resolve it here, before any test
# gets the tripwire PATH below, and hand it over as QS_BIN (PRP-0054: under `env -i` + the tripwire PATH,
# qs-loadtest.sh's own `command -v qs` found the qs stand-in and every --qml run failed with rc 97)
REAL_QS=""
if [ "$QML" = 1 ]; then
  REAL_QS="$(command -v qs || true)"
  case "$REAL_QS" in /*) [ -x "$REAL_QS" ] && ! grep -qs TRIPWIRE "$REAL_QS" || REAL_QS="";; *) REAL_QS="";; esac
fi
# tripwire stand-ins: any test reaching a real root/system tool through PATH fails loudly
for t in sudo pkexec run0 doas paccache firewall-cmd rfkill nmcli bluetoothctl systemctl busctl gdbus loginctl hyprctl qs ydotool dbus-send notify-send; do
  printf '#!/bin/sh\necho "TRIPWIRE: test reached real %s ($*)" >&2\nexit 97\n' "$t" > "$BASE/trip/$t"; chmod +x "$BASE/trip/$t"
done
# PRP-0102: the shell's Prefs run `nyxus-publish-look` by name, and a headless shell test builds its own environment, so
# the NYXUS_LOOK_* given to each test below do not reach it (test_t0049_d3_live.py rewrote /var/lib/nyxus/look in a full
# run). This one runs the tree's publisher with the root helper's socket and the look file pointed at nothing, whatever
# environment the test gave it: the publisher then finds no state folder and does nothing, as on a non-Nyxus system.
printf '#!/bin/sh\nNYXUS_LOOK_SOCK="%s/no-nyxus-look.sock" NYXUS_LOOK_FILE="%s/no-look-state/look" exec bash "%s/bin/nyxus-publish-look" "$@"\n' \
  "$BASE" "$BASE" "$ROOT" > "$BASE/trip/nyxus-publish-look"; chmod +x "$BASE/trip/nyxus-publish-look"
CERTS=""
mkcerts() { [ -n "$CERTS" ] || { CERTS="$BASE/certs"; sh "$ROOT/$QS/tests/fixtures/mkcert.sh" "$CERTS" >/dev/null || CERTS=""; }; }

run_one() {   # run_one KIND FILE  -> writes $BASE/logs/<n>.{log,rc}; prints result line
  local kind="$1" f="$2" id; id="$(echo "$f" | tr '/ ' '__')"
  local n=$(( $(printf %s "$f" | cksum | cut -d" " -f1) % 100000 ))
  local home="$BASE/h$n" xdir="$RUN/x$n"; mkdir -p "$RUN/t$n" "$xdir" "$home/.nyxus/agent-state/scratch"; chmod 700 "$xdir"
  local log="$BASE/logs/$id.log" rc t0=$SECONDS
  local tdir="$RUN/t$n"; case "$f" in *restic_backup*) [ -n "$BIG" ] && tdir="$BIG/$(basename "$home")" && mkdir -p "$tdir";; esac
  local -a env=( HOME="$home" TMPDIR="$tdir" XDG_RUNTIME_DIR="$xdir"
                 DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent PYTHONDONTWRITEBYTECODE=1
                 NYX_TEST_TMP="$tdir" NYXUS_REPO="$ROOT" PATH="$BASE/trip:$PATH" LC_ALL=C.UTF-8
                 # PRP-0102: a headless shell's Prefs call the real nyxus-publish-look, which would ask the root helper's
                 # socket to rewrite the login screen's look. A socket and a folder that do not exist make it do nothing.
                 NYXUS_LOOK_SOCK="$xdir/no-nyxus-look.sock" NYXUS_LOOK_FILE="$home/no-look-state/look" )
  local -a cmd; local dir="$ROOT"
  case "$kind" in
    py)  cmd=(python3 -I -B "$ROOT/$f")
         case "$f" in
           *test_calendar_security.py|*test_calendar_sync.py)
             mkcerts; [ -n "$CERTS" ] || { echo "SKIP  $f  (could not make test certs: openssl missing?)"; echo SKIP >"$log.rc"; return; }
             # these assert a SEALED PATH (no /usr/bin): stub dir + the interpreter's own dir only
             local sealed="$home/bin"; mkdir -p "$sealed"; cp -a "$ROOT/$QS/tests/stubs/." "$sealed/"
             ln -sf "$(command -v python3)" "$sealed/python3"
             env=( "${env[@]/PATH=*/PATH=$sealed}" ); env+=( SSL_CERT_FILE="$CERTS/ca.pem" )
             cmd=("$sealed/python3" -I -B "$ROOT/$f" "$ROOT/$QS" "$CERTS");;
           quickshell/tests/*) # a test whose first line of real work is `WT = sys.argv[1]` is given the shell tree; the unittest.main()
             # ones would read an extra argument as a test name, so they get none
             grep -qE '^[A-Za-z_]+ = (os\.path\.abspath\()?sys\.argv\[1\]\)? *$' "$ROOT/$f" && cmd+=("$ROOT/$QS");;
           opt/*/*/tests/*|personal/*/tests/*) dir="$(cd "$(dirname "$ROOT/$f")/.." && pwd)"   # package tests import their package: put its parent on the path
             env+=( PYTHONPATH="$dir" ); cmd=(python3 -s -B "$ROOT/$f");;
         esac;;
    js)  cmd=(node "$ROOT/$f");;
    sh)  cmd=(bash "$ROOT/$f")
         case "$f" in quickshell/tests/test-*.sh) mkdir -p "$tdir/work"; cmd+=("$tdir/work");; esac;;
    cpp) cmd=(bash -c 'command -v g++ >/dev/null && pkg-config --exists Qt6Core 2>/dev/null || { echo "SKIP: needs g++ and Qt6 dev headers (engine build)"; exit 0; }; echo "SKIP: engine tests are built by the engine Makefile, not run here"; exit 0');;
    qml) [ -n "$REAL_QS" ] || { echo "SKIP  $f  (--qml: no real qs on PATH)"; echo SKIP >"$log.rc"; return; }
         # the Wayland/IPC sockets live under its work folder and must fit in 108 bytes: the per-test HOME is too deep
         mkdir -p "$RUN/q"; env+=( QS_BIN="$REAL_QS" QS_LOADTEST_WORK="$RUN/q" ); cmd=(bash "$ROOT/$f" "$ROOT/$QS");;
  esac
  ( cd "$dir" && nice -n 19 timeout "$TMO" env -i "${env[@]}" "${cmd[@]}" ) >"$log" 2>&1 </dev/null; rc=$?
  local res=PASS
  if [ $rc -eq 124 ]; then res="FAIL"; echo "TIMEOUT after ${TMO}s" >>"$log"
  elif [ $rc -eq 77 ]; then res=SKIP
  elif [ $rc -ne 0 ]; then res=FAIL
  elif grep -qE '^SKIP' "$log" && ! grep -qE '^(PASS|ok) ' "$log"; then res=SKIP
  elif grep -q 'TRIPWIRE: test reached real ' "$log"; then res=FAIL; fi   # the stand-in's own line, not a warning that quotes the word
  local why; why="$(grep -F "$f"$'\t' "$ROOT/scripts/run-tests.known-failures.txt" 2>/dev/null | head -1 | cut -f2-)"
  if [ -n "$why" ]; then if [ "$res" = FAIL ]; then res=XFAIL; else [ "$res" = PASS ] && res=XPASS; fi; fi
  echo "$res" >"$log.rc"
  printf '%-5s %-62s rc=%-3s %ss\n' "$res" "$f" "$rc" "$((SECONDS-t0))"
}
export -f run_one mkcerts; export RUN BASE BIG ROOT QS TMO CERTS

echo "== sandbox root: $TROOT (per test: HOME ${BASE}/hNNNNN, TMPDIR ${RUN}/tNNNNN, XDG_RUNTIME_DIR ${RUN}/xNNNNN; caller TMPDIR not used)"

echo "== run-tests: ${#TESTS[@]} tests under $ROOT (jobs=$JOBS, timeout=${TMO}s)"
PRE_TESTS=(); POST_TESTS=()
for t in "${TESTS[@]}"; do
  read -r k f <<<"$t"
  case "$f" in
    quickshell/tests/test_repo_clean.py|tests/test_repo_clean.py) PRE_TESTS+=("$t");;
    *) POST_TESTS+=("$t");;
  esac
done
if [ "${#PRE_TESTS[@]}" -gt 0 ]; then
  for t in "${PRE_TESTS[@]}"; do read -r k f <<<"$t"; run_one "$k" "$f"; done
fi
if [ "${#POST_TESTS[@]}" -gt 0 ]; then
  if [ "$JOBS" -gt 1 ]; then   # calendar tests need certs first; make them before forking
    mkcerts
    printf '%s\n' "${POST_TESTS[@]}" | xargs -P "$JOBS" -L1 bash -c 'run_one "$0" "$1"'
  else
    for t in "${POST_TESTS[@]}"; do read -r k f <<<"$t"; run_one "$k" "$f"; done
  fi
fi
[ "$QML" = 0 ] && echo "SKIP  tests/qs-loadtest.sh  (qml cold-load of the whole shell is opt-in: --qml)"

# ---- load-sensitive retry (PRP-0062) -------------------------------------------
# A test listed in scripts/run-tests.load-sensitive.txt that FAILed above is run ALONE once more. PASS alone =
# FLAKY: counted as passed, named in the summary, its first log kept. FAIL alone = a real FAIL.
LOADSENS="$ROOT/scripts/run-tests.load-sensitive.txt"
if [ -f "$LOADSENS" ]; then
  for t in "${TESTS[@]}"; do read -r k f <<<"$t"; id="$(echo "$f" | tr '/ ' '__')"
    [ "$(cat "$BASE/logs/$id.log.rc" 2>/dev/null)" = FAIL ] || continue
    grep -qF "$f"$'\t' "$LOADSENS" || continue
    cp "$BASE/logs/$id.log" "$BASE/logs/$id.first.log"
    echo "RETRY $f  (load-sensitive: failed in the full run, re-run alone)"
    run_one "$k" "$f"
    [ "$(cat "$BASE/logs/$id.log.rc" 2>/dev/null)" = PASS ] && echo FLAKY >"$BASE/logs/$id.log.rc"
  done
fi

# ---- summary ----------------------------------------------------------------
P=0; F=0; S=0; X=0; XP=0; FAILED=(); FLAKY=()
for t in "${TESTS[@]}"; do read -r k f <<<"$t"; id="$(echo "$f" | tr '/ ' '__')"
  case "$(cat "$BASE/logs/$id.log.rc" 2>/dev/null)" in PASS) P=$((P+1));; SKIP) S=$((S+1));; XFAIL) X=$((X+1));; XPASS) XP=$((XP+1)); P=$((P+1));; FLAKY) P=$((P+1)); FLAKY+=("$f");; *) F=$((F+1)); FAILED+=("$f");; esac; done
[ "$QML" = 0 ] && S=$((S+1))
for f in "${FAILED[@]}"; do id="$(echo "$f" | tr '/ ' '__')"; echo; echo "---- FAIL: $f (last 25 lines)"; tail -25 "$BASE/logs/$id.log"; done
echo
echo "== SUMMARY  PASS=$P  FAIL=$F  XFAIL(known red)=$X  SKIP=$S  TOTAL=$((P+F+X+S))"
echo "   discovery coverage: ${#UNCOVERED[@]} uncovered test file(s)"
[ "${#FLAKY[@]}" -gt 0 ] && echo "   FLAKY (failed in the full run, passed alone; load-sensitive, PRP-0062): ${FLAKY[*]}"
[ "$XP" -gt 0 ] && echo "   note: $XP known-failure test(s) now PASS (XPASS): remove them from scripts/run-tests.known-failures.txt"
[ "$KEEP" = 1 ] && echo "   logs kept in $BASE/logs"
if [ ${#UNCOVERED[@]} -gt 0 ]; then echo "RUN-TESTS: FAIL (${#UNCOVERED[@]} uncovered test file(s): ${UNCOVERED[*]})"; exit 1; fi
if [ "$F" -eq 0 ]; then echo "RUN-TESTS: PASS"; exit 0; fi
echo "RUN-TESTS: FAIL ($F): ${FAILED[*]}"; exit 1
