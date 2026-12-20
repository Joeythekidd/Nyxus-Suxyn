#!/usr/bin/env bash
# Step 3a: kernel/udev/systemd print nothing. Undo: 20-undo-quiet-cmdline.sh
. "$(dirname "$0")/_common.sh"
backup /etc/default/grub
f=/etc/default/grub
cur=$(grep -E '^GRUB_CMDLINE_LINUX_DEFAULT=' $f | sed -E 's/^GRUB_CMDLINE_LINUX_DEFAULT=["'"'"'](.*)["'"'"']$/\1/')
new=" $cur "
for p in loglevel=3 rd.udev.log_priority=3; do new=${new// $p / }; done        # drop the old values we replace
for p in quiet splash loglevel=0 rd.udev.log_level=0 udev.log_priority=0 rd.udev.log_priority=0 vt.global_cursor_default=0 systemd.show_status=false rd.systemd.show_status=false; do
  case " $new " in *" $p "*) ;; *) new="$new $p";; esac
done
new=$(echo $new)
sed -i -E "s|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT=\"$new\"|" $f
regrub
echo "cmdline now: $new"
