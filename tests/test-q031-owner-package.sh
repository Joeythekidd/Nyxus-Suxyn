#!/usr/bin/env bash
# test-q031-owner-package.sh — machines/alienware/owner-steps/q031-dgpu-power install.sh / undo.sh (Q-031 r1, D6).
# SEALED PATH: a stub folder only (the few coreutils the scripts need, plus logging stand-ins for sudo and
# systemctl that never reach a real tool). A fake HOME and a fake ~/.local/bin. Nothing outside the temp dir is
# touched. Exit 0 = PASS.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PKG="$HERE/../machines/alienware/owner-steps/q031-dgpu-power"
T="$(mktemp -d "${TMPDIR:-/tmp}/q031-pkg.XXXXXX")" || exit 2
trap 'rm -rf "$T"' EXIT
PASS=0; FAILN=0
ok()  { echo "ok    $*"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $*"; FAILN=$((FAILN+1)); }
mkdir -p "$T/stub" "$T/home/.local/bin"
for t in sh cp install mv mkdir cat ls sed tail dirname printf grep sha256sum cut patch cmp mktemp chmod rm; do
    r=$(command -v "$t") || { echo "missing $t"; exit 2; }
    ln -s "$r" "$T/stub/$t"
done
for t in sudo systemctl pkexec; do
    printf '#!/bin/sh\necho "%s $*" >> "%s/stand-in.log"\nexit 0\n' "$t" "$T" > "$T/stub/$t"
    chmod 755 "$T/stub/$t"
done
BIN="$T/home/.local/bin"
printf '#!/bin/sh\n# orig desktop\n' > "$BIN/nyxus-desktop"; chmod 755 "$BIN/nyxus-desktop"
EXTRA=$(sha256sum "$BIN/nyxus-desktop" | cut -d' ' -f1)       # the fake original counts as a known version
run() { env -i PATH="$T/stub" HOME="$T/home" NYXUS_USER_BIN="$BIN" NYXUS_APP_DIR="$T/opt" \
            NYXUS_Q031_EXTRA_DESK_SHAS="$EXTRA" sh "$@"; }
# the launcher as it is BEFORE this item: the tree's file with the package's patch taken back out
mkdir -p "$T/opt/desktop"
TREE_PY="$HERE/../opt/nyxus/desktop/nyxus_desktop.py"
patch -R -s -f -o "$T/opt/desktop/nyxus_desktop.py" "$TREE_PY" < "$PKG/files/nyxus_desktop-q031.patch" \
    && [ "$(sha256sum "$T/opt/desktop/nyxus_desktop.py" | cut -d' ' -f1)" = f19946f53e46b8718f970d985d78269ba7f383d6b0ff29f56b472499eb5dc166 ] \
    && ok "the package patch is exactly the tree's launcher change (the tree without it is a version install.sh knows)" \
    || bad "patch vs tree"
PY="$T/opt/desktop/nyxus_desktop.py"

# an unknown launcher version: refused, nothing changed
cp "$PY" "$T/py.keep"; echo "# someone else's edit" >> "$PY"
out=$(run "$PKG/install.sh" --apply user-desktop 2>&1); rc=$?
[ $rc -eq 3 ] && grep -q "refused" <<<"$out" && [ ! -e "$BIN/nyxus-igpu-env" ] && [ ! -e "$PY.bak-q031" ] \
    && [ ! -e "$BIN/nyxus-desktop.bak-q031" ] && ! compgen -G "$T/opt/desktop/.[!.]*" >/dev/null && ! compgen -G "$T/opt/desktop/..?*" >/dev/null \
    && ok "unknown launcher version: refused, nothing changed" || bad "unknown launcher: rc=$rc $out"
cp "$T/py.keep" "$PY"
# an unknown nyxus-desktop: refused, nothing changed
cp "$BIN/nyxus-desktop" "$T/desk.keep"; echo "# edited" >> "$BIN/nyxus-desktop"
out=$(run "$PKG/install.sh" --apply user-desktop 2>&1); rc=$?
[ $rc -eq 3 ] && cmp -s "$PY" "$T/py.keep" && [ ! -e "$BIN/nyxus-igpu-env" ] \
    && ok "unknown nyxus-desktop: refused, launcher untouched" || bad "unknown desktop: rc=$rc $out"
cp "$T/desk.keep" "$BIN/nyxus-desktop"

out=$(run "$PKG/install.sh" --dry-run 2>&1)
[ ! -e "$BIN/nyxus-igpu-env" ] && grep -q "STEP 1" <<<"$out" && ok "dry run prints the plan and changes nothing" || bad "dry run: $out"

run "$PKG/install.sh" --apply user-desktop >/dev/null 2>&1
grep -q "orig desktop" "$BIN/nyxus-desktop.bak-q031" && [ -x "$BIN/nyxus-igpu-env" ] && cmp -s "$PY" "$TREE_PY" \
    && cmp -s "$PY.bak-q031" "$T/py.keep" \
    && ok "apply 1: originals backed up, launcher patched (= tree), wrapper installed" || bad "apply 1"
out=$(run "$PKG/install.sh" --apply user-desktop 2>&1)
grep -q "orig desktop" "$BIN/nyxus-desktop.bak-q031" && grep -q "already there; kept" <<<"$out" \
    && cmp -s "$PY.bak-q031" "$T/py.keep" && cmp -s "$PY" "$TREE_PY" && grep -q "already patched" <<<"$out" \
    && ok "apply 2: the backup is still the ORIGINAL (D6)" || bad "apply 2 overwrote the backup: $out"
run "$PKG/undo.sh" --apply user-desktop >/dev/null 2>&1
grep -q "orig desktop" "$BIN/nyxus-desktop" && [ ! -e "$BIN/nyxus-igpu-env" ] && [ -e "$BIN/nyxus-igpu-env.off" ] \
    && cmp -s "$PY" "$T/py.keep" \
    && ok "undo after two applies: original back, wrapper moved aside (nothing deleted)" || bad "undo"

run "$PKG/install.sh" --apply user-polkit >/dev/null 2>&1
[ -f "$T/home/.config/systemd/user/hyprpolkitagent.service.d/nyxus-igpu.conf" ] && grep -q "systemctl --user daemon-reload" "$T/stand-in.log" \
    && ok "user-polkit: drop-in + daemon-reload (stand-in)" || bad "user-polkit"
run "$PKG/undo.sh" --apply user-polkit >/dev/null 2>&1
[ -f "$T/home/.config/systemd/user/hyprpolkitagent.service.d/nyxus-igpu.conf.off" ] && ok "user-polkit undo: .off" || bad "user-polkit undo"
run "$PKG/install.sh" --apply root-s0ix >/dev/null 2>&1
grep -q "^sudo -n install" "$T/stand-in.log" && ok "root-s0ix only reaches the sudo stand-in" || bad "root-s0ix"
echo "q031 owner package: $PASS passed, $FAILN failed"
[ "$FAILN" -eq 0 ]
