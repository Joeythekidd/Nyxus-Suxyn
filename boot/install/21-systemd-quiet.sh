#!/usr/bin/env bash
# Step 3c (only if text still shows after 20-): silence systemd's own boot status and fsck.
. "$(dirname "$0")/_common.sh"
mkdir -p /etc/systemd/system.conf.d
backup /etc/systemd/system.conf.d/90-nyxus-quiet.conf
printf '[Manager]\nShowStatus=no\n' > /etc/systemd/system.conf.d/90-nyxus-quiet.conf
mkdir -p /etc/systemd/system/systemd-fsck-root.service.d /etc/systemd/system/systemd-fsck@.service.d
for u in systemd-fsck-root systemd-fsck@; do printf '[Service]\nStandardOutput=null\nStandardError=null\n' > /etc/systemd/system/$u.service.d/90-nyxus-quiet.conf; done
echo "done. Undo: sudo $HERE/21-undo-systemd-quiet.sh"
