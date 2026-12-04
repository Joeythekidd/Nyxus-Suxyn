#!/usr/bin/env bash
# Step 3b: GRUB menu hidden (no GRUB text). Hold Shift or tap Esc during the 1-second wait to open it.
# Adds a PERMANENT top-level entry "Nyxus (safe, text boot)": no quiet, no splash, plain messages.
. "$(dirname "$0")/_common.sh"
backup /etc/default/grub
f=/etc/default/grub
setv() { if grep -qE "^#?$1=" $f; then sed -i -E "s|^#?$1=.*|$1=$2|" $f; else echo "$1=$2" >> $f; fi; }
setv GRUB_TIMEOUT_STYLE hidden
setv GRUB_TIMEOUT 1                      # 1 s so Shift/Esc can be caught (UEFI cannot see keys at 0). Set 0 only if you accept no menu key.
setv GRUB_HIDDEN_TIMEOUT_QUIET true
install -m 755 "$HERE/41_nyxus_text" /etc/grub.d/41_nyxus_text
regrub
grep -c 'Nyxus (safe, text boot)' /boot/grub/grub.cfg
echo "done. Undo: sudo $HERE/30-undo-grub-hidden.sh"
