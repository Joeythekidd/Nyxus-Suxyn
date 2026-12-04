#!/usr/bin/env bash
. "$(dirname "$0")/_common.sh"
restore /etc/default/grub || true
rm -f /etc/grub.d/41_nyxus_text
regrub && echo "GRUB menu back to normal (note: this also reverts the quiet cmdline if 20- ran after 30-)."
