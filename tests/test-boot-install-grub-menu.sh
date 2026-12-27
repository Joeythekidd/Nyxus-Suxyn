#!/usr/bin/env bash
# test-boot-install-grub-menu.sh — boot/install/30-grub-hidden.sh must keep the P0-4c visible menu (PRP-0002).
# Runs the real script in `unshare -rm` (fake root, no sudo): /etc/default, /etc/grub.d, /var/lib and /boot/grub are
# tmpfs-backed bind mounts of this test's own dirs, and grub-mkconfig is a stub on PATH that only writes a grub.cfg
# from the fake /etc/default/grub. Nothing on the real system is read for writing or changed. Exit 0 = PASS,
# 77 = SKIP (no user namespaces here).
# shellcheck disable=SC2015  # `check && ok … || bad …`: ok() always returns 0
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$HERE/../boot/install"
T="$(mktemp -d "${TMPDIR:-/tmp}/grubmenu.XXXXXX")" || exit 2
trap 'rm -rf "$T"' EXIT
PASS=0; FAILN=0
ok()  { echo "ok    $*"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $*"; FAILN=$((FAILN+1)); }
if ! unshare -rm true; then echo "SKIP: unshare -rm (user namespaces) is not available here"; exit 77; fi

mkdir -p "$T/bin" "$T/steps"
cp -a "$SRC/30-grub-hidden.sh" "$SRC/_common.sh" "$SRC/41_nyxus_text" "$T/steps/"
cat > "$T/bin/grub-mkconfig" <<'EOF'
#!/bin/bash
# stub: echo the values 00_header would use, plus one row per executable grub.d script
[ "$1" = -o ] || exit 2
. /etc/default/grub
{ echo "set timeout_style=${GRUB_TIMEOUT_STYLE:-menu}"; echo "set timeout=${GRUB_TIMEOUT:-5}"
  [ -n "${GRUB_HIDDEN_TIMEOUT:-}${GRUB_HIDDEN_TIMEOUT_QUIET:-}" ] && echo "HIDDEN-SCHEME-ACTIVE"
  for s in /etc/grub.d/*; do [ -x "$s" ] && echo "### $(basename "$s")"; done
  [ -x /etc/grub.d/41_nyxus_text ] && echo "menuentry 'Nyxus (safe, text boot)' {"; } > "$2"
EOF
chmod +x "$T/bin/grub-mkconfig"

# run <fixture-name> [times]: fresh fake root seeded with fixture $T/fx/<name>, run the step N times, keep the result
run() {
  local name=$1 times=${2:-1} r="$T/root-$1"
  mkdir -p "$r/default" "$r/grub.d" "$r/varlib" "$r/bootgrub"
  cp "$T/fx/$name" "$r/default/grub"
  unshare -rm bash -c '
    set -e; r=$1; times=$2; steps=$3; bin=$4
    mount --bind "$r/default" /etc/default; mount --bind "$r/grub.d" /etc/grub.d
    mount --bind "$r/varlib" /var/lib;      mount --bind "$r/bootgrub" /boot/grub
    for _ in $(seq "$times"); do PATH="$bin:/usr/bin:/bin" bash "$steps/30-grub-hidden.sh"; done
  ' _ "$r" "$times" "$T/steps" "$T/bin" > "$r/out" 2>&1
  echo $? > "$r/rc"
}
val() { grep -E "^$2=" "$T/root-$1/default/grub" | tail -1 | cut -d= -f2-; }
nact() { grep -cE "^$2=" "$T/root-$1/default/grub"; }

mkdir -p "$T/fx"
# what the old step left on the Alienware (live /etc/default/grub on 12-18, values only)
cat > "$T/fx/hidden" <<'EOF'
GRUB_DEFAULT=0
GRUB_TIMEOUT=1
GRUB_DISTRIBUTOR="Arch"
GRUB_CMDLINE_LINUX_DEFAULT="quiet splash loglevel=3"
GRUB_TIMEOUT_STYLE=hidden
GRUB_HIDDEN_TIMEOUT_QUIET=true
#GRUB_HIDDEN_TIMEOUT=3
GRUB_THEME="/usr/share/grub/themes/nyxus/theme.txt"
EOF
# stock Arch file: only commented examples of the style
printf 'GRUB_DEFAULT=0\nGRUB_TIMEOUT=5\n#GRUB_TIMEOUT_STYLE=menu\nGRUB_DISABLE_RECOVERY=true\n' > "$T/fx/stock"
# after scripts/owner-boot-p04c-1218.sh --apply
printf 'GRUB_DEFAULT=0\nGRUB_TIMEOUT=5\nGRUB_TIMEOUT_STYLE=menu\nGRUB_THEME="/usr/share/grub/themes/nyxus/theme.txt"\n' > "$T/fx/p04c"
# both an active hidden-timeout and a commented style example
printf 'GRUB_TIMEOUT=0\nGRUB_HIDDEN_TIMEOUT=2\n#GRUB_TIMEOUT_STYLE=countdown\nGRUB_TIMEOUT_STYLE=hidden\n' > "$T/fx/both"

# ── 1. the live hidden state is turned into the visible menu ───────────────────────────────────────
run hidden
[[ "$(cat "$T/root-hidden/rc")" == 0 ]] && ok "hidden → ran ok" || bad "hidden: rc $(cat "$T/root-hidden/rc"): $(tail -3 "$T/root-hidden/out")"
[[ "$(val hidden GRUB_TIMEOUT_STYLE)" == menu && "$(nact hidden GRUB_TIMEOUT_STYLE)" == 1 ]] && ok "hidden → GRUB_TIMEOUT_STYLE=menu (one active line)" || bad "style: $(grep STYLE "$T/root-hidden/default/grub")"
[[ "$(val hidden GRUB_TIMEOUT)" == 5 && "$(nact hidden GRUB_TIMEOUT)" == 1 ]] && ok "hidden → GRUB_TIMEOUT=5" || bad "timeout: $(grep '^GRUB_TIMEOUT=' "$T/root-hidden/default/grub")"
[[ "$(nact hidden GRUB_HIDDEN_TIMEOUT_QUIET)" == 0 ]] && grep -q '^#GRUB_HIDDEN_TIMEOUT_QUIET=true' "$T/root-hidden/default/grub" \
  && ok "hidden → GRUB_HIDDEN_TIMEOUT_QUIET commented out (kept, inactive)" || bad "hidden-quiet still active"
for k in GRUB_DEFAULT GRUB_DISTRIBUTOR GRUB_CMDLINE_LINUX_DEFAULT GRUB_THEME; do
  [[ "$(val hidden "$k")" == "$(grep -E "^$k=" "$T/fx/hidden" | cut -d= -f2-)" ]] && ok "hidden → $k untouched" || bad "$k changed"
done
grep -qx '#GRUB_HIDDEN_TIMEOUT=3' "$T/root-hidden/default/grub" && ok "an already-commented line is left byte-for-byte" || bad "commented line rewritten"
cmp -s "$T/fx/hidden" "$T/root-hidden/varlib/nyxus-boot-earth/grub.orig" && ok "backup of the original /etc/default/grub kept" || bad "no/incorrect backup"
c="$T/root-hidden/bootgrub/grub.cfg"
grep -qx 'set timeout_style=menu' "$c" && grep -qx 'set timeout=5' "$c" && ! grep -q HIDDEN-SCHEME-ACTIVE "$c" \
  && ok "regenerated grub.cfg: timeout_style=menu, timeout=5, no hidden scheme" || bad "grub.cfg: $(cat "$c")"
grep -q "Nyxus (safe, text boot)" "$c" && [[ -x "$T/root-hidden/grub.d/41_nyxus_text" ]] && ok "41_nyxus_text installed (0755) and its entry generated" || bad "41_nyxus_text missing"
grep -q 'done: menu shows for 5 s' "$T/root-hidden/out" && ok "says what it did" || bad "output: $(tail -2 "$T/root-hidden/out")"

# ── 2. stock file: style appended once, commented example untouched ────────────────────────────────
run stock
[[ "$(nact stock GRUB_TIMEOUT_STYLE)" == 1 && "$(val stock GRUB_TIMEOUT_STYLE)" == menu ]] && grep -qx '#GRUB_TIMEOUT_STYLE=menu' "$T/root-stock/default/grub" \
  && ok "stock → one active style line appended, example kept" || bad "stock: $(cat "$T/root-stock/default/grub")"

# ── 3. after P0-4c --apply: re-running the step changes NOTHING (the PRP-0002 regression) ──────────
run p04c 2
[[ "$(cat "$T/root-p04c/rc")" == 0 ]] && cmp -s "$T/fx/p04c" "$T/root-p04c/default/grub" \
  && ok "P0-4c state + step run twice → /etc/default/grub byte-identical (menu stays visible)" || bad "p04c changed: $(diff "$T/fx/p04c" "$T/root-p04c/default/grub")"

# ── 4. active GRUB_HIDDEN_TIMEOUT and duplicate style lines ────────────────────────────────────────
run both 2
[[ "$(nact both GRUB_HIDDEN_TIMEOUT)" == 0 && "$(nact both GRUB_TIMEOUT_STYLE)" == 1 && "$(val both GRUB_TIMEOUT_STYLE)" == menu && "$(val both GRUB_TIMEOUT)" == 5 ]] \
  && grep -qx '#GRUB_TIMEOUT_STYLE=countdown' "$T/root-both/default/grub" \
  && ok "active GRUB_HIDDEN_TIMEOUT off, one style line, example kept" || bad "both: $(cat "$T/root-both/default/grub")"
[[ "$(grep -c 'overrides GRUB_TIMEOUT_STYLE' "$T/root-both/default/grub")" == 1 ]] && ok "running twice does not stack comments" || bad "comments stacked: $(cat "$T/root-both/default/grub")"

# ── 5. never sets the hidden style back, anywhere in the step ──────────────────────────────────────
! grep -nE '^[^#]*setv +GRUB_TIMEOUT_STYLE +hidden|setv +GRUB_HIDDEN' "$SRC/30-grub-hidden.sh" && ok "no code path re-hides the menu" || bad "re-hide still in the step"

echo "---- $PASS passed, $FAILN failed"
[[ $FAILN -eq 0 ]]
