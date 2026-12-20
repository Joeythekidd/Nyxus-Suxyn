#!/usr/bin/env bash
# test-s04-09-owner-package.sh — machines/alienware/owner-steps/s04-09-suspend install.sh / undo.sh.
# SEALED PATH: a stub folder only (the coreutils the scripts need + logging stand-ins for sudo, systemctl,
# mkinitcpio, systemd-inhibit, pkexec). sudo's stand-in runs the command as the test user, and every path the
# scripts touch is under a fake root (NYXUS_OS_ROOT) and a fake HOME inside the temp dir. Exit 0 = PASS.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PKG="$HERE/../machines/alienware/owner-steps/s04-09-suspend"
SRC="$HERE/.."
T="$(mktemp -d "${TMPDIR:-/tmp}/s0409-pkg.XXXXXX")" || exit 2
trap 'rm -rf "$T"' EXIT
PASS=0; FAILN=0
ok()  { echo "ok    $*"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $*"; FAILN=$((FAILN+1)); }
mkdir -p "$T/stub" "$T/home" "$T/root"
for t in sh cp install mv mkdir cat ls sed tail head dirname printf grep cmp chmod tr date tee rm find sort; do
    r=$(command -v "$t") || { echo "missing $t"; exit 2; }
    ln -s "$r" "$T/stub/$t"
done
cat > "$T/stub/sudo" <<EOF
#!/bin/sh
[ "\$1" = -n ] && shift
echo "sudo \$*" >> "$T/stand-in.log"; echo "sudo \$*" >> "$T/all.log"
[ -e "$T/sudo-fail" ] && exit 1
exec "\$@"
EOF
for t in systemctl mkinitcpio pkexec; do
    printf '#!/bin/sh\necho "%s $*" | tee -a "%s/all.log" >> "%s/stand-in.log"\n[ -e "%s/%s-fail" ] && exit 1\ncase "$*" in *is-active*) echo active;; *is-enabled*) echo enabled;; esac\nexit 0\n' \
        "$t" "$T" "$T" "$T" "$t" > "$T/stub/$t"
    chmod 755 "$T/stub/$t"
done
printf '#!/bin/sh\necho "WHO UID USER PID COMM WHAT WHY MODE"\necho "fake 0 root 1 x sleep test delay"\n' > "$T/stub/systemd-inhibit"
# logind's own answer: what its files said at the last reload
cat > "$T/stub/busctl" <<EOF
#!/bin/sh
echo "busctl \$*" >> "$T/all.log"
[ "\$1" = get-property ] || exit 97
[ -e "$T/busctl-fail" ] && { echo "Failed to connect to bus"; exit 1; }
if [ -e "$T/root/etc/systemd/logind.conf.d/30-nyxus-lock-before-sleep.conf" ] && [ ! -e "$T/no-reload" ]; then echo "t 12000000"; else echo "t 5000000"; fi
EOF
chmod 755 "$T/stub/sudo" "$T/stub/systemd-inhibit" "$T/stub/busctl"

R="$T/root"
mk() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" > "$1"; }
mk "$R/sys/power/mem_sleep" "[s2idle]"
mk "$R/sys/power/state" "freeze mem disk"
mk "$R/sys/power/pm_debug_messages" "0"
mk "$R/sys/power/suspend_stats/success" "0"
mk "$R/proc/acpi/button/lid/LID0/state" "state:      open"
mk "$R/etc/systemd/logind.conf" "[Login]"
mk "$R/etc/systemd/logind.conf.d/10-nyxus-lid.conf" "[Login]
HandleLidSwitch=suspend
HandlePowerKey=suspend"
mk "$R/etc/systemd/logind.conf.d/20-nyxus-powerkey.conf" "[Login]
HandlePowerKey=poweroff"
mk "$R/proc/driver/nvidia/params" "PreserveVideoMemoryAllocations: 1
UseKernelSuspendNotifiers: 1
EnableS0ixPowerManagement: 0"
mk "$R/etc/mkinitcpio.conf" "MODULES=(i915 amdgpu nvidia nvidia_modeset)"
mk "$R/etc/mkinitcpio.conf.d/20-hw.conf" "MODULES=(amdgpu nvidia)"
mk "$R/etc/mkinitcpio.conf.d/30-lean.conf" "MODULES=(amdgpu)"
mk "$R/etc/modprobe.d/nvidia.conf" "options nvidia NVreg_PreserveVideoMemoryAllocations=1"
mkdir -p "$R/usr/local/bin"
mk "$T/home/.config/hypr/hypridle.conf" "general {
  inhibit_sleep = 3
}"
mk "$T/home/.local/state/nyxus/resume.jsonl" '{"v":1,"kind":"sleep","ok":true}'

run() { env -i PATH="$T/stub" HOME="$T/home" NYXUS_OS_ROOT="$R" sh "$@"; }
tree() { (cd "$T" && find root home -type f -exec sh -c 'printf "%s " "$1"; cat "$1" | tr "\n" "|"; echo' _ {} \; | sort); }
log() { cat "$T/stand-in.log" 2>/dev/null; }

# ── dry run: read-only ──────────────────────────────────────────────────────────────────────────────────────
before=$(tree)
out=$(run "$PKG/install.sh" --dry-run 2>&1); rc=$?
[ $rc -eq 0 ] && [ "$(tree)" = "$before" ] && grep -q "STEP 4" <<<"$out" && grep -q "holds sleep until the lock is up" <<<"$out" && grep -q "logind allows 5 s" <<<"$out" && grep -q "power-key=poweroff" <<<"$out" \
    && grep -q "lid=suspend" <<<"$out" && grep -q "no NVIDIA modules listed" <<<"$out" \
    && ! grep -q "^sudo" <<<"$(log)" && ok "dry run: pre-flight + plan, nothing changed, no sudo, last logind drop-in wins" \
    || bad "dry run rc=$rc: $out"
out=$(run "$PKG/undo.sh" 2>&1); rc=$?
[ $rc -eq 0 ] && [ "$(tree)" = "$before" ] && grep -q "root-s0ix" <<<"$out" && ok "undo default is a dry run" || bad "undo dry: $out"
out=$(run "$PKG/install.sh" --bogus 2>&1); rc=$?; [ $rc -eq 2 ] && ok "unknown option: exit 2" || bad "usage rc=$rc"
out=$(run "$PKG/install.sh" --apply nope 2>&1); rc=$?; [ $rc -eq 2 ] && ok "unknown step: exit 2" || bad "step rc=$rc"

# ── user-resume-check ───────────────────────────────────────────────────────────────────────────────────────
U="$T/home/.config/systemd/user"
touch "$T/sudo-fail"
out=$(run "$PKG/install.sh" --apply user-resume-check 2>&1); rc=$?
[ $rc -eq 3 ] && [ ! -e "$U/nyxus-resume-check.service" ] && [ ! -e "$R/usr/local/bin/nyxus-resume-check" ] \
    && ok "sudo refused (password needed): exit 3, nothing installed" || bad "sudo-fail rc=$rc $out"
rm -f "$T/sudo-fail"
printf '#!/bin/sh\n# someone else\n' > "$R/usr/local/bin/nyxus-resume-check"
out=$(run "$PKG/install.sh" --apply user-resume-check 2>&1); rc=$?
[ $rc -eq 3 ] && grep -q "different version" <<<"$out" && [ ! -e "$U/nyxus-resume-check.service" ] \
    && grep -q "someone else" "$R/usr/local/bin/nyxus-resume-check" && ok "foreign binary: refused, nothing changed" \
    || bad "foreign bin rc=$rc $out"
mv "$R/usr/local/bin/nyxus-resume-check" "$T/foreign.keep"
: > "$T/stand-in.log"
out=$(run "$PKG/install.sh" --apply user-resume-check 2>&1); rc=$?
[ $rc -eq 0 ] && cmp -s "$R/usr/local/bin/nyxus-resume-check" "$SRC/bin/nyxus-resume-check" \
    && [ -x "$R/usr/local/bin/nyxus-resume-check" ] \
    && cmp -s "$U/nyxus-resume-check.service" "$SRC/systemd/user/nyxus-resume-check.service" \
    && [ -f "$U/nyxus-resume-check.service.d/10-alienware-path.conf" ] \
    && grep -q "systemctl --user enable --now nyxus-resume-check.service" "$T/stand-in.log" \
    && ok "apply: binary, unit, drop-in installed; unit enabled + started" || bad "apply rc=$rc $out $(log)"
out=$(run "$PKG/install.sh" --apply user-resume-check 2>&1); rc=$?
[ $rc -eq 0 ] && ok "apply twice: same files are not a conflict" || bad "re-apply rc=$rc $out"
echo "# edited" >> "$U/nyxus-resume-check.service"
out=$(run "$PKG/install.sh" --apply user-resume-check 2>&1); rc=$?
[ $rc -eq 3 ] && grep -q "exists and differs" <<<"$out" && ok "edited unit: refused" || bad "edited unit rc=$rc"
cp "$SRC/systemd/user/nyxus-resume-check.service" "$U/nyxus-resume-check.service"
touch "$T/systemctl-fail"
out=$(run "$PKG/install.sh" --apply user-resume-check 2>&1); rc=$?
[ $rc -eq 4 ] && grep -q "half-done" <<<"$out" && grep -q "undo.sh --apply user-resume-check" <<<"$out" \
    && ok "unit does not start: exit 4 with the exact next step" || bad "systemctl-fail rc=$rc $out"
rm -f "$T/systemctl-fail"
: > "$T/stand-in.log"
out=$(run "$PKG/undo.sh" --apply user-resume-check 2>&1); rc=$?
[ $rc -eq 0 ] && [ ! -e "$U/nyxus-resume-check.service" ] && ls "$U"/nyxus-resume-check.service.off-* >/dev/null 2>&1 \
    && [ ! -e "$R/usr/local/bin/nyxus-resume-check" ] && ls "$R"/usr/local/bin/nyxus-resume-check.off-* >/dev/null 2>&1 \
    && ls "$U"/nyxus-resume-check.service.d/10-alienware-path.conf.off-* >/dev/null 2>&1 \
    && grep -q "systemctl --user disable --now" "$T/stand-in.log" \
    && grep -q '"kind":"sleep"' "$T/home/.local/state/nyxus/resume.jsonl" \
    && ok "undo: unit stopped, files moved aside (nothing deleted), records kept" || bad "undo rc=$rc $out"
out=$(run "$PKG/install.sh" --apply user-resume-check 2>&1); rc=$?
[ $rc -eq 0 ] && ok "apply again after undo works" || bad "apply after undo rc=$rc $out"

# ── root-lock-wait ─────────────────────────────────────────────────────────────────────────────────────────
W="$R/etc/systemd/logind.conf.d/30-nyxus-lock-before-sleep.conf"
WS="$SRC/iso-builder/profile/airootfs/etc/systemd/logind.conf.d/30-nyxus-lock-before-sleep.conf"
grep -qx "InhibitDelayMaxSec=[0-9]*" "$WS" && ok "shipped file sets the limit" || bad "shipped limit file"
mk "$R/etc/systemd/logind.conf.d/50-other.conf" "[Login]
InhibitDelayMaxSec=30"
out=$(run "$PKG/install.sh" --apply root-lock-wait 2>&1); rc=$?
[ $rc -eq 3 ] && grep -q "50-other.conf already sets" <<<"$out" && [ ! -e "$W" ] && ok "another logind file sets the limit: refused" || bad "wait conflict rc=$rc $out"
mv "$R/etc/systemd/logind.conf.d/50-other.conf" "$T/other-logind.keep"
mv "$T/home/.config/hypr/hypridle.conf" "$T/hypridle.keep"
out=$(run "$PKG/install.sh" --apply root-lock-wait 2>&1); rc=$?
[ $rc -eq 3 ] && grep -q "no inhibit_sleep = 3" <<<"$out" && [ ! -e "$W" ] && ok "hypridle does not hold sleep: refused" || bad "wait hypridle rc=$rc $out"
mv "$T/hypridle.keep" "$T/home/.config/hypr/hypridle.conf"
touch "$T/sudo-fail"
out=$(run "$PKG/install.sh" --apply root-lock-wait 2>&1); rc=$?
[ $rc -eq 3 ] && [ ! -e "$W" ] && ok "no root: refused, nothing written" || bad "wait no-root rc=$rc $out"
rm -f "$T/sudo-fail"
: > "$T/stand-in.log"
out=$(run "$PKG/install.sh" --apply root-lock-wait 2>&1); rc=$?
[ $rc -eq 0 ] && cmp -s "$W" "$WS" && grep -q "waits up to 12 s" <<<"$out" && grep -q "systemctl reload systemd-logind" "$T/stand-in.log" \
    && ! grep -q "restart systemd-logind" "$T/stand-in.log" && ok "lock-wait: installed, logind reloaded (never restarted), limit read back" || bad "wait rc=$rc $out"
out=$(run "$PKG/install.sh" --apply root-lock-wait 2>&1); rc=$?
[ $rc -eq 0 ] && grep -q "already installed; kept" <<<"$out" && ok "lock-wait twice: kept" || bad "wait twice rc=$rc $out"
echo "# edited" >> "$W"
out=$(run "$PKG/install.sh" --apply root-lock-wait 2>&1); rc=$?
[ $rc -eq 3 ] && grep -q "# edited" "$W" && ok "edited limit file: refused, kept as is" || bad "edited wait rc=$rc $out"
cp "$WS" "$W"
touch "$T/no-reload"
out=$(run "$PKG/install.sh" --apply root-lock-wait 2>&1); rc=$?
[ $rc -eq 4 ] && grep -q "half-done" <<<"$out" && grep -q "undo.sh --apply root-lock-wait" <<<"$out" && ok "logind did not take the limit: exit 4, says so" || bad "wait no-reload rc=$rc $out"
rm -f "$T/no-reload"; touch "$T/busctl-fail"
out=$(run "$PKG/install.sh" --dry-run 2>&1); rc=$?
[ $rc -eq 0 ] && grep -q "could not check (Failed to connect" <<<"$out" && ok "dry run: logind not answering is said, not hidden" || bad "busctl-fail rc=$rc $out"
rm -f "$T/busctl-fail"
out=$(run "$PKG/undo.sh" --apply root-lock-wait 2>&1); rc=$?
[ $rc -eq 0 ] && [ ! -e "$W" ] && ls "$W".off-* >/dev/null 2>&1 && ok "lock-wait undo: moved aside, logind reloaded" || bad "wait undo rc=$rc $out"
out=$(run "$PKG/undo.sh" --apply root-lock-wait 2>&1); rc=$?
[ $rc -eq 0 ] && grep -q "nothing installed" <<<"$out" && ok "lock-wait undo twice: harmless" || bad "wait undo twice rc=$rc $out"

# ── root-debug-on ──────────────────────────────────────────────────────────────────────────────────────────
out=$(run "$PKG/install.sh" --apply root-debug-on 2>&1); rc=$?
[ $rc -eq 0 ] && [ "$(cat "$R/sys/power/pm_debug_messages")" = 1 ] && ok "debug on: 1 written" || bad "debug on rc=$rc $out"
out=$(run "$PKG/undo.sh" --apply root-debug-on 2>&1); rc=$?
[ $rc -eq 0 ] && [ "$(cat "$R/sys/power/pm_debug_messages")" = 0 ] && ok "debug undo: 0 written" || bad "debug undo rc=$rc"
mv "$R/sys/power/pm_debug_messages" "$T/dbg.keep"
out=$(run "$PKG/install.sh" --apply root-debug-on 2>&1); rc=$?
[ $rc -eq 3 ] && [ ! -e "$R/sys/power/pm_debug_messages" ] && ok "debug file missing: refused, nothing created" || bad "debug missing rc=$rc"
mv "$T/dbg.keep" "$R/sys/power/pm_debug_messages"

# ── root-s0ix ───────────────────────────────────────────────────────────────────────────────────────────────
S0="$R/etc/modprobe.d/nvidia-s0ix.conf"
mk "$R/etc/modprobe.d/zz-other.conf" "options nvidia NVreg_EnableS0ixPowerManagement=0"
out=$(run "$PKG/install.sh" --apply root-s0ix 2>&1); rc=$?
[ $rc -eq 3 ] && grep -q "zz-other.conf already sets" <<<"$out" && [ ! -e "$S0" ] && ok "another file sets the option: refused" || bad "conflict rc=$rc $out"
mv "$R/etc/modprobe.d/zz-other.conf" "$T/other.keep"
: > "$T/stand-in.log"
out=$(run "$PKG/install.sh" --apply root-s0ix 2>&1); rc=$?
[ $rc -eq 0 ] && cmp -s "$S0" "$PKG/../q031-dgpu-power/files/nvidia-s0ix.conf" && ! grep -q mkinitcpio "$T/stand-in.log" \
    && ok "s0ix: installed (the one Q-031 file); NVIDIA not in the initramfs -> no rebuild" || bad "s0ix rc=$rc $out $(log)"
out=$(run "$PKG/install.sh" --apply root-s0ix 2>&1); rc=$?
[ $rc -eq 0 ] && grep -q "already installed; kept" <<<"$out" && ok "s0ix twice: kept" || bad "s0ix twice rc=$rc"
echo "# edited" >> "$S0"
out=$(run "$PKG/install.sh" --apply root-s0ix 2>&1); rc=$?
[ $rc -eq 3 ] && grep -q "# edited" "$S0" && ok "edited s0ix file: refused, kept as is" || bad "edited s0ix rc=$rc"
cp "$PKG/../q031-dgpu-power/files/nvidia-s0ix.conf" "$S0"
: > "$T/stand-in.log"
out=$(run "$PKG/undo.sh" --apply root-s0ix 2>&1); rc=$?
[ $rc -eq 0 ] && [ ! -e "$S0" ] && ls "$S0".off-* >/dev/null 2>&1 && ! grep -q mkinitcpio "$T/stand-in.log" \
    && ok "s0ix undo: moved aside, no rebuild needed" || bad "s0ix undo rc=$rc $out"
# a machine whose initramfs DOES carry NVIDIA: the rebuild is part of the step (and of its undo)
mk "$R/etc/mkinitcpio.conf.d/40-nv.conf" "MODULES=(amdgpu nvidia nvidia_drm)"
: > "$T/stand-in.log"
out=$(run "$PKG/install.sh" --apply root-s0ix 2>&1); rc=$?
[ $rc -eq 0 ] && grep -q "sudo mkinitcpio -P" "$T/stand-in.log" && ok "NVIDIA in initramfs: rebuilt as part of the step" || bad "initramfs rc=$rc $out"
out=$(run "$PKG/undo.sh" --apply root-s0ix 2>&1); rc=$?
[ $rc -eq 0 ] && [ "$(grep -c 'sudo mkinitcpio -P' "$T/stand-in.log")" = 2 ] && ok "undo with NVIDIA in initramfs: rebuilt again" || bad "undo initramfs rc=$rc"
touch "$T/mkinitcpio-fail"
out=$(run "$PKG/install.sh" --apply root-s0ix 2>&1); rc=$?
[ $rc -eq 4 ] && grep -q "half-done" <<<"$out" && grep -q "undo.sh --apply root-s0ix" <<<"$out" \
    && ok "rebuild fails: exit 4 with the exact fix / undo" || bad "mkinit-fail rc=$rc $out"
rm -f "$T/mkinitcpio-fail"

# ── sealed: no stand-in for a radio / firewall / polkit tool was ever called ────────────────────────────────
! grep -qE '^(sudo )?(pkexec|nmcli|rfkill|bluetoothctl|firewall-cmd)' "$T/all.log" && ok "no polkit/radio tools" || bad "forbidden tool used"
grep -q 'systemctl suspend\|systemctl hibernate\|systemctl stop nyxus-stay-awake' "$T/all.log" \
    && bad "a step tried to suspend or stop the stay-awake inhibitor" || ok "never suspends, never touches nyxus-stay-awake"

[ -s "$T/all.log" ] && ok "stand-in log is non-empty ($(wc -l < "$T/all.log") calls)" || bad "stand-in log empty"
echo "== $PASS passed, $FAILN failed"
[ "$FAILN" -eq 0 ]
