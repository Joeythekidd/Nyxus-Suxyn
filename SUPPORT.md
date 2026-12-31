# Support & Quick Answers

Welcome to Nyxus Suxyn. This page covers the quickest way to gather diagnostics and answers the most common Day-1 questions on v2.1.0. For the full manual, press **F1** inside the desktop to open the **Help** app or read [`docs/USER-GUIDE.md`](docs/USER-GUIDE.md).

## Quick diagnostic commands

If something behaves unexpectedly, these four sources give the clearest picture:

- **`nyxus-diagnostic-bundle --write`** — creates a privacy-redacted archive in `~/Downloads/nyxus-diagnostics-<timestamp>.tar.gz` ready to attach to a bug report. It strips passwords, passphrases, tokens, secrets, API/private keys, MAC addresses, IPv4/IPv6 addresses, and Wi-Fi SSIDs / NetworkManager connection names, and deliberately excludes Wi-Fi scans, saved network profiles, environment variables, shell history, browser data, SSH/GPG keys, and `settings.json`. Run `nyxus-diagnostic-bundle --preview` first if you want to inspect the exact file list and redaction rules before writing the archive.
- **`nyxus-doctor`** — runs a health check across portals, keyring, polkit, clipboard watchers, user units, audio, network, greetd, shell, compositor, disk space, snapper, backups, and updates (`nyxus-doctor --fast` skips the slower `pacman -Qu` check).
- **`nyxus-selfcheck`** — checks kernel images, initramfs, bootloader entries, DKMS modules, greetd, the shell supervisor, and `/etc/nyxus-build` (`nyxus-selfcheck --status` prints the last recorded post-update verdict).
- **`~/.cache/nyxus/shell.log`** — the desktop shell log written by `nyxus-shell-supervisor`. When reading or pasting from it, start at the **last** `Configuration Loaded` line so errors from earlier sessions are left out.

## Day-1 Quick Answers

### Updating safely

Use **Settings → Updates** or `nyxus-update` in a terminal instead of bare `sudo pacman -Syu` (`nyxus-update --check` lists pending updates without changing anything).

`quickshell` (which powers the bar, lock screen, and greeter) links Qt private APIs and must stay in exact lockstep with Qt. `nyxus-update` runs `nyxus-qt-guard` before touching packages: if an upstream Qt update arrives ahead of a matching Quickshell build, it holds the Qt set back safely while installing the rest of your updates, takes pre- and post-update Btrfs restore points, and runs `nyxus-selfcheck` afterwards.

### Dual-booting Windows (where is my boot menu?)

On fresh v2.1.0 installs, GRUB is hidden with a 1-second timeout (`GRUB_TIMEOUT_STYLE="hidden"`, `GRUB_TIMEOUT=1`) so the machine boots straight into Nyxus.

- **One-time menu:** Tap **Esc** (or hold **Shift**) right after the firmware logo — or right after entering your LUKS passphrase if your disk is encrypted — to reveal the GRUB boot menu.
- **Show the menu every boot:** Edit `/etc/default/grub` and set:

  ```sh
  GRUB_TIMEOUT_STYLE=menu
  GRUB_TIMEOUT=5
  ```

  Then rebuild the GRUB configuration:

  ```sh
  sudo grub-mkconfig -o /boot/grub/grub.cfg
  ```

### Disk encryption (LUKS2)

**Encrypt system** is enabled by default in the v2.1.0 installer and locks the system partition with LUKS2.

- The boot-time unlock prompt always uses a **US keyboard layout**. Keep that in mind if you type a different layout in the desktop, and write your passphrase down — there is no way to recover a forgotten passphrase.
- To install without disk encryption, untick **Encrypt system** on the Partitions page during installation.
- *Known cosmetic quirk in the v2.1.0 live installer:* the two passphrase input boxes clip slightly along their bottom border at 1920×1080. Typing, passphrase confirmation (the green checkmark), and LUKS2 encryption work normally; the stylesheet clipping is fixed for the next image.

### Warm laptop or high idle GPU on older or integrated GPUs

Open **Settings → Accessibility** and toggle **Reduce motion** on. That switches the live bar fluid shader and sky animations to a single still frame.

### Black screen on the live USB or older NVIDIA GPUs (GTX 10xx / 9xx)

Pick **Basic Graphics (nomodeset)** from the USB boot menu.

The v2.1.0 image ships the open NVIDIA kernel driver (`nvidia-open-dkms`), which supports Turing (GTX 16xx / RTX 20xx) and newer. Older NVIDIA cards (Pascal / GTX 10xx, Maxwell / GTX 9xx, and earlier) fall back to the open `nouveau` driver.

### Broadcom or older USB Wi-Fi on the live USB

If your Wi-Fi adapter needs an out-of-tree driver that is not bundled on the live ISO, use Ethernet or USB phone tethering during installation so you can get online and install the driver once booted into the installed system.

### Rolling back an update

- **From a working session or a text console (`Ctrl + Alt + F2`):** run `nyxus-update --rollback --dry-run` to preview what will change, then `nyxus-update --rollback` to undo the last update transaction while leaving your personal files alone.
- **If the machine will not reach the desktop:** tap **Esc** at startup to open the GRUB menu, then choose **Nyxus Suxyn snapshots** to boot a previous Btrfs snapshot, or choose **Nyxus Suxyn (recovery)** for a safe-mode desktop and recovery console.

See [`docs/UPGRADING.md`](docs/UPGRADING.md) for additional recovery steps.

## Where to ask

- **Questions, help, and showing off your setup:** [GitHub Discussions](https://github.com/Joeythekidd/Nyxus-Suxyn/discussions)
- **Bug reports & hardware compatibility:** Open an issue using the **Bug Report** or **Hardware Compatibility Report** template on [GitHub Issues](https://github.com/Joeythekidd/Nyxus-Suxyn/issues/new/choose). Hardware portability issues are treated as real bugs — see [`CONTRIBUTING.md`](CONTRIBUTING.md).
- **Security vulnerabilities:** Please **do not** report security problems in a public issue. Follow [`SECURITY.md`](SECURITY.md) to disclose them privately.
