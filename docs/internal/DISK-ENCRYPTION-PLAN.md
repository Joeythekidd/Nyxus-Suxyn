# Disk encryption and Secure Boot — plan for the travelling laptop (S04-07)

Status: **PLAN, waiting for the owner's decision.** Nothing here has been run on the laptop.
Kernel, bootloader and unlock-screen changes are STOP items: the owner approves, then the head
runs it with the owner present. Prerequisite: a full, checked backup (S04-01).

## Why

Today the whole system and every file sit on one plain btrfs partition (`nvme0n1p1`), and
Secure Boot is off. A lost or stolen laptop gives away everything on it to anyone who takes
the disk out. Windows (BitLocker) and macOS (FileVault) encrypt by default.

## What the laptop has now (read 2026-12-04)

| | |
|---|---|
| Disk | `nvme0n1p1` btrfs 953 GiB (`/`, `/home`, `/.snapshots`, `/swap`, `/var/log`, pacman cache); `nvme0n1p2` vfat 512 MiB ESP at `/boot/efi` (692 KiB used) |
| Boot | GRUB 2.14; kernels and initramfs in `/boot` **inside** the btrfs partition |
| initramfs | mkinitcpio, busybox `udev` hooks + plymouth; `linux` 174 MB, `linux-lts` 172 MB, fallback 240 MB (NVIDIA modules make them big) |
| Hibernation | swap file on btrfs, `resume=UUID=… resume_offset=…` |
| TPM | TPM 2.0 present (`/dev/tpmrm0`) |
| Secure Boot | disabled; `sbctl` installed |

## The plan (recommended: A)

### A. LUKS2 in place + kernels on the ESP + TPM2 with a PIN (recommended)

1. **Backup** (S04-01) and a recovery USB with the Nyxus ISO. Check the backup restores.
2. **Boot files move to the ESP.** The kernel must be readable before the disk is unlocked.
   Build unified kernel images (UKI: kernel + initramfs + command line in one signed file)
   into `/boot/efi/EFI/Linux/`. Size: two UKIs ≈ 2 × 190 MB = 380 MB of the 511 MB ESP; the
   fallback image is not built (the LTS kernel is the fallback). Shrinking the initramfs by
   taking the NVIDIA modules out of `MODULES=` (they then load after the switch to the real
   root) would bring each UKI to roughly 60 MB — a separate, small decision.
3. **initramfs hooks** switch from busybox to systemd so the TPM can unlock:
   `HOOKS=(base systemd plymouth autodetect microcode modconf kms keyboard sd-vconsole block sd-encrypt filesystems fsck)`
   plus `rd.luks.name=<luks-uuid>=root root=/dev/mapper/root` on the command line. Hibernation
   keeps working: the swap file lives inside the encrypted root, so the hibernation image is
   encrypted too, and resume happens after the unlock.
4. **Encrypt in place, offline, from the Nyxus live USB** (the rehearsed steps, below):
   `btrfs filesystem resize -32M /mnt` (mounted), unmount, then
   `cryptsetup reencrypt --encrypt --type luks2 --cipher aes-xts-plain64 --key-size 512 --pbkdf argon2id --reduce-device-size 32M /dev/nvme0n1p1`.
   It can be interrupted and resumed (`cryptsetup reencrypt --resume-only`). Time: the whole
   953 GB partition is rewritten once; at NVMe speed that is about 15–30 minutes, on mains power.
5. **Keys**: a passphrase (keyslot 0), a **recovery key** printed on paper and stored in the
   password vault (keyslot 1), a **LUKS header backup** kept off the laptop, then
   `systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7 --tpm2-with-pin=yes /dev/nvme0n1p1`:
   at boot the laptop asks for a short PIN (the TPM refuses guessing), not the long passphrase.
6. **Secure Boot (optional, after 1–5 work):** `sbctl create-keys`, `sbctl enroll-keys -m`
   (keeps Microsoft's keys for firmware option ROMs), sign the UKIs and the boot loader, turn
   Secure Boot on in the firmware. With Secure Boot on, PCR 7 is stable and the TPM only
   releases the key to a boot chain the owner signed. A pacman hook re-signs each new kernel.
7. **Unlock screen**: plymouth draws the PIN / passphrase prompt in the Nyxus look (the
   plymouth theme already ships; it is a STOP item to change, listed for the owner).

### B. Keep GRUB and an encrypted /boot (not recommended)

GRUB unlocks LUKS itself, so `/boot` can stay inside. But GRUB needs a PBKDF2 keyslot (much
weaker against guessing than argon2id), cannot use the TPM, asks for the passphrase twice
(GRUB, then the initramfs, unless a key file is added) and is slow to unlock.

### C. At the next reinstall

The installer encrypts from the start (no in-place step). Same keys and TPM enrolment as A.

## Rehearsed in a VM (2026-12-04, Q-032)

`tools/luks-rehearsal/rehearse.sh` (run as the user; `LUKS_REHEARSAL_WORK=<scratch dir>`) boots the
host kernel in a throwaway qemu VM with a btrfs disk holding test data, and as root inside the
VM only: shrinks btrfs by 32 MiB, encrypts in place with the exact command of step 4, adds a
recovery key, opens with the passphrase and with the recovery key alone (checksums of the data
match every time), backs up the header, and then **rolls back** (decrypts in place) with the
data still intact (same btrfs UUID after the rollback). Result 2026-12-04: `RESULT ALL-OK`; 768 MiB encrypted in 23 s and decrypted in 14 s inside the VM (argon2id, aes-xts-512).

## Rollback (one step each)

| Step | Undo |
|---|---|
| Encryption (4) | from the live USB: `cryptsetup reencrypt --decrypt --header <a NEW file on the USB> /dev/nvme0n1p1` (the header is exported there first, then the data moves back), then `btrfs filesystem resize max /` (rehearsed) |
| Keys (5) | `cryptsetup luksKillSlot` / `systemd-cryptenroll --wipe-slot=tpm2` (the passphrase keeps working) |
| Secure Boot (6) | turn it off in the firmware setup; nothing else changes |
| Boot files (2–3) | the previous GRUB entries keep pointing at `/boot`; the old `mkinitcpio.conf` is kept as a backup |

## Risks, said plainly

* A power cut during step 4 is survivable (LUKS2 keeps a resumable checkpoint), but only on a
  charged battery plus mains, and only with the backup done first.
* Forgetting both the PIN/passphrase and the recovery key = the data is gone. That is the point
  of encryption; the recovery key on paper is not optional.
* A firmware update or a Secure Boot change can make the TPM refuse; the passphrase or recovery
  key still unlocks, then `systemd-cryptenroll --wipe-slot=tpm2 --tpm2-device=auto …` re-enrols.

## What the owner decides

1. Go / no go, and when (A now from the live USB, or C at the next reinstall).
2. TPM2 + PIN (recommended), or passphrase only.
3. Secure Boot now, later, or never.
4. Whether the NVIDIA modules leave the initramfs (smaller UKIs).
