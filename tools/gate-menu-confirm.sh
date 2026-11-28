#!/bin/bash
# Gate: every literal menu ENTRY ({ label: ..., danger: true ... }) must carry an explicit confirm: true|false.
# A menu entry has "label:" on the danger line or the line above. SetButton/PillBtn (two-tap by construction)
# do not. Bar*.qml is not lane 4's file: its Restart shell entry has no flag and so arms by default (needsConfirm).
cd "$(dirname "$0")/.." || exit 2
bad=0
while IFS=: read -r f n line; do
  case "$f" in Bar*.qml) continue;; esac
  case "$(echo "$line" | sed 's/^ *//')" in //*) continue;; esac
  sed -n "$((n>1?n-1:n)),${n}p" "$f" | grep -q "label:" || continue
  sed -n "$((n>1?n-1:n)),$((n+2))p" "$f" | grep -q "confirm: *\(true\|false\)" || { echo "MISSING confirm: $f:$n"; bad=1; }
done < <(grep -n "danger: true" *.qml appkit/*.qml | grep -v "^SetPage")
[ $bad = 0 ] && echo "gate-menu-confirm: OK"
exit $bad
