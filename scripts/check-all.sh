#!/bin/bash
# check-all.sh [--tests] [--fence] [ROOT]  — local CI for the Nyxus shell tree (clean-build P3a, 2026-12-02).
# Run on a checkout of the tip BEFORE it is installed (aw-merge.sh does this). Exit 0 = clean, 1 = failures.
#   1. python3 -m py_compile on every *.py       (bytecode goes to a temp dir, never into the tree)
#   2. bash -n on every shell script             (*.sh, plus files whose first line is a bash/sh shebang)
#   3. the scripts/check-*.py linters that exist (build-source tree) and pass today; the rest are listed, not run
#   4. qmldir completeness + IPC-hidden-function scan (scripts/check_qml.py)
#   5. lint gates (scripts/lint_gates.py): Qt6 qmllint, shellcheck, pyflakes — only NEW findings vs scripts/lint-baseline/ fail.
#      A missing tool is a loud SKIP, or a FAIL with NYX_LINT_STRICT=1. NYX_LINT_BIN=<dir> adds a dir holding the tools to PATH.
#      NYX_LINT_CHANGED=<gitref> lints only files changed since that ref (fast pre-commit use).
#   6. optional --tests: scripts/run-tests.sh (every unit/integration test in the tree; minutes, not seconds)
#   7. optional --fence: cold-load in the sealed fence (needs the shared fence lock; slow) — set P3A_FENCE_RUN
# ROOT defaults to the tree this script lives in. Works on the live shell tree and on the build source.
set -u
FENCE=0; TESTS=0
while [ "${1:-}" = "--fence" ] || [ "${1:-}" = "--tests" ]; do [ "$1" = "--fence" ] && FENCE=1 || TESTS=1; shift; done
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${1:-$HERE/..}" && pwd)"
QROOT="$ROOT"; [ -f "$ROOT/shell.qml" ] || { [ -f "$ROOT/quickshell/shell.qml" ] && QROOT="$ROOT/quickshell"; }
TMP="$(mktemp -d "${TMPDIR:-/tmp}/check-all.XXXXXX")" || exit 2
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
GATED="check-ship-drift check-personal check-deps check-display-features check-gtk-css check-live-ssh check-readout-labels check-resolver"
if [ -d scripts ] && ls scripts/check-*.py >/dev/null 2>&1; then
  for l in scripts/check-*.py; do
    b=$(basename "$l" .py)
    if [[ " $GATED " == *" $b "* ]]; then
      python3 -I -X pycache_prefix="$TMP/pyc" "$l" >"$TMP/out" 2>&1 </dev/null || { fail "$l: $(tail -1 "$TMP/out")"; }
    else echo "   (not gated, fails on baseline) $b"; fi
  done
else echo "   no scripts/check-*.py in this tree (they live in the build source)"; fi

echo "== 4. qml: qmldir + IPC-hidden functions"
python3 -I -X pycache_prefix="$TMP/pyc" "$HERE/check_qml.py" "$QROOT" || FAIL=$((FAIL+1))

echo "== 5. lint gates (qmllint / shellcheck / pyflakes vs baseline)"
if [ -f "$HERE/lint_gates.py" ] && [ -d "$ROOT/scripts/lint-baseline" ]; then
  LA=(); [ "${NYX_LINT_STRICT:-0}" = 1 ] && LA+=(--strict); [ -n "${NYX_LINT_CHANGED:-}" ] && LA+=(--changed "$NYX_LINT_CHANGED")
  python3 -I "$HERE/lint_gates.py" "$ROOT" "${LA[@]}" || FAIL=$((FAIL+1))
else echo "   no scripts/lint_gates.py + scripts/lint-baseline in this tree (they live in the build source)"; fi

if [ "$TESTS" = 1 ]; then
  echo "== 6. test runner"
  if [ -x "$HERE/run-tests.sh" ]; then "$HERE/run-tests.sh" "$ROOT" || FAIL=$((FAIL+1)); else echo "   no scripts/run-tests.sh in this tree"; fi
fi

if [ "$FENCE" = 1 ]; then
  echo "== 7. fence cold-load"
  : "${P3A_FENCE_RUN:?set P3A_FENCE_RUN to the fence command, e.g. 'flock LOCK bash fence/run-x.sh name planned fence/act-load.txt'}"
  bash -c "$P3A_FENCE_RUN" >"$TMP/fence" 2>&1 || fail "fence run failed: $(tail -1 "$TMP/fence")"
fi

if [ "$FAIL" -eq 0 ]; then echo "CHECK-ALL: PASS"; exit 0; fi
echo "CHECK-ALL: $FAIL FAILURE(S)"; exit 1
