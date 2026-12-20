#!/bin/bash
# PID 1 of the rehearsal VM. /dev/vda = the "laptop" btrfs partition, /dev/vdb = the report disk.
export PATH=/usr/bin
mount -t proc proc /proc; mount -t sysfs sys /sys; mount -t devtmpfs dev /dev; mount -t tmpfs run /run
for m in /modules/*.ko; do insmod "$m" 2>/dev/null; done
exec > /run/report 2>&1
echo "=== REPORT $(date -u +%FT%TZ) kernel $(cat /proc/sys/kernel/osrelease)"
ok=1; step() { echo; echo "## $*"; }; fail() { echo "FAIL: $*"; ok=0; }
PASS='correct horse battery staple'          # the rehearsal's passphrase (a real one is chosen by the owner)
step "0. the plain btrfs partition (as on the laptop today)"
blkid /dev/vda
mount /dev/vda /mnt && (cd /mnt && sha256sum -c SHA256SUMS) || fail "data not readable before"
step "1. make room for the LUKS2 header: shrink btrfs by 32 MiB (online, mounted)"
btrfs filesystem resize -32M /mnt || fail resize
umount /mnt
step "2. in-place encryption, offline (cryptsetup reencrypt --encrypt), LUKS2 + argon2id + aes-xts"
t0=$(date +%s)
printf '%s' "$PASS" | cryptsetup reencrypt --encrypt --type luks2 --cipher aes-xts-plain64 --key-size 512 \
  --pbkdf argon2id --reduce-device-size 32M --batch-mode --key-file - /dev/vda || fail "reencrypt"
echo "took $(( $(date +%s) - t0 )) s for $(( $(cat /sys/class/block/vda/size) * 512 / 1048576 )) MiB"
cryptsetup luksDump /dev/vda | grep -E "^Version|Cipher|PBKDF|Keyslots|^\s+[0-9]: luks2|Requirements" | head -12
step "3. a recovery key in a second keyslot (printed once, kept on paper / in the vault)"
RK=$(head -c 24 /dev/urandom | sha256sum | cut -c1-48 | sed 's/.\{8\}/&-/g;s/-$//')
echo "recovery key (rehearsal only): $RK"
printf '%s' "$RK" > /run/rk
[ "$(wc -c < /run/rk)" -ge 40 ] || fail "recovery key was not made"
printf '%s' "$PASS" | cryptsetup luksAddKey --batch-mode --key-file - --pbkdf argon2id /dev/vda /run/rk || fail "add recovery key"
step "4. unlock with the passphrase, data intact"
printf '%s' "$PASS" | cryptsetup open --key-file - /dev/vda root || fail "open with passphrase"
mount /dev/mapper/root /mnt && (cd /mnt && sha256sum -c SHA256SUMS) || fail "data after encryption"
umount /mnt; cryptsetup close root
step "5. unlock with the recovery key only"
cryptsetup open --key-file /run/rk /dev/vda root || fail "open with recovery key"
mount /dev/mapper/root /mnt && (cd /mnt && sha256sum -c SHA256SUMS) || fail "data via recovery key"
umount /mnt; cryptsetup close root
step "6. a header backup (what the plan keeps off the laptop)"
cryptsetup luksHeaderBackup /dev/vda --header-backup-file /run/hdr.img && echo "header backup $(stat -c %s /run/hdr.img) bytes" || fail "header backup"
step "7. ROLLBACK: decrypt in place (cryptsetup reencrypt --decrypt), btrfs back to plain"
# cryptsetup >= 2.6: the header is first exported to a NEW file (--header), the data moves back to the start
t0=$(date +%s)
printf '%s' "$PASS" | cryptsetup reencrypt --decrypt --header /run/decrypt-header.img --batch-mode --key-file - /dev/vda || fail "decrypt"
echo "took $(( $(date +%s) - t0 )) s"
blkid /dev/vda
mount /dev/vda /mnt && (cd /mnt && sha256sum -c SHA256SUMS) || fail "data after rollback"
btrfs filesystem resize max /mnt || true
umount /mnt
[ $ok = 1 ] && echo "RESULT ALL-OK" || echo "RESULT FAILED"
echo "=== END"
exec >/dev/console 2>&1
dd if=/run/report of=/dev/vdb bs=4k conv=fsync status=none
sync; echo 1 > /proc/sys/kernel/sysrq; echo o > /proc/sysrq-trigger; sleep 5
