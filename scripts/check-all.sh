#!/bin/bash
# check-all.sh [--fence] [ROOT]  — local CI for the Nyxus shell tree (clean-build P3a, 2026-12-02).
# Run on a checkout of the tip BEFORE it is installed (aw-merge.sh does this). Exit 0 = clean, 1 = failures.
#   1. python3 -m py_compile on every *.py       (bytecode goes to a temp dir, never into the tree)
#   2. bash -n on every shell script             (*.sh, plus files whose first line is a bash/sh shebang)
#   3. the scripts/check-*.py linters that exist (build-source tree) and pass today; the rest are listed, not run
#   4. qmldir completeness + IPC-hidden-function scan (scripts/check_qml.py)
#   4b. scripts/check-pdeathsig.py: every monitor/follow/daemon Process starts via setpriv --pdeathsig TERM
#   4c. a11y: every interactive kit control has an Accessible.name (scripts/check-a11y-names.py + self-test)
#   4d. the device-pixel guard (tools/pixel-lint.sh, Q-042): gated
#   5. optional --fence: cold-load in the sealed fence (needs the shared fence lock; slow) — set P3A_FENCE_RUN
# ROOT defaults to the tree this script lives in. Works on the live shell tree and on the build source.
set -u
FENCE=0; [ "${1:-}" = "--fence" ] && { FENCE=1; shift; }
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${1:-$HERE/..}" && pwd)"
QROOT="$ROOT"; [ -f "$ROOT/shell.qml" ] || { [ -f "$ROOT/quickshell/shell.qml" ] && QROOT="$ROOT/quickshell"; }
TMP="$(mktemp -d "${TMPDIR:-$HOME/.nyxus/agent-state/scratch}/check-all.XXXXXX")" || exit 2
trap 'rm -rf "$TMP"' EXIT
FAIL=0; fail(){ echo "FAIL  $*"; FAIL=$((FAIL+1)); }
cd "$ROOT" || exit 2
prune=( -path ./.git -o -path '*/node_modules' -o -path '*/tests/fixtures' )

echo "== 1. python compile"
n=0
while IFS= read -r -d '' f; do
  n=$((n+1))
  python3 -I -X pycache_prefix="$TMP/pyc" -m py_compile "$f" 2>"$TMP/err" || { fail "$f: $(tail -1 "$TMP/err")"; }
done < <(find . \( "${prune[@]}" \) -prune -o -type f -name '*.py' -print0)
echo "   $n python files"

echo "== 2. shell syntax"
n=0
while IFS= read -r -d '' f; do
  case "$f" in *.sh) ;; *) head -c 64 "$f" | head -1 | grep -qE '^#!.*\b(ba)?sh\b' || continue ;; esac
  head -c 64 "$f" | head -1 | grep -qE '^#!.*\b(zsh|fish|python|env +python)' && continue
  n=$((n+1)); bash -n "$f" 2>"$TMP/err" || fail "$f: $(head -1 "$TMP/err")"
done < <(find . \( "${prune[@]}" \) -prune -o -type f ! -name '*.py' ! -name '*.qml' ! -name '*.png' ! -name '*.js' ! -name '*.webm' ! -name '*.svg' -size -400k -print0)
echo "   $n shell scripts"

echo "== 3. linters"
# Known good today; the others (assets, exec-bits, image-dns, part6, settings-index, sudoers-order, sysmon-app,
# theme-switch, agenda-sync) fail on the baseline and are reported, not gated.
GATED="check-esc-tooltips check-deps check-display-features check-gtk-css check-live-ssh check-readout-labels check-resolver"
if [ -d scripts ] && ls scripts/check-*.py >/dev/null 2>&1; then
  for l in scripts/check-*.py; do
    b=$(basename "$l" .py); [ "$b" = check-pdeathsig ] && continue  # run as step 4b
    if [ "$b" = check-a11y-names ]; then :   # run in step 4c with the qml root
    elif [[ " $GATED " == *" $b "* ]]; then
      python3 -I -X pycache_prefix="$TMP/pyc" "$l" >"$TMP/out" 2>&1 </dev/null || { fail "$l: $(tail -1 "$TMP/out")"; }
    else echo "   (not gated, fails on baseline) $b"; fi
  done
else echo "   no scripts/check-*.py in this tree (they live in the build source)"; fi

echo "== 4. qml: qmldir + IPC-hidden functions"
python3 -I -X pycache_prefix="$TMP/pyc" "$HERE/check_qml.py" "$QROOT" || FAIL=$((FAIL+1))

echo "== 4b. long-running children die with the shell (Q-043: setpriv --pdeathsig TERM)"
if [ -f "$HERE/check-pdeathsig.py" ]; then
  python3 -I -X pycache_prefix="$TMP/pyc" "$HERE/check-pdeathsig.py" "$QROOT" || FAIL=$((FAIL+1))
else echo "   check-pdeathsig.py missing"; FAIL=$((FAIL+1)); fi
echo "== 4c. a11y: every interactive kit control has an Accessible.name"
python3 -I "$HERE/check-a11y-names.py" "$QROOT" || fail "check-a11y-names: interactive kit controls without Accessible.name"
python3 -I "$HERE/../tests/test_check_a11y_names.py" || fail "check-a11y-names self-test (planted unnamed MouseArea must fail)"
echo "== 4d. pixel grid (tools/pixel-lint.sh: geometry, layer textures, type rule, hex outside tokens)"
if [ -f "$QROOT/tools/pixel-lint.sh" ]; then
  bash "$QROOT/tools/pixel-lint.sh" "$QROOT" >"$TMP/pixel" 2>&1 || { fail "pixel-lint: $(tail -1 "$TMP/pixel")"; grep -E '^(GEOM|LAYER|TYPE|TEXT|HEX|EXEMPT)' "$TMP/pixel" | sed 's/^/   /'; }
  tail -1 "$TMP/pixel" | sed 's/^/   /'
else echo "   no tools/pixel-lint.sh in this tree"; fi

if [ "$FENCE" = 1 ]; then
  echo "== 5. fence cold-load"
  : "${P3A_FENCE_RUN:?set P3A_FENCE_RUN to the fence command, e.g. 'flock LOCK bash fence/run-x.sh name planned fence/act-load.txt'}"
  bash -c "$P3A_FENCE_RUN" >"$TMP/fence" 2>&1 || fail "fence run failed: $(tail -1 "$TMP/fence")"
fi

if [ "$FAIL" -eq 0 ]; then echo "CHECK-ALL: PASS"; exit 0; fi
echo "CHECK-ALL: $FAIL FAILURE(S)"; exit 1
