#!/bin/bash
# check-all.sh [--tests] [--fence] [ROOT]  — local CI for the Nyxus shell tree (clean-build P3a, 2026-12-02).
# Run on a checkout of the tip BEFORE it is installed (aw-merge.sh does this). Exit 0 = clean, 1 = failures.
#   1. python3 -m py_compile on every *.py       (bytecode goes to a temp dir, never into the tree)
#   2. bash -n on every shell script             (*.sh, plus files whose first line is a bash/sh shebang)
#   3. every scripts/check-*.py and check-*.sh linter (build-source tree): gated, or listed by name with a reason;
#      a linter in no list fails the run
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
# F-D6-05 (T-0050): every scripts/check-*.py is in exactly one of three lists, and one that is in none FAILS the
# run (the rule quickshell/scripts/check-all.sh already has). Before this, a linter that was not in GATED only
# printed a "not gated" note and the run stayed green: that is how the asset gate went red unseen (F-D5-10) and how three
# green linters were run by nothing here.
#   GATED       run here; red fails the run.
#   NEEDS_IMAGE take the staged image tree as their argument, so they cannot run on the source tree; the image
#               build runs them (iso-builder/build-iso.sh) and stops on red.
#   KNOWN_FAIL  red today, each with its reason; one that turns green fails the run until it is moved to GATED.
GATED="check-ship-drift check-personal check-ipc-doc check-deps check-display-features check-gtk-css check-live-ssh check-readout-labels check-resolver"
GATED="$GATED check-part6-features check-sysmon-app check-theme-switch check-settings-index check-assets"
NEEDS_IMAGE="check-exec-bits check-image-dns check-sudoers-order"
declare -A KNOWN_FAIL=(
  # the shell's copy has the safe load (nyxus_safe: a damaged agenda.json is set aside, not overwritten) and the
  # canonical opt/ copy does not; which one moves is not this script's call (PRP-0090)
  [check-agenda-sync]="quickshell/nyxus_agenda.py is ahead of opt/nyxus/nyxus_agenda.py, PRP-0090"
)
runlint() { case "$1" in *.sh) sh "$1" ;; *) python3 -I -X pycache_prefix="$TMP/pyc" "$1" ;; esac >"$TMP/out" 2>&1 </dev/null; }
if [ -d scripts ] && ls scripts/check-*.py >/dev/null 2>&1; then
  for l in scripts/check-*.py scripts/check-*.sh; do
    [ -f "$l" ] || continue
    b=$(basename "$l"); b=${b%.py}; b=${b%.sh}
    [ "$b" = check-all ] && continue
    if [[ " $GATED " == *" $b "* ]]; then
      runlint "$l" || { fail "$l: $(tail -1 "$TMP/out")"; }
    elif [[ " $NEEDS_IMAGE " == *" $b "* ]]; then echo "   (needs the staged image; run by iso-builder/build-iso.sh) $b"
    elif [ -n "${KNOWN_FAIL[$b]:-}" ]; then
      if runlint "$l"; then
        fail "$l now PASSES: move it from KNOWN_FAIL to GATED in scripts/check-all.sh"
      else echo "   (known-failing, listed: ${KNOWN_FAIL[$b]}) $b"; fi
    else fail "$l is in neither GATED, NEEDS_IMAGE nor KNOWN_FAIL in scripts/check-all.sh (a new linter must be gated or listed with a reason)"; fi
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
