#!/bin/sh
# gate-runtime.sh <tree> <harness>  -- the BEHAVIOUR stage of the gate that drives the REAL press-handling
# components. It copies <tree>'s shell components (the files a confirm fault could sit in) into the harness,
# regenerates the PowerMenu Item copy from <tree>'s PowerMenu.qml, then renders pv/GateRuntime.qml through
# the shared lead/r.sh (NEVER prun.sh directly: r.sh holds the pause gate, the per-harness lock, the slot
# and heat/RAM/disk gates). GateRuntime plays the presses that must NOT act - one double-click, a quick
# second press, a triple-click, Enter Enter, a held key, moving off an armed thing - and FAILs if any acts.
# A one-token timing fault (armedAt = 0, a removed disarm handler) keeps the text the static guards look
# for, so this stage is what actually catches it. <harness> is a pv-* tree listed in lead/ALLOW.
set -e
tree=$1; H=$2
[ -d "$tree" ] && [ -d "$H/shell" ] && [ -x "$H/tools/prun.sh" ] || { echo "FAIL R0 runtime: bad tree/harness ($tree / $H)"; exit 2; }
B=$(cd "$H/.." && pwd); hb=$(basename "$H")
[ -r "$B/lead/r.sh" ] || { echo "FAIL R0 runtime: no $B/lead/r.sh"; exit 2; }
# the components that can carry a confirm fault; harness-only files (Bar/Lock/Sigil/Vitals, *Live/*Test,
# Mock*, PreviewKit) are NEVER overwritten, exactly as the harness sync.sh keeps them.
rsync -a --include='*/' \
  --exclude='Bar*' --exclude='Lock*' --exclude='Sigil*' --exclude='Vitals*' \
  --exclude='*Live.qml' --exclude='*Test.qml' --exclude='Mock*' --exclude='PreviewKit.qml' \
  --include='*.qml' --include='*.js' --exclude='*' \
  "$tree"/ "$H/shell"/ >/dev/null
cp "$tree/pv/GateRuntime.qml" "$H/shell/GateRuntime.qml"
python3 -I "$tree/tools/pm2item.py" "$tree/PowerMenu.qml" "$H/shell/PowerMenuItem.qml" >/dev/null
grep -qx 'PowerMenuItem 1.0 PowerMenuItem.qml' "$H/shell/qmldir" || echo 'PowerMenuItem 1.0 PowerMenuItem.qml' >> "$H/shell/qmldir"
out=$(mktemp -d "$B/lead/gate-runtime.XXXXXX")
PV_WAIT="${GATE_PV_WAIT:-13}" sh "$B/lead/r.sh" "$hb" GateRuntime ice hib1 "$out" gate-runtime >/dev/null 2>&1 || true
log="$out/gate-runtime.qs.log"
if [ ! -s "$log" ]; then echo "FAIL R2 runtime: no log from r.sh (gated out? see $out)"; exit 1; fi
clean=$(sed 's/\x1b\[[0-9;]*m//g' "$log")
pass=$(printf '%s\n' "$clean" | grep -c 'PV-TEST PASS' || true)
fail=$(printf '%s\n' "$clean" | grep -c 'PV-TEST FAIL' || true)
end=$(printf '%s\n' "$clean" | grep -c 'PV-TEST END' || true)
echo "runtime: $pass PASS, $fail FAIL, END=$end (GateRuntime, real components, via r.sh, offscreen)  [$out]"
if [ "$fail" != 0 ] || [ "$end" = 0 ] || [ "$pass" -lt 24 ]; then
  printf '%s\n' "$clean" | grep -E 'PV-TEST (FAIL|SUMMARY)|TypeError|ReferenceError|is not a' | sed 's/^/  /' | head -30
  echo "FAIL R1 runtime: GateRuntime did not fully pass (expected >=24 PASS, 0 FAIL, END=1)"
  exit 1
fi
exit 0
