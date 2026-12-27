#!/usr/bin/env bash
. "$(dirname "$0")/_common.sh"
restore /etc/default/grub && regrub && echo "cmdline restored (GRUB timeout/hidden settings restored too - they share the file)."
