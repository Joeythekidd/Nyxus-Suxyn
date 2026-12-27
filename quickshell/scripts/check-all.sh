#!/bin/bash
# check-all.sh [--fence] [ROOT]  — local CI for the Nyxus shell tree (clean-build P3a, 2026-12-02).
# Run on a checkout of the tip BEFORE it is installed (aw-merge.sh does this). Exit 0 = clean, 1 = failures.
#   1. python3 -m py_compile on every *.py       (bytecode goes to a temp dir, never into the tree)
#   2. bash -n on every shell script             (*.sh, plus files whose first line is a bash/sh shebang)
#   3. the scripts/check-*.py linters: gated, gated in 4d-4g, or listed known-failing with a reason (ratchet)
#   4h. every runnable test in tests/ via scripts/run-tests.sh (hermetic; baseline scripts/tests-baseline.txt), with a self-test
#   4. qmldir completeness + IPC-hidden-function scan (scripts/check_qml.py)
#   5. optional --fence: cold-load in the sealed fence (needs the shared fence lock; slow) — set P3A_FENCE_RUN
# ROOT defaults to the tree this script lives in. Works on the live shell tree and on the build source.
set -u
FENCE=0; [ "${1:-}" = "--fence" ] && { FENCE=1; shift; }
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${1:-$HERE/..}" && pwd)"
QROOT="$ROOT"; [ -f "$ROOT/shell.qml" ] || { [ -f "$ROOT/quickshell/shell.qml" ] && QROOT="$ROOT/quickshell"; }
_tmpbase="${TMPDIR:-$HOME/.nyxus/agent-state/scratch}"
[ -d "$_tmpbase" ] || _tmpbase="/tmp"
TMP="$(mktemp -d "$_tmpbase/check-all.XXXXXX")" || exit 2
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
# GATED: must pass. STEP4: gated further down (4d-4g, with their baselines and self-tests). KNOWN_FAIL: fail today for a
# stated reason; they are run every time and the gate FAILS if one starts passing (ratchet: take it off the list).
# The other linters named in older notes (assets, exec-bits, image-dns, part6, settings-index, sudoers-order, sysmon-app,
# theme-switch) live in the Nyxus-Suxyn build source, not in this tree, so they are not run here.
GATED="check-app-doors check-i18n check-settings-index check-esc-tooltips check-deps check-display-features check-gtk-css check-live-ssh check-readout-labels check-resolver check-freeze"
STEP4="check-plaintext check-one-surface check-fonts check-scale check-corners check-fields check-contrast"
declare -A KNOWN_FAIL=(
)
if [ -d scripts ] && ls scripts/check-*.py >/dev/null 2>&1; then
  for l in scripts/check-*.py; do
    b=$(basename "$l" .py)
    if [[ " $STEP4 " == *" $b "* ]]; then echo "   (gated in step 4d-4g) $b"
    elif [[ " $GATED " == *" $b "* ]]; then
      python3 -I -X pycache_prefix="$TMP/pyc" "$l" >"$TMP/out" 2>&1 </dev/null || { fail "$l: $(tail -1 "$TMP/out")"; }
    elif [ -n "${KNOWN_FAIL[$b]:-}" ]; then
      if python3 -I -X pycache_prefix="$TMP/pyc" "$l" >"$TMP/out" 2>&1 </dev/null; then
        fail "$l now PASSES: remove it from KNOWN_FAIL in scripts/check-all.sh so it is gated"
      else echo "   (known-failing, listed: ${KNOWN_FAIL[$b]}) $b"; fi
    else fail "$l is in neither GATED, STEP4 nor KNOWN_FAIL in scripts/check-all.sh (a new linter must be gated or listed with a reason)"; fi
  done
else echo "   no scripts/check-*.py in this tree (they live in the build source)"; fi

echo "== 4. qml: qmldir + IPC-hidden functions"
python3 -I -X pycache_prefix="$TMP/pyc" "$HERE/check_qml.py" "$QROOT" || FAIL=$((FAIL+1))

echo "== 4d. untrusted text never renders as rich text (Q-039f: notification/app/mail/window strings are PlainText)"
if [ -f "$HERE/check-plaintext.py" ]; then
  python3 -I "$HERE/check-plaintext.py" "$QROOT" || fail "check-plaintext: a Text shows outside text without textFormat: Text.PlainText"
  if [ -f "$HERE/../tests/test_check_plaintext.py" ]; then
    TMPDIR="$TMP" python3 -I "$HERE/../tests/test_check_plaintext.py" >"$TMP/ptest" 2>&1 && tail -1 "$TMP/ptest" \
      || { cat "$TMP/ptest"; fail "check-plaintext self-test (planted holes + real-tree mutations must fail)"; }
  fi
else echo "   check-plaintext.py missing"; FAIL=$((FAIL+1)); fi

echo "== 4e. one glass surface per panel (the owner 12-12: no glass, dark fill or warm colour literal drawn inside a panel)"
if [ -f "$HERE/check-one-surface.py" ]; then
  python3 -I "$HERE/check-one-surface.py" "$QROOT" || fail "check-one-surface: a file draws more glass / dark fill / warm literal than its baseline (scripts/one-surface-baseline.json)"
  if [ -f "$HERE/../tests/test_check_one_surface.py" ]; then
    TMPDIR="$TMP" python3 -I "$HERE/../tests/test_check_one_surface.py" >"$TMP/ostest" 2>&1 && tail -1 "$TMP/ostest" \
      || { cat "$TMP/ostest"; fail "check-one-surface self-test (planted violations must fail)"; }
  fi
else echo "   check-one-surface.py missing"; FAIL=$((FAIL+1)); fi

echo "== 4e1. one font in the whole system (the owner 12-25: words and numbers in the system's face, every exception written down)"
if [ -f "$HERE/check-fonts.py" ]; then
  python3 -I "$HERE/check-fonts.py" "$QROOT" || fail "check-fonts: a file uses a face that is not the system's (scripts/fonts-allowed.json lists the exceptions)"
  if [ -f "$HERE/../tests/test_check_fonts.py" ]; then
    TMPDIR="$TMP" python3 -I "$HERE/../tests/test_check_fonts.py" >"$TMP/fotest" 2>&1 && tail -1 "$TMP/fotest" \
      || { cat "$TMP/fotest"; fail "check-fonts self-test (planted faces must fail)"; }
  fi
else echo "   check-fonts.py missing"; FAIL=$((FAIL+1)); fi

echo "== 4e2. ship drift (every type / file / command the shell names is in the build tree)"
SHIPGATE="$HERE/../../scripts/check-ship-drift.py"
if [ -f "$SHIPGATE" ]; then
  python3 -I "$SHIPGATE" --root "$(cd "$HERE/../.." && pwd)" || fail "check-ship-drift: the shell names something the tree does not ship"
else echo "   no scripts/check-ship-drift.py (only the ship tree has it)"; fi
echo "== 4f. one spacing, type and timing scale (the owner 12-12: no new gap off the scale, text size or transition time set by hand)"
if [ -f "$HERE/check-scale.py" ]; then
  python3 -I "$HERE/check-scale.py" "$QROOT" || fail "check-scale: a file sets more gaps / text sizes / times by hand than its baseline (scripts/scale-baseline.json)"
  if [ -f "$HERE/../tests/test_check_scale.py" ]; then
    TMPDIR="$TMP" python3 -I "$HERE/../tests/test_check_scale.py" >"$TMP/sctest" 2>&1 && tail -1 "$TMP/sctest" \
      || { cat "$TMP/sctest"; fail "check-scale self-test (planted hand-set numbers must fail)"; }
  fi
else echo "   check-scale.py missing"; FAIL=$((FAIL+1)); fi

echo "== 4f2. the readability floor (the owner 12-12: no dark thing in a dark place; an OFF switch is a finished control)"
if [ -f "$HERE/check-contrast.py" ]; then
  python3 -I "$HERE/check-contrast.py" "$QROOT" || fail "check-contrast: a quiet thing of the look (small text, an OFF switch, a picture's edge) is under its contrast floor (Theme.qml)"
  if [ -f "$HERE/../tests/test_check_contrast.py" ]; then
    TMPDIR="$TMP" python3 -I "$HERE/../tests/test_check_contrast.py" >"$TMP/cntest" 2>&1 && tail -1 "$TMP/cntest" \
      || { cat "$TMP/cntest"; fail "check-contrast self-test (planted weak values must fail)"; }
  fi
else echo "   check-contrast.py missing"; FAIL=$((FAIL+1)); fi

echo "== 4g. one curve per corner (the owner 12-12: no cut-off glow, mismatched floor or clipped rounded box behind a rounded panel)"
if [ -f "$HERE/check-corners.py" ]; then
  python3 -I "$HERE/check-corners.py" "$QROOT" || fail "check-corners: a file has more square-backed corner sources than its baseline (scripts/corners-baseline.json)"
  if [ -f "$HERE/../tests/test_check_corners.py" ]; then
    TMPDIR="$TMP" python3 -I "$HERE/../tests/test_check_corners.py" >"$TMP/cotest" 2>&1 && tail -1 "$TMP/cotest" \
      || { cat "$TMP/cotest"; fail "check-corners self-test (planted square-backed corners must fail)"; }
  fi
else echo "   check-corners.py missing"; FAIL=$((FAIL+1)); fi

echo "== 4g2. a text field shows its shape at rest (the owner 12-12: a field you cannot see until you click it is a bug)"
if [ -f "$HERE/check-fields.py" ]; then
  python3 -I "$HERE/check-fields.py" "$QROOT" || fail "check-fields: a text field has no rest rim (Theme.fieldRim* tokens, FieldRim.qml, SetField / RoseFace asField)"
  if [ -f "$HERE/../tests/test_check_fields.py" ]; then
    TMPDIR="$TMP" python3 -I "$HERE/../tests/test_check_fields.py" >"$TMP/fltest" 2>&1 && tail -1 "$TMP/fltest" \
      || { cat "$TMP/fltest"; fail "check-fields self-test (a planted field with no rest rim must fail)"; }
  fi
else echo "   check-fields.py missing"; FAIL=$((FAIL+1)); fi

echo "== 4h. tests/ run hermetically (scripts/run-tests.sh: no network, scratch HOME, stand-in tools; the owner 12-12: the gate runs the test suite)"
if [ -f "$HERE/run-tests.sh" ]; then
  RUN_TESTS_TMP="$TMP" bash "$HERE/run-tests.sh" "$ROOT" >"$TMP/rt" 2>&1; rtrc=$?
  grep -v '^PASS' "$TMP/rt"
  [ "$rtrc" -eq 0 ] || fail "tests: a test failed, a baselined one now passes, or a tests/ file is not in the run-tests.sh manifest (see above)"
  # self-test: the gate must FAIL when a test fails, when a baselined test starts passing, and when a test file is unlisted
  printf 'zz_planted_fail.py|run|false\n' > "$TMP/extra"
  RUN_TESTS_EXTRA="$TMP/extra" RUN_TESTS_TMP="$TMP" bash "$HERE/run-tests.sh" --only zz_planted_fail.py "$ROOT" >"$TMP/rt1" 2>&1; r1=$?
  printf 'test_about_model.js|ratchet check\n' > "$TMP/bl"
  RUN_TESTS_TMP="$TMP" bash "$HERE/run-tests.sh" --baseline "$TMP/bl" --only test_about_model.js "$ROOT" >"$TMP/rt2" 2>&1; r2=$?
  mkdir -p "$TMP/fakeroot/tests"; : > "$TMP/fakeroot/tests/test_new_unlisted.py"
  RUN_TESTS_TMP="$TMP" bash "$HERE/run-tests.sh" --list "$TMP/fakeroot" >"$TMP/rt3" 2>&1; r3=$?
  if [ "$r1" -ne 0 ] && grep -q '^FAIL  zz_planted_fail.py' "$TMP/rt1" \
     && [ "$r2" -ne 0 ] && grep -q '^FIXED test_about_model.js' "$TMP/rt2" \
     && [ "$r3" -ne 0 ] && grep -q 'test_new_unlisted.py: in tests/ but not in' "$TMP/rt3"; then
    echo "run-tests self-test: PASS (planted failing test, stale baseline entry and unlisted test file each fail the gate)"
  else cat "$TMP/rt1" "$TMP/rt2" "$TMP/rt3"; fail "run-tests self-test: the gate did not fail on a planted fault (rc $r1/$r2/$r3)"; fi
else echo "   run-tests.sh missing"; FAIL=$((FAIL+1)); fi

if [ "$FENCE" = 1 ]; then
  echo "== 5. fence cold-load"
  : "${P3A_FENCE_RUN:?set P3A_FENCE_RUN to the fence command, e.g. 'flock LOCK bash fence/run-x.sh name planned fence/act-load.txt'}"
  bash -c "$P3A_FENCE_RUN" >"$TMP/fence" 2>&1 || fail "fence run failed: $(tail -1 "$TMP/fence")"
fi

if [ "$FAIL" -eq 0 ]; then echo "CHECK-ALL: PASS"; exit 0; fi
echo "CHECK-ALL: $FAIL FAILURE(S)"; exit 1
