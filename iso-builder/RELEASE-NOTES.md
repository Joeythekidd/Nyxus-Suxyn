# Nyxus Suxyn 2.1.1 — release notes

<!-- release:image -->
Version 2.1.1 is the signed image `nyxus-suxyn-2026.12.31-x86_64.iso`: 6.1 GiB (6,503,493,632 bytes), built from commit `cd1112dd` with 380 packages on its list.

| File | |
|---|---|
| [`nyxus-suxyn-2026.12.31-x86_64.iso`](https://download.nyxussuxyn.com/v2.1.1/nyxus-suxyn-2026.12.31-x86_64.iso) | the image |
| [`.sha256`](https://download.nyxussuxyn.com/v2.1.1/nyxus-suxyn-2026.12.31-x86_64.iso.sha256), [`.b2`](https://download.nyxussuxyn.com/v2.1.1/nyxus-suxyn-2026.12.31-x86_64.iso.b2) | checksums |
| [`.sig`](https://download.nyxussuxyn.com/v2.1.1/nyxus-suxyn-2026.12.31-x86_64.iso.sig) | the signature |
| [`.buildinfo`](https://download.nyxussuxyn.com/v2.1.1/nyxus-suxyn-2026.12.31-x86_64.iso.buildinfo) | how it was made |

SHA-256: `c1d6acb5d39fb9fdfdddb488270911df98a1943d3c03ede21a0387e46299f08e`
<!-- /release:image -->

**Signed by:** Nyxus OS Packaging, key `7537 EEED 1D9F CC21 0A36  B386 6E39 E1D8 D3AE 8D40`

## Since 2.1.0

The whole list is in [`CHANGELOG.md`](../CHANGELOG.md). In short:

- **For new installations:** the protection against a power cut during a kernel update is there from the first start (until now it came
  with the first update), and the installer no longer cuts off the text in the passphrase boxes.
- **Faster apps**, Calendar most of all, and separate screen-off and sleep times on battery.
- **Shield's alerts** show in Settings and on the Ctrl+Alt+Del screen.
- **Repaired:** clicks near the top of the screen, the smoke in the bar, network speed and Intel graphics load.

Whoever has 2.1.0 does not need this image: the update comes through Settings > Updates.

## Since 2.0.0

The whole list is in [`CHANGELOG.md`](../CHANGELOG.md). In short:

- **Encrypt system** is ticked from the start in the installer. Without its passphrase there is no way into the disk.
- **Shield** watches downloads, autostart entries, open ports and USB devices from sign-in on. It only watches.
- **Kernel updates survive a power cut**, and the start-up image holds only the drivers of this computer.
- **A night sky in the terminal, six wallpapers drawn in characters**, new equalizer presets, and lighter smoke in the bar.

## Since 1.0.0

What is new is in [`docs/V2-HIGHLIGHTS.md`](../docs/V2-HIGHLIGHTS.md), the whole list in [`CHANGELOG.md`](../CHANGELOG.md).
Three things matter most to people who have 1.0.0:

- **Updates of Nyxus itself.** The update channel is on in this image. In 1.0.0 it was switched off:
  [`docs/UPGRADING.md`](../docs/UPGRADING.md) has the steps to switch it on and get to 2.0.0 without installing again.
- **Change your passwords.** On a computer installed from a 1.0 image every program could read the files that hold the scrambled
  passwords. This image does not have that fault, and the update repairs it. Keep the old password: it opens the saved mail and
  browser passwords. The page above says how.
- **Your own Hyprland files stay as they are** after an update. The same page says how to take the new ones.

## Version scheme

The release has a number, `MAJOR.MINOR.PATCH`: this one is 2.1.1. The image
file has a date in its name instead, `nyxus-suxyn-YYYY.MM.DD-x86_64.iso`: the
UTC date of the commit being baked. That is the date `archiso` stamps into the
image (`iso_version` in `iso-builder/profile/profiledef.sh`). A second image
published with the same date gets a suffix, `YYYY.MM.DD.N` with N starting
at 2. The commit hash above and the `.buildinfo` file next to the image are
what identify a build exactly. The date is only a label.

## What is in the image

- **Base:** Arch Linux, stock `linux` kernel, full `linux-firmware`, and
  `amd-ucode` plus `intel-ucode` (loaded early through the mkinitcpio
  `microcode` hook). Intel, AMD and NVIDIA graphics stacks are all on the
  image, so an unknown PC has drivers. `nyxus-hwdetect` writes the initramfs
  module list for that machine at install time.
- **Desktop:** Hyprland 0.56.2, shipped privately in `/opt/hyprland-0.56.2`
  with its own copies of libjxl 0.12 and libdisplay-info 0.3. Arch's 0.57 package ignores the Nyxus
  `hyprland.conf`, so the image does not use it. On top of Hyprland runs the
  Nyxus shell, written in Quickshell: bar, Start menu, side panel, desktop
  widgets, lock screen and the greetd greeter. Quickshell is a build of our
  own, made for the Qt in the image; updates of it come through the channel.
- **Nyxus apps:** Files, Notes, Calendar, Weather, Store, Media, Viewer,
  Reader, Screenshot, Settings (58 pages), Help, Hardware, Monitor, Clock,
  Calculator and Archive. Also included: Chromium, Thunderbird, Ghostty,
  GNOME Disks and mpv. Folders, text, PDFs, pictures and music open in the
  Nyxus apps by default.
- **Installer:** Calamares 3.4.2 with Nyxus branding. It offers automatic
  Btrfs partitioning (subvolumes `@`, `@home`, `@snapshots`, `@log`, `@pkg`),
  an optional swap file with hibernation, and **Encrypt system** (LUKS2).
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
  - 18 Nyxus user services and timers enabled for every new account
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

The image has four companion files beside it:

- `.sha256`
- `.b2`
- `.buildinfo`
- `.sig` (detached, ASCII-armoured GPG signature)

The public key is not kept beside the image. It is in the source tree, `packaging/keys/nyxus-signing.asc`.

<!-- release:check -->
```bash
sha256sum -c nyxus-suxyn-2026.12.31-x86_64.iso.sha256      # integrity
gpg --import nyxus-signing.asc      # once
gpg --fingerprint 7537EEED1D9FCC210A36B3866E39E1D8D3AE8D40 # must match a fingerprint you got from a second source
gpg --verify nyxus-suxyn-2026.12.31-x86_64.iso.sig nyxus-suxyn-2026.12.31-x86_64.iso
```
<!-- /release:check -->

With a checkout of the source tree, `bin/nyxus-iso-verify path/to/the.iso` does all three.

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

- **Tested:** the image of 1.0.0 was installed from start to finish on a QEMU/KVM
  virtual machine (UEFI/OVMF): Erase disk with Encrypt system (LUKS2), Btrfs
  and a swap file, then the disk unlock, the boot animation, the login screen
  and a sign-in to the desktop. Nyxus Suxyn is
  installed on the author's three laptops: an MSI Stealth GS77 from the image of
  2.0.0, a Lenovo IdeaPad 1 from a test image of 2.1, and an Alienware 15 from an
  early image. This exact image has not been installed on a real computer yet,
  and nothing was tested on other hardware.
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
- **Disk encryption** is on unless you untick **Encrypt system** in the
  installer. There is no way into the disk without its passphrase: write it
  down before you install.
- **System Monitor on laptops with Intel graphics** can show the graphics chip
  busier than it is. The repair is ready and comes as an update.
- **"Restart shell" can, rarely, leave the shell down** until the fallback
  card is closed. It needs the button to be pressed in a window of about a
  millisecond while the shell is already being restarted. Closing the card
  brings the shell back.
- **Package installs can pause for about a minute** in the "Notifying Nyxus"
  step when an account without a notification service is signed in (a
  second person at a text console, for example). The install then carries on.
- **On-screen keyboard at the login screen:** off, because the greeter's
  compositor (cage) cannot host it. The OSK works inside the desktop.
- **Package databases:** the installed system starts with no synced package
  databases. Settings and the Store sync them on their first install or
  update, and the background update check uses `checkupdates`.
- **Weather app** opens with no place set. Search for a city once; the desktop
  and the lock screen use the same place.
- **No telemetry**, and no AI assistant or AI model is bundled.
- **Hyprland 0.56.2 is pinned** and receives no upstream fixes until the Lua
  configuration replaces the pin.
- **NVIDIA:** the open kernel modules are built for the shipped kernel. Very
  old NVIDIA cards (pre-Turing) are not supported by them and fall back to
  nouveau.

## Not included

The author's personal apps are not part of the OS.
