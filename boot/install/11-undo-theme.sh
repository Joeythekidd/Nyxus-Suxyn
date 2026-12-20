#!/usr/bin/env bash
# Back to the 'suxyn' splash (still installed).
. "$(dirname "$0")/_common.sh"
if [ -e "$STATE/plymouthd.conf.orig" ]; then restore /etc/plymouth/plymouthd.conf; else sed -i 's/^Theme=.*/Theme=suxyn/' /etc/plymouth/plymouthd.conf; fi
mkinitcpio -P
echo "suxyn is the splash again."
