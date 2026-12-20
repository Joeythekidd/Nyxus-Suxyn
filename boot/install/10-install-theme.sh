#!/usr/bin/env bash
# Step 1: copy the nyxus-earth theme next to the others. Does NOT activate it. The 'suxyn' theme stays installed.
. "$(dirname "$0")/_common.sh"
SRC="$HERE/../plymouth/nyxus-earth"
rm -rf /usr/share/plymouth/themes/nyxus-earth.new
cp -a "$SRC" /usr/share/plymouth/themes/nyxus-earth.new
rm -rf /usr/share/plymouth/themes/nyxus-earth
mv /usr/share/plymouth/themes/nyxus-earth.new /usr/share/plymouth/themes/nyxus-earth
echo "installed. test without rebooting:  sudo plymouth-set-default-theme -l   (nyxus-earth should be listed)"
