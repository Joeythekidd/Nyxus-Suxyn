#!/usr/bin/env bash
. "$(dirname "$0")/_common.sh"
rm -f /etc/systemd/system.conf.d/90-nyxus-quiet.conf /etc/systemd/system/systemd-fsck-root.service.d/90-nyxus-quiet.conf /etc/systemd/system/systemd-fsck@.service.d/90-nyxus-quiet.conf
echo "systemd status/fsck output restored."
