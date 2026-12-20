#!/usr/bin/env bash
# test-q031c-owner-package.sh — machines/alienware/owner-steps/q031c-compositor-igpu install.sh / undo.sh.
# SANDBOX: NYXUS_ROOT = a temp root (so the scripts never call sudo), fake HOME, and a SEALED PATH: a stub folder
# with only the coreutils the scripts need plus logging stand-ins for sudo, pkexec, run0, doas, systemctl, pacman,
# paccache, flatpak, firewall-cmd, rfkill, nmcli, bluetoothctl that never reach a real tool. Exit 0 = PASS.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$HERE/.." && pwd)"
PKG="$SRC/machines/alienware/owner-steps/q031c-compositor-igpu"
T="$(mktemp -d "${TMPDIR:-/tmp}/q031c-pkg.XXXXXX")" || exit 2
trap 'rm -rf "$T"' EXIT
PASS=0; FAILN=0
ok()  { echo "ok    $*"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $*"; FAILN=$((FAILN+1)); }
mkdir -p "$T/stub" "$T/home" "$T/root/usr/local/bin" "$T/tmp"
for t in sh bash cp install mv mkdir cat sed dirname printf grep sha256sum cut patch cmp mktemp chmod rm python3; do
    r=$(type -P "$t") || { echo "missing $t"; exit 2; }
    ln -s "$r" "$T/stub/$t"
done
for t in sudo pkexec run0 doas systemctl pacman paccache flatpak firewall-cmd rfkill nmcli bluetoothctl; do
    printf '#!/bin/sh\necho "%s $*" >> "%s/stand-in.log"\nexit 1\n' "$t" "$T" > "$T/stub/$t"; chmod 755 "$T/stub/$t"
done
L="$T/root/usr/local/bin/nyxus-session-start"
BEFORE="$T/before"                  # the launcher as on nyxus/main-1204 = the tree's file without the block
patch -R -s -f -o - "$SRC/bin/nyxus-session-start" < "$PKG/files/nyxus-session-start-q031c.patch" > "$BEFORE"
[ "$(sha256sum "$BEFORE" | cut -d' ' -f1)" = 2ebdc8028c7be92f70a5c79403b6dbbc7624869e7189a2ea46a9e380a429e80a ] \
    && ok "the package patch is exactly the tree's launcher change on top of ship/main-1217 (P1-A11y1)" || bad "patch vs tree"
run() { env -i PATH="$T/stub" HOME="$T/home" TMPDIR="$T/tmp" NYXUS_ROOT="$T/root" NYXUS_Q031C_EXTRA_SHAS="${EXTRA:-}" sh "$@"; }
snap() { (cd "$T/root" && find . -type f -exec sha256sum {} + | sort); }

# 1. dry run changes nothing
cp "$BEFORE" "$L"; chmod 755 "$L"; s0=$(snap)
run "$PKG/install.sh" --dry-run > "$T/out" 2>&1
[ "$(snap)" = "$s0" ] && grep -q 'root-session' "$T/out" && ok "dry run prints the steps and changes nothing" || bad "dry run"

# 2. unknown launcher version: refused, nothing changed
echo "# someone else's edit" >> "$L"; s0=$(snap)
out=$(run "$PKG/install.sh" --apply root-session 2>&1); rc=$?
[ $rc -eq 3 ] && grep -q refused <<<"$out" && [ "$(snap)" = "$s0" ] && ok "unknown launcher refused, nothing changed" \
    || bad "unknown launcher: rc=$rc $out"

# 3. a foreign prime-run already in /usr/local/bin: refused, nothing changed
cp "$BEFORE" "$L"; printf '#!/bin/sh\n# not ours\n' > "$T/root/usr/local/bin/prime-run"; s0=$(snap)
out=$(run "$PKG/install.sh" --apply root-session 2>&1); rc=$?
[ $rc -eq 3 ] && grep -q 'prime-run already exists' <<<"$out" && [ "$(snap)" = "$s0" ] \
    && ok "foreign /usr/local/bin/prime-run refused, nothing changed" || bad "foreign prime-run: rc=$rc $out"
mv "$T/root/usr/local/bin/prime-run" "$T/foreign-prime-run"

# 4. apply on the main-1204 launcher
out=$(run "$PKG/install.sh" --apply root-session 2>&1); rc=$?
[ $rc -eq 0 ] && cmp -s "$L" "$SRC/bin/nyxus-session-start" && cmp -s "$L.bak-q031c" "$BEFORE" \
    && cmp -s "$T/root/usr/local/bin/nyxus-compositor-gpu" "$SRC/bin/nyxus-compositor-gpu" \
    && cmp -s "$T/root/usr/local/bin/prime-run" "$SRC/bin/prime-run" \
    && [ -x "$L" ] && [ -x "$T/root/usr/local/bin/nyxus-compositor-gpu" ] && [ -x "$T/root/usr/local/bin/prime-run" ] \
    && ok "apply: launcher == tree version, backup == original, both tools installed 0755" || bad "apply: rc=$rc $out"
{ compgen -G "$T/root/usr/local/bin/*q031c-new*" >/dev/null || compgen -G "$T/root/usr/local/bin/.*q031c-new*" >/dev/null; } && bad "temp file left behind" || ok "no temp files left in /usr/local/bin"

# 5. second apply: kept, backup still the ORIGINAL
s0=$(snap); out=$(run "$PKG/install.sh" --apply root-session 2>&1); rc=$?
[ $rc -eq 0 ] && grep -q 'already patched; kept' <<<"$out" && [ "$(snap)" = "$s0" ] && cmp -s "$L.bak-q031c" "$BEFORE" \
    && ok "re-apply: nothing changes, backup is still the original" || bad "re-apply: rc=$rc $out"

# 6. status
out=$(run "$PKG/install.sh" --status 2>&1)
grep -q 'launcher .*: patched' <<<"$out" && grep -q 'nyxus-compositor-gpu: installed (this version)' <<<"$out" \
    && ok "status reports patched + installed" || bad "status: $out"

# 7. undo: byte-for-byte back, tools moved aside (nothing deleted)
out=$(run "$PKG/undo.sh" --apply root-session 2>&1); rc=$?
[ $rc -eq 0 ] && cmp -s "$L" "$BEFORE" && [ ! -e "$L.bak-q031c" ] \
    && [ ! -e "$T/root/usr/local/bin/nyxus-compositor-gpu" ] && [ -e "$T/root/usr/local/bin/nyxus-compositor-gpu.off" ] \
    && [ ! -e "$T/root/usr/local/bin/prime-run" ] && [ -e "$T/root/usr/local/bin/prime-run.off" ] \
    && ok "undo: launcher byte-identical to before; tools kept as .off" || bad "undo: rc=$rc $out"

# 8. a launcher of the other known lineage (stands in for the live 12-05 file: a fake original made known by hook)
printf '#!/usr/bin/env bash\nset -euo pipefail\nSESSION_LOG=/dev/null\nif false; then\n  exec nyxus-hypr-launch >>"${SESSION_LOG}" 2>&1\nfi\n\n# Prefer the distro wrapper if present (Hyprland 0.55+), else bare binary.\n# Redirect all compositor output to the session log so the VT stays clean.\nif command -v start-hyprland >/dev/null 2>&1; then\n  exec start-hyprland\nfi\n' > "$L"
EXTRA=$(sha256sum "$L" | cut -d' ' -f1); cp "$L" "$T/other.orig"
rm -f "$T/root/usr/local/bin/"*.off
out=$(EXTRA=$EXTRA run "$PKG/install.sh" --apply root-session 2>&1); rc=$?
[ $rc -eq 0 ] && grep -q 'COMPOSITOR GPU (Q-031c' "$L" && bash -n "$L" && cmp -s "$L.bak-q031c" "$T/other.orig" \
    && ok "applies by context to an older launcher lineage (offset), result parses" || bad "other lineage: rc=$rc $out"
EXTRA=$EXTRA run "$PKG/undo.sh" --apply root-session >/dev/null 2>&1
cmp -s "$L" "$T/other.orig" && ok "undo restores that lineage byte for byte too" || bad "other lineage undo"

# 9. user-off / user-on (no root)
run "$PKG/undo.sh" --apply user-off >/dev/null 2>&1
[ "$(cat "$T/home/.config/nyxus/compositor-gpu")" = off ] && ok "user-off writes 'off' (no root)" || bad "user-off"
env -i HOME="$T/home" NYXUS_DRM_SYSFS="$T/none" python3 -I "$SRC/bin/nyxus-compositor-gpu" --json | grep -q '"pin": false' \
    && ok "helper honours it" || bad "helper vs off"
run "$PKG/undo.sh" --apply user-on >/dev/null 2>&1
[ ! -e "$T/home/.config/nyxus/compositor-gpu" ] && [ -e "$T/home/.config/nyxus/compositor-gpu.off" ] \
    && ok "user-on moves the file aside (kept as .off)" || bad "user-on"

[ ! -e "$T/stand-in.log" ] && ok "no sudo/pkexec/systemctl/package stand-in was ever called" \
    || { bad "stand-ins called"; cat "$T/stand-in.log"; }
echo "== $PASS passed, $FAILN failed"
[ "$FAILN" -eq 0 ]
