#!/usr/bin/env bash
# test-owner-boot-p04c.sh — scripts/owner-boot-p04c-1218.sh (--dry-run / --apply / --undo + auto-rollback).
# SEALED: every path lives under a fake root (NYXUS_OS_ROOT) in a temp dir, seeded with the Alienware's real
# shapes (/etc/default/grub, 01_nyxus_quiet, mkinitcpio.conf + 3 drop-ins, 3 initramfs images, grub.cfg 0600).
# The four tools are stand-ins that behave like the real ones on that fake root:
#   mkinitcpio -P       rebuilds every image from the EFFECTIVE HOOKS (base file, then conf.d lexically, last
#                       wins), refuses an unknown hook like the real one, writes the hook list + overlay.ko
#   grub-mkconfig -o F  runs every EXECUTABLE script in etc/grub.d in order with BEGIN/END markers (as the real one),
#                       sourcing etc/default/grub; writes F.new, then F
#   grub-script-check   fails on demand
#   lsinitcpio IMG      prints the image's file list
# No real mkinitcpio/grub tool, sudo or /etc file is ever reached. Exit 0 = PASS.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../scripts/owner-boot-p04c-1218.sh"
T="$(mktemp -d "${TMPDIR:-/tmp}/p04c-owner.XXXXXX")" || exit 2
trap 'rm -rf "$T"' EXIT
PASS=0; FAILN=0
ok()  { echo "ok    $*"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $*"; FAILN=$((FAILN+1)); }
R="$T/root"; S="$T/stub"; mkdir -p "$S"

# ── stand-ins ──────────────────────────────────────────────────────────────────────────────────────────────────
cat > "$S/mkinitcpio" <<'EOF'
#!/usr/bin/env bash
set -eu
R="$NYXUS_OS_ROOT"; echo "mkinitcpio $*" >> "$R/../tool.log"
[[ "${1:-}" == -P ]] || { echo "stub mkinitcpio: only -P" >&2; exit 2; }
[[ -e "$R/../mkinitcpio-slow" ]] && sleep 1                 # long enough for a pipe reader to be gone
if [[ -e "$R/../mkinitcpio-hold" ]]; then          # holds INT/TERM/HUP like a real build, writes after the signal
  trap '' INT TERM HUP; : > "$R/../mk-started"
  for _ in $(seq 200); do [[ -e "$R/../mk-signalled" ]] && break; sleep 0.05; done
  sleep 0.3; echo "==> Building image from preset" >&2 || exit 1   # like a real build under set -e
  : > "$R/../mk-finished"
fi
if [[ -e "$R/../mkinitcpio-kill9" ]]; then echo HALF-WRITTEN > "$R/boot/initramfs-linux.img"; kill -9 "$PPID"; exit 137; fi   # power cut mid-build
if [[ -e "$R/../mkinitcpio-damage-fail" ]]; then echo HALF-WRITTEN > "$R/boot/initramfs-linux.img"; echo "==> ERROR: out of space" >&2; exit 1; fi
[[ -e "$R/../mkinitcpio-fail" ]] && { echo "==> ERROR: simulated build failure" >&2; exit 1; }
w=""; for f in "$R/etc/mkinitcpio.conf" "$R"/etc/mkinitcpio.conf.d/*.conf; do
  [[ -f "$f" ]] || continue; l=$(grep -E '^[[:space:]]*HOOKS=\(' "$f" | tail -n 1 || true); [[ -n "$l" ]] && w="$l"; done
hooks=$(sed -E 's/^[[:space:]]*HOOKS=\(//; s/\).*//' <<<"$w")
for h in $hooks; do
  [[ -f "$R/usr/lib/initcpio/install/$h" ]] || { echo "==> ERROR: Hook '$h' cannot be found" >&2; exit 1; }
done
for img in "$R"/boot/initramfs-linux.img "$R"/boot/initramfs-linux-fallback.img "$R"/boot/initramfs-linux-lts.img; do
  { echo "IMAGE $(basename "$img") rebuilt"; for h in $hooks; do echo "hooks/$h"; done
    hl=" "; for h in $hooks; do hl+="$h "; done        # word-split like mkinitcpio: tabs or spaces between hooks
    [[ "$hl" == *" grub-btrfs-overlayfs "* ]] && echo "usr/lib/modules/7.3.9-arch1-1/kernel/fs/overlayfs/overlay.ko.zst"
    echo "usr/lib/modules/7.3.9-arch1-1/kernel/fs/btrfs/btrfs.ko.zst"; } > "$img"
  [[ -e "$R/../image-drops-overlay" ]] && sed -i '/overlay\.ko/d' "$img"
done
echo "==> Image generation successful"
[[ -e "$R/../mkinitcpio-int" ]] && kill -INT "$PPID"     # Ctrl-C lands while mkinitcpio runs (handled after it)
exit 0
EOF
cat > "$S/grub-mkconfig" <<'EOF'
#!/usr/bin/env bash
set -eu
R="$NYXUS_OS_ROOT"; echo "grub-mkconfig $*" >> "$R/../tool.log"
[[ "${1:-}" == -o ]] || { echo "stub grub-mkconfig: only -o FILE" >&2; exit 2; }
out="$2"
[[ -e "$R/../grub-mkconfig-fail" ]] && { echo "simulated grub-mkconfig failure" >&2; exit 1; }
set -a; . "$R/etc/default/grub"; set +a
{ for s in "$R"/etc/grub.d/*; do
    [[ -f "$s" && -x "$s" ]] || continue
    echo "### BEGIN /etc/grub.d/$(basename "$s") ###"; NYXUS_OS_ROOT="$R" "$s"; echo "### END /etc/grub.d/$(basename "$s") ###"
  done; } > "$out.new"
mv "$out.new" "$out"
EOF
cat > "$S/grub-script-check" <<'EOF'
#!/usr/bin/env bash
R="$NYXUS_OS_ROOT"; echo "grub-script-check $*" >> "$R/../tool.log"
[[ -e "$R/../script-check-fail" ]] && { echo "error: simulated syntax error" >&2; exit 1; }
[[ -s "$1" ]]
EOF
cat > "$S/lsinitcpio" <<'EOF'
#!/usr/bin/env bash
grep -v '^IMAGE ' "$1"
EOF
chmod 755 "$S"/*
# Fault-injection wrappers for the tools the script runs by name (only on PATH for run_w): each behaves exactly like
# the real tool unless its NYX_T_* variable asks for a failure or a signal.
W="$T/wrap"; mkdir -p "$W"
for t in cp mv sha256sum cmp; do printf '%s\n' "$(command -v "$t")" > "$W/.$t.real"; done
cat > "$W/mv" <<'EOF'
#!/usr/bin/env bash
if [[ -n "${NYX_T_MV_FAIL:-}" && "$*" =~ $NYX_T_MV_FAIL ]]; then echo "mv: simulated failure: $*" >&2; exit 1; fi
# spy: record the mode of the file being renamed (the temp) — proves a restore temp is never executable
if [[ -n "${NYX_T_MV_SPY:-}" && "$*" =~ $NYX_T_MV_SPY ]]; then stat -c '%a' -- "$3" >> "$NYX_T_MV_SPY_LOG"; fi
# Ctrl-C right AFTER a matching rename has happened (the race between a commit and the bookkeeping after it)
if [[ -n "${NYX_T_MV_INT:-}" && "$*" =~ $NYX_T_MV_INT && ! -e "${NYX_T_MV_INT_DONE:-/nonexistent}" ]]; then
  "$(cat "$(dirname "$0")/.mv.real")" "$@"; rc=$?; : > "$NYX_T_MV_INT_DONE"; kill "-${NYX_T_MV_SIG:-INT}" "$PPID"; exit $rc; fi
exec "$(cat "$(dirname "$0")/.mv.real")" "$@"
EOF
cat > "$W/sha256sum" <<'EOF'
#!/usr/bin/env bash
f="${*: -1}"
if [[ -n "${NYX_T_SHA_FAIL:-}" && "$f" =~ $NYX_T_SHA_FAIL ]]; then echo "sha256sum: simulated read error: $f" >&2; exit 1; fi
if [[ -n "${NYX_T_SHA_FAIL_NEWCFG:-}" && "$f" == */boot/grub/grub.cfg && "$(head -n 1 "$f")" != "ORIGINAL grub.cfg" ]]; then
  echo "sha256sum: simulated read error on the new grub.cfg" >&2; exit 1; fi
exec "$(cat "$(dirname "$0")/.sha256sum.real")" "$@"
EOF
cat > "$W/cp" <<'EOF'
#!/usr/bin/env bash
# VER-0046: kill -9 (or a power cut) in the middle of the backup copy of an image: a SHORT backup file, then death
if [[ -n "${NYX_T_CP_KILL:-}" && "$*" == */owner-steps/p04c-1218/images/* && "${*: -1}" =~ $NYX_T_CP_KILL ]]; then
  head -c 8 -- "${*: -2:1}" > "${*: -1}"; kill -9 "$PPID"; exit 137; fi
if [[ -n "${NYX_T_CP_INT:-}" && "$*" == */owner-steps/p04c-1218/images/* && ! -e "$NYX_T_CP_INT" ]]; then
  : > "$NYX_T_CP_INT"; kill -INT "$PPID"; fi                 # Ctrl-C while the backup is being taken
exec "$(cat "$(dirname "$0")/.cp.real")" "$@"
EOF
cat > "$W/cmp" <<'EOF'
#!/usr/bin/env bash
if [[ -n "${NYX_T_CMP_TERM:-}" && ! -e "$NYX_T_CMP_TERM" ]]; then
  : > "$NYX_T_CMP_TERM"; kill -TERM "$PPID"; kill -INT "$PPID"; fi   # a 2nd/3rd signal DURING the rollback
exec "$(cat "$(dirname "$0")/.cmp.real")" "$@"
EOF
chmod 755 "$W"/cp "$W"/mv "$W"/sha256sum "$W"/cmp
export NYXUS_MKINITCPIO="$S/mkinitcpio" NYXUS_GRUB_MKCONFIG="$S/grub-mkconfig" \
       NYXUS_GRUB_SCRIPT_CHECK="$S/grub-script-check" NYXUS_LSINITCPIO="$S/lsinitcpio"

# ── fake root seeded with the live Alienware shapes (2026-12-18) ───────────────────────────────────────────────
seed() {
  rm -rf "$R" "$T"/*-fail "$T/mkinitcpio-int" "$T/mkinitcpio-slow" "$T/mkinitcpio-kill9" "$T/mkinitcpio-hold" "$T/mk-started" "$T/mk-signalled" "$T/mk-finished" "$T/image-drops-overlay" "$T/tool.log"
  mkdir -p "$R/etc/default" "$R/etc/grub.d" "$R/etc/mkinitcpio.conf.d" "$R/boot/grub" \
           "$R/usr/lib/initcpio/install" "$R/usr/lib/initcpio/hooks" "$R/var/lib"
  cat > "$R/etc/default/grub" <<'EOF'
GRUB_DEFAULT='saved'
GRUB_DISABLE_OS_PROBER='false'
GRUB_DISABLE_SUBMENU='true'
GRUB_DISTRIBUTOR='Nyxus Suxyn'
GRUB_GFXMODE='1920x1200,auto'
GRUB_TERMINAL_INPUT='console'
GRUB_THEME='/usr/share/grub/themes/nyxus/theme.txt'
GRUB_TIMEOUT=1
GRUB_CMDLINE_LINUX_DEFAULT="quiet vt.global_cursor_default=0 splash resume=UUID=d5927817 resume_offset=4596992 loglevel=0"
GRUB_TIMEOUT_STYLE=hidden
GRUB_HIDDEN_TIMEOUT_QUIET=true
EOF
  # 00_header stand-in: the real make_timeout() result for these keys.
  cat > "$R/etc/grub.d/00_header" <<'EOF'
#!/usr/bin/env bash
style="${GRUB_TIMEOUT_STYLE:-menu}"
[[ -n "${GRUB_HIDDEN_TIMEOUT:-}" && "${GRUB_HIDDEN_TIMEOUT}" != 0 ]] && style=hidden
echo "if [ x\$feature_timeout_style = xy ] ; then"; echo "  set timeout_style=${style}"; echo "  set timeout=${GRUB_TIMEOUT}"; echo "fi"
echo "set theme=(\$root)${GRUB_THEME}"
EOF
  cat > "$R/etc/grub.d/01_nyxus_quiet" <<'EOF'
#!/bin/sh
cat <<'EOF2'
set color_normal=black/black
set menu_color_normal=light-gray/black
set menu_color_highlight=black/light-gray
EOF2
EOF
  printf '#!/bin/sh\necho "menuentry '"'"'Nyxus Suxyn'"'"' --class nyxus {"\necho "}"\necho "menuentry '"'"'Nyxus Suxyn, with Linux linux-lts'"'"' {"\necho "}"\n' > "$R/etc/grub.d/10_linux"
  printf '#!/bin/sh\necho "submenu '"'"'Nyxus Suxyn (recovery)'"'"' {"\necho "}"\n' > "$R/etc/grub.d/41_nyxus_recovery"
  printf '#!/bin/sh\necho "if [ -s \\$prefix/grub-btrfs.cfg ]; then source \\${prefix}/grub-btrfs.cfg; fi"\necho "snapshots" > "$NYXUS_OS_ROOT/boot/grub/grub-btrfs.cfg"\n' > "$R/etc/grub.d/41_snapshots-btrfs"
  printf 'Readme, not executable\n' > "$R/etc/grub.d/README"
  chmod 0755 "$R"/etc/grub.d/[0-9]*; chmod 0644 "$R/etc/grub.d/README"
  cat > "$R/etc/mkinitcpio.conf" <<'EOF'
MODULES=()
# nyxus-postinstall step 4d. Gate 13s20 pins the order in BOTH HOOKS lines.
#HOOKS=(base udev autodetect modconf block filesystems fsck)
HOOKS=(base udev plymouth autodetect microcode modconf kms keyboard keymap consolefont block filesystems resume fsck)

COMPRESSION="zstd"
EOF
  cat > "$R/etc/mkinitcpio.conf.d/10-nyxus-plymouth.conf" <<'EOF'
# in BOTH, kept in the same relative slot, and gate 13s20 pins the pair.
HOOKS=(base udev autodetect microcode modconf kms plymouth keyboard keymap consolefont block filesystems resume fsck)
EOF
  printf 'MODULES=(amdgpu nvidia nvidia_modeset nvidia_uvm nvidia_drm)\n' > "$R/etc/mkinitcpio.conf.d/20-nyxus-hardware.conf"
  printf '# Nyxus Alienware: keep NVIDIA out of the initramfs\nMODULES=(amdgpu)\n' > "$R/etc/mkinitcpio.conf.d/30-nyxus-lean-early.conf"
  for h in base udev plymouth autodetect microcode modconf kms keyboard keymap consolefont block filesystems resume fsck grub-btrfs-overlayfs; do
    printf '#!/bin/bash\nbuild() { :; }\n' > "$R/usr/lib/initcpio/install/$h"
  done
  printf '#!/usr/bin/ash\nrun_latehook() { :; }\n' > "$R/usr/lib/initcpio/hooks/grub-btrfs-overlayfs"
  for i in linux linux-fallback linux-lts; do
    printf 'IMAGE initramfs-%s.img ORIGINAL\nhooks/udev\nhooks/resume\n' "$i" > "$R/boot/initramfs-$i.img"; chmod 0600 "$R/boot/initramfs-$i.img"
  done
  printf 'ORIGINAL grub.cfg\nset timeout_style=hidden\nset color_normal=black/black\n' > "$R/boot/grub/grub.cfg"; chmod 0600 "$R/boot/grub/grub.cfg"
  printf 'ORIGINAL grub-btrfs.cfg\n' > "$R/boot/grub/grub-btrfs.cfg"
}
# Fingerprint of every file + mode in the fake root except the owner-step state dir and its archives.
fp() { (cd "$R" && find . -path ./var/lib/nyxus -prune -o -type f -printf '%m %p\n' | sort | while read -r m p; do printf '%s %s %s\n' "$m" "$(sha256sum "$p" | cut -d' ' -f1)" "$p"; done); }
run() { NYXUS_OS_ROOT="$R" bash "$SCRIPT" "$@" > "$T/out" 2>&1; echo $?; }
# run with the fault-injection wrappers first on PATH (env NYX_T_*=… before the call picks the fault); a hung
# script is a FAIL (timeout), never a hung test
run_w() { PATH="$W:$PATH" NYXUS_OS_ROOT="$R" timeout -k 5 60 bash "$SCRIPT" "$@" > "$T/out" 2>&1; echo $?; }
# inode + ctime of every image: an image that was rewritten (even byte-identical, even with cp -a) changes one
imgstat() { stat -c '%i %z %n' "$R"/boot/initramfs-*.img; }
show() { sed 's/^/      | /' "$T/out"; }
hooks_line() { grep -E '^HOOKS=' "$1" | tail -n 1; }
STATE="$R/var/lib/nyxus/owner-steps/p04c-1218"

# ── 1. --dry-run changes nothing and shows the plan ────────────────────────────────────────────────────────────
seed; before=$(fp)
rc=$(run --dry-run)
[[ "$rc" == 0 ]] && ok "dry-run exits 0" || { bad "dry-run exit $rc"; show; }
[[ "$(fp)" == "$before" && ! -e "$R/var/lib/nyxus" ]] && ok "dry-run changed nothing (all files + modes identical, no state dir)" || bad "dry-run changed the fake root"
[[ ! -e "$T/tool.log" ]] && ok "dry-run ran no tool (mkinitcpio/grub-mkconfig untouched)" || bad "dry-run ran a tool: $(cat "$T/tool.log")"
grep -q '^+GRUB_TIMEOUT=5$' "$T/out" && grep -q '^+GRUB_TIMEOUT_STYLE=menu$' "$T/out" && grep -q '^-GRUB_HIDDEN_TIMEOUT_QUIET=true$' "$T/out" \
  && ok "dry-run diff: TIMEOUT 1->5, STYLE hidden->menu, HIDDEN_TIMEOUT_QUIET removed" || { bad "dry-run grub diff wrong"; show; }
[[ $(grep -c '^+HOOKS=.*fsck grub-btrfs-overlayfs)$' "$T/out") == 2 ]] && ok "dry-run diff: hook appended in mkinitcpio.conf AND 10-nyxus-plymouth.conf" || { bad "dry-run HOOKS diff wrong"; show; }
grep -q '30-nyxus-lean-early.conf: no HOOKS= line, untouched' "$T/out" && ok "dry-run: 30-nyxus-lean-early.conf reported untouched" || bad "dry-run: lean-early not reported"

# ── 2. --apply on the Alienware shape ──────────────────────────────────────────────────────────────────────────
seed; orig=$(fp)
cp -a "$R/etc" "$T/etc.orig"
rc=$(run --apply)
[[ "$rc" == 0 ]] && ok "apply exits 0" || { bad "apply exit $rc"; show; }
g="$R/etc/default/grub"
grep -qx 'GRUB_TIMEOUT=5' "$g" && grep -qx 'GRUB_TIMEOUT_STYLE=menu' "$g" && ! grep -q 'GRUB_HIDDEN_TIMEOUT' "$g" \
  && ok "/etc/default/grub: GRUB_TIMEOUT=5, GRUB_TIMEOUT_STYLE=menu, no GRUB_HIDDEN_TIMEOUT*" || bad "/etc/default/grub wrong: $(cat "$g")"
diff <(grep -vE '^GRUB_(TIMEOUT|TIMEOUT_STYLE|HIDDEN_TIMEOUT_QUIET)=' "$T/etc.orig/default/grub") <(grep -vE '^GRUB_(TIMEOUT|TIMEOUT_STYLE)=' "$g") >/dev/null \
  && ok "/etc/default/grub: every other key byte-identical (THEME, CMDLINE with resume=, DEFAULT=saved ...)" || bad "/etc/default/grub: another key changed"
[[ "$(stat -c %a "$R/etc/grub.d/01_nyxus_quiet")" == 644 ]] && cmp -s "$R/etc/grub.d/01_nyxus_quiet" "$T/etc.orig/grub.d/01_nyxus_quiet" \
  && ok "01_nyxus_quiet disabled (0644) and kept byte-identical (not deleted)" || bad "01_nyxus_quiet not disabled correctly"
for f in mkinitcpio.conf mkinitcpio.conf.d/10-nyxus-plymouth.conf; do
  [[ "$(hooks_line "$R/etc/$f")" == *" resume fsck grub-btrfs-overlayfs)" ]] && ok "$f: HOOKS end 'resume fsck grub-btrfs-overlayfs)'" || bad "$f: $(hooks_line "$R/etc/$f")"
done
grep -qx '#HOOKS=(base udev autodetect modconf block filesystems fsck)' "$R/etc/mkinitcpio.conf" && ok "commented HOOKS example left alone" || bad "commented HOOKS line was edited"
cmp -s "$R/etc/mkinitcpio.conf.d/30-nyxus-lean-early.conf" "$T/etc.orig/mkinitcpio.conf.d/30-nyxus-lean-early.conf" \
  && cmp -s "$R/etc/mkinitcpio.conf.d/20-nyxus-hardware.conf" "$T/etc.orig/mkinitcpio.conf.d/20-nyxus-hardware.conf" \
  && ok "20-nyxus-hardware.conf + 30-nyxus-lean-early.conf (MODULES=(amdgpu)) byte-identical" || bad "a MODULES drop-in was modified"
for i in linux linux-fallback linux-lts; do
  img="$R/boot/initramfs-$i.img"
  grep -qx 'hooks/grub-btrfs-overlayfs' "$img" && grep -q 'overlay\.ko' "$img" && ok "initramfs-$i.img rebuilt with hooks/grub-btrfs-overlayfs + overlay.ko" || bad "initramfs-$i.img not rebuilt right"
done
c="$R/boot/grub/grub.cfg"
[[ "$(stat -c %a "$c")" == 600 ]] && ok "grub.cfg installed mode 0600" || bad "grub.cfg mode $(stat -c %a "$c")"
grep -q 'set timeout_style=menu' "$c" && grep -q 'set timeout=5' "$c" && ! grep -q 'color_normal=black/black' "$c" \
  && ok "grub.cfg: timeout_style=menu, timeout=5, no black/black" || bad "grub.cfg content wrong"
grep -q "submenu 'Nyxus Suxyn (recovery)'" "$c" && grep -q 'grub-btrfs.cfg' "$c" && ok "grub.cfg: recovery submenu + grub-btrfs snapshot source present" || bad "grub.cfg: recovery/snapshots missing"
grep -q 'ok    grub.cfg: 3 top-level rows (theme fits 9)' "$T/out" && ok "row count reported against the theme's 9 rows" || { bad "row count not reported"; show; }
grep -q 'grub-script-check' "$T/tool.log" && ok "grub-script-check ran on the staged grub.cfg" || bad "grub-script-check never ran"
grep -q '^applied ' "$STATE/manifest" && [[ $(grep -c '^image ' "$STATE/manifest") == 3 ]] && [[ "$(stat -c %a "$STATE")" == 700 ]] \
  && ok "state: manifest marked applied, 3 image backups, dir mode 0700" || bad "state manifest incomplete"
grep -q 'ORIGINAL' "$STATE/images/initramfs-linux.img" && ok "original initramfs kept in the backup" || bad "initramfs backup missing"

# ── 3. --apply again refuses, changes nothing ──────────────────────────────────────────────────────────────────
after=$(fp)
rc=$(run --apply)
[[ "$rc" == 3 && "$(fp)" == "$after" ]] && ok "second --apply refused (exit 3), nothing changed" || { bad "second --apply rc=$rc"; show; }

# ── 4. --undo restores the originals byte-for-byte and rebuilds ────────────────────────────────────────────────
rc=$(run --undo)
[[ "$rc" == 0 ]] && ok "undo exits 0" || { bad "undo exit $rc"; show; }
same=1; for f in default/grub grub.d/01_nyxus_quiet mkinitcpio.conf mkinitcpio.conf.d/10-nyxus-plymouth.conf; do
  cmp -s "$R/etc/$f" "$T/etc.orig/$f" || { bad "undo: /etc/$f differs from the original"; same=0; }
done
(( same )) && ok "undo: all four config files byte-identical to the originals"
[[ "$(stat -c %a "$R/etc/grub.d/01_nyxus_quiet")" == 755 ]] && ok "undo: 01_nyxus_quiet mode 0755 again" || bad "undo: 01_nyxus_quiet mode $(stat -c %a "$R/etc/grub.d/01_nyxus_quiet")"
! grep -q 'grub-btrfs-overlayfs' "$R/boot/initramfs-linux.img" && grep -q 'IMAGE initramfs-linux.img rebuilt' "$R/boot/initramfs-linux.img" \
  && ok "undo: initramfs rebuilt by mkinitcpio -P for the current kernels (not old images copied back)" || bad "undo: initramfs not rebuilt from the restored config"
grep -q 'set timeout_style=hidden' "$R/boot/grub/grub.cfg" && [[ "$(stat -c %a "$R/boot/grub/grub.cfg")" == 600 ]] \
  && ok "undo: grub.cfg regenerated from the restored config (hidden again, 0600)" || bad "undo: grub.cfg not regenerated"
[[ ! -e "$STATE" ]] && compgen -G "$STATE.undone-*" >/dev/null && ok "undo: state dir archived as .undone-<stamp> (not deleted)" || bad "undo: state dir not archived"
rc=$(run --undo); [[ "$rc" == 3 ]] && ok "second --undo refused (exit 3)" || bad "second --undo rc=$rc"

# ── 5. auto-rollback: mkinitcpio fails / overlay missing / grub-mkconfig fails / grub-script-check fails ───────
for fail in mkinitcpio-fail image-drops-overlay grub-mkconfig-fail script-check-fail; do
  seed; orig=$(fp); touch "$T/$fail"
  rc=$(run --apply)
  [[ "$rc" == 4 ]] && ok "$fail: apply exits 4 (failed, rolled back)" || { bad "$fail: apply exit $rc"; show; }
  [[ "$(fp)" == "$orig" ]] && ok "$fail: every file, image and mode byte-identical to before (grub.cfg never replaced)" || { bad "$fail: rollback left changes"; diff <(echo "$orig") <(fp) | sed 's/^/      /'; }
  [[ ! -e "$STATE" ]] && compgen -G "$STATE.rolledback-*" >/dev/null && ok "$fail: state archived as .rolledback-<stamp>" || bad "$fail: state dir not archived"
done

# ── 6. refusals that must change nothing ───────────────────────────────────────────────────────────────────────
seed; rm -f "$R/usr/lib/initcpio/install/grub-btrfs-overlayfs"; orig=$(fp)
rc=$(run --apply); [[ "$rc" == 3 && "$(fp)" == "$orig" && ! -e "$R/var/lib/nyxus" ]] && ok "hook not installed: refused (exit 3), nothing changed" || { bad "missing hook rc=$rc"; show; }
seed; sed -i 's/^HOOKS=(base udev /HOOKS=(base systemd /' "$R/etc/mkinitcpio.conf.d/10-nyxus-plymouth.conf"; orig=$(fp)
rc=$(run --apply); [[ "$rc" == 3 && "$(fp)" == "$orig" ]] && ok "systemd-init HOOKS: refused (run_latehook would never run), nothing changed" || { bad "systemd HOOKS rc=$rc"; show; }
seed; rc=$(NYXUS_OS_ROOT="$R" NYXUS_MKINITCPIO="" bash "$SCRIPT" --apply > "$T/out" 2>&1; echo $?)
[[ "$rc" == 3 && ! -e "$R/var/lib/nyxus" ]] && ok "fake root without every tool override: refused (cannot reach the real tools)" || { bad "missing override rc=$rc"; show; }
if [[ "$EUID" -ne 0 ]]; then
  rc=$(env -u NYXUS_OS_ROOT -u NYXUS_MKINITCPIO -u NYXUS_GRUB_MKCONFIG -u NYXUS_GRUB_SCRIPT_CHECK -u NYXUS_LSINITCPIO bash "$SCRIPT" --apply > "$T/out" 2>&1; echo $?)
  [[ "$rc" == 3 ]] && grep -q 'needs root' "$T/out" && ok "real --apply as non-root: refused before touching anything" || { bad "non-root real apply rc=$rc"; show; }
fi
rc=$(run --bogus); [[ "$rc" == 2 ]] && ok "unknown option: exit 2" || bad "unknown option rc=$rc"

# ── 7. --undo refuses when a file was edited after --apply ─────────────────────────────────────────────────────
seed; rc=$(run --apply)
echo 'GRUB_GFXMODE=auto' >> "$R/etc/default/grub"; mid=$(fp)
rc=$(run --undo)
[[ "$rc" == 3 && "$(fp)" == "$mid" && -d "$STATE" ]] && grep -q '/etc/default/grub changed after --apply' "$T/out" \
  && ok "undo after a later hand edit: refused, nothing clobbered, backups kept" || { bad "undo-after-edit rc=$rc"; show; }

# ── 8. idempotent edit: a file that already has the hook is not touched ────────────────────────────────────────
seed; sed -i '/^HOOKS=/ s/ fsck)$/ fsck grub-btrfs-overlayfs)/' "$R/etc/mkinitcpio.conf"; pre=$(sha256sum "$R/etc/mkinitcpio.conf")
rc=$(run --apply)
[[ "$rc" == 0 && "$(sha256sum "$R/etc/mkinitcpio.conf")" == "$pre" ]] && [[ $(grep -o grub-btrfs-overlayfs "$R/etc/mkinitcpio.conf" | wc -l) == 1 ]] \
  && ok "hook already present in one file: that file untouched, no duplicate" || { bad "idempotency rc=$rc"; show; }

# ── 9. Stage-1 cycle 2 (VER-0001) regressions ─────────────────────────────────────────────────────────────────
# 9a. drop-ins WITHOUT HOOKS= are not this step's files: not in the manifest, not restored, never block --undo
seed; rc=$(run --apply)
! grep -qE '20-nyxus-hardware|30-nyxus-lean-early' "$STATE/manifest" && [[ ! -e "$STATE/files/etc/mkinitcpio.conf.d/20-nyxus-hardware.conf" ]] \
  && ok "manifest + backup hold only HOOKS= files (20-/30- drop-ins absent)" || { bad "20-/30- in manifest/backup"; sed 's/^/      /' "$STATE/manifest"; }
printf 'MODULES=(amdgpu nvidia)\n# regenerated by nyxus-hwdetect\n' > "$R/etc/mkinitcpio.conf.d/20-nyxus-hardware.conf"
printf 'MODULES=(amdgpu i915)\n' > "$R/etc/mkinitcpio.conf.d/30-nyxus-lean-early.conf"
hw=$(sha256sum < "$R/etc/mkinitcpio.conf.d/20-nyxus-hardware.conf"); le=$(sha256sum < "$R/etc/mkinitcpio.conf.d/30-nyxus-lean-early.conf")
rc=$(run --undo)
[[ "$rc" == 0 ]] && ok "undo after nyxus-hwdetect/Owner edited 20-/30- drop-ins: not refused" || { bad "undo refused over a 20-/30- edit rc=$rc"; show; }
[[ "$(sha256sum < "$R/etc/mkinitcpio.conf.d/20-nyxus-hardware.conf")" == "$hw" && "$(sha256sum < "$R/etc/mkinitcpio.conf.d/30-nyxus-lean-early.conf")" == "$le" ]] \
  && ok "undo kept the later 20-/30- edits (not clobbered with the old copies)" || bad "undo overwrote a 20-/30- drop-in"

# 9b. a config write that fails half way rolls back the writes before it (not left half-applied)
# (configs are written by temp + rename now, so the write is failed at its rename: the mv wrapper)
if true; then
  seed; orig=$(fp); ist=$(imgstat); sleep 0.05
  rc=$(NYX_T_MV_FAIL='^-fT -- .*/10-nyxus-plymouth\.conf\.p04c-1218\.[A-Za-z0-9]{6} ' run_w --apply)
  [[ "$(imgstat)" == "$ist" ]] && grep -q 'never rebuilt in this run' "$T/out" \
    && ok "B5: rollback before mkinitcpio leaves the initramfs images alone (same inode + ctime)" \
    || { bad "B5: images rewritten by a rollback that never rebuilt them"; diff <(echo "$ist") <(imgstat) | sed 's/^/      /'; }
  [[ "$rc" == 4 ]] && grep -q 'could not write /etc/mkinitcpio.conf.d/10-nyxus-plymouth.conf' "$T/out" \
    && ok "write failure on the 2nd mkinitcpio file: exit 4, names the file" || { bad "partial write rc=$rc"; show; }
  [[ "$(fp)" == "$orig" ]] && ok "partial write: /etc/default/grub, 01_nyxus_quiet, mkinitcpio.conf already written are all restored" \
    || { bad "partial write left changes"; diff <(echo "$orig") <(fp) | sed 's/^/      /'; }
  [[ ! -e "$STATE" ]] && compgen -G "$STATE.rolledback-*.*" >/dev/null && ok "partial write: state archived as .rolledback-<stamp>.<pid>" || bad "partial write: state not archived"
  ! compgen -G "$R/etc/mkinitcpio.conf.d/*.p04c-1218.*" >/dev/null && ok "partial write: the config temp was removed (no stray file in conf.d)" || bad "config temp left: $(ls "$R/etc/mkinitcpio.conf.d")"
fi

# 9c. grub.cfg goes in by same-dir temp + rename: new inode, mode 0600, no temp left; a failed rename rolls back
seed; ino=$(stat -c %i "$R/boot/grub/grub.cfg"); rc=$(run --apply)
[[ "$rc" == 0 && "$(stat -c %i "$R/boot/grub/grub.cfg")" != "$ino" && "$(stat -c %a "$R/boot/grub/grub.cfg")" == 600 ]] \
  && ! compgen -G "$R/boot/grub/grub.cfg.*" >/dev/null && ok "grub.cfg replaced atomically (rename: new inode, 0600, no temp left)" || { bad "grub.cfg install rc=$rc"; show; }
# B3: the rename itself fails (mv stub): exit 4, old grub.cfg whole, the mktemp temp removed — no orphan, no mask
seed; orig=$(fp); cfg=$(sha256sum < "$R/boot/grub/grub.cfg")
rc=$(NYX_T_MV_FAIL='^-fT -- .*/boot/grub/grub\.cfg\.p04c-1218\.[A-Za-z0-9]{6} .*/boot/grub/grub\.cfg$' run_w --apply)
[[ "$rc" == 4 ]] && grep -q 'could not install /boot/grub/grub.cfg (the old one is still in place)' "$T/out" \
  && ok "grub.cfg rename failure: exit 4 (rolled back)" || { bad "cfg rename failure rc=$rc"; show; }
[[ "$(sha256sum < "$R/boot/grub/grub.cfg")" == "$cfg" ]] && ok "grub.cfg rename failure: the old grub.cfg is whole" || bad "old grub.cfg damaged"
[[ "$(fp)" == "$orig" ]] && ! compgen -G "$R/boot/grub/grub.cfg.*" >/dev/null && ok "grub.cfg rename failure: everything rolled back, no temp file left" \
  || { bad "cfg failure left changes / an orphan temp"; diff <(echo "$orig") <(fp) | sed 's/^/      /'; }
if [[ "$EUID" -ne 0 ]]; then
  # mktemp itself fails (/boot/grub not writable): exit 4, nothing left
  seed; orig=$(fp); chmod 555 "$R/boot/grub"; rc=$(run --apply); chmod 755 "$R/boot/grub"
  [[ "$rc" == 4 && "$(fp)" == "$orig" ]] && ! compgen -G "$R/boot/grub/grub.cfg.*" >/dev/null \
    && ok "B3: /boot/grub not writable: exit 4, all rolled back, no temp" || { bad "ro /boot/grub rc=$rc"; show; }
fi
# --undo with the same failure: exit 5, configs restored, grub.cfg left as it was
seed; rc=$(run --apply); applied_cfg=$(sha256sum < "$R/boot/grub/grub.cfg")
rc=$(NYX_T_MV_FAIL='^-fT -- .*/boot/grub/grub\.cfg\.p04c-1218\.[A-Za-z0-9]{6} .*/boot/grub/grub\.cfg$' run_w --undo)
[[ "$rc" == 5 && "$(sha256sum < "$R/boot/grub/grub.cfg")" == "$applied_cfg" ]] && cmp -s "$R/etc/default/grub" "$T/etc.orig/default/grub" \
  && ! compgen -G "$R/boot/grub/grub.cfg.*" >/dev/null \
  && ok "undo grub.cfg install failure: exit 5, configs restored, grub.cfg left whole, no temp" || { bad "undo cfg failure rc=$rc"; show; }

# 9d. exactly one mode: `--apply --dry-run` (and any extra argument) is a usage error that changes nothing
for args in "--apply --dry-run" "--dry-run --apply" "--undo --apply" "--apply extra"; do
  seed; orig=$(fp)
  # shellcheck disable=SC2086  # split on purpose: two arguments
  rc=$(run $args)
  [[ "$rc" == 2 && "$(fp)" == "$orig" && ! -e "$R/var/lib/nyxus" ]] && grep -q 'one mode only' "$T/out" \
    && ok "'$args': exit 2, nothing changed" || { bad "'$args' rc=$rc"; show; }
done

# 9e. /etc/default/grub missing: the dry run reports it cleanly (no sed error), --apply refuses
seed; mv "$R/etc/default/grub" "$T/grub.aside"
rc=$(run --dry-run)
[[ "$rc" == 3 ]] && grep -q '/etc/default/grub missing' "$T/out" && ! grep -q 'No such file' "$T/out" \
  && ok "dry run without /etc/default/grub: FAIL line, no sed error, exit 3" || { bad "missing default/grub rc=$rc"; show; }

# ── 10. Stage-1 cycle 3 (VER-0008) regressions ────────────────────────────────────────────────────────────────
arch_of() { compgen -G "$STATE.$1-*" | head -n 1; }
# B1a. a hash that cannot be read during the backup is a failure (was: an empty field in the manifest, apply went on)
seed; orig=$(fp)
rc=$(NYX_T_SHA_FAIL='/etc/grub\.d/01_nyxus_quiet$' run_w --apply)
[[ "$rc" == 3 && "$(fp)" == "$orig" && ! -e "$STATE" ]] && grep -q 'could not write the backup' "$T/out" && [[ -n "$(arch_of backup-failed)" ]] \
  && ok "B1: sha failure while backing up: refused (3), nothing changed, partial backup archived" || { bad "B1 backup sha rc=$rc"; show; }
# B1b. a 'new' manifest line that cannot be written after grub.cfg went in: full rollback, grub.cfg too (atomic)
seed; orig=$(fp); ino=$(stat -c %i "$R/boot/grub/grub.cfg")
rc=$(NYX_T_SHA_FAIL_NEWCFG=1 run_w --apply)
[[ "$rc" == 4 && "$(fp)" == "$orig" ]] && grep -q 'could not hash /boot/grub/grub.cfg' "$T/out" && [[ -n "$(arch_of rolledback)" ]] \
  && ok "B1: post-install manifest failure: exit 4, grub.cfg + configs + images restored" || { bad "B1 post-install rc=$rc"; show; diff <(echo "$orig") <(fp) | sed 's/^/      /'; }
[[ "$(stat -c '%i %a' "$R/boot/grub/grub.cfg")" != "$ino 600" && "$(stat -c %a "$R/boot/grub/grub.cfg")" == 600 ]] && ! compgen -G "$R/boot/grub/grub.cfg.*" >/dev/null \
  && ok "B1: grub.cfg restored by atomic rename (new inode, 0600, no temp)" || bad "B1: grub.cfg not restored atomically"

# B2. Ctrl-C while mkinitcpio runs: rolled back (images too), exit 4; a 2nd TERM + INT during the rollback is ignored
seed; orig=$(fp); touch "$T/mkinitcpio-int"
rc=$(run_w --apply)
[[ "$rc" == 4 && "$(fp)" == "$orig" ]] && grep -q 'interrupted — rolling back' "$T/out" && grep -q 'restored /boot/initramfs-linux.img' "$T/out" \
  && ok "B2: SIGINT mid-mkinitcpio: exit 4, configs + images restored" || { bad "B2 SIGINT rc=$rc"; show; }
seed; orig=$(fp); touch "$T/mkinitcpio-int"
rc=$(NYX_T_CMP_TERM="$T/cmp-term.done" run_w --apply)
[[ "$rc" == 4 && "$(fp)" == "$orig" && -e "$T/cmp-term.done" && ! -e "$STATE" ]] && [[ "$(grep -c '== ROLLBACK' "$T/out")" == 1 ]] \
  && ok "B2: TERM + INT during the rollback: ignored, ONE complete rollback, exit 4" || { bad "B2 2nd signal rc=$rc"; show; }
rm -f "$T/cmp-term.done"
seed; orig=$(fp)
rc=$(NYX_T_CP_INT="$T/cp-int.done" run_w --apply)
[[ "$rc" == 3 && "$(fp)" == "$orig" && ! -e "$STATE" && -n "$(arch_of backup-failed)" ]] && grep -q 'interrupted' "$T/out" \
  && ok "B2: SIGINT while taking the backup: refused (3), nothing changed, partial state archived" || { bad "B2 backup SIGINT rc=$rc"; show; }
rm -f "$T/cp-int.done"

# B4. archive moves are checked: mkdir failed (no state dir) → 3, not a crash; rollback/undo archive failure → 5
if [[ "$EUID" -ne 0 ]]; then
  seed; orig=$(fp); chmod 555 "$R/var/lib"; rc=$(run --apply); chmod 755 "$R/var/lib"
  [[ "$rc" == 3 && "$(fp)" == "$orig" ]] && grep -q 'could not write the backup' "$T/out" && ! grep -q 'mv: ' "$T/out" \
    && ok "B4: state dir cannot be created: refused (3), no stray mv error" || { bad "B4 mkdir rc=$rc"; show; }
fi
seed; orig=$(fp); touch "$T/mkinitcpio-fail"
rc=$(NYX_T_MV_FAIL='p04c-1218\.rolledback-' run_w --apply)
[[ "$rc" == 5 && "$(fp)" == "$orig" && -d "$STATE" ]] && grep -q 'could not archive' "$T/out" \
  && ok "B4: rollback archive rename fails: exit 5 (files restored, state kept, hand command shown)" || { bad "B4 rollback mv rc=$rc"; show; }
seed; rc=$(run --apply)
rc=$(NYX_T_MV_FAIL='p04c-1218\.undone-' run_w --undo)
[[ "$rc" == 5 && -d "$STATE" ]] && cmp -s "$R/etc/default/grub" "$T/etc.orig/default/grub" && grep -q 'Archive the state by hand' "$T/out" \
  && ok "B4: undo archive rename fails: exit 5 with the manual command" || { bad "B4 undo mv rc=$rc"; show; }

# B6. symlinks are refused everywhere (preflight / backup / undo), and nothing is written through them
seed; printf 'VICTIM\n' > "$T/victim"; chmod 600 "$T/victim"; cp "$R/etc/default/grub" "$T/victim"
rm "$R/etc/default/grub"; ln -s "$T/victim" "$R/etc/default/grub"; orig=$(fp); vs=$(sha256sum < "$T/victim")
rc=$(run --apply)
[[ "$rc" == 3 && "$(fp)" == "$orig" && "$(sha256sum < "$T/victim")" == "$vs" ]] && grep -q '/etc/default/grub is a symlink' "$T/out" \
  && ok "B6: /etc/default/grub symlink: refused, target untouched" || { bad "B6 grub link rc=$rc"; show; }
for x in etc/grub.d/01_nyxus_quiet etc/mkinitcpio.conf boot/grub/grub.cfg boot/initramfs-linux.img; do
  seed; cp -a "$R/$x" "$T/victim"; rm "$R/$x"; ln -s "$T/victim" "$R/$x"; orig=$(fp); vst=$(stat -c '%a %Y' "$T/victim")
  rc=$(run --apply)
  [[ "$rc" == 3 && "$(fp)" == "$orig" && "$(stat -c '%a %Y' "$T/victim")" == "$vst" && ! -e "$STATE" ]] \
    && ok "B6: /$x symlink: --apply refused, nothing written" || { bad "B6 /$x link rc=$rc"; show; }
done
seed; mv "$R/etc/grub.d" "$T/grub.d.real"; ln -s "$T/grub.d.real" "$R/etc/grub.d"; orig=$(fp)
rc=$(run --apply)
[[ "$rc" == 3 && "$(fp)" == "$orig" ]] && grep -q '/etc/grub.d is a symlink' "$T/out" && ok "B6: symlinked parent dir /etc/grub.d: refused" || { bad "B6 dir link rc=$rc"; show; }
seed; mkdir -p "$R/var/lib/nyxus/owner-steps" "$T/elsewhere"; ln -s "$T/elsewhere" "$STATE"
rc=$(run --apply)
[[ "$rc" == 3 && -z "$(ls -A "$T/elsewhere")" ]] && ok "B6: \$STATE symlink: refused, nothing written through it" || { bad "B6 state link rc=$rc"; show; }
rm -f "$STATE"; rmdir "$T/elsewhere"
# undo: 01_nyxus_quiet swapped for a link (same bytes) to a 0600 victim: refused, victim keeps 0600 (no chmod 755)
seed; rc=$(run --apply)
cp -a "$R/etc/grub.d/01_nyxus_quiet" "$T/victim"; chmod 600 "$T/victim"; rm "$R/etc/grub.d/01_nyxus_quiet"; ln -s "$T/victim" "$R/etc/grub.d/01_nyxus_quiet"
rc=$(run --undo)
[[ "$rc" == 3 && "$(stat -c %a "$T/victim")" == 600 && -d "$STATE" ]] && ok "B6: --undo through a symlinked 01_nyxus_quiet: refused, victim keeps 0600" || { bad "B6 undo link rc=$rc"; show; }

# polish: trailing slashes, "" argument, HOOKS+= / quoted HOOKS, unreadable default/grub, plan temp, --help
seed; rc=$(NYXUS_OS_ROOT="$R///" bash "$SCRIPT" --apply > "$T/out" 2>&1; echo $?)
[[ "$rc" == 0 ]] && ! grep -q '//' "$STATE/manifest" && ! grep -qE ' //|\(//' "$T/out" && ok "NYXUS_OS_ROOT with trailing slashes: applied, no // paths" || { bad "trailing slash rc=$rc"; show; }
seed; orig=$(fp); rc=$(run "")
[[ "$rc" == 2 && "$(fp)" == "$orig" && ! -e "$R/var/lib/nyxus" ]] && ok "empty \"\" argument: usage error (2), not a dry run" || { bad "empty arg rc=$rc"; show; }
for form in 'HOOKS+=(grub-btrfs-overlayfs)' 'HOOKS="base udev autodetect"'; do
  seed; printf '%s\n' "$form" > "$R/etc/mkinitcpio.conf.d/40-extra.conf"; orig=$(fp)
  rc=$(run --dry-run); rc2=$(run --apply)
  [[ "$rc" == 3 && "$rc2" == 3 && "$(fp)" == "$orig" ]] && grep -q '40-extra.conf sets HOOKS with += or a quoted string' "$T/out" \
    && ok "pre-flight refuses $form" || { bad "$form rc=$rc/$rc2"; show; }
done
if [[ "$EUID" -ne 0 ]]; then
  seed; chmod 000 "$R/etc/default/grub"; rc=$(run --dry-run); chmod 644 "$R/etc/default/grub"
  [[ "$rc" == 3 ]] && grep -q '/etc/default/grub is not readable' "$T/out" && ok "unreadable /etc/default/grub: FAIL line, exit 3" || { bad "unreadable rc=$rc"; show; }
fi
seed; mkdir -p "$T/tmpd"; rc=$(TMPDIR="$T/tmpd" run --dry-run)
[[ "$rc" == 0 && -z "$(ls -A "$T/tmpd")" ]] && ok "dry run removes its plan temp dir (EXIT trap)" || { bad "plan temp left rc=$rc"; ls -A "$T/tmpd"; }
rc=$(run --help)
[[ "$rc" == 0 ]] && grep -q 'NYXUS_LSINITCPIO' "$T/out" && grep -q 'root check is skipped' "$T/out" && ! grep -q 'set -euo' "$T/out" \
  && ok "--help prints the whole header (through the test-hook note), no code" || { bad "--help rc=$rc"; show; }

# ── 11. Stage-1 cycle 4 (VER-0029) regressions ────────────────────────────────────────────────────────────────
# B1. SIGINT right after the rename that commits the new grub.cfg: the rollback still restores grub.cfg
seed; orig=$(fp); rm -f "$T/mvint.done"
rc=$(NYX_T_MV_INT='^-fT -- .*/boot/grub/grub\.cfg\.p04c-1218\.[A-Za-z0-9]{6} .*/boot/grub/grub\.cfg$' NYX_T_MV_INT_DONE="$T/mvint.done" run_w --apply)
[[ "$rc" == 4 && -e "$T/mvint.done" && "$(fp)" == "$orig" ]] && grep -q 'restored /boot/grub/grub.cfg' "$T/out" && [[ "$(stat -c %a "$R/boot/grub/grub.cfg")" == 600 ]] \
  && ok "B1: SIGINT right after grub.cfg is renamed in: rolled back, the OLD grub.cfg restored (0600)" || { bad "B1 race rc=$rc"; show; diff <(echo "$orig") <(fp) | sed 's/^/      /'; }
rm -f "$T/mvint.done"

# B2. --undo restores 01_nyxus_quiet through a 0600 temp (never an executable stray in /etc/grub.d), mode set after
seed; rc=$(run --apply); : > "$T/spy.log"
rc=$(NYX_T_MV_SPY='^-fT -- .*/etc/grub\.d/01_nyxus_quiet\.p04c-1218\.rb\.[A-Za-z0-9]{6} ' NYX_T_MV_SPY_LOG="$T/spy.log" run_w --undo)
[[ "$rc" == 0 && "$(cat "$T/spy.log")" == 600 && "$(stat -c %a "$R/etc/grub.d/01_nyxus_quiet")" == 755 ]] && cmp -s "$R/etc/grub.d/01_nyxus_quiet" "$T/etc.orig/grub.d/01_nyxus_quiet" \
  && ! compgen -G "$R/etc/grub.d/*p04c*" >/dev/null && ok "B2: undo's restore temp is 0600 (not executable), 0755 applied after the rename, none left" \
  || { bad "B2 restore temp rc=$rc spy=$(tr '\n' ' ' < "$T/spy.log") mode=$(stat -c %a "$R/etc/grub.d/01_nyxus_quiet")"; show; }
# B2. --undo checks the state BEFORE reading it: manifest / files dir as symlinks are refused
for x in manifest files; do
  seed; rc=$(run --apply); mv "$STATE/$x" "$T/state-$x.real"; ln -s "$T/state-$x.real" "$STATE/$x"; mid=$(fp)
  rc=$(run --undo)
  [[ "$rc" == 3 && "$(fp)" == "$mid" ]] && grep -q "p04c-1218/$x is a symlink" "$T/out" && ok "B2: --undo with \$STATE/$x symlinked: refused before reading it" || { bad "B2 state $x link rc=$rc"; show; }
  rm -rf "$T/state-$x.real"
done
# B2 (cycle 5). a LEAF backup file swapped for a symlink (to identical bytes) is refused too: undo never copies from it
seed; rc=$(run --apply); cp -a "$STATE/files/etc/default/grub" "$T/bk.same"; mv "$STATE/files/etc/default/grub" "$T/bk.real"; ln -s "$T/bk.same" "$STATE/files/etc/default/grub"; mid=$(fp)
rc=$(run --undo); [[ "$rc" == 3 && "$(fp)" == "$mid" ]] && grep -q 'files/etc/default/grub is a symlink' "$T/out" && ok "B2: --undo with a symlinked leaf backup file: refused" || { bad "B2 leaf backup link rc=$rc"; show; }
# B2. a TERM during --undo's restores is ignored: the undo finishes (configs back, images + grub.cfg rebuilt), exit 0
# (TERM, not INT: with no trap bash defers an INT until its child ends and then carries on, so only TERM shows the shield)
seed; rc=$(run --apply); rm -f "$T/mvint.done"
rc=$(NYX_T_MV_SIG=TERM NYX_T_MV_INT='^-fT -- .*/etc/default/grub\.p04c-1218\.rb\.[A-Za-z0-9]{6} ' NYX_T_MV_INT_DONE="$T/mvint.done" run_w --undo)
[[ "$rc" == 0 && -e "$T/mvint.done" ]] && cmp -s "$R/etc/default/grub" "$T/etc.orig/default/grub" && cmp -s "$R/etc/mkinitcpio.conf" "$T/etc.orig/mkinitcpio.conf" \
  && [[ ! -e "$STATE" ]] && ok "B2: SIGTERM during --undo: ignored, the undo finishes (exit 0)" || { bad "B2 undo SIGTERM rc=$rc"; show; }
rm -f "$T/mvint.done"

# B3. the test seam never reaches the real root
ln -s / "$T/rootlink"; mkdir -p "$T/realroot-alias"; ln -s "$R" "$T/fakeroot-link" 2>&1 || true
for rr in / /// /. /./ /tmp/.. "$T/rootlink" "$T/rootlink/" "$(realpath --relative-to="$PWD" /)" "$T/no-such-dir" "$T/fakeroot-link"; do
  rc=$(NYXUS_OS_ROOT="$rr" bash "$SCRIPT" --dry-run > "$T/out" 2>&1; echo $?)
  [[ "$rc" == 3 ]] && grep -q "is not a fake root" "$T/out" && ! grep -q 'PRE-FLIGHT' "$T/out" \
    && ok "B3: NYXUS_OS_ROOT='${rr/#$T/\$T}': refused at once (3), nothing read" || { bad "B3 root '$rr' rc=$rc"; show; }
done
# a valid fake root given with "." / ".." in it is canonicalised: every recorded path is plain in-root
seed; rc=$(NYXUS_OS_ROOT="$R/./etc/.." bash "$SCRIPT" --apply > "$T/out" 2>&1; echo $?)
[[ "$rc" == 0 ]] && ! grep -qE '/\.\.?/' "$STATE/manifest" && grep -q '^orig [0-7]* [0-9a-f]* /etc/default/grub$' "$STATE/manifest" \
  && ok "B3: NYXUS_OS_ROOT=<root>/./etc/.. is made canonical: applied, manifest paths plain" || { bad "B3 canonical rc=$rc"; show; }
for v in NYXUS_MKINITCPIO NYXUS_GRUB_MKCONFIG NYXUS_GRUB_SCRIPT_CHECK NYXUS_LSINITCPIO; do
  rc=$(env -u NYXUS_OS_ROOT -u NYXUS_MKINITCPIO -u NYXUS_GRUB_MKCONFIG -u NYXUS_GRUB_SCRIPT_CHECK -u NYXUS_LSINITCPIO "$v=/bin/true" bash "$SCRIPT" --dry-run > "$T/out" 2>&1; echo $?)
  [[ "$rc" == 3 ]] && grep -q "$v is set: tool overrides are for the test seam" "$T/out" && ! grep -q 'PRE-FLIGHT' "$T/out" \
    && ok "B3: real root + $v in the environment: refused (3)" || { bad "B3 $v rc=$rc"; show; }
done

# B4. the HOOKS=( … ) parser: tabs, inline comments, a space before ")", non-last hook, multi-line, no filesystems
PLY="$R/etc/mkinitcpio.conf.d/10-nyxus-plymouth.conf"
hk() { seed; sed -i -E "s|^HOOKS=\(.*\)$|$1|" "$PLY"; }
hk $'HOOKS=(base\tudev\tautodetect\tmicrocode\tmodconf\tkms\tplymouth\tkeyboard\tkeymap\tconsolefont\tblock\tfilesystems\tresume\tfsck)'
rc=$(run --apply); l=$(grep -E '^HOOKS=' "$PLY")
[[ "$rc" == 0 && "$(grep -o grub-btrfs-overlayfs <<<"$l" | wc -l)" == 1 && "$l" == *$'\tfsck grub-btrfs-overlayfs)' ]] \
  && ok "B4: tab-separated HOOKS: udev seen, hook appended ONCE, last" || { bad "B4 tabs rc=$rc line=$l"; show; }
# idempotency with tabs: the hook already last on a tab-separated line → applied without touching that file, still ONE
hk $'HOOKS=(base\tudev\tautodetect\tmicrocode\tmodconf\tkms\tplymouth\tkeyboard\tkeymap\tconsolefont\tblock\tfilesystems\tresume\tfsck\tgrub-btrfs-overlayfs)'
pre=$(sha256sum < "$PLY"); rc=$(run --apply)
[[ "$rc" == 0 && "$(sha256sum < "$PLY")" == "$pre" && "$(grep -E '^HOOKS=' "$PLY" | grep -o grub-btrfs-overlayfs | wc -l)" == 1 ]] && grep -q '10-nyxus-plymouth.conf: grub-btrfs-overlayfs already present' "$T/out" \
  && ok "B4: tab line that already ends with the hook: rc 0, file untouched, hook once" || { bad "B4 tabs idempotent rc=$rc"; show; }
hk $'HOOKS=(base\tsystemd\tautodetect\tfilesystems\tfsck)'; orig=$(fp)
rc=$(run --apply); [[ "$rc" == 3 && "$(fp)" == "$orig" ]] && grep -q 'use the systemd init' "$T/out" && ok "B4: a tab before systemd is still seen: refused" || { bad "B4 tab systemd rc=$rc"; show; }
hk 'HOOKS=(base udev autodetect modconf kms plymouth block filesystems fsck)  # nyxus: plymouth after kms'
rc=$(run --apply); l=$(grep -E '^HOOKS=' "$PLY")
[[ "$rc" == 0 && "$l" == 'HOOKS=(base udev autodetect modconf kms plymouth block filesystems fsck grub-btrfs-overlayfs) # nyxus: plymouth after kms' ]] \
  && ok "B4: inline # comment kept after the ')' (hook not swallowed into the comment)" || { bad "B4 comment rc=$rc line=$l"; show; }
hk 'HOOKS=(base udev autodetect modconf kms plymouth block filesystems fsck )'
rc=$(run --apply); l=$(grep -E '^HOOKS=' "$PLY")
[[ "$rc" == 0 && "$l" == 'HOOKS=(base udev autodetect modconf kms plymouth block filesystems fsck grub-btrfs-overlayfs)' ]] \
  && ok "B4: a space before ')': appended cleanly" || { bad "B4 trailing space rc=$rc line=$l"; show; }
hk 'HOOKS=(base udev grub-btrfs-overlayfs autodetect modconf kms plymouth block filesystems fsck)'; orig=$(fp)
rc=$(run --dry-run); rc2=$(run --apply)
[[ "$rc" == 3 && "$rc2" == 3 && "$(fp)" == "$orig" ]] && grep -q 'is already there but NOT the last hook' "$T/out" && ok "B4: hook present but not last: refused" || { bad "B4 non-last rc=$rc/$rc2"; show; }
seed; sed -i -E 's|^HOOKS=\(.*\)$|HOOKS=(base udev autodetect modconf\n       systemd filesystems fsck)|' "$PLY"; orig=$(fp)
rc=$(run --apply); [[ "$rc" == 3 && "$(fp)" == "$orig" ]] && grep -q 'spread over several lines' "$T/out" && ok "B4: multi-line HOOKS=( … ): refused (its systemd on line 2 is never missed)" || { bad "B4 multiline rc=$rc"; show; }
hk 'HOOKS=(base udev autodetect modconf kms plymouth block resume fsck)'; orig=$(fp)
rc=$(run --apply); [[ "$rc" == 3 && "$(fp)" == "$orig" ]] && grep -q 'no filesystems hook' "$T/out" && ok "B4: effective HOOKS without filesystems: refused" || { bad "B4 filesystems rc=$rc"; show; }

# bonus: configs are written by temp + rename (new inode, owner mode kept); prose mentioning GRUB_TIMEOUT is kept
seed; printf '# GRUB_TIMEOUT= is how long the menu waits (seconds)\n' >> "$R/etc/default/grub"; chmod 640 "$R/etc/default/grub"
gi=$(stat -c %i "$R/etc/default/grub"); rc=$(run --apply)
[[ "$rc" == 0 && "$(stat -c %i "$R/etc/default/grub")" != "$gi" && "$(stat -c %a "$R/etc/default/grub")" == 640 ]] && grep -qx '# GRUB_TIMEOUT= is how long the menu waits (seconds)' "$R/etc/default/grub" \
  && [[ "$(grep -c '^GRUB_TIMEOUT=' "$R/etc/default/grub")" == 1 ]] && ! compgen -G "$R/etc/default/grub.p04c-1218.*" >/dev/null \
  && ok "bonus: /etc/default/grub replaced atomically (new inode, mode 640 kept), the prose comment untouched, one GRUB_TIMEOUT" || { bad "bonus atomic/prose rc=$rc"; cat "$R/etc/default/grub"; }
[[ "$(stat -c %a "$STATE")" == 700 && "$(stat -c %a "$STATE/files")" == 700 && "$(stat -c %a "$STATE/images")" == 700 ]] && ok "bonus: state dirs created 0700 (umask 077)" || bad "state dir modes: $(stat -c '%a %n' "$STATE" "$STATE/files" "$STATE/images")"

# ── Stage 1 T-0001 cycle 5 (SIGPIPE): a dead stdout never ends a run before its rollback ────────────────────
piped() {  # mode reader-quits-at-regex: prints the script's exit code
  rm -f "$T/rc"; { NYXUS_OS_ROOT="$R" bash "$SCRIPT" "$1" 2>&1; echo $? > "$T/rc"; } | sed -n "/$2/q"; cat "$T/rc"
}
closed() {  # mode: stdout and stderr are a pipe whose reader is already gone; prints the exit code
  python3 -c 'import os, subprocess, sys
r, w = os.pipe(); os.close(r)
print(subprocess.run(sys.argv[1:], stdout=w, stderr=w).returncode)' env NYXUS_OS_ROOT="$R" bash "$SCRIPT" "$1"
}
seed; touch "$T/mkinitcpio-slow" "$T/mkinitcpio-damage-fail"; orig=$(fp); rc=$(piped --apply '^-- mkinitcpio -P')
[[ $rc == 4 && "$(fp)" == "$orig" ]] && ! grep -q HALF-WRITTEN "$R/boot/initramfs-linux.img" \
  && ok "SIGPIPE (c): the reader quits, mkinitcpio half-writes an image and fails → rollback still runs: exit 4, every config and image as before (was 141, nothing restored)" \
  || bad "piped failing apply rc=$rc"
seed; touch "$T/mkinitcpio-slow"; rc=$(piped --apply '^-- mkinitcpio -P')
[[ $rc == 0 ]] && grep -q '^applied ' "$STATE/manifest" && grep -q 'overlay.ko' "$R/boot/initramfs-linux.img" \
  && ok "SIGPIPE: the reader quits during a good --apply → it finishes (exit 0, recorded as applied)" || bad "piped good apply rc=$rc"
seed; rc=$(run --apply); rc2=$(closed --undo)
[[ $rc == 0 && $rc2 == 0 && ! -e "$STATE" ]] && compgen -G "$STATE.undone-*" >/dev/null && ! grep -q grub-btrfs-overlayfs "$R/etc/mkinitcpio.conf" \
  && ok "SIGPIPE (b): --undo into a pipe nobody reads finishes (configs restored, state archived)" || bad "closed undo rc=$rc/$rc2"
hp=1; for h in say ok warn bad; do grep -E "^$h\(\) +\{ printf .*\|\| :; \}$" "$SCRIPT" >/dev/null || { hp=0; bad "$h() can still fail under set -e"; }; done
(( hp )) && ok "the output helpers (say/ok/warn/bad) cannot fail under set -e"
# kill -9 / power loss mid --apply (VER-0046): --undo never offers a backup that may be partial, and what it does offer
# is checked against the manifest and, run as printed, gives back exactly the original system
cut_cmds() { grep -E '^  sudo cp -a ' "$T/out" || true; }
run_cut_cmds() { local _s _c _a src dst; while read -r _s _c _a src dst; do cp -a -- "$R$src" "$R$dst"; done < <(cut_cmds); }
# (a) a state dir with no backup-complete marker (the shape cycle 6 advised a cp -a over /boot for)
seed; orig=$(fp); mkdir -p "$STATE/files/etc" "$STATE/images"; printf 'orig 644 %s /etc/default/grub\n' "$(printf 0%.0s {1..64})" > "$STATE/manifest"; rc=$(run --undo)
[[ $rc == 3 && "$(fp)" == "$orig" ]] && grep -q 'was cut off' "$T/out" && grep -q 'BEFORE it wrote anything' "$T/out" && [[ -z "$(cut_cmds)" ]] \
  && ! grep -qE 'cp -a|images/\. /boot' "$T/out" && grep -q "sudo mv /var/lib/nyxus/owner-steps/p04c-1218 /var/lib/nyxus/owner-steps/p04c-1218.cut-off" "$T/out" \
  && ok "VER-0046 (a): cut off before backup-complete → --undo refuses (3), says nothing changed, prints NO cp, only the move aside" || { bad "cut-off undo (a) rc=$rc"; show; }
# (b) the verifier's repro: kill -9 while backup_all copies initramfs-linux.img (an 8-byte backup is left behind)
seed; orig=$(fp); good_img=$(sha256sum "$R/boot/initramfs-linux.img" | cut -d' ' -f1)
rc=$(NYX_T_CP_KILL='/images/initramfs-linux\.img$' run_w --apply)
short=$(stat -c %s "$STATE/images/initramfs-linux.img" 2>&1)
rc2=$(run --undo)
[[ $rc == 137 && "$short" == 8 && $rc2 == 3 && "$(fp)" == "$orig" ]] && ! grep -q '^backup-complete ' "$STATE/manifest" && [[ -z "$(cut_cmds)" ]] && ! grep -q 'cp -a' "$T/out" \
  && [[ "$(sha256sum "$R/boot/initramfs-linux.img" | cut -d' ' -f1)" == "$good_img" ]] \
  && ok "VER-0046 (b): kill -9 mid image backup (8-byte backup left) → system untouched, --undo prints no cp, /boot/initramfs-linux.img intact" \
  || { bad "kill -9 mid backup: apply rc=$rc short=$short undo rc=$rc2"; show; }
# (c) kill -9 inside mkinitcpio (one image half-written): configs + images are listed, verified, and restore everything
seed; orig=$(fp); touch "$T/mkinitcpio-kill9"; rc=$(run --apply); rm -f "$T/mkinitcpio-kill9"
half=$(head -n 1 "$R/boot/initramfs-linux.img"); rc2=$(run --undo)
[[ $rc == 137 && "$half" == HALF-WRITTEN && $rc2 == 3 ]] && grep -q '^mkinitcpio-started ' "$STATE/manifest" \
  && [[ $(cut_cmds | grep -c '/images/') == 3 ]] && cut_cmds | grep -q ' /etc/default/grub$' && ! cut_cmds | grep -q ' /boot/grub/' \
  && grep -q 'matches the sha256 recorded' "$T/out" \
  && ok "VER-0046 (c): kill -9 mid mkinitcpio → --undo lists the 3 verified images + the configs, not grub.cfg (never replaced)" \
  || { bad "kill -9 mid mkinitcpio: apply rc=$rc half=$half undo rc=$rc2"; show; }
run_cut_cmds; [[ "$(fp)" == "$orig" ]] && ok "VER-0046 (c): running the printed list gives back every original file and mode" || bad "printed restore (c) did not give the original system back"
# (d) the same, but one image backup was damaged after it was taken: no restore list at all
seed; touch "$T/mkinitcpio-kill9"; rc=$(run --apply); rm -f "$T/mkinitcpio-kill9"
printf 'BAD' > "$STATE/images/initramfs-linux-lts.img"; rc2=$(run --undo)
[[ $rc == 137 && $rc2 == 3 && -z "$(cut_cmds)" ]] && grep -q 'initramfs-linux-lts.img does not match' "$T/out" && grep -q '1 of ' "$T/out" \
  && ok "VER-0046 (d): a backup that no longer matches its manifest sha256 → no restore list is printed at all" || { bad "damaged backup undo rc=$rc2"; show; }
# (e) kill -9 right after grub.cfg was renamed into place: grub.cfg and grub-btrfs.cfg join the (verified) list
seed; orig=$(fp); rc=$(NYX_T_MV_INT='/boot/grub/grub.cfg$' NYX_T_MV_SIG=KILL NYX_T_MV_INT_DONE="$T/mv-done" run_w --apply); rm -f "$T/mv-done"
newcfg=$(head -n 1 "$R/boot/grub/grub.cfg"); rc2=$(run --undo)
[[ $rc == 137 && "$newcfg" != "ORIGINAL grub.cfg" && $rc2 == 3 ]] && cut_cmds | grep -q 'files/boot/grub/grub.cfg /boot/grub/grub.cfg$' \
  && cut_cmds | grep -q ' /boot/grub/grub-btrfs.cfg$' \
  && ok "VER-0046 (e): kill -9 after the grub.cfg rename → grub.cfg + grub-btrfs.cfg are in the verified list" || { bad "kill -9 after grub.cfg: apply rc=$rc cfg=$newcfg undo rc=$rc2"; show; }
run_cut_cmds; [[ "$(fp)" == "$orig" ]] && ok "VER-0046 (e): running the printed list gives back every original file and mode" || bad "printed restore (e) did not give the original system back"
# (f) kill -9 right after /etc/default/grub was rewritten (before mkinitcpio): only configs, never an image
seed; orig=$(fp); rc=$(NYX_T_MV_INT='/etc/default/grub$' NYX_T_MV_SIG=KILL NYX_T_MV_INT_DONE="$T/mv-done" run_w --apply); rm -f "$T/mv-done"
rc2=$(run --undo)
[[ $rc == 137 && $rc2 == 3 ]] && grep -q '^backup-complete ' "$STATE/manifest" && ! grep -q '^mkinitcpio-started ' "$STATE/manifest" \
  && cut_cmds | grep -q ' /etc/default/grub$' && ! cut_cmds | grep -qE '/images/| /boot/' && grep -q 'never rebuilt' "$T/out" \
  && ok "VER-0046 (f): kill -9 before mkinitcpio → only the verified configs are listed, no image, no /boot file" || { bad "kill -9 before mkinitcpio: apply rc=$rc undo rc=$rc2"; show; }
run_cut_cmds; [[ "$(fp)" == "$orig" ]] && ok "VER-0046 (f): running the printed list gives back every original file and mode" || bad "printed restore (f) did not give the original system back"
# PRP-0027 (VER-0051): Ctrl-C / hangup / TERM to the WHOLE process group while mkinitcpio runs. The stand-in holds
# those signals (as a real build does) and writes to stderr after it: if tee died on the signal, that write fails.
pg_run() {  # SIG mode: the script in its own process group, the whole group signalled once mkinitcpio is running
  local p rc
  rm -f "$T/mk-started" "$T/mk-signalled" "$T/mk-finished"; touch "$T/mkinitcpio-hold"
  # (a background job starts with SIGINT ignored in a non-interactive shell: give the group the default back)
  NYXUS_OS_ROOT="$R" setsid env --default-signal=INT,TERM,HUP bash "$SCRIPT" "$2" > "$T/out" 2>&1 &
  p=$!
  for _ in $(seq 200); do [[ -e "$T/mk-started" ]] && break; sleep 0.05; done
  kill "-$1" -- "-$p"; : > "$T/mk-signalled"
  wait "$p"; rc=$?
  rm -f "$T/mkinitcpio-hold"
  echo "$rc"
}
for sig in INT HUP TERM; do
  seed; orig=$(fp); rc=$(pg_run "$sig" --apply)
  # --apply's INT trap is a handler, so tee got the DEFAULT disposition: unshielded, it died and the build failed at
  # its next write (the rollback came either way; the build was torn and its log cut short)
  [[ $rc == 4 && "$(fp)" == "$orig" && -e "$T/mk-finished" ]] && grep -q 'interrupted — rolling back' "$T/out" \
    && grep -qs '==> Building image from preset' "$STATE".rolledback-*/.tool-mkinitcpio.*.log \
    && ok "PRP-0027: SIG$sig to the group during --apply's mkinitcpio → the build finishes (its log complete), then the rollback (4, all as before)" \
    || { bad "pg apply SIG$sig rc=$rc"; show; }
  seed; rc0=$(run --apply); rc=$(pg_run "$sig" --undo)
  # --undo already IGNORES INT/TERM/HUP before mkinitcpio, and an ignored signal stays ignored in tee: this held before
  # PRP-0027 too, and must keep holding
  [[ $rc0 == 0 && $rc == 0 && ! -e "$STATE" && -e "$T/mk-finished" ]] && compgen -G "$STATE.undone-*" >/dev/null && ! grep -q grub-btrfs-overlayfs "$R/etc/mkinitcpio.conf" \
    && ! grep -q 'mkinitcpio -P failed' "$T/out" \
    && ok "PRP-0027: SIG$sig to the group during --undo's mkinitcpio → the undo finishes (0, configs back, state archived)" \
    || { bad "pg undo SIG$sig rc=$rc0/$rc"; show; }
done
grep -qF '"$@" 2>&1 | { trap '"''"' INT TERM HUP; exec tee -p -a -- "$log"; }' "$SCRIPT" && ok "run_tool: tee ignores INT/TERM/HUP" || bad "run_tool tee is not shielded"
# /var/lib/nyxus created by --apply keeps the normal mode (umask 077 is for the state dir only)
seed; rm -rf "$R/var/lib/nyxus"; rc=$(run --apply)
[[ $rc == 0 && "$(stat -c %a "$R/var/lib/nyxus")" == 755 && "$(stat -c %a "$R/var/lib/nyxus/owner-steps")" == 755 && "$(stat -c %a "$STATE")" == 700 ]] \
  && ok "a missing /var/lib/nyxus is created 0755 (only the state dir is 0700)" || bad "parent modes: $(stat -c '%a %n' "$R/var/lib/nyxus" "$R/var/lib/nyxus/owner-steps" "$STATE")"

echo "---- $PASS passed, $FAILN failed"
[[ $FAILN -eq 0 ]]
