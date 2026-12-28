#!/usr/bin/env bash
# test-p04c-boot-menu.sh — P0-4c pins on the SHIPPED ISO profile (what Calamares installs).
#   1. Both installed-system HOOKS lines (etc/mkinitcpio.conf + the conf.d winner 10-nyxus-plymouth.conf) carry
#      grub-btrfs-overlayfs as the LAST hook, keep `filesystems resume fsck` in that slot, and agree with each
#      other once plymouth's position (the one intended difference) is ignored. This is what the cited-but-missing
#      "gate 13s20" was meant to pin.
#   2. The hook can run: busybox init (`udev`, no `systemd`), and grub-btrfs (which ships the hook) + btrfs-progs
#      are in the ISO package list, so mkinitcpio on the target finds it.
#   3. grubcfg.conf keeps the menu out of sight in a normal start (PRP-0550): GRUB_TIMEOUT_STYLE "hidden", GRUB_TIMEOUT 1
#      (never 0: Esc would have no moment to count), no GRUB_HIDDEN_TIMEOUT*. RECOVERY.md and the user guide say how to
#      open it, and nothing in them still promises a menu that shows by itself on a new installation.
#   4. Nothing in the profile ships a GRUB script that blanks the console (color_normal=black/black, the
#      Alienware-local 01_nyxus_quiet) and the recovery generator 41_nyxus_recovery is shipped executable.
#   5. The FDE and hibernate wiring still compose with the new tail: nyxus-fde-wire --selftest against the shipped
#      profile passes (encrypt lands before filesystems), and nyxus-hibernate's HOOKS editor leaves the line alone.
# Exit 0 = PASS.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$HERE/.." && pwd)"
P="$SRC/iso-builder/profile/airootfs"
PKGS="$SRC/iso-builder/packages.x86_64"
BASE="$P/etc/mkinitcpio.conf"
DROP="$P/etc/mkinitcpio.conf.d/10-nyxus-plymouth.conf"
GRUBCFG="$P/etc/calamares/modules/grubcfg.conf"
PASS=0; FAILN=0
ok()  { echo "ok    $*"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $*"; FAILN=$((FAILN+1)); }

hooks_of() { grep -E '^[[:space:]]*HOOKS=\(' "$1" | tail -n 1 | sed -E 's/^[[:space:]]*HOOKS=\(//; s/\)[[:space:]]*$//'; }
last_hook() { awk '{print $NF}' <<<"$1"; }

# ── 1. the HOOKS pair ───────────────────────────────────────────────────────────────────────────────────────────
for f in "$BASE" "$DROP"; do
  rel=${f#"$SRC/"}
  [[ -f "$f" ]] || { bad "$rel missing"; continue; }
  n=$(grep -cE '^[[:space:]]*HOOKS=\(' "$f")
  [[ "$n" == 1 ]] && ok "$rel: exactly one active HOOKS= line" || bad "$rel: $n active HOOKS= lines (want 1)"
  h=$(hooks_of "$f")
  [[ "$(last_hook "$h")" == grub-btrfs-overlayfs ]] && ok "$rel: grub-btrfs-overlayfs is the LAST hook" \
    || bad "$rel: last hook is '$(last_hook "$h")': ($h)"
  n=$(grep -o 'grub-btrfs-overlayfs' <<<"$h" | wc -l)
  [[ "$n" == 1 ]] && ok "$rel: grub-btrfs-overlayfs listed once" || bad "$rel: grub-btrfs-overlayfs listed $n times (want 1)"
  [[ " $h " == *" block filesystems resume fsck grub-btrfs-overlayfs "* ]] \
    && ok "$rel: tail is 'block filesystems resume fsck grub-btrfs-overlayfs'" \
    || bad "$rel: tail order wrong: ($h)"
  [[ " $h " == *" udev "* && " $h " != *" systemd "* ]] && ok "$rel: busybox init (udev, no systemd) — run_latehook runs" \
    || bad "$rel: needs udev and no systemd hook for grub-btrfs-overlayfs: ($h)"
done
hb=$(hooks_of "$BASE"); hd=$(hooks_of "$DROP")
strip_ply() { tr ' ' '\n' <<<"$1" | grep -vx plymouth | tr '\n' ' '; }
[[ "$(strip_ply "$hb")" == "$(strip_ply "$hd")" ]] && ok "base and conf.d HOOKS agree apart from plymouth's slot" \
  || bad "HOOKS pair drifted: base=($hb) drop-in=($hd)"
[[ " $hd " == *" kms plymouth "* ]] && ok "10-nyxus-plymouth.conf: plymouth right after kms (WIP-618)" || bad "10-nyxus-plymouth.conf: plymouth not after kms: ($hd)"
# The conf.d winner: no later drop-in in the profile may override HOOKS (archiso.conf is removed on the target).
w=""; for f in "$P"/etc/mkinitcpio.conf.d/*.conf; do
  [[ "$(basename "$f")" == archiso.conf ]] && continue
  grep -qE '^[[:space:]]*HOOKS=\(' "$f" && w="$f"
done
[[ "$w" == "$DROP" ]] && ok "10-nyxus-plymouth.conf is the installed-system HOOKS winner" || bad "HOOKS winner on the target is '${w#"$SRC/"}', not 10-nyxus-plymouth.conf"
grep -qE 'rm -f /etc/mkinitcpio.conf.d/archiso.conf' "$P/etc/calamares/modules/shellprocess_initramfs.conf" \
  && ok "archiso.conf (live-only HOOKS) is removed on the target before the initramfs build" \
  || bad "shellprocess_initramfs.conf no longer removes archiso.conf: the live HOOKS would win on the target"

# ── 2. the hook exists on the target ───────────────────────────────────────────────────────────────────────────
pkg() { grep -qxE "[[:space:]]*$1[[:space:]]*" "$PKGS"; }
pkg grub-btrfs  && ok "packages.x86_64: grub-btrfs (ships the grub-btrfs-overlayfs initcpio hook)" || bad "packages.x86_64: grub-btrfs missing — mkinitcpio on the target would fail on an unknown hook"
pkg btrfs-progs && ok "packages.x86_64: btrfs-progs (the hook adds btrfs/btrfsck to the image)" || bad "packages.x86_64: btrfs-progs missing"
pkg mkinitcpio  && ok "packages.x86_64: mkinitcpio" || bad "packages.x86_64: mkinitcpio missing"
if [[ -f /usr/lib/initcpio/install/grub-btrfs-overlayfs ]]; then
  grep -qE 'add_module[[:space:]]+overlay' /usr/lib/initcpio/install/grub-btrfs-overlayfs \
    && ok "host grub-btrfs-overlayfs install hook adds the overlay module" || bad "host grub-btrfs-overlayfs install hook no longer adds overlay"
  grep -q 'run_latehook' /usr/lib/initcpio/hooks/grub-btrfs-overlayfs \
    && ok "host grub-btrfs-overlayfs runtime hook is a run_latehook (needs the busybox init)" || bad "host runtime hook changed shape: re-check the udev/systemd assumption"
else
  echo "note  host has no grub-btrfs installed: upstream hook shape not re-checked here"
fi

# ── 3. hidden menu on installs ──────────────────────────────────────────────────────────────────────────────────
defaults=$(sed -n '/^defaults:/,/^[^[:space:]#]/p' "$GRUBCFG")
style=$(sed -n -E 's/^[[:space:]]+GRUB_TIMEOUT_STYLE:[[:space:]]*"?([a-z]+)"?.*/\1/p' <<<"$defaults")
tmo=$(sed -n -E 's/^[[:space:]]+GRUB_TIMEOUT:[[:space:]]*"?([0-9]+)"?.*/\1/p' <<<"$defaults")
[[ "$style" == hidden ]] && ok "grubcfg.conf: GRUB_TIMEOUT_STYLE hidden" || bad "grubcfg.conf: GRUB_TIMEOUT_STYLE is '${style:-unset}' (want hidden)"
[[ "$tmo" == 1 ]] && ok "grubcfg.conf: GRUB_TIMEOUT 1 s (Esc still opens the menu)" || bad "grubcfg.conf: GRUB_TIMEOUT '${tmo:-unset}' (want 1)"
[[ "$(grep -cE '^[[:space:]]+GRUB_TIMEOUT(_STYLE)?:' "$GRUBCFG")" == 2 ]] && ok "grubcfg.conf: each of the two keys is there once" || bad "grubcfg.conf: a timeout key is there twice"
for f in "$P/usr/share/doc/nyxus/RECOVERY.md" "$SRC/docs/USER-GUIDE.md"; do
  t=$(tr -s ' \n' ' ' < "$f")
  [[ "$t" == *"stays out of sight"* && "$t" == *"**Esc** once"* ]] && ok "${f##*/}: says that Esc opens the menu" || bad "${f##*/}: does not say how to open the hidden menu"
  [[ "$t" != *"shows by itself for 5 seconds"* && "$t" == *"installed from the 2.0 image shows the menu for"* ]] && ok "${f##*/}: a menu that shows by itself is only said of the 2.0 image" || bad "${f##*/}: still promises a visible menu on a new installation"
done
grep -qE '^[[:space:]]+GRUB_HIDDEN_TIMEOUT' <<<"$defaults" && bad "grubcfg.conf: GRUB_HIDDEN_TIMEOUT* set (overrides the style)" || ok "grubcfg.conf: no GRUB_HIDDEN_TIMEOUT*"
grep -qE '^overwrite:[[:space:]]*true' "$GRUBCFG" && ok "grubcfg.conf: overwrite: true (defaults are the whole /etc/default/grub policy)" || bad "grubcfg.conf: overwrite is not true — a stale hidden style could survive"

# ── 4. no console-blanking GRUB script; recovery generator shipped ─────────────────────────────────────────────
blank=""; for d in "$P/etc/grub.d" "$P/etc/default"; do [[ -d "$d" ]] && blank+=$(grep -rlE 'color_normal=black/black' "$d" || true); done
[[ -z "$blank" ]] && ok "profile ships no GRUB script that sets color_normal=black/black" || bad "console-blanking GRUB script shipped: $blank"
[[ ! -e "$P/etc/grub.d/01_nyxus_quiet" ]] && ok "profile does not ship 01_nyxus_quiet" || bad "profile ships 01_nyxus_quiet"
[[ -x "$P/etc/grub.d/41_nyxus_recovery" ]] && ok "41_nyxus_recovery shipped executable (recovery submenu)" || bad "41_nyxus_recovery missing or not executable"

# ── 5. FDE + hibernate HOOKS editors still compose with the new tail ───────────────────────────────────────────
if out=$(bash "$SRC/bin/nyxus-fde-wire" --selftest "$P" 2>&1); then ok "nyxus-fde-wire --selftest on the shipped profile: PASS"
else bad "nyxus-fde-wire --selftest on the shipped profile failed:"; printf '%s\n' "$out" | sed 's/^/      /'; fi
cmp -s "$SRC/bin/nyxus-fde-wire" "$P/usr/local/bin/nyxus-fde-wire" && ok "nyxus-fde-wire: bin/ and airootfs copies identical" || bad "nyxus-fde-wire: bin/ and airootfs copies differ"
# Drive the FDE edit on a copy and check where the unlock hook lands relative to the new tail.
T="$(mktemp -d "${TMPDIR:-/tmp}/p04c-hooks.XXXXXX")" || exit 2
trap 'rm -rf "$T"' EXIT
cp "$DROP" "$T/h.conf"
sed -i -E "s/^(HOOKS=\([^)]*[( ])filesystems([ )])/\1encrypt filesystems\2/" "$T/h.conf"
h=$(hooks_of "$T/h.conf")
[[ " $h " == *" block encrypt filesystems resume fsck grub-btrfs-overlayfs "* ]] \
  && ok "FDE edit (nyxus-fde-wire's sed) keeps grub-btrfs-overlayfs last: ($h)" || bad "FDE edit broke the tail: ($h)"
# nyxus-hibernate: resume already present → its editor must report 'already' and change nothing.
if grep -q 'hooks_ensure_resume\|ensure_resume_hook\|hooks_has()' "$SRC/bin/nyxus-hibernate"; then
  if out=$(bash "$SRC/bin/nyxus-hibernate" --selftest 2>&1); then ok "nyxus-hibernate --selftest: PASS"
  else bad "nyxus-hibernate --selftest failed:"; printf '%s\n' "$out" | tail -n 15 | sed 's/^/      /'; fi
fi

echo "---- $PASS passed, $FAILN failed"
[[ $FAILN -eq 0 ]]
