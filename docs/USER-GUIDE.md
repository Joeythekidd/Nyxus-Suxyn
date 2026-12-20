# Nyxus Suxyn user guide

This page is the short version for someone who has just got hold of Nyxus Suxyn. The day-to-day manual is the
**Help** app that ships inside the desktop (Start menu, or **F1** in any app); this guide agrees with it and
points at it rather than repeating it. Where this guide says "see Help", the topic names below are the Help
app's own.

Contents: [Before you start](#before-you-start) · [Install](#install) · [First run](#first-run) ·
[Updates](#updates) · [Backups and restore points](#backups-and-restore-points) · [Recovery](#recovery) ·
[Privacy](#privacy) · [Getting help](#getting-help)

## Before you start

- Early software. It has been tested in a QEMU/KVM virtual machine (UEFI) and on its author's own laptops;
  nothing else (`iso-builder/RELEASE-NOTES.md`, "Known limitations"). Back up anything you care about first.
- You need an x86-64 PC with UEFI, 4 GB of RAM or more, an 8 GB USB stick and 25 GB of disk
  (40 GB is comfortable). BIOS/CSM boot is built but not regularly tested (`docs/ISO.md`).
- **Secure Boot must be turned off** in the firmware: the image is not signed for it.
- **Disk encryption is a tick box, and it is off unless you tick it.** The installer's automatic
  partitioning offers **Encrypt system**, which locks the disk with a passphrase (LUKS2). The `2026.12.20`
  image carries it.

## Install

1. **Get the image and check it.** The links to the image, its checksums, its signature and its build record
   are in the README ("Install it yourself") and in `docs/ISO.md` ("Status"). Whatever copy you have, verify it first with plain `sha256sum -c` and `gpg --verify` (exact commands in the README, step 1; `bin/nyxus-iso-verify` does the same if you have a checkout). Checksums from the same place
   as the image prove only that it downloaded intact; the GPG signature proves it is the image that was built.
   Import the public key (`packaging/keys/nyxus-signing.asc`) and make sure its fingerprint reads
   `7537EEED1D9FCC210A36B3866E39E1D8D3AE8D40` from a source other than the download, then
   `gpg --verify <image>.iso.sig <image>.iso`.
2. **Write it to a USB stick**, the whole device, not a partition (this erases the stick):
   `sudo dd if=<image>.iso of=/dev/sdX bs=4M conv=fsync oflag=direct status=progress`. Check `/dev/sdX` with `lsblk` first.
3. **Boot from the stick.** A firmware boot-menu key (often F12) opens the boot menu. The live desktop starts
   on its own and writes nothing to your disk. If the screen stays black, pick the "Basic Graphics (nomodeset)"
   entry.
4. **Double-click Install Nyxus Suxyn.** Choose language, time zone, keyboard, the disk, and your account.
   "Erase disk" wipes the entire selected disk and does not ask twice: read the drive name and size.
   Help: *Installing NYXUS onto this machine*.
5. **Restart, remove the stick, sign in.**

**Already running Arch with Hyprland?** Install only the shell, from a clone you have looked at (no
download is piped into a shell). The commands and what they change are in the README, "Already on Arch with
Hyprland?". In short: `git clone`, read `tools/apply-shell.sh`, run it with `--preflight-only`, then without. Note that
it is not user-config only: it installs the privileged helpers into `/usr/local/libexec` and the polkit actions
into `/usr/share/polkit-1/actions` when it is root or has passwordless `sudo`; otherwise it prints the `sudo
install` commands and you decide whether to run them. The rollback snapshot covers only the user config.

## First run

The welcome runs once, on your first login on the installed system (never on the live stick). Its steps, in
order: Before anything else, Welcome, Make it yours, Get online, Pick a
wallpaper, Your privacy, Keys worth knowing, and You're all set. Run it again from Settings. Then:

- **Super + Space** opens the Start menu; **Super + I** opens Settings; **F1** opens Help for the current app;
  **Super + /** shows the shortcut sheet; **Super + Q** closes a window.
- A new account starts with a few things in it: radio stations in **Media**, a *Nyxus Wallpapers* album in **Photos**,
  a Welcome note in **Notes**, and this guide as a PDF in your Documents folder. They are yours: delete what you do not
  want and it stays deleted.
- Wi-Fi is in the bar's tray or Settings. Weather opens with no place set: search for your city once.
- No AI assistant or AI model is bundled (`iso-builder/RELEASE-NOTES.md`).

## Updates

- **Settings ▸ Updates** shows what is waiting and has **Install updates**, which takes a restore point first.
  From a terminal the same engine is `nyxus-update` (`--check` only looks). It asks for your password
  through the desktop's authentication prompt.
- After a kernel update, restart when convenient; nothing breaks if you wait.
- **Undo the last update:** Settings ▸ Updates, or in a terminal `nyxus-undo preview` (shows what would
  change) and `sudo nyxus-undo apply --confirm`.
- A background check looks for updates about 20 minutes after sign-in, then every 6 hours. It only tells you; nothing
  installs updates unless you press Install. Create `~/.config/nyxus/update-check.disabled` to switch it off.
- **Shell-only installs** update with `tools/update-shell.sh` (`--check` to look only), which refuses to run
  over local edits and makes a fresh rollback snapshot.
- New ISO releases are separate downloads; verify each one as in [Install](#install).

## Backups and restore points

They are different. A **restore point** rewinds the system after a bad change and leaves your documents
alone. A **backup** is a copy of your files on another disk; you need both. Settings ▸ **Backup & rollback**
lists restore points (btrfs snapshots made with snapper; the installer uses btrfs by default), lets you roll
back, and sets up the daily file backup to a drive you choose. A backup only runs while that drive is plugged
in. Help: *Updates and restore points*, *Backups*.

## Recovery

In order; stop as soon as one works (Help: *If something breaks*).

1. One app misbehaves: **Super + Q**. The bar and **Super + Tab** still work.
2. The desktop looks wrong: log out and in (**Super + X** then Log out).
3. Black screen or no response: **Ctrl + Alt + F2** opens a text console; **Ctrl + Alt + F1** returns.
4. Will not reach a desktop: at the start-up menu (about five seconds) choose **Nyxus Suxyn (recovery)**, which has a
   safe-mode desktop, basic graphics and a recovery console. In the console, `nyxus-doctor` prints a health report and
   `nyxus-undo preview` shows what undoing the last package change would alter. Keep the install stick as well.
5. Undo a change: Settings ▸ Backup & rollback ▸ Roll back to a restore point from before the trouble.
6. Shell-only installs: the rollback snapshot is in `~/.local/share/nyxus/shell-bak-<timestamp>/`; its
   `RESTORE.txt` has the exact commands.

## Privacy

- **No telemetry** is built in (`iso-builder/RELEASE-NOTES.md`). Settings ▸ **Privacy** controls what apps may reach
  (camera, microphone, location, screen recording) and lists per-app decisions.
- Some features contact the internet. The endpoints in the source, by program:
  - Weather app (`quickshell/weather-io.py`): `api.open-meteo.com` (forecast), `air-quality-api.open-meteo.com`,
    `geocoding-api.open-meteo.com` (city search) and `api.weather.gov` (US alerts).
  - Desktop and lock-screen weather picture (`bin/nyxus-lock-weather`): `wttr.in`, and NASA GIBS
    (`gibs.earthdata.nasa.gov`, `wvs.earthdata.nasa.gov`) for the Earth imagery.
  - Radio stations in Media, only while one is playing. The stations a new account starts with are
    `stream.radioparadise.com` and `stream0.wfmu.org`.
  - Media app genre lookups (`quickshell/media-io.py`): MusicBrainz (`musicbrainz.org`) and the iTunes Search API
    (`itunes.apple.com`); Settings ▸ Privacy turns them off.
  - Package updates: the Arch mirrors, through `pacman`.
  This list was made by reading the source; it is not a guarantee that it is complete. The update
  check (see [Updates](#updates)) sends nothing but the usual package-database requests.
- Security: Settings ▸ Security (firewall, AppArmor "System Shield", optional encrypted DNS and MAC
  randomisation, a quick malware scan on request). Help: *What is protecting you*.
- Reporting a vulnerability: see [`SECURITY.md`](../SECURITY.md).

## Getting help

1. The **Help** app (F1).
2. Settings ▸ Health (**Super + Shift + H**) for the machine's health, and `nyxus-doctor` in a terminal for a report to attach.
3. Open an issue on the project's GitHub repository (<https://github.com/Joeythekidd/Nyxus-Suxyn>) with what
   you did, what happened, your hardware, and the doctor report. Portability problems are treated as bugs
   ([`CONTRIBUTING.md`](../CONTRIBUTING.md)).
