#!/usr/bin/env bash
# test-run-tests-flaky-retry.sh — PRP-0062: scripts/run-tests.sh re-runs a test listed in
# scripts/run-tests.load-sensitive.txt ALONE once when it fails in the full run. PASS alone = FLAKY (counted as
# passed, named in the summary, first log kept). FAIL alone = FAIL. An UNLISTED test that fails is never retried.
# Runs the real runner on a synthetic tree in a temp dir.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/rt-flaky.XXXXXX")"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { echo "PASS $*"; pass=$((pass + 1)); }
bad() { echo "FAIL $*"; fail=$((fail + 1)); }

R="$T/tree"; mkdir -p "$R/scripts" "$R/tests" "$R/quickshell"
cp "$REPO/scripts/run-tests.sh" "$R/scripts/"
echo 'import QtQuick' >"$R/quickshell/shell.qml"
# fails the first time in this run (its per-test HOME persists between the two runs), passes the second
printf '#!/usr/bin/env bash\nif [ -e "$HOME/ran" ]; then echo "PASS second time"; exit 0; fi\ntouch "$HOME/ran"; echo "FAIL first time"; exit 1\n' >"$R/tests/test-once.sh"
cp "$R/tests/test-once.sh" "$R/tests/test-once-unlisted.sh"
printf '#!/usr/bin/env bash\necho "FAIL always"; exit 1\n' >"$R/tests/test-always.sh"
printf '#!/usr/bin/env bash\necho "PASS fine"; exit 0\n' >"$R/tests/test-fine.sh"
printf 'tests/test-once.sh\tfails once\ntests/test-always.sh\tlisted but really broken\n' >"$R/scripts/run-tests.load-sensitive.txt"
: >"$R/scripts/run-tests.known-failures.txt"
git -C "$R" init -q && git -C "$R" add -A && git -C "$R" -c user.name=t -c user.email=t@t.invalid commit -qm t

# the runner wants a short sandbox root (socket paths): a private one under /tmp, removed with the rest
TR="$(mktemp -d /tmp/rtf.XXXXXX)"; trap 'rm -rf "$T" "$TR"' EXIT
if out="$(NYX_TEST_ROOT="$TR" bash "$R/scripts/run-tests.sh" --keep "$R" 2>&1)"; then rc=0; else rc=$?; fi
logs="$(sed -n 's/.*logs kept in //p' <<<"$out" | tail -1)"

grep -q "^RETRY tests/test-once.sh" <<<"$out" && grep -qE "^PASS +tests/test-once.sh" <<<"$out" \
  && ok "a listed test that fails once is re-run alone and passes" || { bad "listed once"; echo "$out"; }
grep -q "FLAKY (failed in the full run, passed alone; load-sensitive, PRP-0062): tests/test-once.sh" <<<"$out" \
  && ok "it is named FLAKY in the summary" || bad "no FLAKY line"
[[ -n "$logs" && -f "$logs/tests_test-once.sh.first.log" ]] && grep -q "FAIL first time" "$logs/tests_test-once.sh.first.log" \
  && ok "the first (failing) log is kept" || bad "first log not kept ($logs)"
grep -q "^RETRY tests/test-always.sh" <<<"$out" && grep -q "RUN-TESTS: FAIL" <<<"$out" && grep -q "tests/test-always.sh" <<<"$(grep '^RUN-TESTS' <<<"$out")" \
  && ok "a listed test that fails alone too is a real FAIL" || { bad "listed always"; echo "$out"; }
! grep -q "^RETRY tests/test-once-unlisted.sh" <<<"$out" && grep -q "tests/test-once-unlisted.sh" <<<"$(grep '^RUN-TESTS' <<<"$out")" \
  && ok "an unlisted test that fails is never retried: FAIL" || { bad "unlisted retried"; echo "$out"; }
[[ $rc -ne 0 ]] && grep -q "SUMMARY  PASS=2  FAIL=2" <<<"$out" \
  && ok "summary: once + fine passed, always + unlisted failed; the run fails" || { bad "summary rc=$rc"; grep SUMMARY <<<"$out"; }

echo "test-run-tests-flaky-retry: $pass passed, $fail failed"
(( fail == 0 ))
