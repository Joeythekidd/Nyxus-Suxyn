#!/usr/bin/env bash
# Step 3b: the GRUB menu and the permanent "Nyxus (safe, text boot)" entry.
#
# The file name is historical: this step used to HIDE the menu (GRUB_TIMEOUT_STYLE=hidden, 1 s, Shift/Esc to open).
# P0-4c (2026-12-18) made the boot menu visible on every boot. The snapshot and recovery rows are only a safety net
# if people can see them, and a 1-second window for a key that UEFI keyboards often miss was not one. Running this
# step again used to hide the menu again and quietly undo P0-4c (PRP-0002). Now it sets the same visible menu as the
# ISO (calamares grubcfg.conf) and scripts/owner-boot-p04c-1218.sh:
#   GRUB_TIMEOUT_STYLE=menu, GRUB_TIMEOUT=5 (press an arrow key to stop the countdown),
#   active GRUB_HIDDEN_TIMEOUT / GRUB_HIDDEN_TIMEOUT_QUIET lines commented out (that deprecated scheme overrides the
#   style in grub-mkconfig's 00_header), and nothing else in /etc/default/grub touched.
# It still adds the PERMANENT top-level entry "Nyxus (safe, text boot)": no quiet, no splash, plain messages.
# /etc/default/grub is backed up first (first copy only, under /var/lib/nyxus-boot-earth). Running it twice is harmless.
. "$(dirname "$0")/_common.sh"
backup /etc/default/grub
f=/etc/default/grub
# set KEY=VALUE: replace every ACTIVE line, else append one. Commented examples are left as they are, so a file with
# both `#GRUB_TIMEOUT_STYLE=…` and `GRUB_TIMEOUT_STYLE=…` does not end up with two active lines.
setv() { if grep -qE "^$1=" "$f"; then sed -i -E "s|^$1=.*|$1=$2|" "$f"; else echo "$1=$2" >> "$f"; fi; }
setv GRUB_TIMEOUT_STYLE menu
setv GRUB_TIMEOUT 5
sed -i -E 's/^(GRUB_HIDDEN_TIMEOUT(_QUIET)?=.*)$/#\1   # off: overrides GRUB_TIMEOUT_STYLE (P0-4c)/' "$f"
install -m 755 "$HERE/41_nyxus_text" /etc/grub.d/41_nyxus_text
regrub
grep -c 'Nyxus (safe, text boot)' /boot/grub/grub.cfg
grep -m1 -oE 'timeout_style=[a-z]+' /boot/grub/grub.cfg || echo "note: no timeout_style line in grub.cfg (menu is GRUB's default)"
echo "done: menu shows for 5 s every boot. Undo: sudo $HERE/30-undo-grub-hidden.sh"
