#!/bin/bash
# gate-menu-confirm.sh [tree]  -- popups-safety gate: every dangerous action asks first, by a structured flag.
#   1. STATIC  tools/gate_menu_confirm.py: parses every menu entry in every .qml/.js of the tree (all folders,
#              comments stripped, any spelling/quoting/line breaks): danger/confirm must be boolean literals,
#              confirm:false needs an allowed `why` AND a line in tools/menu-confirm-allow.txt, every
#              destructive-looking row/trail must ask or be allowlisted as not dangerous by the rule, flags
#              must sit on the literal; the double-click / auto-repeat / identity guards must be where they
#              belong (MenuCard, ContextMenu, PowerMenu, Clipboard, ReminderFace, WidgetColumn); destructive
#              sinks are reached only through their guard.
#   2. MODEL     tools/tst_menu_model.qml in Qt's qmltestrunner, OFFSCREEN (no window, no session, nothing run):
#              the real MenuModel.js truth table (truthy danger asks, skip only with an allowed why) and the
#              two-press timing (inside the double-click interval refused, bursts refused, floor 400 ms).
#   3. RUNTIME  tools/gate-runtime.sh (only when a harness is given: env GATE_HARNESS=<pv-* tree>, or the
#              harness beside this tree): pv/GateRuntime.qml in the fence, driving the REAL MenuCard /
#              PowerMenu Item copy / Clipboard Delete key / ReminderFace x / Sticky with a double-click, a
#              quick second press, a triple-click, Enter Enter, a held key and moving off an armed thing -
#              and FAILS if any acts. A one-token timing fault (armedAt = 0, a removed disarm handler) keeps
#              the text stage 1's guards look for, so stage 3 is what actually catches it. Without a harness
#              stage 3 is SKIPPED with a notice (stages 1-2 still run); the mutation proof always runs it.
# Exit 0 = all run stages pass. Prints every fault.
tree="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
cd "$tree" || exit 2
rc=0
python3 -I tools/gate_menu_confirm.py "$tree" || rc=1
runner=/usr/lib/qt6/bin/qmltestrunner
[ -x "$runner" ] || runner=$(command -v qmltestrunner6 || command -v qmltestrunner)
if [ -z "$runner" ]; then
  echo "FAIL B0 behaviour: no qmltestrunner (Qt 6) found - cannot run tools/tst_menu_model.qml"; rc=1
else
  out=$(env -i PATH=/usr/bin:/bin HOME="${HOME:-/nonexistent}" QT_QPA_PLATFORM=offscreen \
        timeout 60 "$runner" -platform offscreen -input "$tree/tools/tst_menu_model.qml" 2>&1)
  if echo "$out" | grep -q "^Totals: .* 0 failed"; then
    echo "model: $(echo "$out" | grep '^Totals')"
  else
    echo "$out" | grep -E "^(FAIL|Totals)|Actual|Expected|Loc:" | sed 's/^/  /'
    echo "FAIL B1 model: tools/tst_menu_model.qml did not pass"; rc=1
  fi
fi
# ── stage 3: RUNTIME behaviour on the real components (needs a harness) ──
H="${GATE_HARNESS:-}"
if [ -z "$H" ]; then
  # a sibling pv-* harness next to this worktree, if one exists
  for cand in "$tree/../../pv-gate" "$tree/../../pv-popsafe"; do
    [ -d "$cand/shell" ] && [ -x "$cand/tools/prun.sh" ] && { H=$(cd "$cand" && pwd); break; }
  done
fi
if [ -z "$H" ]; then
  echo "runtime: SKIPPED (no harness; set GATE_HARNESS=<pv-* tree> to run GateRuntime on the real components)"
else
  sh "$tree/tools/gate-runtime.sh" "$tree" "$H" || rc=1
fi
[ $rc = 0 ] && echo "gate-menu-confirm: OK" || echo "gate-menu-confirm: FAILED"
exit $rc
