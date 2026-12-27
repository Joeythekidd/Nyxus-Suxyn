#!/usr/bin/env bash
# S04-07 rehearsal (Q-032): in-place LUKS2 encryption of a btrfs partition, its unlock, a recovery key,
# and the one-step rollback (decrypt in place) — inside a throwaway qemu VM, as root THERE only.
# Host side runs as the user: builds a tiny initramfs (bash, cryptsetup, btrfs-progs, coreutils + the
# dm-crypt modules of the running kernel), a 768 MiB disk image with a btrfs filesystem holding test data,
# boots the host kernel in qemu (-nographic, no network, no host devices) and reads the VM's report.
# Nothing on the host's disks, keys or boot is touched.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); W=${LUKS_REHEARSAL_WORK:-$HERE/work}; rm -rf "$W"; mkdir -p "$W/root" "$W/data"
KV=$(uname -r)
R=$W/root
mkdir -p $R/{bin,sbin,lib,lib64,usr/lib,usr/bin,etc,proc,sys,dev,run,tmp,mnt,modules}
copy_bin() { for b in "$@"; do p=$(command -v "$b"); cp -L "$p" "$R/usr/bin/"; ldd "$p" | grep -oE '/[^ ]+' | while read -r l; do mkdir -p "$R$(dirname "$l")"; cp -nL "$l" "$R$l"; done; done; }
copy_bin bash cryptsetup btrfs mkfs.btrfs sha256sum cat ls mkdir mount umount sync head tail sed dd cp sleep insmod date wc tr cut grep blkid stat
ln -s ../usr/bin/bash $R/bin/sh; ln -s ../usr/bin/bash $R/bin/bash
for l in /usr/lib/ld-linux-x86-64.so.2; do cp -nL $l $R/usr/lib/; done
ln -sf ../usr/lib/ld-linux-x86-64.so.2 $R/lib64/ld-linux-x86-64.so.2
modprobe -S "$KV" --show-depends dm-crypt | awk '{print $2}' > "$W/mods.txt"
modprobe -S "$KV" --show-depends algif_skcipher | awk '{print $2}' >> "$W/mods.txt"
i=0; while read -r m; do i=$((i+1)); zstd -dqc "$m" > "$R/modules/$(printf %02d $i)-$(basename "${m%.zst}")"; done < "$W/mods.txt"
cp "$HERE/vm-init.sh" "$R/init"; chmod +x "$R/init"
( cd "$R" && find . -print0 | cpio --null -o -H newc --quiet ) | zstd -q -3 > "$W/initrd.img"
# the "laptop disk": btrfs with data, its checksum list
head -c 64M /dev/urandom > "$W/data/photo.bin"; printf 'notes that must survive\n' > "$W/data/notes.txt"
( cd "$W/data" && sha256sum photo.bin notes.txt > SHA256SUMS )
truncate -s 768M "$W/disk.img"
mkfs.btrfs -q -L nyxus-test --rootdir "$W/data" "$W/disk.img"
truncate -s 64M "$W/report.img"   # the VM writes its report onto this raw disk (no shared folders)
timeout 600 qemu-system-x86_64 -enable-kvm -m 1024 -smp 2 -nographic -no-reboot -nodefaults -serial stdio \
  -net none -kernel "/boot/vmlinuz-linux" -initrd "$W/initrd.img" -append "console=ttyS0 quiet panic=-1" \
  -drive file="$W/disk.img",if=virtio,format=raw -drive file="$W/report.img",if=virtio,format=raw > "$W/console.log" 2>&1 || true
tr -d '\0' < "$W/report.img" | sed -n '/^=== REPORT/,/^=== END/p' > "$HERE/report.txt"
cat "$HERE/report.txt"
grep -q "^RESULT ALL-OK" "$HERE/report.txt"
