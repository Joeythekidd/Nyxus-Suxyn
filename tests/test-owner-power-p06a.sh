#!/usr/bin/env bash
# test-owner-power-p06a.sh — scripts/owner-power-p06a-1218.sh in a fake root (NYXUS_OS_ROOT), never the real system.
# Stand-ins: findmnt (btrfs), btrfs inspect-internal map-swapfile -r (reads the fake current offset), lsattr, and the
# `nyxus-hibernate --setup --strict` it runs (NYXUS_P06A_SETUP), which here replaces the fake swapfile, moves the
# offset and rewrites /etc/default/grub, grub.cfg and hibernate.state the way the real one does — or fails at a
# chosen point. The script runs from a COPY of the repo payload whose OLD pin is re-pointed at this test's fixture
# (the real pin is the Alienware's 09-02 binary, which is not in git); every other pin is the real one.
# Exit 0 = PASS.
# shellcheck disable=SC2015  # `check && ok … || bad …`: ok() always returns 0
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/p06a.XXXXXX")" || exit 2
trap 'rm -rf "$T"' EXIT
PASS=0; FAILN=0
ok()  { echo "ok    $*"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $*"; FAILN=$((FAILN+1)); }

PAYLOAD=(bin/nyxus-hibernate bin/nyxus-resume-check iso-builder/profile/airootfs/etc/systemd/logind.conf.d/30-nyxus-lock-before-sleep.conf)
SR="$T/repo"; for f in scripts/owner-power-p06a-1218.sh "${PAYLOAD[@]}"; do mkdir -p "$SR/$(dirname "$f")"; cp -a "$REPO/$f" "$SR/$f"; done
S="$SR/scripts/owner-power-p06a-1218.sh"
REAL_OLD=$(grep -oE '\|/usr/local/bin/nyxus-hibernate\|0755\|[0-9a-f]{64}\|[0-9a-f]{64}' "$REPO/scripts/owner-power-p06a-1218.sh" | awk -F'|' '{ print $5 }')
printf '#!/bin/bash\n# the 09-02 nyxus-hibernate stand-in\n' > "$T/old-hib"
OLD_FX=$(sha256sum < "$T/old-hib" | cut -d' ' -f1)
sed -i "s/$REAL_OLD/$OLD_FX/" "$S"
sha() { sha256sum "$1" | cut -d' ' -f1; }

mkdir -p "$T/bin"
cat > "$T/bin/findmnt" <<'EOF'
#!/bin/bash
echo btrfs
EOF
cat > "$T/bin/btrfs" <<'EOF'
#!/bin/bash
[[ "$1 $2 $3" == "inspect-internal map-swapfile -r" ]] || exit 2
cat "$NYXUS_OS_ROOT/../offset"
EOF
cat > "$T/bin/lsattr" <<'EOF'
#!/bin/bash
if [[ -e "$NYXUS_OS_ROOT/../nocow-missing" ]]; then echo "---------------------- $1"; else echo "---------------C------ $1"; fi
EOF
# the --setup stand-in: X = $R/.. holds the control files
cat > "$T/bin/setup" <<'EOF'
#!/bin/bash
R="$NYXUS_OS_ROOT"; X="$R/.."
echo "setup $*" >> "$X/tool.log"
[[ -e "$X/setup-sleep" ]] && sleep 1
[[ -e "$X/setup-fails-early" ]] && { echo "nyxus-hibernate: WARN swapoff /swap/swapfile failed — not touched" >&2; exit 1; }
need_kb=$(cat "$X/need-kb")
echo NEWSWAP > "$R/swap/swapfile"; echo 9999999 > "$X/offset"
sed -i "s#^/swap/swapfile .*#/swap/swapfile file ${need_kb} 0 -2#" "$R/proc/swaps"
[[ -e "$X/setup-fails-late" ]] && { echo "nyxus-hibernate: WARN grub-mkconfig failed" >&2; exit 1; }
sed -i 's/resume_offset=[0-9]*/resume_offset=9999999/' "$R/etc/default/grub"
[[ -e "$X/cfg-stale" ]] || sed -i 's/resume_offset=[0-9]*/resume_offset=9999999/' "$R/boot/grub/grub.cfg"
[[ -e "$X/sys-symlink" ]] && { mv "$R/sys/power/resume_offset" "$X/sysoff.moved"; echo victim > "$X/victim"; ln -s "$X/victim" "$R/sys/power/resume_offset"; }
if [[ -e "$X/no-state" ]]; then mv "$R/var/lib/nyxus/hibernate.state" "$X/hstate.moved"
else printf 'available=yes\nreason=\nswap_kind=file\n' > "$R/var/lib/nyxus/hibernate.state"; fi
# like a real tool under set -e: a write error on its own stdout is fatal
[[ -e "$X/setup-sleep" ]] && { echo "nyxus-hibernate: setup done" || exit 7; }
exit 0
EOF
chmod 755 "$T"/bin/*
export NYXUS_P06A_SETUP="$T/bin/setup" NYXUS_BTRFS="$T/bin/btrfs" NYXUS_LSATTR="$T/bin/lsattr" NYXUS_FINDMNT="$T/bin/findmnt"
# sizing for a tiny fake machine: 1 GiB RAM, no margin, no free floor -> the swapfile must grow to 1 GiB
export NYXUS_SWAP_MARGIN_GIB=0 NYXUS_FREE_FLOOR_GIB=0

seed() {
  X="$T/x-$1"; R="$X/root"; rm -rf "$X"
  mkdir -p "$R"/{etc/default,etc/systemd/logind.conf.d,boot/grub,var/lib/nyxus,usr/local/bin,proc,sys/power,swap}
  echo '/swap/swapfile none swap defaults 0 0' > "$R/etc/fstab"
  echo OLDSWAP > "$R/swap/swapfile"; echo 4596992 > "$X/offset"; echo 4596992 > "$R/sys/power/resume_offset"
  printf 'Filename Type Size Used Priority\n/dev/zram0 partition 11964924 0 100\n/swap/swapfile file 17825788 195252 -1\n' > "$R/proc/swaps"
  printf 'MemTotal:        1048576 kB\nMemAvailable:   13311768 kB\n' > "$R/proc/meminfo"
  echo 'BOOT_IMAGE=/@/boot/vmlinuz-linux root=UUID=x resume=UUID=d59 resume_offset=4596992 quiet' > "$R/proc/cmdline"
  printf 'GRUB_TIMEOUT=5\nGRUB_CMDLINE_LINUX_DEFAULT="quiet splash resume=UUID=d59 resume_offset=4596992"\n' > "$R/etc/default/grub"
  printf "menuentry 'Nyxus' {\n\tlinux /vmlinuz-linux root=UUID=x quiet splash resume=UUID=d59 resume_offset=4596992\n}\n" > "$R/boot/grub/grub.cfg"
  printf 'available=yes\nreason=\nswap_kind=file\nswap_bytes=18253611008\n' > "$R/var/lib/nyxus/hibernate.state"
  printf '[Login]\nHandleLidSwitch=suspend\n' > "$R/etc/systemd/logind.conf.d/10-nyxus-lid.conf"
  cp "$T/old-hib" "$R/usr/local/bin/nyxus-hibernate"; chmod 755 "$R/usr/local/bin/nyxus-hibernate"
  echo $(( 1048576 )) > "$X/need-kb"
}
ST() { printf '%s' "$R/var/lib/nyxus/owner-steps/p06a-1218"; }
fp() { (cd "$R" && find . -path ./var/lib/nyxus/owner-steps -prune -o -type f -printf '%m %p\n' | sort | while read -r m p; do printf '%s %s %s\n' "$m" "$(sha256sum "$p" | cut -d' ' -f1)" "$p"; done); }
run() { NYXUS_OS_ROOT="$R" bash "$S" "$@" > "$T/out" 2>&1; echo $?; }
show() { sed 's/^/      | /' "$T/out"; }
NEWHIB=$(sha "$SR/bin/nyxus-hibernate"); NEWRC=$(sha "$SR/bin/nyxus-resume-check")
LD=etc/systemd/logind.conf.d/30-nyxus-lock-before-sleep.conf

# ── 1. dry run: plan, read-only ────────────────────────────────────────────────────────────────────
seed a; before=$(fp)
rc=$(run --dry-run)
[[ $rc == 0 ]] && grep -q 'dry run OK: --apply would install 3 file' "$T/out" && ok "dry run OK: 3 files + sizing planned" || { bad "dry run rc=$rc"; show; }
grep -q 'size: sizing the swapfile to 1 GiB' "$T/out" && grep -q '→ 1024m with btrfs filesystem mkswapfile' "$T/out" && ok "dry run: sizing comes from nyxus-hibernate's own hib_plan" || { bad "no sizing line"; show; }
grep -q "swapoff can take back /swap/swapfile's 190 MiB" "$T/out" && ok "dry run: memory check for swapoff shown" || bad "no memory line"
grep -q 'resume_offset now: /etc/default/grub=4596992  /proc/cmdline=4596992  /sys/power/resume_offset=4596992' "$T/out" && ok "dry run: the three resume_offsets shown" || bad "offset line missing"
[[ "$(fp)" == "$before" && ! -e "$R/var/lib/nyxus/owner-steps" ]] && ok "dry run wrote nothing" || bad "dry run changed the fake root"

# ── 2. apply ───────────────────────────────────────────────────────────────────────────────────────
rc=$(run --apply)
[[ $rc == 0 ]] && ok "apply: rc 0" || { bad "apply rc=$rc"; show; }
[[ "$(sha "$R/usr/local/bin/nyxus-hibernate")" == "$NEWHIB" && "$(sha "$R/usr/local/bin/nyxus-resume-check")" == "$NEWRC" ]] \
  && cmp -s "$R/$LD" "$SR/iso-builder/profile/airootfs/$LD" && ok "apply: the 3 files are the pinned sources" || bad "apply: files wrong"
[[ "$(stat -c %a "$R/$LD")" == 644 && "$(stat -c %a "$R/usr/local/bin/nyxus-resume-check")" == 755 ]] && ok "apply: modes 644 / 755" || bad "modes"
grep -q 'setup' "$X/tool.log" && ok "apply: ran nyxus-hibernate --setup --strict (the new one)" || bad "setup not run"
[[ "$(cat "$R/sys/power/resume_offset")" == 9999999 ]] && ok "apply: running kernel's /sys/power/resume_offset = the new offset (HybridSleep-safe before the reboot)" || bad "sysfs offset $(cat "$R/sys/power/resume_offset")"
grep -q 'Do NOT hibernate on purpose until you have RESTARTED' "$T/out" && grep -q 'nyxus-hibernate --check' "$T/out" && ok "apply: the do-not-hibernate-until-restart warning is printed" || bad "no warning"
grep -q 'resume_offset=4596992' "$(ST)/backup/etc/default/grub" && grep -q 'resume_offset=4596992' "$(ST)/backup/boot/grub/grub.cfg" && [[ -f "$(ST)/backup/usr/local/bin/nyxus-hibernate" ]] \
  && ok "apply: backups hold the old grub, grub.cfg and nyxus-hibernate" || bad "backups incomplete"
! grep -rqi 'logind' "$X/tool.log" && ! grep -qE 'systemctl (restart|reload)' "$S" && ok "never restarts or reloads systemd-logind" || bad "logind touched"

# ── 3. again: refused ──────────────────────────────────────────────────────────────────────────────
after=$(fp); rc=$(run --apply)
[[ $rc == 3 && "$(fp)" == "$after" ]] && ok "second apply refused (3), nothing changed" || bad "second apply rc=$rc"

# ── 4. undo refuses after an edit; then undo ───────────────────────────────────────────────────────
echo '# edit' >> "$R/$LD"; mid=$(fp); rc=$(run --undo)
[[ $rc == 3 && "$(fp)" == "$mid" ]] && grep -q "$LD changed after --apply" "$T/out" && ok "undo refuses (3) after a later edit; nothing changed" || { bad "undo-after-edit rc=$rc"; show; }
cp "$SR/iso-builder/profile/airootfs/$LD" "$R/$LD"
rc=$(run --undo)
[[ $rc == 0 ]] && ok "undo: rc 0" || { bad "undo rc=$rc"; show; }
[[ "$(sha "$R/usr/local/bin/nyxus-hibernate")" == "$OLD_FX" && ! -e "$R/usr/local/bin/nyxus-resume-check" && ! -e "$R/$LD" ]] \
  && ok "undo: old nyxus-hibernate back, the 2 new files out of place" || bad "undo: files"
arch=$(compgen -G "$(ST).undone-*" | head -1)
[[ -n "$arch" && -f "$arch/removed-by-undo/usr/local/bin/nyxus-resume-check" && -f "$arch/removed-by-undo/$LD" && -f "$arch/removed-by-undo/usr/local/bin/nyxus-hibernate" ]] \
  && ok "undo: what it took away is kept in removed-by-undo; state archived" || bad "undo: archive"
grep -q 'resume_offset=9999999' "$R/etc/default/grub" && grep -q 'resume_offset=9999999' "$R/boot/grub/grub.cfg" \
  && ok "undo: grub keeps the offset of the swapfile on disk (the old one would point at the wrong place)" || bad "undo restored a stale offset"
grep -q 'they agree: map-swapfile -r = 9999999' "$T/out" && ok "undo: checks that swapfile, grub and grub.cfg agree" || { bad "undo agreement line"; show; }

# ── 5. --setup fails BEFORE touching the swapfile: everything put back exactly (4) ────────────────
seed b; orig=$(fp); touch "$X/setup-fails-early"
rc=$(run --apply)
[[ $rc == 4 ]] && grep -q 'the swapfile was not replaced and every file is as before' "$T/out" && ok "setup fails early: exit 4" || { bad "early fail rc=$rc"; show; }
[[ "$(fp)" == "$orig" ]] && ok "setup fails early: every file byte-identical (new files moved aside, old binary back)" || { bad "early fail left changes"; diff <(echo "$orig") <(fp) | sed 's/^/      /'; }
grep -q 'swapoff /swap/swapfile failed' "$T/out" && ok "setup's own error is shown" || bad "setup stderr hidden"
compgen -G "$(ST).failed-*" >/dev/null && [[ ! -e "$(ST)" ]] && ok "setup fails early: state archived, apply can run again" || bad "state not archived"

# ── 6. --setup fails AFTER replacing the swapfile: grub NOT put back, kernel offset fixed, exit 5 ────
seed c; touch "$X/setup-fails-late"
rc=$(run --apply)
[[ $rc == 5 ]] && grep -q 'the swapfile WAS replaced' "$T/out" && grep -q 'DO NOT HIBERNATE' "$T/out" && ok "setup fails late: exit 5, says the swapfile was replaced and not to hibernate" || { bad "late fail rc=$rc"; show; }
[[ "$(cat "$R/sys/power/resume_offset")" == 9999999 ]] && ok "setup fails late: running kernel already points at the new swapfile" || bad "sysfs not updated after late fail"
grep -q "sudo /usr/local/bin/nyxus-hibernate --setup --strict" "$T/out" && ok "setup fails late: names the exact command to finish" || bad "no hand step named"
[[ -d "$(ST)/backup" ]] && grep -q 'resume_offset=4596992' "$(ST)/backup/etc/default/grub" && ok "setup fails late: backups kept for a hand merge (old grub not copied back over the new swapfile)" || bad "late fail: backups"

# ── 7. grub.cfg not regenerated: a check fails after the swapfile changed → exit 5 ────────────────
seed d; touch "$X/cfg-stale"
rc=$(run --apply)
[[ $rc == 5 ]] && grep -q 'grub.cfg does not carry resume_offset=9999999' "$T/out" && ok "stale grub.cfg caught: exit 5" || { bad "cfg-stale rc=$rc"; show; }
seed d2; touch "$X/nocow-missing"; rc=$(run --apply)
[[ $rc == 5 ]] && grep -q 'is not NOCOW' "$T/out" && ok "a swapfile without NOCOW is caught" || { bad "nocow rc=$rc"; show; }

# ── 8. refusals that change nothing ───────────────────────────────────────────────────────────────
seed e; sed -i 's/^MemAvailable:.*/MemAvailable:    1048576 kB/' "$R/proc/meminfo"; orig=$(fp)
rc=$(run --apply); [[ $rc == 3 && "$(fp)" == "$orig" ]] && grep -q 'close some apps first' "$T/out" && ok "too little memory for swapoff: refused, nothing changed" || { bad "low mem rc=$rc"; show; }
seed f; printf '[Login]\nInhibitDelayMaxSec=30\n' > "$R/etc/systemd/logind.conf.d/50-mine.conf"; orig=$(fp)
rc=$(run --apply); [[ $rc == 3 && "$(fp)" == "$orig" ]] && grep -q '50-mine.conf already sets InhibitDelayMaxSec' "$T/out" && ok "another InhibitDelayMaxSec: refused" || { bad "other wait rc=$rc"; show; }
seed g; echo '# hotfix' >> "$R/usr/local/bin/nyxus-hibernate"; orig=$(fp)
rc=$(run --apply); [[ $rc == 3 && "$(fp)" == "$orig" ]] && grep -q 'not the version this was built on' "$T/out" && ok "unknown nyxus-hibernate: refused" || { bad "unknown target rc=$rc"; show; }
seed h; orig=$(fp); cp "$SR/bin/nyxus-resume-check" "$T/rc.keep"; echo '# tamper' >> "$SR/bin/nyxus-resume-check"
rc=$(run --apply); [[ $rc == 3 && "$(fp)" == "$orig" ]] && grep -q 'changed after review' "$T/out" && ok "tampered source: refused" || { bad "tamper rc=$rc"; show; }
cp "$T/rc.keep" "$SR/bin/nyxus-resume-check"
seed i
allrej=1; orig=$(fp)
for args in "--apply --dry-run" "--dry-run --apply" "--undo extra"; do
  # shellcheck disable=SC2086  # split on purpose
  rc=$(run $args); [[ $rc == 2 ]] || { allrej=0; bad "'$args' rc=$rc"; }
done; (( allrej )) && [[ "$(fp)" == "$orig" ]] && ok "two arguments (e.g. --apply --dry-run): usage, exit 2, nothing changed"
rc=$(run ""); [[ $rc == 2 && "$(fp)" == "$orig" ]] && grep -q 'empty argument' "$T/out" && ok "B2: an empty \"\" argument: usage, exit 2 (it ran a dry run)" || bad "empty arg rc=$rc"
rc=$(NYXUS_OS_ROOT="$R" NYXUS_BTRFS="" bash "$S" --apply > "$T/out" 2>&1; echo $?)
[[ $rc == 3 && ! -e "$R/var/lib/nyxus/owner-steps" ]] && ok "fake root without every tool override: refused" || bad "override guard rc=$rc"

# ── 10. Stage-1 VER-0010 (cycle 2) regressions ────────────────────────────────────────────────────
# B3 / VER-0024 #4: the real root in any disguise is refused (3) before a single path is derived from it. Run ONLY as
# non-root (VER-0024 #9): the guard comes first, so a regression can never become a real-root --apply.
if [[ "$(id -u)" -ne 0 ]]; then
  seed rr; ln -s / "$T/rootlink"; ln -s "$R" "$T/fakelink"; relroot=$(realpath --relative-to="$T" /); b3=1
  for v in / /// /. /./ /tmp/.. "$T/rootlink" "$T/rootlink/" "$relroot" "$T/no-such-dir" "$T/fakelink"; do
    rc=$(cd "$T" && NYXUS_OS_ROOT="$v" bash "$S" --apply > "$T/out" 2>&1; echo $?)
    [[ $rc == 3 ]] && grep -q 'is not a fake root' "$T/out" || { b3=0; bad "NYXUS_OS_ROOT='$v' rc=$rc: $(cat "$T/out")"; }
  done
  (( b3 )) && ok "#4: NYXUS_OS_ROOT = / /// /. /./ /tmp/.. a link to / (and with /) a relative / a missing dir a link to a fake root: refused (3)"
fi
seed cn; rc=$(NYXUS_OS_ROOT="$R/./etc/.." bash "$S" --apply > "$T/out" 2>&1; echo $?)
[[ $rc == 0 && "$(sha "$R/usr/local/bin/nyxus-hibernate")" == "$NEWHIB" ]] && ok "#4: a fake root given as \$R/./etc/.. is made canonical and works" || { bad "canonical root rc=$rc"; show; }
# #4: on the real root the tool overrides are refused (the real tools are used), even set alone or empty
ov=1
for v in NYXUS_P06A_SETUP NYXUS_BTRFS NYXUS_LSATTR NYXUS_FINDMNT; do
  rc=$(env -u NYXUS_OS_ROOT -u NYXUS_P06A_SETUP -u NYXUS_BTRFS -u NYXUS_LSATTR -u NYXUS_FINDMNT "$v=" bash "$S" --dry-run > "$T/out" 2>&1; echo $?)
  [[ $rc == 3 ]] && grep -q "$v is set: tool overrides are for the test seam" "$T/out" || { ov=0; bad "real root with $v set rc=$rc: $(cat "$T/out")"; }
done
(( ov )) && ok "#4: on the real root a tool override (NYXUS_P06A_SETUP / BTRFS / LSATTR / FINDMNT, even empty) is refused (3)"
seed tr; rc=$(NYXUS_OS_ROOT="$R//" bash "$S" --apply > "$T/out" 2>&1; echo $?)
[[ $rc == 0 && "$(sha "$R/usr/local/bin/nyxus-hibernate")" == "$NEWHIB" ]] && ok "B3: a fake root with trailing slashes works" || bad "trailing slashes rc=$rc"
# B1: INT while --setup runs → the put-back (offset unchanged: 4; swapfile already replaced: 5 + kernel offset set)
cat > "$T/bin/setup-int" <<'EOF'
#!/bin/bash
kill -INT "$PPID"
[[ -e "$NYXUS_OS_ROOT/../int-late" ]] && exec "$(dirname "$0")/setup"
exit 0
EOF
chmod 755 "$T/bin/setup-int"
seed i1; orig=$(fp); rc=$(NYXUS_P06A_SETUP="$T/bin/setup-int" run --apply)
[[ $rc == 4 && "$(fp)" == "$orig" ]] && grep -q 'interrupted' "$T/out" && ok "B1: Ctrl-C during --setup (swapfile unchanged): put back exactly, exit 4" || { bad "INT early rc=$rc"; show; }
seed i2; touch "$X/int-late"; rc=$(NYXUS_P06A_SETUP="$T/bin/setup-int" run --apply)
[[ $rc == 5 && "$(cat "$R/sys/power/resume_offset")" == 9999999 ]] && grep -q 'interrupted' "$T/out" && ok "B1: Ctrl-C after the swapfile was replaced: exit 5, kernel offset set, grub kept" || { bad "INT late rc=$rc"; show; }
# B4/B5: symlinks refused before anything changes
for what in etc/default/grub boot/grub/grub.cfg var/lib/nyxus/hibernate.state swap/swapfile; do
  seed "l-${what//\//-}"; mv "$R/$what" "$T/real-${what//\//-}"; ln -s "$T/real-${what//\//-}" "$R/$what"; orig=$(fp)
  rc=$(run --apply); [[ $rc == 3 && "$(fp)" == "$orig" && ! -e "$R/var/lib/nyxus/owner-steps" ]] && grep -q 'is a symlink' "$T/out" || { bad "symlinked /$what rc=$rc"; show; }
done; ok "B4: a symlinked grub / grub.cfg / hibernate.state / swapfile: refused, nothing changed"
seed l-st; mkdir -p "$R/var/lib/nyxus/owner-steps" "$T/elsewhere"; ln -s "$T/elsewhere" "$(ST)"; rc=$(run --apply)
[[ $rc == 3 && -z "$(ls -A "$T/elsewhere")" ]] && ok "B4: a symlinked state dir: refused, nothing written through it" || bad "state symlink rc=$rc"
# B6/B7: odd inputs never crash with exit 1
seed m1; rm "$R/var/lib/nyxus/hibernate.state"; rc=$(run --dry-run)
[[ $rc == 0 ]] && ok "B6: no hibernate.state yet: dry run OK" || { bad "no hstate dry rc=$rc"; show; }
seed m2; printf 'GRUB_TIMEOUT=5\n' > "$R/etc/default/grub"; rc=$(run --dry-run)
[[ $rc == 0 ]] && grep -q '/etc/default/grub=none' "$T/out" && ok "B6: no GRUB_CMDLINE_LINUX_DEFAULT line: dry run shows 'none', no crash" || { bad "no cmdline dry rc=$rc"; show; }
rc=$(run --apply); [[ $rc == 5 ]] && grep -q '/etc/default/grub has none' "$T/out" && ok "B6: …and --apply ends in the named hand step (5), not a crash (1)" || { bad "no cmdline apply rc=$rc"; show; }
seed m3; touch "$X/no-state"; rc=$(run --apply)
[[ $rc == 5 ]] && grep -q 'available=? (missing)' "$T/out" && ok "B6: --setup leaves no hibernate.state: exit 5 named, no crash" || { bad "no state after setup rc=$rc"; show; }
# B8: the kernel offset file not writable → loud warning, exit 5
seed s1; chmod 444 "$R/sys/power/resume_offset"; rc=$(run --apply); chmod 644 "$R/sys/power/resume_offset"
[[ $rc == 5 ]] && grep -q 'COULD NOT SET /sys/power/resume_offset' "$T/out" && grep -q 'still points at the OLD swapfile' "$T/out" \
  && ok "B8: /sys/power/resume_offset not writable: exit 5 with a loud warning" || { bad "sysoff rc=$rc"; show; }
seed s2; touch "$X/sys-symlink"; rc=$(run --apply)
[[ $rc == 5 && "$(cat "$X/victim")" == victim ]] && grep -q 'COULD NOT SET' "$T/out" && ok "B8: /sys/power/resume_offset turned into a symlink: never written through (exit 5, loud)" || { bad "sys symlink rc=$rc victim=$(cat "$X/victim")"; show; }
# B5: a failed install leaves no temp file behind, and everything is put back (4)
seed t1; orig=$(fp); mkdir -p "$T/badinst"; printf '#!/bin/bash\nfor a; do last=$a; done; echo partial > "$last"; echo "install: write error" >&2; exit 1\n' > "$T/badinst/install"; chmod 755 "$T/badinst/install"
rc=$(PATH="$T/badinst:$PATH" run --apply)
[[ $rc == 4 && "$(fp)" == "$orig" ]] && ! compgen -G "$R/usr/local/bin/.*p06a-1218*" >/dev/null && ok "B5: a failed install: exit 4, every file as before, no temp file left" || { bad "install fail rc=$rc: $(compgen -G "$R/usr/local/bin/.*")"; show; }
# B9: SETUP is one argv word (a path with a space is not split)
mkdir -p "$T/with space"; cp "$T/bin/setup" "$T/with space/setup"
seed sp; rc=$(NYXUS_P06A_SETUP="$T/with space/setup" run --apply); [[ $rc == 0 ]] && ok "B9: a --setup path with a space runs (SETUP is an array)" || { bad "space setup rc=$rc"; show; }
# B10/B11: no hidden pgrep stderr; --undo never sends the owner to the restored OLD nyxus-hibernate
! grep -qE 'pgrep[^|]*2>/dev/null' "$S" && grep -q 'pgrep --quiet -x rsync' "$S" && ok "B10: pgrep --quiet (no 2>/dev/null)" || bad "pgrep still hides stderr"
seed u1; rc=$(run --apply); echo 1234 > "$X/offset"; rc2=$(run --undo)
[[ $rc == 0 && $rc2 == 0 ]] && grep -q 'they do NOT agree' "$T/out" && grep -q "sudo bash .* --apply" "$T/out" && ! grep -q 'run sudo /usr/local/bin/nyxus-hibernate --setup' "$T/out" \
  && ok "B11: --undo with a disagreement points to --apply, not the restored old nyxus-hibernate" || { bad "undo hint rc=$rc/$rc2"; show; }
grep -q 'resume_offset now:.*grub.cfg\|grub.cfg carries resume_offset=4596992 (agrees' <(seed g2; run --dry-run >/dev/null; cat "$T/out") && ok "B11: --dry-run checks grub.cfg too" || bad "dry run does not check grub.cfg"

# ── 11. Stage-1 VER-0024 (cycle 3) regressions ───────────────────────────────────────────────────
# #1 a valid state dir is a directory, not "not a regular file"
seed sd; mkdir -p "$(ST)"; rc=$(run --dry-run)
[[ $rc == 0 ]] && ! grep -q 'not a regular file' "$T/out" && ok "#1: an existing state DIRECTORY passes the dry run (it was refused as 'not a regular file')" || { bad "state dir dry rc=$rc"; show; }
rc=$(run --apply); [[ $rc == 3 ]] && grep -qE 'already applied|was cut off' "$T/out" && ok "#1: …and --apply still refuses to run over it" || { bad "state dir apply rc=$rc"; show; }
# #1 no symlink on the way to any target (a parent dir), nothing written through it
for d in usr/local/bin usr/local etc/default etc/systemd/logind.conf.d boot/grub var/lib/nyxus sys/power swap; do
  seed "pl-${d//\//-}"; mv "$R/$d" "$T/real-${d//\//-}"; ln -s "$T/real-${d//\//-}" "$R/$d"
  before=$(cd "$T/real-${d//\//-}" && find . -printf '%m %s %p\n' | sort | sha256sum); rc=$(run --apply)
  after=$(cd "$T/real-${d//\//-}" && find . -printf '%m %s %p\n' | sort | sha256sum)
  [[ $rc == 3 && "$before" == "$after" && ! -e "$R/var/lib/nyxus/owner-steps" ]] && grep -q 'is a symlink' "$T/out" || { bad "symlinked parent /$d rc=$rc"; show; continue; }
done; ok "#1: a symlinked parent dir (bin, local, default, logind.conf.d, grub, nyxus, sys/power, swap): refused (3), nothing written"
# #1 state internals: --undo refuses a symlinked backup dir / leaf backup / removed-by-undo
for what in backup/usr/local/bin backup/etc/default/grub removed-by-undo; do
  seed "su-${what//\//-}"; rc=$(run --apply); [[ $rc == 0 ]] || { bad "su apply rc=$rc"; show; continue; }
  if [[ -e "$(ST)/$what" ]]; then mv "$(ST)/$what" "$T/moved-${what//\//-}"; else mkdir -p "$T/moved-${what//\//-}"; fi
  ln -s "$T/moved-${what//\//-}" "$(ST)/$what"; orig=$(fp); rc=$(run --undo)
  [[ $rc == 3 && "$(fp)" == "$orig" && "$(sha "$R/usr/local/bin/nyxus-hibernate")" == "$NEWHIB" ]] && grep -q 'is a symlink' "$T/out" || { bad "undo with symlinked $what rc=$rc"; show; continue; }
done; ok "#1: --undo with a symlinked backup dir, leaf backup, or removed-by-undo: refused (3), nothing changed"
# #2 put_back_all fails CLOSED: an unknown or unreadable applied list is never "nothing to put back" (exit 5, not 4)
cat > "$T/bin/setup-corrupt" <<'EOF'
#!/bin/bash
st="$NYXUS_OS_ROOT/var/lib/nyxus/owner-steps/p06a-1218"
if [[ -e "$NYXUS_OS_ROOT/../unreadable" ]]; then chmod 000 "$st/applied"; else printf 'garbage line\n' >> "$st/applied"; fi
exit 1
EOF
chmod 755 "$T/bin/setup-corrupt"
seed pc; rc=$(NYXUS_P06A_SETUP="$T/bin/setup-corrupt" run --apply)
[[ $rc == 5 ]] && grep -q "unknown line in" "$T/out" && grep -q 'PUT-BACK INCOMPLETE' "$T/out" && ok "#2: an unknown line in the applied list: PUT-BACK INCOMPLETE, exit 5 (not 'put back exactly')" || { bad "corrupt applied rc=$rc"; show; }
if [[ "$(id -u)" -ne 0 ]]; then
  seed pu; touch "$X/unreadable"; rc=$(NYXUS_P06A_SETUP="$T/bin/setup-corrupt" run --apply); chmod 600 "$(ST)/applied"
  [[ $rc == 5 ]] && grep -q 'applied missing or unreadable' "$T/out" && ok "#2: an unreadable applied list: exit 5 (tac's failure was read as an empty list → 4)" || { bad "unreadable applied rc=$rc"; show; }
fi
# #3 restores go through mktemp + mv -T: no fixed-name temp, none left behind, the backup's mode comes back
! grep -qE '\.(rb|undo)\.\$\$' "$S" && grep -q 'TMPS+=("$inst")' "$S" && ok "#3: no predictable .rb.\$\$ / .undo.\$\$ temp names; the installed-list temp is tracked for cleanup" || bad "#3 temp names"
seed rt; touch "$X/setup-fails-early"; orig=$(fp); rc=$(run --apply)
[[ $rc == 4 && "$(fp)" == "$orig" && -z "$(find "$R" -name '.*p06a-1218*' -print -quit)" ]] && ok "#3: a put-back restores bytes and modes exactly and leaves no temp file" || { bad "put-back temps rc=$rc: $(find "$R" -name '.*p06a-1218*')"; show; }
seed ru; rc=$(run --apply); rc2=$(run --undo)
[[ $rc == 0 && $rc2 == 0 && -z "$(find "$R" -name '.*p06a-1218*' -print -quit)" && "$(stat -c %a "$R/usr/local/bin/nyxus-hibernate")" == 755 && "$(sha "$R/usr/local/bin/nyxus-hibernate")" == "$OLD_FX" ]] \
  && ok "#3: --undo restores the old nyxus-hibernate (0755) through a temp, none left behind" || { bad "undo temps rc=$rc/$rc2"; show; }

# ── 12. a dead stdout (| tee + Ctrl-C, a reader that quits) never ends a run before its put-back (SIGPIPE, #183-#185)
piped() {  # mode: the reader quits at the "-- <setup>" line; prints the script's exit code
  rm -f "$T/rc"; { NYXUS_OS_ROOT="$R" bash "$S" "$1" 2>&1; echo $? > "$T/rc"; } | sed -n '/^-- /q'; cat "$T/rc"
}
closed() {  # mode: stdout and stderr are a pipe whose reader is already gone; prints the exit code
  python3 -c 'import os, subprocess, sys
r, w = os.pipe(); os.close(r)
print(subprocess.run(sys.argv[1:], stdout=w, stderr=w).returncode)' env NYXUS_OS_ROOT="$R" bash "$S" "$1"
}
seed p1; touch "$X/setup-sleep" "$X/setup-fails-early"; orig=$(fp); rc=$(piped --apply)
[[ $rc == 4 && "$(fp)" == "$orig" && ! -e "$(ST)" ]] && compgen -G "$(ST).failed-*" >/dev/null \
  && ok "SIGPIPE: the reader quits, then --setup fails → the put-back still runs (exit 4, every file as before; was 141, nothing put back)" || bad "piped failing apply rc=$rc"
seed p2; touch "$X/setup-sleep"; rc=$(piped --apply)
[[ $rc == 0 && "$(sha "$R/usr/local/bin/nyxus-hibernate")" == "$NEWHIB" && -s "$(ST)/installed" && "$(cat "$R/sys/power/resume_offset")" == 9999999 ]] \
  && ok "SIGPIPE: the reader quits during a good --apply → it finishes (exit 0, installed list written, kernel offset set)" || bad "piped good apply rc=$rc"
seed p3; rc=$(run --apply); orig_undo=$(sha "$R/usr/local/bin/nyxus-hibernate"); rc2=$(closed --undo)
[[ $rc == 0 && $rc2 == 0 && "$(sha "$R/usr/local/bin/nyxus-hibernate")" == "$OLD_FX" && "$orig_undo" == "$NEWHIB" && ! -e "$(ST)" ]] && compgen -G "$(ST).undone-*" >/dev/null \
  && ok "SIGPIPE: --undo into a pipe nobody reads finishes (old nyxus-hibernate back, state archived)" || bad "closed undo rc=$rc/$rc2"
hp=1; for h in say ok warn bad; do grep -E "^$h\(\) +\{ printf .*\|\| :; \}$" "$S" >/dev/null || { hp=0; bad "$h() can still fail under set -e"; }; done
(( hp )) && ok "the output helpers (say/ok/warn/bad) cannot fail under set -e"

# ── 9. pins ───────────────────────────────────────────────────────────────────────────────────────
for f in "${PAYLOAD[@]}"; do grep -qF "$(sha "$REPO/$f")" "$REPO/scripts/owner-power-p06a-1218.sh" || bad "pin for $f is stale"; done
ok "pins: the 3 payload files match their NEW pins"
if [[ -r /usr/local/bin/nyxus-hibernate && "$(hostname)" == *lienware* ]]; then
  [[ "$(sha /usr/local/bin/nyxus-hibernate)" == "$REAL_OLD" || "$(sha /usr/local/bin/nyxus-hibernate)" == "$NEWHIB" ]] \
    && ok "pins: the OLD pin is this machine's installed nyxus-hibernate (or it is already new)" || bad "OLD pin does not match this machine"
fi

# ── 13. cycle 4 (VER-0051) ────────────────────────────────────────────────────────────────────────
# Ctrl-C / hangup / TERM to the WHOLE process group while --setup resizes the swapfile. The stand-in holds those
# signals like the real resize, and (like grub-mkconfig under set -e) writes to stderr just before grub.cfg: if tee
# died on the signal, that write fails and grub.cfg keeps the OLD offset while the swapfile has a new one.
cat > "$T/bin/setup-hold" <<'EOF'
#!/bin/bash
trap '' INT TERM HUP
R="$NYXUS_OS_ROOT"; X="$R/.."
echo "setup $*" >> "$X/tool.log"
: > "$X/setup-started"
for _ in $(seq 200); do [[ -e "$X/signalled" ]] && break; sleep 0.05; done
sleep 0.3                                    # time for a tee that would die to be dead
need_kb=$(cat "$X/need-kb")
echo NEWSWAP > "$R/swap/swapfile"; echo 9999999 > "$X/offset"
sed -i "s#^/swap/swapfile .*#/swap/swapfile file ${need_kb} 0 -2#" "$R/proc/swaps"
sed -i 's/resume_offset=[0-9]*/resume_offset=9999999/' "$R/etc/default/grub"
echo "Generating grub configuration file ..." >&2 || exit 1
sed -i 's/resume_offset=[0-9]*/resume_offset=9999999/' "$R/boot/grub/grub.cfg"
printf 'available=yes\nreason=\nswap_kind=file\n' > "$R/var/lib/nyxus/hibernate.state"
exit 0
EOF
chmod 755 "$T/bin/setup-hold"
pg_run() {  # SIG: --apply in its own process group (setsid), the whole group signalled once --setup is running
  local p rc
  rm -f "$X/setup-started" "$X/signalled"
  # (a background job starts with SIGINT ignored in a non-interactive shell: give the group the default back, as a terminal does)
  NYXUS_OS_ROOT="$R" NYXUS_P06A_SETUP="$T/bin/setup-hold" setsid env --default-signal=INT,TERM,HUP bash "$S" --apply > "$T/out" 2>&1 &
  p=$!
  for _ in $(seq 200); do [[ -e "$X/setup-started" ]] && break; sleep 0.05; done
  kill "-$1" -- "-$p"; : > "$X/signalled"
  wait "$p"; rc=$?
  echo "$rc"
}
for sig in INT HUP TERM; do
  seed "pg-$sig"; rc=$(pg_run "$sig")
  g=$(grep -o 'resume_offset=[0-9]*' "$R/etc/default/grub"); c=$(grep -o 'resume_offset=[0-9]*' "$R/boot/grub/grub.cfg")
  [[ $rc == 5 && "$(cat "$X/offset")" == 9999999 && "$g" == resume_offset=9999999 && "$c" == resume_offset=9999999 ]] \
    && grep -q '^available=yes' "$R/var/lib/nyxus/hibernate.state" && [[ "$(cat "$R/sys/power/resume_offset")" == 9999999 ]] \
    && grep -q 'interrupted' "$T/out" \
    && ok "VER-0051: SIG$sig to the whole process group during the resize → --setup finishes (swapfile, grub, grub.cfg, state, kernel all at the new offset), then exit 5" \
    || { bad "process-group SIG$sig: rc=$rc offset=$(cat "$X/offset") grub=$g cfg=$c"; show; }
done
grep -qF '"$@" 2>&1 | { trap '"''"' INT TERM HUP; exec tee -p -a -- "$log"; }' "$S" && ok "run_tool: tee ignores INT/TERM/HUP" || bad "run_tool tee is not shielded"
# a cut-off --apply (kill -9 / power loss: a state dir with no installed list): --apply and --undo both say the way
# out (move aside, re-apply; never the old grub files), change nothing, exit 3
seed co; touch "$X/setup-sleep"
NYXUS_OS_ROOT="$R" bash "$S" --apply > "$T/out" 2>&1 & p=$!
for _ in $(seq 100); do [[ -f "$X/tool.log" ]] && grep -q '^setup' "$X/tool.log" && break; sleep 0.05; done
kill -9 "$p"; wait "$p" 2>/dev/null; sleep 1.2      # the orphaned stand-in finishes on its own
mid=$(fp); midst=$(cd "$(ST)" && find . | sort)
for m in --apply --undo; do
  rc=$(run "$m")
  [[ $rc == 3 && "$(fp)" == "$mid" && "$(cd "$(ST)" && find . | sort)" == "$midst" ]] && grep -q 'was cut off' "$T/out" \
    && grep -q "sudo mv /var/lib/nyxus/owner-steps/p06a-1218 /var/lib/nyxus/owner-steps/p06a-1218.cut-off" "$T/out" \
    && grep -q 'Do NOT copy the old /etc/default/grub' "$T/out" && grep -q "backup/etc/default/grub$" "$T/out" \
    && ok "cut-off state dir: $m names the way out (move aside, re-apply), lists the complete backups, changes nothing (3)" \
    || { bad "cut-off $m rc=$rc"; show; }
done
mv "$(ST)" "$(ST).cut-off"; rc=$(run --apply)
[[ $rc == 0 ]] && grep -q '^applied ' "$(ST)/offset-before" && ok "cut-off: after the move aside, --apply finishes (0)" || { bad "re-apply after cut-off rc=$rc"; show; }
# ISO copy parity (now in this ticket's globs)
cmp -s "$REPO/bin/nyxus-hibernate" "$REPO/iso-builder/profile/airootfs/usr/local/bin/nyxus-hibernate" && ok "ISO nyxus-hibernate = bin/nyxus-hibernate" || bad "ISO nyxus-hibernate differs"

echo "---- $PASS passed, $FAILN failed"
[[ $FAILN -eq 0 ]]
