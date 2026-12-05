#!/usr/bin/env bash
# test-restore-point.sh — S04-14 (Q-035): the restore-point tool chain, proven in a SANDBOX only.
# nyxus-restore-point (CLI) -> pkexec -> libexec/nyxus-recovery-helper -> snapper / grub-reboot, and
# -> pkexec -> nyxus-undo. Runs in bubblewrap (read-only /, empty /run /tmp /var, no network, cleared env);
# pkexec, snapper, grub-reboot, grub-editenv and nyxus-undo are log-only stand-ins, so nothing is ever
# snapshotted, restored or queued for real. The LIVE "create a restore point" / restore test is a STOP item
# for the owner (see the Q-035 hand-back). Needs: bwrap. Exit 0 = all pass.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
command -v bwrap >/dev/null || { echo "SKIP: bwrap not installed"; exit 0; }
SB="$(mktemp -d "${TMPDIR:-/tmp}/q035-rp.XXXXXX")"; trap 'rm -rf "$SB"' EXIT
# SEALED PATH: $B holds ONLY stand-ins; $T holds links to the few plain tools the scripts need. /usr/bin is
# never on PATH, so no real privileged or package tool (sudo, pkexec, systemctl, snapper, grub-*, pacman…)
# can be reached by name.
B="$SB/bin"; T="$SB/tools"; mkdir -p "$B" "$T" "$SB/snaps" "$SB/hsnaps" "$SB/polkit"
for t in sh bash python3 env timeout date dirname grep id mkdir cat; do
  p="$(command -v "$t")" || { echo "SKIP: $t not installed"; exit 0; }; ln -s "$p" "$T/$t"
done
for t in sudo run0 doas paccache pacman systemctl flatpak paru yay grub-install grub-mkconfig firewall-cmd rfkill nmcli bluetoothctl; do
  printf '#!/bin/sh\necho "STAND-IN %s $*" >> "%s/calls"\nexit 0\n' "$t" "$SB" > "$B/$t"
done
pass=0; fail=0
ok()  { echo "PASS  $*"; pass=$((pass+1)); }
bad() { echo "FAIL  $*"; fail=$((fail+1)); }
mk() { mkdir -p "$SB/snaps/$1"; printf '<?xml version="1.0"?>\n<snapshot>\n  <type>%s</type>\n  <num>%s</num>\n  <date>%s</date>\n  <description>%s</description>\n%s</snapshot>\n' "$2" "$1" "$3" "$4" "${5:-}" > "$SB/snaps/$1/info.xml"; }
mk 10 single "2026-12-01 10:00:00" "timeline" "  <cleanup>timeline</cleanup>\n"
mk 11 pre "2026-12-02 09:00:00" "pacman -Syu"
mk 12 post "2026-12-02 09:05:00" "linux mesa" "  <pre_num>11</pre_num>\n"
# stand-ins
# like the real pkexec, the stand-in sets its own PATH (here: the stand-ins first, so no real tool is reached)
# stub mode: it refuses to run anything that is not one of the stand-ins / the helper copy in $B
printf '#!/bin/sh\necho "pkexec $*" >> "%s/calls"\ncase "$1" in "%s"/*) ;; *) echo "pkexec stand-in: refusing $1" >&2; exit 127;; esac\nPATH="%s:%s"; export PATH\nexec "$@"\n' "$SB" "$B" "$B" "$T" > "$B/pkexec"
printf '#!/bin/sh\necho "snapper $*" >> "%s/calls"\necho 13\n' "$SB" > "$B/snapper"
printf '#!/bin/sh\necho "grub-reboot $*" >> "%s/calls"\n' "$SB" > "$B/grub-reboot"
printf '#!/bin/sh\necho "grub-editenv $*" >> "%s/calls"\n[ "$2" = list ] && [ -f "%s/queued" ] && echo next_entry=nyxus-recovery\nexit 0\n' "$SB" "$SB" > "$B/grub-editenv"
cat > "$B/nyxus-undo" <<UNDO
#!/bin/sh
echo "nyxus-undo \$*" >> "$SB/calls"
case "\$1" in
  preview) echo '{"ok":true,"plan":{"pre":10,"post":12,"files":412,"package_count":28}}' ;;
  apply)   echo '{"ok":true,"headline":"Done"}' ;;
esac
UNDO
chmod +x "$B"/*
cp "$HERE/libexec/nyxus-recovery-helper" "$B/helper"; chmod +x "$B/helper"
touch "$SB/polkit/com.nyxus.recovery.policy"
printf "menuentry 'Nyxus' {\n}\n" > "$SB/grub-noentry.cfg"
printf "submenu 'Nyxus recovery' \$menuentry_id_option 'nyxus-recovery' {\n}\n" > "$SB/grub-entry.cfg"
sed -i "s/\\\$menuentry_id_option/menuentry_id_option/" "$SB/grub-entry.cfg"

box() {  # box [K=V ...] -- cmd...
  local envs=(); while [ "$1" != -- ]; do envs+=(--setenv "${1%%=*}" "${1#*=}"); shift; done; shift
  bwrap --ro-bind / / --dev /dev --proc /proc --tmpfs /run --tmpfs /tmp --tmpfs /var --bind "$SB" "$SB" \
    --unshare-net --unshare-ipc --die-with-parent --clearenv --setenv HOME "$SB" --setenv PATH "$B:$T" \
    --setenv NYXUS_SNAP_DIR "$SB/snaps" --setenv NYXUS_SNAP_HOME_DIR "$SB/hsnaps" --setenv NYXUS_PKEXEC "$B/pkexec" \
    --setenv NYXUS_RECOVERY_HELPER "$B/helper" --setenv NYXUS_UNDO "$B/nyxus-undo" --setenv NYXUS_POLKIT_DIR "$SB/polkit" \
    "${envs[@]}" "$@"
}
RP="$HERE/bin/nyxus-restore-point"
: > "$SB/calls"

out="$(box -- python3 -I "$RP" list --json)"
echo "$out" | python3 -c 'import json,sys; d=json.load(sys.stdin); n=[p["num"] for p in d["points"]]; sys.exit(0 if n==[12,11,10] else 1)' \
  && ok "list: newest first from info.xml" || bad "list: $out"

box -- python3 -I "$RP" create "Before driver change" >/dev/null
grep -q "^snapper -c root create --description Before driver change --type single" "$SB/calls" \
  && grep -q "^snapper -c home create --description Before driver change --type single" "$SB/calls" \
  && ok "create: pkexec -> helper -> snapper, root then home" || bad "create calls: $(cat "$SB/calls")"
grep -q "^pkexec $B/helper snapshot-create root Before driver change" "$SB/calls" && ok "create goes through pkexec + the whitelisted helper verb" || bad "no pkexec helper call"

: > "$SB/calls"
box -- python3 -I "$RP" create 'x; rm -rf /' >/dev/null; rc=$?
[ $rc = 1 ] && [ ! -s "$SB/calls" ] && ok "a bad description is refused before pkexec" || bad "bad description rc=$rc calls=$(cat "$SB/calls")"

box -- python3 -I "$RP" changes 10 >"$SB/o" ; grep -q "would change 412 file" "$SB/o" && grep -q "^nyxus-undo preview --pair 10..12 --json" "$SB/calls" \
  && ok "changes: nyxus-undo preview --pair NUM..LATEST, in words" || bad "changes: $(cat "$SB/o")"
: > "$SB/calls"
box -- python3 -I "$RP" restore 10 >/dev/null; rc=$?
[ $rc = 1 ] && [ ! -s "$SB/calls" ] && ok "restore without --yes only explains (nothing runs)" || bad "restore without --yes ran: $(cat "$SB/calls")"
box -- python3 -I "$RP" restore 12 --yes >"$SB/o"; rc=$?
[ $rc = 1 ] && grep -q "newest" "$SB/o" && ok "restore to the newest point is refused (nothing to put back)" || bad "restore newest: $(cat "$SB/o")"
box -- python3 -I "$RP" restore 10 --yes >"$SB/o"; rc=$?
[ $rc = 0 ] && grep -q "^nyxus-undo apply --pair 10..12 --confirm --json" "$SB/calls" && ok "restore --yes: nyxus-undo apply --pair 10..12 --confirm" || bad "restore: $(cat "$SB/o") $(cat "$SB/calls")"

# the root helper itself (as the stand-in pkexec would run it)
: > "$SB/calls"
box NYXUS_GRUB_CFG="$SB/grub-noentry.cfg" -- "$B/helper" boot-recovery-next 2>"$SB/e"; rc=$?
[ $rc = 2 ] && grep -q "not in the boot menu" "$SB/e" && [ ! -s "$SB/calls" ] && ok "helper: no recovery entry -> refuses, grub untouched" || bad "helper noentry rc=$rc $(cat "$SB/e")"
box NYXUS_GRUB_CFG="$SB/grub-entry.cfg" -- "$B/helper" boot-recovery-next 2>"$SB/e"; rc=$?
[ $rc = 0 ] && grep -q "^grub-reboot nyxus-recovery$" "$SB/calls" && ok "helper: recovery entry -> grub-reboot nyxus-recovery (next start only)" || bad "helper entry rc=$rc $(cat "$SB/e") $(cat "$SB/calls")"
st="$(box NYXUS_GRUB_CFG="$SB/grub-entry.cfg" -- "$B/helper" boot-state)"; touch "$SB/queued"
st2="$(box NYXUS_GRUB_CFG="$SB/grub-entry.cfg" -- "$B/helper" boot-state)"
[ "$st" = idle ] && [ "$st2" = queued ] && ok "helper: boot-state idle / queued" || bad "boot-state $st/$st2"
box -- "$B/helper" snapshot-create etc "x" 2>/dev/null; r1=$?
box -- "$B/helper" snapshot-create root 'a;b' 2>/dev/null; r2=$?
box -- "$B/helper" rm-everything 2>/dev/null; r3=$?
[ $r1 = 2 ] && [ $r2 = 2 ] && [ $r3 = 2 ] && ok "helper: unknown config, bad comment, unknown verb all refused" || bad "helper refusals $r1 $r2 $r3"

out="$(box NYXUS_GRUB_CFG="$SB/grub-entry.cfg" -- python3 -I "$RP" doctor --json)"
echo "$out" | python3 -c 'import json,sys; d={c["check"]:c["ok"] for c in json.load(sys.stdin)["checks"]}; sys.exit(0 if d["recovery helper installed"] and d["polkit action installed"] and d["recovery boot entry"] and d["nyxus-undo installed"] else 1)' \
  && ok "doctor: helper, policy, nyxus-undo, boot entry all seen" || bad "doctor: $out"

! grep -q "^STAND-IN \(sudo\|run0\|doas\|pacman\|paccache\)" "$SB/calls" && ok "sealed PATH: no sudo/run0/doas/pacman/paccache was even asked for" || bad "a privileged tool was called: $(grep STAND-IN "$SB/calls")"
echo "restore-point tests: $pass passed, $fail failed"
[ "$fail" = 0 ]
