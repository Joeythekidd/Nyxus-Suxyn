#!/usr/bin/env bash
# test-nyxus-hibernate-swapfile.sh — swapfile_resize() in bin/nyxus-hibernate on a RUNNING system (P0-6a).
# The real function, sourced through NYXUS_HIBERNATE_LIB=1, with stand-ins on PATH for findmnt, swapoff, swapon,
# btrfs and mkswap, and a scratch /proc/swaps (NYXUS_PROC_SWAPS). Small files in a temp dir; nothing real is
# switched off, on or created. Exit 0 = PASS.
# Covers: an active swapfile is switched off first and ON again after; a failed swapoff stops with the old file
# untouched and still active; a failed mkswapfile / swapon puts the old file back (and on); install time (inactive)
# never calls swapoff/swapon; a leftover from an earlier run and a full disk are refused before anything changes;
# section 8–9 = Stage-1 VER-0010 regressions (lying swapon, findmnt failure, symlinks, sizes, signals, --setup
# --strict keeping resume= on a failed resize, stale grub.cfg regenerated, no hidden stderr).
# shellcheck disable=SC2015  # `check && ok … || bad …`: ok() always returns 0
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HIB="${HIB:-$HERE/../bin/nyxus-hibernate}"
T="$(mktemp -d "${TMPDIR:-/tmp}/hibswap.XXXXXX")" || exit 2
trap 'rm -rf "$T"' EXIT
PASS=0; FAILN=0
ok()  { echo "ok    $*"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $*"; FAILN=$((FAILN+1)); }
mkdir -p "$T/bin" "$T/swap"
F="$T/swap/swapfile"; SW="$T/swaps"; LOG="$T/calls"

# stand-ins: every call is logged; a flag file in $T makes one of them fail
cat > "$T/bin/findmnt" <<EOF
#!/bin/bash
[[ -e "$T/findmnt-fails" ]] && { echo "findmnt: can't read /proc/self/mountinfo" >&2; exit 1; }
[[ "\$*" == *UUID* ]] && { echo d59-uuid; exit 0; }
echo "\${FAKE_FSTYPE:-btrfs}"
EOF
cat > "$T/bin/swapoff" <<EOF
#!/bin/bash
echo "swapoff \$*" >> "$LOG"
[[ -e "$T/swapoff-fails" ]] && { echo "swapoff: \$1: Cannot allocate memory" >&2; exit 1; }
[[ -e "$T/swapoff-lies" ]] && exit 0
grep -v "^\$1 " "$SW" > "$SW.n"; mv "$SW.n" "$SW"
EOF
cat > "$T/bin/swapon" <<EOF
#!/bin/bash
echo "swapon \$*" >> "$LOG"
if [[ -e "$T/swapon-fails-once" ]]; then rm -f "$T/swapon-fails-once"; echo "swapon: \$1: read swap header failed" >&2; exit 1; fi
if [[ -e "$T/swapon-lies-once" ]]; then rm -f "$T/swapon-lies-once"; exit 0; fi
[[ -e "$T/swapon-signals" ]] && { kill -INT "\$PPID"; kill -TERM "\$PPID"; }
printf '%s file 1024 0 -2\n' "\$1" >> "$SW"
EOF
cat > "$T/bin/btrfs" <<EOF
#!/bin/bash
echo "btrfs \$*" >> "$LOG"
if [[ "\$1 \$2 \$3" == "inspect-internal map-swapfile -r" ]]; then
  [[ -e "$T/map-fails" ]] && { echo "12"; echo "ERROR: map-swapfile: Operation not permitted" >&2; exit 1; }
  echo 4596992; exit 0
fi
[[ "\$1 \$2" == "filesystem mkswapfile" ]] || exit 2
[[ -e "$T/mkswapfile-fails" ]] && { echo "ERROR: no space left" >&2; : > "\$5"; exit 1; }
sz=\${4%m}; head -c \$(( sz * 1048576 )) /dev/zero > "\$5"; echo NEWSWAP >> "\$5"
EOF
cat > "$T/bin/filefrag" <<EOF
#!/bin/bash
echo "filefrag \$*" >> "$LOG"
[[ -e "$T/filefrag-fails" ]] && { echo "filefrag: \$2: FIBMAP: Operation not permitted" >&2; exit 1; }
printf 'Filesystem type is: ef53\nFile size of %s is 1048576 (256 blocks of 4096 bytes)\n ext:     logical_offset:        physical_offset: length:   expected: flags:\n   0:        0..     255:      34816..     35071:    256:             last,eof\n' "\$2"
EOF
cat > "$T/bin/mkswap" <<EOF
#!/bin/bash
echo "mkswap \$*" >> "$LOG"
EOF
chmod 755 "$T"/bin/*

# setup [active]: a fresh 1 MiB "old" swapfile holding the word OLDSWAP; listed in the scratch /proc/swaps if active
setup() {
  rm -f "$F" "$F".nyxus-resize-old "$LOG" "$T"/*-fails "$T"/*-fails-once "$T/map-fails" "$T"/swapoff-lies "$T"/swapon-lies-once "$T"/swapon-signals
  { head -c 1048576 /dev/zero; echo OLDSWAP; } > "$F"; chmod 600 "$F"
  printf 'Filename\tType\tSize\tUsed\tPriority\n/dev/zram0 partition 11964924 0 100\n' > "$SW"
  [[ "${1:-}" == active ]] && printf '%s file 1024 0 -2\n' "$F" >> "$SW"
  : > "$LOG"; INO=$(stat -c %i "$F")
}
# resize BYTES: run the real function; prints its exit code; its own output goes to $T/out
resize() {
  ( export PATH="$T/bin:$PATH" NYXUS_PROC_SWAPS="$SW" NYXUS_HIBERNATE_LIB=1
    # shellcheck source=/dev/null
    . "$HIB"; swapfile_resize "$F" "$1" ) > "$T/out" 2>&1
  echo $?
}
active() { grep -q "^$F " "$SW"; }
is_old() { [[ -f "$F" && "$(stat -c %i "$F")" == "$INO" ]] && grep -q OLDSWAP "$F"; }
calls() { tr '\n' ';' < "$LOG"; }
MIB2=$(( 2 * 1048576 ))

# ── 1. a running system: off, new file, on again, old one gone ─────────────────────────────────────
setup active; rc=$(resize "$MIB2")
[[ $rc == 0 ]] && ok "active swapfile resized: rc 0" || bad "rc=$rc: $(cat "$T/out")"
[[ "$(calls)" == "swapoff $F;btrfs filesystem mkswapfile --size 2m $F;swapon $F;" ]] && ok "order: swapoff, btrfs mkswapfile, swapon" || bad "calls: $(calls)"
grep -q NEWSWAP "$F" && [[ "$(stat -c %a "$F")" == 600 ]] && ok "new file in place, mode 0600" || bad "new file wrong"
active && ok "disk swap is ON again afterwards (it used to stay off until reboot)" || bad "swap left off"
[[ ! -e "$F.nyxus-resize-old" ]] && ok "old file removed only after the new one is on" || bad "old file left"

# ── 2. swapoff fails: stop, old file untouched and still in use ────────────────────────────────────
setup active; touch "$T/swapoff-fails"; rc=$(resize "$MIB2")
[[ $rc == 1 ]] && grep -q 'swapoff .* failed — the swapfile is still in use and was NOT touched' "$T/out" && ok "swapoff failure: rc 1, says so" || bad "swapoff fail rc=$rc: $(cat "$T/out")"
is_old && active && [[ ! -e "$F.nyxus-resize-old" ]] && ok "swapoff failure: same file (inode), same content, still active" || bad "swapoff failure touched the file"
grep -q 'Cannot allocate memory' "$T/out" && ok "swapoff's own error is shown (no 2>/dev/null)" || bad "swapoff stderr hidden"
[[ "$(calls)" == "swapoff $F;" ]] && ok "swapoff failure: nothing else ran" || bad "calls after swapoff failure: $(calls)"
setup active; touch "$T/swapoff-lies"; rc=$(resize "$MIB2")
[[ $rc == 1 ]] && is_old && ok "swapoff says 0 but the file is still listed: refused, untouched" || bad "lying swapoff rc=$rc"

# ── 3. mkswapfile fails: the old file comes back, and back on ──────────────────────────────────────
setup active; touch "$T/mkswapfile-fails"; rc=$(resize "$MIB2")
[[ $rc == 1 ]] && is_old && active && [[ ! -e "$F.nyxus-resize-old" ]] \
  && ok "mkswapfile failure: old file back (same inode + content) and swap on again" || bad "mkswapfile failure rc=$rc: $(cat "$T/out")"

# ── 4. swapon of the new file fails: new one out, old one back and on ──────────────────────────────
setup active; touch "$T/swapon-fails-once"; rc=$(resize "$MIB2")
[[ $rc == 1 ]] && is_old && active && [[ ! -e "$F.nyxus-resize-old" ]] \
  && ok "swapon failure: the new file is taken out, the old one is back and on" || bad "swapon failure rc=$rc: $(cat "$T/out"); calls $(calls)"

# ── 5. install time (not active): no swapoff/swapon at all ─────────────────────────────────────────
setup; rc=$(resize "$MIB2")
[[ $rc == 0 && "$(calls)" == "btrfs filesystem mkswapfile --size 2m $F;" ]] && grep -q NEWSWAP "$F" && ! active \
  && ok "inactive swapfile (installer): replaced without swapoff/swapon" || bad "inactive rc=$rc calls $(calls)"

# ── 6. refusals before anything changes ────────────────────────────────────────────────────────────
setup active; : > "$F.nyxus-resize-old"; rc=$(resize "$MIB2")
[[ $rc == 1 && "$(calls)" == "" ]] && is_old && active && grep -q 'an earlier resize did not finish' "$T/out" && ok "a leftover .nyxus-resize-old: refused, nothing ran" || bad "leftover rc=$rc"
setup active; rc=$(resize $(( 1 << 60 )))
[[ $rc == 1 && "$(calls)" == "" ]] && is_old && active && grep -q 'cannot be made beside the old one' "$T/out" && ok "no room for the new file beside the old: refused, nothing ran" || bad "no-room rc=$rc"

# ── 7. not btrfs: dd + mkswap, still off/on around it ─────────────────────────────────────────────
setup active; rc=$(FAKE_FSTYPE=ext4 resize "$MIB2")
[[ $rc == 0 ]] && [[ "$(stat -c %s "$F")" == "$MIB2" && "$(stat -c %a "$F")" == 600 ]] && active \
  && [[ "$(calls)" == "swapoff $F;mkswap $F;swapon $F;" ]] && ok "ext4: dd + mkswap, 0600, swapon again" || bad "ext4 rc=$rc calls $(calls): $(cat "$T/out")"

# ── 8. Stage-1 VER-0010 (cycle 2): B12–B14 ───────────────────────────────────────────────────────
# swapon returns 0 but the kernel does not list the new file: the old one must NOT be removed
setup active; touch "$T/swapon-lies-once"; rc=$(resize "$MIB2")
[[ $rc == 1 ]] && is_old && active && [[ ! -e "$F.nyxus-resize-old" ]] && grep -q 'does not list it' "$T/out" \
  && ok "swapon says 0 but /proc/swaps does not list the new file: old file back and on, never removed" || bad "lying swapon rc=$rc: $(cat "$T/out")"
# findmnt fails: never fall back to dd on what may be btrfs
setup active; touch "$T/findmnt-fails"; rc=$(resize "$MIB2")
[[ $rc == 1 && "$(calls)" == "" ]] && is_old && active && grep -q 'could not tell the filesystem' "$T/out" && grep -q "can't read" "$T/out" \
  && ok "findmnt fails: refused before swapoff, no dd (its error shown)" || bad "findmnt fail rc=$rc calls $(calls)"
# a symlinked swapfile, a dangling leftover, bad sizes
setup active; mv "$F" "$F.real"; ln -s "$F.real" "$F"; rc=$(resize "$MIB2")
[[ $rc == 1 && "$(calls)" == "" && -L "$F" ]] && grep -q 'is a symlink' "$T/out" && ok "symlinked swapfile: refused, nothing ran" || bad "symlink rc=$rc"
rm -f "$F"; mv "$F.real" "$F"
setup active; ln -s "$T/nowhere" "$F.nyxus-resize-old"; rc=$(resize "$MIB2")
[[ $rc == 1 && "$(calls)" == "" ]] && is_old && grep -q 'an earlier resize did not finish' "$T/out" && ok "a DANGLING .nyxus-resize-old symlink: refused" || bad "dangling old rc=$rc"
rm -f "$F.nyxus-resize-old"
allbad=1; for sz in 0 1000 "" abc -5; do setup active; rc=$(resize "$sz"); [[ $rc == 1 && "$(calls)" == "" ]] && is_old || { allbad=0; bad "size '$sz' rc=$rc"; }; done
(( allbad )) && ok "size 0 / under 1 MiB / empty / not a number: refused, nothing ran"
# INT + TERM arriving while swap is off and the file is half replaced: held until consistent, the caller's trap back
setup active; touch "$T/swapon-signals"
rc=$( ( export PATH="$T/bin:$PATH" NYXUS_PROC_SWAPS="$SW" NYXUS_HIBERNATE_LIB=1
        # shellcheck source=/dev/null
        . "$HIB"; trap 'echo CALLER-TRAP >> "$T/trap"' INT; rm -f "$T/trap"
        swapfile_resize "$F" "$MIB2"; r=$?; trap -p INT > "$T/trap.after"; echo "r=$r" ) 2>&1 | tail -1 )
[[ "$rc" == r=0 ]] && grep -q NEWSWAP "$F" && active && [[ ! -e "$F.nyxus-resize-old" ]] && ok "INT+TERM during the resize: held, it finishes consistently (new file on)" || bad "signals: $rc"
grep -q CALLER-TRAP "$T/trap.after" && ok "…and the caller's own INT trap is restored afterwards" || bad "caller trap lost: $(cat "$T/trap.after")"
# (VER-0024 #9) checked INSIDE a shell that sourced the hibernate and ran a resize that needed the put-back
setup active; touch "$T/mkswapfile-fails"
pb=$( ( export PATH="$T/bin:$PATH" NYXUS_PROC_SWAPS="$SW" NYXUS_HIBERNATE_LIB=1
        # shellcheck source=/dev/null
        . "$HIB"; swapfile_resize "$F" "$MIB2" > "$T/out" 2>&1; echo "rc=$?"
        declare -F put_back >/dev/null && echo LEAKED; declare -F _resize_put_back >/dev/null && echo TOPLEVEL ) | tr '\n' ' ' )
[[ "$pb" == "rc=1 TOPLEVEL " ]] && is_old && active && grep -q 'the old swapfile is back at' "$T/out" \
  && ok "a failed mkswapfile goes through the top-level _resize_put_back (old file back and on); no put_back() leaks into the caller" || bad "put-back: '$pb' $(cat "$T/out")"

# ── 9. do_setup (B15, B16): a failed resize keeps resume=, a stale grub.cfg is regenerated ─────────
# setup_run: --setup --strict over scratch files; the resize / grub-mkconfig / offset / meminfo are stand-in functions
SD="$T/setup"
setup_files() {
  rm -rf "$SD"; mkdir -p "$SD/mkinit.d"
  printf 'GRUB_TIMEOUT=5\nGRUB_CMDLINE_LINUX_DEFAULT="quiet resume=UUID=d59-uuid resume_offset=4596992"\n' > "$SD/grub"
  printf 'linux /vmlinuz root=x quiet resume=UUID=d59-uuid resume_offset=4596992\n' > "$SD/grub.cfg"
  printf 'HOOKS=(base udev autodetect resume filesystems)\n' > "$SD/mkinitcpio.conf"
  printf '%s none swap defaults 0 0\n' "$F" > "$SD/fstab"
  setup active
}
setup_run() {  # resize-result(0|1) offset-after
  ( export PATH="$T/bin:$PATH" NYXUS_PROC_SWAPS="$SW" NYXUS_HIBERNATE_LIB=1 NYXUS_GRUB_DEFAULT="$SD/grub" NYXUS_GRUB_CFG="$SD/grub.cfg" \
      NYXUS_MKINITCPIO_CONF="$SD/mkinitcpio.conf" NYXUS_MKINITCPIO_DIR="$SD/mkinit.d" NYXUS_FSTAB="$SD/fstab" \
      NYXUS_HIB_STATE="$SD/hibernate.state" NYXUS_HIB_SCRATCH_STEPS=1 NYXUS_SWAP_MARGIN_GIB=0 NYXUS_FREE_FLOOR_GIB=0
    # shellcheck source=/dev/null
    . "$HIB"
    swapfile_resize() { echo "resize $*" >> "$LOG"; return "$RZ"; }
    swapfile_offset() { echo "$OFF"; }
    grub-mkconfig() { echo "grub-mkconfig $*" >> "$LOG"; sed -E "s/resume_offset=[0-9]+/resume_offset=$OFF/" "$SD/grub.cfg" > "$SD/grub.cfg.n" && mv "$SD/grub.cfg.n" "$SD/grub.cfg"; }
    hib_plan() { echo "$(( 2 * 1048576 )) grow test-sizing"; }
    RZ="$1" OFF="$2" do_setup --strict ) > "$T/out" 2>&1
  echo $?
}
setup_files; g0=$(sha256sum < "$SD/grub"); c0=$(sha256sum < "$SD/grub.cfg")
rc=$(setup_run 1 4596992)
[[ $rc == 1 ]] && ok "B15: --setup --strict with a FAILED resize exits 1 (it exited 0)" || bad "B15 rc=$rc: $(cat "$T/out")"
[[ "$(sha256sum < "$SD/grub")" == "$g0" && "$(sha256sum < "$SD/grub.cfg")" == "$c0" ]] && ! grep -q grub-mkconfig "$LOG" \
  && ok "B15: /etc/default/grub and grub.cfg untouched — resume= / resume_offset= kept (it stripped them)" || bad "B15: grub changed: $(grep CMDLINE "$SD/grub")"
grep -q '^available=no' "$SD/hibernate.state" && grep -q 'could not be resized' "$SD/hibernate.state" && ok "B15: the failure is recorded in hibernate.state" || bad "B15 state: $(cat "$SD/hibernate.state")"
setup_files; rc=$(setup_run 0 7777777)
[[ $rc == 0 ]] && grep -q 'resume_offset=7777777' "$SD/grub" && grep -q 'resume_offset=7777777' "$SD/grub.cfg" && grep -q '^available=yes' "$SD/hibernate.state" \
  && ok "a successful resize: new offset in grub and grub.cfg (regenerated), available=yes" || bad "resize ok rc=$rc: $(cat "$T/out")"
setup_files; sed -i 's/resume_offset=4596992/resume_offset=1111/' "$SD/grub.cfg"; rc=$(setup_run 0 4596992)
[[ $rc == 0 ]] && grep -q 'grub-mkconfig -o' "$LOG" && grep -q 'resume_offset=4596992' "$SD/grub.cfg" && grep -q 'will be regenerated' "$T/out" \
  && ok "B16: /etc/default/grub already right but grub.cfg stale → grub-mkconfig runs" || bad "B16 rc=$rc: $(cat "$T/out"); $(calls)"
setup_files; rc=$(setup_run 0 4596992)
[[ $rc == 0 ]] && ! grep -q 'grub-mkconfig' "$LOG" && ok "B16: both already right → no grub-mkconfig (idempotent)" || bad "needless grub-mkconfig: $(calls)"
# (VER-0024 #9) every pattern on its own: an OR would pass with one of them gone
b17=1
grep -qF 'if grub-mkconfig -o "$GRUB_CFG"; then' "$HIB" || { b17=0; bad "B17: the grub-mkconfig call is not the expected unhidden form"; }
grep -qF 'mkinitcpio -P >/dev/null && say' "$HIB" || { b17=0; bad "B17: the mkinitcpio -P call is not the expected form (stdout only)"; }
hid=$(grep -nE '(grub-mkconfig|mkinitcpio -P|map-swapfile|filefrag|findmnt)[^|]*2>' "$HIB") && { b17=0; bad "B17/#5: stderr still hidden: $hid"; }
(( b17 )) && ok "B17 + VER-0024 #5: grub-mkconfig / mkinitcpio -P / map-swapfile / filefrag / findmnt stderr never hidden"

# ── 11. Stage-1 VER-0024 (cycle 3) regressions ─────────────────────────────────────────────────────
# #6 swapfile_offset fails CLOSED: no filefrag guess on what may be btrfs, no partial number, status 1
so() {  # prints "<offset> rc=N" ; the stand-ins' stderr goes to $T/out
  ( export PATH="$T/bin:$PATH" NYXUS_HIBERNATE_LIB=1
    # shellcheck source=/dev/null
    . "$HIB"; swapfile_offset "$F"; echo "rc=$?" ) 2> "$T/out" | tr '\n' ' '
}
setup; r=$(so); [[ "$r" == "4596992 rc=0 " ]] && ok "#6: btrfs → map-swapfile -r offset" || bad "#6 btrfs: '$r'"
setup; touch "$T/findmnt-fails"; r=$(so)
[[ "$r" == "rc=1 " ]] && ! grep -q filefrag "$LOG" && grep -q "can't read" "$T/out" \
  && ok "#6: findmnt fails → no offset, status 1, filefrag never run on what may be btrfs (findmnt's error shown)" || bad "#6 findmnt: '$r' $(calls)"
setup; touch "$T/map-fails"; r=$(so)
[[ "$r" == "rc=1 " ]] && grep -q 'Operation not permitted' "$T/out" && ok "#6: map-swapfile fails → status 1, its partial output is not an offset" || bad "#6 map fails: '$r'"
setup; r=$(FAKE_FSTYPE=ext4 so); [[ "$r" == "34816 rc=0 " ]] && ok "#6: ext4 → filefrag's first physical extent in pages" || bad "#6 ext4: '$r'"
setup; touch "$T/filefrag-fails"; r=$(FAKE_FSTYPE=ext4 so)
[[ "$r" == "rc=1 " ]] && grep -q FIBMAP "$T/out" && ok "#6: filefrag fails → status 1 (its error shown)" || bad "#6 filefrag fails: '$r'"
# #8 sizes: base 10 (a leading 0 is not octal), whole MiB only (never cut down)
setup active; rc=$(resize "0$MIB2")
[[ $rc == 0 ]] && grep -q NEWSWAP "$F" && grep -q "mkswapfile --size 2m" "$LOG" && ok "#8: a leading 0 is base 10 (0${MIB2} bytes = 2 MiB)" || bad "#8 leading 0 rc=$rc: $(cat "$T/out") $(calls)"
for b in $(( MIB2 + 4096 )) $(( MIB2 - 1 )) 1048577; do
  setup active; rc=$(resize "$b")
  [[ $rc == 1 && "$(calls)" == "" ]] && is_old && active && grep -q 'not a whole number of MiB' "$T/out" || { bad "#8 size $b rc=$rc: $(cat "$T/out") $(calls)"; continue; }
done; ok "#8: a size that is not a whole number of MiB is refused before anything runs (it was cut down)"
# #7 grub.cfg: whole tokens (459699 is not 4596992), and no other resume= / resume_offset= may be left in it
setup_files; sed -i 's/resume_offset=4596992/resume_offset=459699/' "$SD/grub"; rc=$(setup_run 0 459699)
[[ $rc == 0 ]] && grep -q 'grub-mkconfig -o' "$LOG" && grep -q 'resume_offset=459699$' "$SD/grub.cfg" \
  && ok "#7: grub.cfg with resume_offset=4596992 does not carry resume_offset=459699 → regenerated" || bad "#7 prefix rc=$rc: $(cat "$T/out"); $(calls)"
for extra in 'resume_offset=1234' 'resume=/dev/sda2' 'resume=UUID=old-uuid'; do
  setup_files; printf 'linux /vmlinuz-fallback root=x %s\n' "$extra" >> "$SD/grub.cfg"; rc=$(setup_run 0 4596992)
  [[ $rc == 0 ]] && grep -q 'grub-mkconfig -o' "$LOG" && grep -q 'will be regenerated' "$T/out" || { bad "#7 leftover '$extra' rc=$rc: $(calls)"; continue; }
  ok "#7: a leftover ${extra} in grub.cfg (e.g. after a switch to a partition) → regenerated"
done

# ── 10. the shipped copy on the ISO is the same file ────────────────────────────────────────────────
cmp -s "$HERE/../bin/nyxus-hibernate" "$HERE/../iso-builder/profile/airootfs/usr/local/bin/nyxus-hibernate" && ok "ISO nyxus-hibernate = bin/nyxus-hibernate" || bad "ISO copy differs"
bash "$HIB" --selftest > "$T/st" 2>&1 && grep -q 'swap_active: a path with a space' "$T/st" && ok "--selftest green, swap_active covered" || bad "selftest: $(grep BAD "$T/st")"

echo "---- $PASS passed, $FAILN failed"
[[ $FAILN -eq 0 ]]
