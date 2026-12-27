#!/usr/bin/env bash
# Step 2: make nyxus-earth the boot splash and rebuild the initramfs. Undo: 11-undo-theme.sh (one command).
. "$(dirname "$0")/_common.sh"
[ -d /usr/share/plymouth/themes/nyxus-earth ] || { echo "run 10-install-theme.sh first"; exit 1; }
backup /etc/plymouth/plymouthd.conf
sed -i 's/^Theme=.*/Theme=nyxus-earth/' /etc/plymouth/plymouthd.conf
grep -q '^Theme=nyxus-earth' /etc/plymouth/plymouthd.conf
mkinitcpio -P
echo "done. next boot shows nyxus-earth. Undo: sudo $HERE/11-undo-theme.sh"
