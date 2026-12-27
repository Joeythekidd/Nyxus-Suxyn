#!/usr/bin/env bash
# test-owner-dgpu-p02c.sh — scripts/owner-dgpu-p02c-1218.sh in a fake root (NYXUS_OS_ROOT), never the real system.
# Stand-ins on PATH log any call to nvidia-smi / modprobe / rmmod / systemctl / mkinitcpio: the step must make none.
# Exit 0 = PASS.
# shellcheck disable=SC2015  # `check && ok … || bad …`: ok() always returns 0
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
S="$REPO/scripts/owner-dgpu-p02c-1218.sh"
T="$(mktemp -d "${TMPDIR:-/tmp}/p02c.XXXXXX")" || exit 2
trap 'rm -rf "$T"' EXIT
PASS=0; FAILN=0
ok()  { echo "ok    $*"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $*"; FAILN=$((FAILN+1)); }
sha() { sha256sum "$1" | cut -d' ' -f1; }
Q="$REPO/machines/alienware/owner-steps/q031-dgpu-power"

mkdir -p "$T/bin"
for tool in nvidia-smi modprobe rmmod systemctl mkinitcpio; do
  printf '#!/bin/bash\necho "%s $*" >> "%s/forbidden.log"\nexit 0\n' "$tool" "$T" > "$T/bin/$tool"
done
chmod 755 "$T"/bin/*
export PATH="$T/bin:$PATH"

seed() {
  X="$T/x-$1"; R="$X/root"; H="$X/home"; rm -rf "$X"
  mkdir -p "$R"/{usr/local/bin,opt/nyxus/desktop,etc/modprobe.d,usr/lib/modprobe.d,etc/mkinitcpio.conf.d,sys/power,var/lib/nyxus} \
           "$R/etc/systemd/system/systemd-suspend.service.wants" "$R/etc/systemd/system/systemd-hibernate.service.wants" \
           "$H/.config/systemd/user/hyprpolkitagent.service.d"
  printf '#!/bin/sh\n_igpu="$(dirname "$(readlink -f "$0")")/nyxus-igpu-env"\n[ -x "$_igpu" ] || _igpu=""\n' > "$R/usr/local/bin/nyxus-desktop"
  chmod 755 "$R/usr/local/bin/nyxus-desktop"
  printf 'import os\n_IGPU_VARS = (("__EGL_VENDOR_LIBRARY_FILENAMES", "NYXUS_IGPU_ORIG_EGL"),)\n\ndef _child_env(base=None) -> dict:\n    return {}\n' > "$R/opt/nyxus/desktop/nyxus_desktop.py"
  printf 'options nvidia_drm modeset=1\noptions nvidia NVreg_PreserveVideoMemoryAllocations=1 NVreg_TemporaryFilePath=/var/tmp\n' > "$R/etc/modprobe.d/nvidia.conf"
  printf '# RTD3\noptions nvidia NVreg_DynamicPowerManagement=0x02\n' > "$R/etc/modprobe.d/nvidia-rtd3.conf"
  printf 'blacklist nouveau\noptions nvidia NVreg_TemporaryFilePath=/var/tmp\n' > "$R/usr/lib/modprobe.d/nvidia-utils.conf"
  ln -s /usr/lib/systemd/system/nvidia-suspend.service "$R/etc/systemd/system/systemd-suspend.service.wants/nvidia-suspend.service"
  ln -s /usr/lib/systemd/system/nvidia-resume.service "$R/etc/systemd/system/systemd-suspend.service.wants/nvidia-resume.service"
  printf 'MODULES=(i915 amdgpu nvidia nvidia_modeset nvidia_uvm nvidia_drm) # comment\nHOOKS=(base udev)\n' > "$R/etc/mkinitcpio.conf"
  printf 'MODULES=(amdgpu nvidia nvidia_modeset)\n' > "$R/etc/mkinitcpio.conf.d/20-nyxus-hardware.conf"
  printf 'MODULES=(amdgpu)\n' > "$R/etc/mkinitcpio.conf.d/30-nyxus-lean-early.conf"
  echo '[s2idle]' > "$R/sys/power/mem_sleep"
  cp "$Q/files/hyprpolkitagent-igpu.conf" "$H/.config/systemd/user/hyprpolkitagent.service.d/nyxus-igpu.conf"
  rm -f "$T/forbidden.log"
}
ST() { printf '%s' "$R/var/lib/nyxus/owner-steps/p02c-1218"; }
fp() { (cd "$R" && find . -path ./var/lib/nyxus/owner-steps -prune -o \( -type f -o -type l \) -printf '%m %p %l\n' | sort | while read -r m p l; do
        if [[ -f "$p" && ! -L "$p" ]]; then printf '%s %s %s\n' "$m" "$(sha256sum "$p" | cut -d' ' -f1)" "$p"; else printf 'L %s %s\n' "$p" "$l"; fi; done); }
run() { NYXUS_OS_ROOT="$R" NYXUS_P02C_USER_HOME="$H" bash "$S" "$@" > "$T/out" 2>&1; echo $?; }
show() { sed 's/^/      | /' "$T/out"; }
IGPU=$(sha "$REPO/bin/nyxus-igpu-env"); DOC=$(sha "$REPO/bin/nyxus-dgpu-doctor"); S0IX=$(sha "$Q/files/nvidia-s0ix.conf")
no_temps() { [[ -z "$(find "$R" -name '.*p02c-1218*' -print -quit)" ]]; }
forbidden_none() { [[ ! -s "$T/forbidden.log" ]]; }

# ── 1. dry run, apply, again, undo ─────────────────────────────────────────────────────────────────
seed a; orig=$(fp); rc=$(run --dry-run)
[[ $rc == 0 && "$(fp)" == "$orig" && ! -e "$(ST)" ]] && [[ $(grep -c 'will be CREATED' "$T/out") == 3 ]] && grep -q 'polkit agent drop-in (user) is in place' "$T/out" \
  && ok "dry run: 3 files to create, every check green, nothing written" || { bad "dry run rc=$rc"; show; }
rc=$(run)
[[ $rc == 0 ]] && grep -q 'dry run OK' "$T/out" && ok "no argument = --dry-run" || bad "default mode rc=$rc"
rc=$(run --apply)
[[ $rc == 0 && "$(sha "$R/usr/local/bin/nyxus-igpu-env")" == "$IGPU" && "$(sha "$R/usr/local/bin/nyxus-dgpu-doctor")" == "$DOC" && "$(sha "$R/etc/modprobe.d/nvidia-s0ix.conf")" == "$S0IX" ]] \
  && [[ "$(stat -c %a "$R/usr/local/bin/nyxus-igpu-env")" == 755 && "$(stat -c %a "$R/usr/local/bin/nyxus-dgpu-doctor")" == 755 && "$(stat -c %a "$R/etc/modprobe.d/nvidia-s0ix.conf")" == 644 ]] \
  && ok "--apply: the 3 files installed with the pinned bytes and modes 0755/0755/0644" || { bad "apply rc=$rc"; show; }
after=$(fp)
[[ "$(grep -vE 'nyxus-igpu-env|nyxus-dgpu-doctor|nvidia-s0ix.conf' <<<"$after")" == "$orig" ]] && no_temps && [[ $(wc -l < "$(ST)/installed") == 3 ]] \
  && ok "--apply changed nothing else, left no temp file, recorded 3 installed files" || bad "apply side effects"
[[ "$(stat -c %a "$(ST)")" == 700 ]] && ok "state dir is 0700" || bad "state dir mode $(stat -c %a "$(ST)")"
grep -q 'RESTART' "$T/out" && grep -q 'Nothing was restarted' "$T/out" && ok "--apply says what takes effect when (restart for S0ix)" || bad "apply message"
rc=$(run --apply); [[ $rc == 3 && "$(fp)" == "$after" ]] && grep -q 'already applied' "$T/out" && ok "--apply twice: refused (3), nothing changed" || bad "second apply rc=$rc"
rc=$(run --dry-run); [[ $rc == 0 ]] && [[ $(grep -c 'already this version' "$T/out") == 3 ]] && ok "dry run after --apply: all 3 already in place" || { bad "dry after apply rc=$rc"; show; }
rc=$(run --undo)
[[ $rc == 0 && "$(fp)" == "$orig" && ! -e "$(ST)" ]] && compgen -G "$(ST).undone-*/removed-by-undo/etc/modprobe.d/nvidia-s0ix.conf" >/dev/null \
  && ok "--undo: the 3 files moved into the archived state dir, the tree is exactly as before" || { bad "undo rc=$rc"; show; }
rc=$(run --undo); [[ $rc == 3 ]] && ok "--undo with nothing applied: refused (3)" || bad "undo twice rc=$rc"
forbidden_none && ok "no nvidia-smi / modprobe / rmmod / systemctl / mkinitcpio call in dry run, apply or undo" || bad "forbidden calls: $(cat "$T/forbidden.log")"

# ── 2. usage ────────────────────────────────────────────────────────────────────────────────────────
seed u; orig=$(fp); u=1
for args in "--apply --undo" "--dry-run extra" "--bogus" ""; do
  # shellcheck disable=SC2086  # split on purpose
  if [[ -z "$args" ]]; then rc=$(run ""); else rc=$(run $args); fi
  [[ $rc == 2 && "$(fp)" == "$orig" ]] || { u=0; bad "args '$args' rc=$rc"; }
done; (( u )) && ok "two modes, an unknown mode, an empty \"\" argument: usage, exit 2, nothing changed"

# ── 3. refusals before anything changes (rc 3, tree identical, no state dir) ─────────────────────────
refused() {  # name  expect-pattern
  local rc; orig=$(fp); rc=$(run --apply)
  if [[ $rc == 3 && "$(fp)" == "$orig" && ! -e "$(ST)" ]] && grep -q -- "$2" "$T/out"; then ok "refused: $1"; else bad "$1 rc=$rc"; show; fi
}
seed r1; echo other > "$R/usr/local/bin/nyxus-igpu-env"; refused "a different nyxus-igpu-env already there" 'not absent'
seed r2; echo 'options nvidia NVreg_EnableS0ixPowerManagement=0' > "$R/etc/modprobe.d/zz-mine.conf"; refused "S0ix already set in another file" 'already set elsewhere'
seed r3; echo 'options nvidia NVreg_S0ixPowerManagementVideoMemoryThreshold=256' >> "$R/usr/lib/modprobe.d/nvidia-utils.conf"; refused "an S0ix threshold set in /usr/lib/modprobe.d" 'already set elsewhere'
seed r4; printf 'options nvidia_drm modeset=1\n' > "$R/etc/modprobe.d/nvidia.conf"; refused "no NVreg_PreserveVideoMemoryAllocations=1" 'PreserveVideoMemoryAllocations=1 is not set'
seed r4b; printf 'options nvidia NVreg_TemporaryFilePath=/var/tmp # NVreg_PreserveVideoMemoryAllocations=1\n' > "$R/etc/modprobe.d/nvidia.conf"; refused "PreserveVideoMemoryAllocations=1 only in a comment" 'PreserveVideoMemoryAllocations=1 is not set'
seed r5; rm "$R/etc/systemd/system/systemd-suspend.service.wants/nvidia-suspend.service"; refused "nvidia-suspend.service not enabled" 'nvidia-suspend.service is not enabled'
seed r6; rm "$R/etc/mkinitcpio.conf.d/30-nyxus-lean-early.conf"; refused "nvidia in the initramfs (last MODULES= wins)" 'loaded from the initramfs'
seed r7; printf 'def other():\n    pass\n' > "$R/opt/nyxus/desktop/nyxus_desktop.py"; refused "the desktop launcher lacks _child_env" 'lacks _child_env'
seed r8; printf '#!/bin/sh\nexec python3 app.py\n' > "$R/usr/local/bin/nyxus-desktop"; refused "nyxus-desktop does not use nyxus-igpu-env" 'does not use nyxus-igpu-env'
seed r9; chmod 000 "$R/etc/modprobe.d/nvidia-rtd3.conf"
if [[ "$(id -u)" -ne 0 ]]; then refused "an unreadable modprobe.d file" 'cannot read'; fi; chmod 644 "$R/etc/modprobe.d/nvidia-rtd3.conf"
seed m0; printf 'MODULES=()\n' > "$R/etc/mkinitcpio.conf.d/30-nyxus-lean-early.conf"; rc=$(run --dry-run)
[[ $rc == 0 ]] && grep -q 'initramfs MODULES=())' "$T/out" && ok "an empty MODULES=() in a later file clears nvidia (not refused)" || { bad "MODULES=() rc=$rc"; show; }
seed m1; rm "$H/.config/systemd/user/hyprpolkitagent.service.d/nyxus-igpu.conf"; rc=$(run --dry-run)
[[ $rc == 0 ]] && grep -q 'WARN  the polkit agent drop-in is not in place' "$T/out" && ok "no polkit user drop-in: a warning naming the user step, not a refusal" || { bad "polkit warn rc=$rc"; show; }
# symlinks anywhere on the way
for d in usr/local/bin usr/local etc/modprobe.d var/lib/nyxus; do
  seed "l-${d//\//-}"; mv "$R/$d" "$T/real-${d//\//-}"; ln -s "$T/real-${d//\//-}" "$R/$d"
  before=$(cd "$T/real-${d//\//-}" && find . -printf '%m %s %p\n' | sort | sha256sum); rc=$(run --apply)
  after=$(cd "$T/real-${d//\//-}" && find . -printf '%m %s %p\n' | sort | sha256sum)
  [[ $rc == 3 && "$before" == "$after" ]] && grep -q 'is a symlink' "$T/out" || { bad "symlinked /$d rc=$rc"; show; continue; }
done; ok "a symlinked parent (/usr/local/bin, /usr/local, /etc/modprobe.d, /var/lib/nyxus): refused, nothing written through it"
seed l-tgt; ln -s "$T/victim" "$R/etc/modprobe.d/nvidia-s0ix.conf"; refused "the target is a dangling symlink" 'is symlink'
seed l-st; mkdir -p "$R/var/lib/nyxus/owner-steps" "$T/elsewhere"; ln -s "$T/elsewhere" "$(ST)"; rc=$(run --apply)
[[ $rc == 3 && -z "$(ls -A "$T/elsewhere")" ]] && ok "a symlinked state dir: refused, nothing written through it" || bad "state symlink rc=$rc"
# the fake root itself
if [[ "$(id -u)" -ne 0 ]]; then
  seed rr; ln -s / "$T/rootlink"; ln -s "$R" "$T/fakelink"; relroot=$(realpath --relative-to="$T" /); b=1
  for v in / /// /. /./ /tmp/.. "$T/rootlink" "$T/rootlink/" "$relroot" "$T/no-such-dir" "$T/fakelink"; do
    rc=$(cd "$T" && NYXUS_OS_ROOT="$v" bash "$S" --apply > "$T/out" 2>&1; echo $?)
    [[ $rc == 3 ]] && grep -q 'is not a fake root' "$T/out" || { b=0; bad "NYXUS_OS_ROOT='$v' rc=$rc: $(cat "$T/out")"; }
  done
  (( b )) && ok "NYXUS_OS_ROOT = / /// /. /./ /tmp/.. a link to / (and with /) a relative / a missing dir a link to a fake root: refused (3)"
  rc=$(env -u NYXUS_OS_ROOT NYXUS_P02C_USER_HOME=/tmp bash "$S" --dry-run > "$T/out" 2>&1; echo $?)
  [[ $rc == 3 ]] && grep -q 'NYXUS_P02C_USER_HOME is set' "$T/out" && ok "on the real root the test-only NYXUS_P02C_USER_HOME is refused" || { bad "user home override rc=$rc"; show; }
  rc=$(env -u NYXUS_OS_ROOT -u NYXUS_P02C_USER_HOME bash "$S" --apply > "$T/out" 2>&1; echo $?)
  [[ $rc == 2 ]] && grep -q 'with sudo' "$T/out" && ok "real root --apply without root: exit 2, sudo (before any check)" || { bad "non-root real apply rc=$rc"; show; }
fi
seed cn; rc=$(NYXUS_OS_ROOT="$R/./etc/.." NYXUS_P02C_USER_HOME="$H" bash "$S" --apply > "$T/out" 2>&1; echo $?)
[[ $rc == 0 && "$(sha "$R/etc/modprobe.d/nvidia-s0ix.conf")" == "$S0IX" ]] && ok "a fake root given as \$R/./etc/.. is made canonical and works" || { bad "canonical rc=$rc"; show; }

# ── 4. failures during --apply: everything this run created goes aside again ───────────────────────
mkdir -p "$T/inst-fail" "$T/inst-term" "$T/inst-corrupt"
cat > "$T/inst-fail/install" <<'EOF'
#!/bin/bash
n=$(cat "$NYX_T_CNT" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$NYX_T_CNT"
if (( n == 2 )); then for a; do last=$a; done; echo partial > "$last"; echo "install: write error" >&2; exit 1; fi
exec /usr/bin/install "$@"
EOF
cat > "$T/inst-term/install" <<'EOF'
#!/bin/bash
n=$(cat "$NYX_T_CNT" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$NYX_T_CNT"
(( n == 2 )) && kill -TERM "$PPID"
exec /usr/bin/install "$@"
EOF
cat > "$T/inst-corrupt/install" <<'EOF'
#!/bin/bash
n=$(cat "$NYX_T_CNT" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$NYX_T_CNT"
if (( n == 2 )); then printf 'garbage line\n' >> "$NYXUS_OS_ROOT/var/lib/nyxus/owner-steps/p02c-1218/applied"; exit 1; fi
exec /usr/bin/install "$@"
EOF
chmod 755 "$T"/inst-*/install
seed f1; orig=$(fp); rc=$(NYX_T_CNT="$T/cnt-f1" PATH="$T/inst-fail:$PATH" run --apply)
[[ $rc == 4 && "$(fp)" == "$orig" && ! -e "$(ST)" ]] && no_temps && compgen -G "$(ST).failed-*/rolled-back-*/usr/local/bin/nyxus-igpu-env" >/dev/null \
  && ok "the 2nd install fails: exit 4, the 1st file moved aside, no temp left, tree exactly as before" || { bad "install fail rc=$rc $(find "$R" -name '.*p02c*')"; show; }
seed f2; orig=$(fp); rc=$(NYX_T_CNT="$T/cnt-f2" PATH="$T/inst-term:$PATH" run --apply)
[[ $rc == 4 && "$(fp)" == "$orig" ]] && grep -q 'interrupted' "$T/out" && no_temps && ok "TERM during --apply: the same put-back, exit 4, no temp left" || { bad "TERM rc=$rc"; show; }
seed f3; rc=$(NYX_T_CNT="$T/cnt-f3" PATH="$T/inst-corrupt:$PATH" run --apply)
[[ $rc == 5 ]] && grep -q 'unknown line in' "$T/out" && grep -q 'PUT-BACK INCOMPLETE' "$T/out" && ok "an unknown line in the applied list fails CLOSED: exit 5, not 'put back'" || { bad "corrupt applied rc=$rc"; show; }

# ── 5. --undo refusals and shield ───────────────────────────────────────────────────────────────────
seed v1; run --apply >/dev/null; echo '# mine' >> "$R/etc/modprobe.d/nvidia-s0ix.conf"; after=$(fp); rc=$(run --undo)
[[ $rc == 3 && "$(fp)" == "$after" && -e "$(ST)" ]] && grep -q 'changed or missing after --apply' "$T/out" && ok "--undo refuses when a file changed after --apply (nothing moved)" || { bad "undo changed rc=$rc"; show; }
seed v2; run --apply >/dev/null; mkdir -p "$T/rbu"; ln -s "$T/rbu" "$(ST)/removed-by-undo"; after=$(fp); rc=$(run --undo)
[[ $rc == 3 && "$(fp)" == "$after" && -z "$(ls -A "$T/rbu")" ]] && ok "--undo refuses a symlinked removed-by-undo (nothing moved through it)" || { bad "undo symlink rc=$rc"; show; }
seed v3; run --apply >/dev/null; printf '%s /etc/passwd\n' "$(printf 0%.0s {1..64})" >> "$(ST)/installed"; after=$(fp); rc=$(run --undo)
[[ $rc == 3 && "$(fp)" == "$after" ]] && grep -q 'is not a file this step installs' "$T/out" && ok "--undo refuses an installed list naming a file it never installs" || { bad "undo foreign rc=$rc"; show; }
mkdir -p "$T/mv-term"
cat > "$T/mv-term/mv" <<'EOF'
#!/bin/bash
[[ -e "$NYX_T_ONCE" ]] || { touch "$NYX_T_ONCE"; kill -TERM "$PPID"; }
exec /usr/bin/mv "$@"
EOF
chmod 755 "$T/mv-term/mv"
seed v4; orig=$(fp); run --apply >/dev/null; rc=$(NYX_T_ONCE="$T/once-v4" PATH="$T/mv-term:$PATH" run --undo)
[[ $rc == 0 && "$(fp)" == "$orig" && ! -e "$(ST)" ]] && ok "TERM during --undo is held: it finishes (all 3 moved, state archived)" || { bad "undo TERM rc=$rc"; show; }

# ── 5b. a dead stdout (| tee + Ctrl-C, a reader that quits) never ends a run half way (SIGPIPE) ──────────
closed() {  # mode: stdout and stderr are a pipe whose reader is already gone; prints the exit code
  python3 -c 'import os, subprocess, sys
r, w = os.pipe(); os.close(r)
print(subprocess.run(sys.argv[1:], stdout=w, stderr=w).returncode)' env NYXUS_OS_ROOT="$R" NYXUS_P02C_USER_HOME="$H" bash "$S" "$1"
}
mkdir -p "$T/inst-slowfail"
cat > "$T/inst-slowfail/install" <<'EOF'
#!/bin/bash
n=$(cat "$NYX_T_CNT" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$NYX_T_CNT"
if (( n == 2 )); then sleep 1; echo "install: No space left on device" >&2; exit 1; fi
exec /usr/bin/install "$@"
EOF
chmod 755 "$T/inst-slowfail/install"
seed pp1; orig=$(fp); rm -f "$T/rc"
{ NYX_T_CNT="$T/cnt-pp1" PATH="$T/inst-slowfail:$PATH" NYXUS_OS_ROOT="$R" NYXUS_P02C_USER_HOME="$H" bash "$S" --apply 2>&1; echo $? > "$T/rc"; } | sed -n '/^== APPLY/q'
rc=$(cat "$T/rc")
[[ $rc == 4 && "$(fp)" == "$orig" ]] && no_temps && ok "SIGPIPE: the reader quits, then an install fails → the put-back still runs (exit 4, tree as before; was 141)" || bad "piped failing apply rc=$rc"
seed pp2; rm -f "$T/rc"
{ NYX_T_CNT="$T/cnt-pp2" PATH="$T/inst-term:$PATH" NYXUS_OS_ROOT="$R" NYXUS_P02C_USER_HOME="$H" bash "$S" --apply 2>&1; echo $? > "$T/rc"; } | sed -n '/^== APPLY/q'
rc=$(cat "$T/rc"); [[ $rc == 4 ]] && no_temps && ok "SIGPIPE + TERM (| tee, then Ctrl-C): exit 4 with the put-back" || bad "piped TERM rc=$rc"
seed pp3; orig=$(fp); run --apply >/dev/null; rc=$(closed --undo)
[[ $rc == 0 && "$(fp)" == "$orig" && ! -e "$(ST)" ]] && ok "SIGPIPE: --undo into a pipe nobody reads finishes (all 3 moved, state archived)" || bad "closed undo rc=$rc"
hp=1; for h in say ok warn bad; do grep -E "^$h\(\) +\{ printf .*\|\| :; \}$" "$S" >/dev/null || { hp=0; bad "$h() can still fail under set -e"; }; done
(( hp )) && ok "the output helpers (say/ok/warn/bad) cannot fail under set -e"

# ── 6. pins ─────────────────────────────────────────────────────────────────────────────────────────
grep -qF "$IGPU" "$S" && grep -qF "$DOC" "$S" && grep -qF "$S0IX" "$S" && grep -qF "$(sha "$Q/files/hyprpolkitagent-igpu.conf")" "$S" \
  && ok "pins: nyxus-igpu-env, nyxus-dgpu-doctor, nvidia-s0ix.conf, the polkit drop-in match the repo" || bad "a pin is stale"
! grep -nE '2>/dev/null' "$S" && ok "no stderr hidden in the owner script" || bad "stderr hidden"

echo "---- $PASS passed, $FAILN failed"
[[ $FAILN -eq 0 ]]
