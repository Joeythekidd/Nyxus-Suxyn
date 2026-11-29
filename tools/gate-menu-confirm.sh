#!/bin/bash
# gate-menu-confirm.sh [tree]  -- popups-safety gate: every dangerous action asks first, by a structured flag.
#   1. STATIC  tools/gate_menu_confirm.py: parses every menu entry in every .qml/.js of the tree (all folders,
#              comments stripped, any spelling/quoting/line breaks): danger/confirm must be boolean literals,
#              confirm:false needs an allowed `why` AND a line in tools/menu-confirm-allow.txt, every
#              destructive-looking row/trail must ask or be allowlisted as not dangerous by the rule, flags
#              must sit on the literal; the double-click / auto-repeat / identity guards must be where they
#              belong (MenuCard, ContextMenu, PowerMenu, Clipboard, ReminderFace, WidgetColumn); destructive
#              sinks are reached only through their guard.
#   2. BEHAVIOUR tools/tst_menu_model.qml in Qt's qmltestrunner, OFFSCREEN (no window, no session, nothing run):
#              the real MenuModel.js truth table (truthy danger asks, skip only with an allowed why) and the
#              two-press timing (inside the double-click interval refused, bursts refused, floor 400 ms).
# Exit 0 = both pass. Prints every fault.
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
    echo "behaviour: $(echo "$out" | grep '^Totals')"
  else
    echo "$out" | grep -E "^(FAIL|Totals)|Actual|Expected|Loc:" | sed 's/^/  /'
    echo "FAIL B1 behaviour: tools/tst_menu_model.qml did not pass"; rc=1
  fi
fi
[ $rc = 0 ] && echo "gate-menu-confirm: OK" || echo "gate-menu-confirm: FAILED"
exit $rc
