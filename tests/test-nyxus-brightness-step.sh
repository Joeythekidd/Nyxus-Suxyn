#!/usr/bin/env bash
# test-nyxus-brightness-step.sh — PRP-0012: the Fn brightness keys go through `nyxus-brightness step ±5`, which never
# goes under the 5 % floor (holding Brightness-Down never blacks the panel out) and always writes the largest-max
# backlight (never brightnessctl's own pick). A scratch /sys/class/backlight and a brightnessctl stand-in that writes
# the brightness file. Exit 0 = PASS.
# shellcheck disable=SC2015  # `check && ok … || bad …`: ok() always returns 0
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
B="$REPO/bin/nyxus-brightness"
T="$(mktemp -d "${TMPDIR:-/tmp}/brstep.XXXXXX")" || exit 2
trap 'rm -rf "$T"' EXIT
PASS=0; FAILN=0
ok()  { echo "ok    $*"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $*"; FAILN=$((FAILN+1)); }
SYS="$T/backlight"; mkdir -p "$SYS/amdgpu_bl1" "$SYS/acpi_video0"
echo 255 > "$SYS/amdgpu_bl1/max_brightness"; echo 15 > "$SYS/acpi_video0/max_brightness"; echo 7 > "$SYS/acpi_video0/brightness"
cat > "$T/brightnessctl" <<EOS
#!/bin/bash
echo "\$*" >> "$T/calls"
[[ "\$1 \$2 \$3 \$4 \$5" == "-c backlight -d amdgpu_bl1 -q" && "\$6" == set ]] || exit 9
p=\${7%\\%}; m=\$(cat "$SYS/\$4/max_brightness"); echo \$(( (p * m + 50) / 100 )) > "$SYS/\$4/brightness"
EOS
chmod 755 "$T/brightnessctl"
at() { echo $(( ($1 * 255 + 50) / 100 )) > "$SYS/amdgpu_bl1/brightness"; }
step() { NYXUS_BACKLIGHT_SYS="$SYS" NYXUS_BRIGHTNESSCTL="$T/brightnessctl" bash "$B" step "$@" 2> "$T/err"; }

at 50; [[ "$(step +5)" == 55 ]] && ok "step +5 from 50 % → 55 %" || bad "+5: $(cat "$T/err")"
at 50; [[ "$(step -5)" == 45 ]] && ok "step -5 from 50 % → 45 %" || bad "-5: $(cat "$T/err")"
at 8;  [[ "$(step -5)" == 5 ]] && ok "step -5 from 8 % → 5 % (the floor, not 3 %)" || bad "floor from 8: $(cat "$T/err")"
at 5;  r=$(step -5); [[ "$r" == 5 && "$(cat "$SYS/amdgpu_bl1/brightness")" -gt 0 ]] && ok "step -5 AT the floor stays 5 % (never 0 — the panel never blacks out)" || bad "at floor: $r"
at 5;  for _ in 1 2 3 4 5 6 7 8 9 10; do step -5 > /dev/null; done; [[ "$(step -5)" == 5 ]] && ok "holding Brightness-Down (11 repeats) still 5 %" || bad "repeat"
at 98; [[ "$(step +5)" == 100 ]] && ok "step +5 from 98 % → 100 % (ceiling)" || bad "ceil"
at 30; [[ "$(step -50)" == 5 ]] && ok "a big step down is still floored at 5 %" || bad "big step"
grep -q 'step -50: 30% → 0%' "$T/err" && grep -q 'applied=5%' "$T/err" && ok "stderr names the step and the applied value" || bad "log: $(cat "$T/err")"
! grep -v '^-c backlight -d amdgpu_bl1 -q set ' "$T/calls" >/dev/null && ok "every write went to the largest-max device (amdgpu_bl1), never acpi_video0" || bad "calls: $(cat "$T/calls")"
# base 10 always: a leading zero is not octal (+08 used to be a bash error, +010 was +8, set 0140 was 96 % → no clamp)
at 50; r=$(step +08); [[ "$r" == 58 ]] && ok "step +08 → +8 (no octal error)" || bad "+08: '$r' $(cat "$T/err")"
at 50; r=$(step -08); [[ "$r" == 42 ]] && ok "step -08 → -8" || bad "-08: '$r' $(cat "$T/err")"
at 50; r=$(step +010); [[ "$r" == 60 ]] && ok "step +010 → +10 (not octal 8)" || bad "+010: '$r' $(cat "$T/err")"
r=$(NYXUS_BACKLIGHT_SYS="$SYS" NYXUS_BRIGHTNESSCTL="$T/brightnessctl" bash "$B" set 0140 2> "$T/err"); [[ "$r" == 100 ]] && grep -q 'applied=100%' "$T/err" \
  && ok "set 0140 → 140 → clamped to the 100 % ceiling (not octal 96)" || bad "set 0140: '$r' $(cat "$T/err")"
r=$(NYXUS_BACKLIGHT_SYS="$SYS" NYXUS_BRIGHTNESSCTL="$T/brightnessctl" bash "$B" set 009 2> "$T/err"); [[ "$r" == 9 ]] && ok "set 009 → 9 %" || bad "set 009: '$r' $(cat "$T/err")"
nref=0
for v in 5 +x "" --5 +1234567 +0x10; do
  NYXUS_BACKLIGHT_SYS="$SYS" NYXUS_BRIGHTNESSCTL="$T/brightnessctl" bash "$B" step "$v" > /dev/null 2> "$T/err"; rc=$?
  if [[ $rc == 64 ]] && grep -q usage "$T/err"; then nref=$((nref+1)); else bad "step '$v' not refused (rc=$rc)"; fi
done
[[ $nref == 6 ]] && ok "step without a sign / not a number / too long / hex: usage (64), all 6" || bad "only $nref/6 refused"
grep -qE '^bindel = , XF86MonBrightnessUp, +exec, nyxus-brightness step \+5$' "$REPO/hypr/hyprland.conf" \
  && grep -qE '^bindel = , XF86MonBrightnessDown, +exec, nyxus-brightness step -5$' "$REPO/hypr/hyprland.conf" \
  && ! grep -qE '^bind[a-z]* = .*XF86MonBrightness.*brightnessctl' "$REPO/hypr/hyprland.conf" \
  && ok "hyprland.conf: Fn brightness keys → nyxus-brightness step ±5 (no raw brightnessctl)" || bad "hyprland.conf binds"
echo "---- $PASS passed, $FAILN failed"
[[ $FAILN -eq 0 ]]
