# Nyxus Suxyn 2026.11.20 — release notes

**Image:** `nyxus-suxyn-2026.11.20-x86_64.iso` (volume label `NYXUS_SUXYN`)
**Built from:** commit `4cb3dd4` of the Nyxus-Suxyn source tree
**SHA-256:** `592a63af5b18cf5633de933d152102335e337bc049daf71070eb140adc0849ce`
**Signed by:** Nyxus OS Packaging, key `7537 EEED 1D9F CC21 0A36  B386 6E39 E1D8 D3AE 8D40`

## Version scheme

Releases use calendar versions: `YYYY.MM.DD`, the UTC build date. That is the
date `archiso` stamps into the image (`iso_version` in
`iso-builder/profile/profiledef.sh`), and it is the name of the file. A second
build published on the same day gets a suffix, `YYYY.MM.DD.N` with N starting
at 2. The commit hash above and the `.buildinfo` file next to the image are
what identify a build exactly. The version is only a label.

## What is in the image

- **Base:** Arch Linux, stock `linux` kernel, full `linux-firmware`, and
  `amd-ucode` plus `intel-ucode` (loaded early through the mkinitcpio
  `microcode` hook). Intel, AMD and NVIDIA graphics stacks are all on the
  image, so an unknown PC has drivers. `nyxus-hwdetect` writes the initramfs
  module list for that machine at install time.
- **Desktop:** Hyprland 0.56.2, shipped privately in `/opt/hyprland-0.56.2`
  with its own copy of libjxl 0.12. Arch's 0.57 package ignores the Nyxus
  `hyprland.conf`, so the image does not use it. On top of Hyprland runs the
  Nyxus shell, written in Quickshell: bar, Start menu, side panel, desktop
  widgets, lock screen and the greetd greeter.
- **Nyxus apps:** Files, Notes, Calendar, Weather, Store, Media, Viewer,
  Reader, Screenshot, Settings (48 pages), Help, Hardware, Monitor, Clock,
  Calculator and Archive. Also included: Chromium, Thunderbird, Ghostty,
  GNOME Disks and mpv. Folders, text, PDFs, pictures and music open in the
  Nyxus apps by default.
- **Installer:** Calamares 3.4.2 with Nyxus branding. It offers automatic
  Btrfs partitioning (subvolumes `@`, `@home`, `@snapshots`, `@log`, `@pkg`)
  and an optional swap file with hibernation.
- **Installed system:**
  - snapper root and home configs with timeline/cleanup timers, and an
    initial snapshot
  - zram swap (zstd, half of RAM, at most 8 GiB)
  - a persistent pacman keyring
  - persistent journald
  - plocate
  - firewall and AppArmor on
  - USB drives mount for the person at the seat (udisks2 + polkit rule)
  - the login keyring unlocks with the login password
  - 12 Nyxus user services and timers enabled for every new account
  - a first-login welcome wizard that runs once
- **Live session:** user `nyx`, password `nyx`. There is no SSH key on the
  image, and the live sshd accepts no passwords.

## System requirements

| | Minimum | Recommended |
|---|---|---|
| CPU | x86-64, 64-bit | 4 cores or more |
| RAM | 4 GB | 8 GB |
| Disk | 25 GB | 40 GB or more |
| Firmware | UEFI or BIOS/CSM | UEFI |
| Graphics | any GPU with a kernel KMS driver | AMD or Intel |
| USB stick | 8 GB | 16 GB |

## How to verify the download

The image ships with five companion files:

- `.sha256`
- `.b2`
- `.buildinfo`
- `.sig` (detached, ASCII-armoured GPG signature)
- `nyxus-signing-key.asc` (the public key)

```sh
sha256sum -c nyxus-suxyn-2026.11.20-x86_64.iso.sha256     # integrity
gpg --import nyxus-signing-key.asc                         # once
gpg --verify nyxus-suxyn-2026.11.20-x86_64.iso.sig \
             nyxus-suxyn-2026.11.20-x86_64.iso             # authenticity
```

The key fingerprint must read `7537EEED1D9FCC210A36B3866E39E1D8D3AE8D40`.
A checksum fetched from the same place as the image only proves the download
is not corrupt. Use the signature, from a key you obtained separately, to prove
the image is the one that was built.

## Writing the stick and installing

1. Write the ISO to the whole USB device, not to a partition. Use
   `dd if=… of=/dev/sdX bs=4M conv=fsync oflag=direct status=progress`,
   GNOME Disks "Restore Disk Image", or Rufus in DD mode. **Everything on the
   stick is erased.**
2. Boot from it. On many laptops a key opens the boot menu (F12 on Lenovo,
   or use the Novo button). The live desktop then starts on its own.
   "Basic Graphics (nomodeset)" is the fallback boot entry if the screen
   stays black.
3. Double-click **Install Nyxus Suxyn**. Choose a time zone, keyboard and
   disk, then your user. "Erase disk" **wipes the whole selected disk.**
4. Reboot, remove the stick, and sign in. The welcome wizard runs once.

## Known limitations

- **Tested:** on a QEMU/KVM virtual machine (UEFI/OVMF, virtio-gpu) and on
  the author's own laptops. This release has not been tested on other
  hardware yet.
- **BIOS/CSM boot** is built in but has not been regularly tested. UEFI is
  the tested path.
- **NVIDIA graphics: Turing (GTX 16xx / RTX 20xx) and newer only.** The image
  ships the open NVIDIA kernel driver (`nvidia-open-dkms`) and nothing else
  from NVIDIA, and that driver supports Turing and newer. Older cards
  (Pascal / GTX 10xx, Maxwell / GTX 9xx and earlier) are not supported with the
  NVIDIA driver; `nyxus-hwdetect` falls back to the open `nouveau` driver for
  them, which runs a desktop but is slower and has no CUDA.
  Intel and AMD graphics are unaffected.
- **Right-to-left languages (Arabic, Hebrew, Persian, Urdu) are not supported
  yet.** The shell ships English plus partial Spanish and French. The layout
  does not mirror, and right-to-left text is not shaped or aligned for it.
  Do not expect a usable desktop in an RTL language.
- **Secure Boot:** turn it off in the firmware. The image is not signed for
  Secure Boot.
- **Disk encryption:** the automatic partitioning does not encrypt. Use
  manual partitioning for LUKS.
- **On-screen keyboard at the login screen:** off, because the greeter's
  compositor (cage) cannot host it. The OSK works inside the desktop.
- **Package databases:** the installed system starts with no synced package
  databases. Settings and the Store sync them on their first install or
  update, and the background update check uses `checkupdates`.
- **Weather app** opens with no place set. The desktop and lock-screen
  weather work out the place from your network; in the app, search for a
  city once.
- **No telemetry**, and no AI model is bundled. Brain needs a local `ollama`,
  which you install yourself.
- **Hyprland 0.56.2 is pinned** and receives no upstream fixes until the Lua
  configuration replaces the pin.
- **NVIDIA:** the open kernel modules are built for the shipped kernel. Very
  old NVIDIA cards (pre-Turing) are not supported by them and fall back to
  nouveau.

## Not included

These are the author's personal apps, not part of the OS:

- Helm
- Gen Studio
- the card binder
- TV and lab tools
- music production tools

Their launcher tiles only appear when the apps are installed.
