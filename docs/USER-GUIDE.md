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
- **Disk encryption is on unless you untick it.** The installer's automatic partitioning starts with
  **Encrypt system** ticked, which locks the disk with a passphrase (LUKS2). Untick it only if you do not
  want encryption; it cannot be added later without installing again. Write your passphrase down: there is no
  way into the disk without it.

## Install

1. **Get the image and check it.** The links to the image, its checksums, its signature and its build record
   are in the README ("Install it yourself") and in `docs/ISO.md` ("The image"). Whatever copy you have, verify it first with plain `sha256sum -c` and `gpg --verify` (exact commands in the README, step 1; `bin/nyxus-iso-verify` does the same if you have a checkout). Checksums from the same place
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
into `/usr/share/polkit-1/actions`. When it cannot become root it stops and changes nothing: run `sudo -v` first, or
leave those pieces out with `--user-only`. The rollback snapshot covers only the user config.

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
- No AI assistant is built in (`iso-builder/RELEASE-NOTES.md`).

## Updates

- **You came from version 1.0?** There the updates of Nyxus itself were switched off. `docs/UPGRADING.md` has the steps to
  2.0.
- **Settings ▸ Updates** shows what is waiting, for Arch Linux and for Nyxus, and has **Install updates**, which takes a
  restore point first. From a terminal the same engine is `nyxus-update` (`--check` only looks). It asks for your password
  through the desktop's authentication prompt.
- After a kernel update, restart when convenient; nothing breaks if you wait.
- **Undo the last update:** Settings ▸ Updates, or in a terminal `nyxus-undo preview` (shows what would
  change) and `sudo nyxus-undo apply --confirm`.
- A background check looks for updates about 20 minutes after sign-in, then every 6 hours. It only tells you; nothing
  installs updates unless you press Install. Create `~/.config/nyxus/update-check.disabled` to switch it off.
- **Shell-only installs** update with `tools/update-shell.sh` (`--check` to look only), which refuses to run
  over local edits and makes a fresh rollback snapshot.
- You do not need a new image to stay up to date. If you download one, verify it as in [Install](#install).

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
- Some features contact the internet. The endpoints in the source, by program, and the ones the bundled services use as they
  are set up here, are listed below. A server that you contact can see your internet address.
  - **By itself, on a new installation:**
    - Clock: `2.arch.pool.ntp.org`. Network check (is this Wi-Fi asking for a sign-in?): `ping.archlinux.org`, over plain
      HTTP; the sign-in window opens the same address, or `nmcheck.gnome.org` when none is set.
    - Updates: the Arch mirrors, through `pacman`. Once a week `reflector` fetches the list of mirrors from `archlinux.org`
      and times some of them. Firmware news comes from `cdn.fwupd.org`.
    - Pictures of Earth for the lock screen (`bin/nyxus-lock-weather`), while the screen is locked and while Settings ▸
      **Lock screen** shows its preview: `cdn.star.nesdis.noaa.gov`, `mesonet.agron.iastate.edu`, `gibs.earthdata.nasa.gov`
      and `wvs.earthdata.nasa.gov`. Each picture is asked for about once an hour at most. Nothing is asked when the computer
      reports that it runs on battery or that the connection is metered. Your place is not sent.
    - While you install, the installer tests the connection at `archlinux.org`.
  - **Where you are.** Weather's *My location* and the automatic time zone each have a switch. When you switch one on, it asks
    the location service (GeoClue), which sends the Wi-Fi networks near you, or only your internet address, to
    `api.beacondb.net`. If that gives no answer, **your place is looked up from your internet address** at
    `get.geojs.io`, then `ipwho.is`. Weather gets the town's name from `nominatim.openstreetmap.org`, for a position rounded
    to about a kilometre.
  - **Weather, once a place is set:** `api.open-meteo.com` (forecast), `air-quality-api.open-meteo.com`,
    `geocoding-api.open-meteo.com` (city search), and for the United States `api.weather.gov` (alerts) and
    `radar.weather.gov` (radar). Places are sent rounded to about a kilometre. The desktop and the lock screen use the same
    forecast. For the lock screen, `wttr.in` is asked about a place that is written in `weather.conf`.
  - **Media:** genre lookups send artist names to `musicbrainz.org` and `itunes.apple.com`. They are on until you turn them
    off in Settings ▸ Privacy. Synced lyrics are off until you turn them on; then the artist, title and length go to `lrclib.net`.
    Radio connects to the station you play. The ones a new account starts with are on `stream.radioparadise.com` and
    `stream0.wfmu.org`.
  - **Store:** the Arch mirrors, Arch news from `archlinux.org`, and `flathub.org` with its download server `dl.flathub.org`.
    Pictures of an app come from the address its maker gives. With an AUR helper installed, also `aur.archlinux.org`.
  - **Mail and Calendar:** the servers of the accounts and calendars you add. To find a mail server's settings, Mail asks your
    DNS server, then `autoconfig.thunderbird.net`, then your mail domain; these questions carry the part after the @, not
    your whole address. Signing in with your own Google or Microsoft app registration uses `accounts.google.com` and
    `oauth2.googleapis.com`, or `login.microsoftonline.com`. Pictures from the internet inside a message are blocked until
    you ask for them, or choose *Always show* in Mail's preferences.
  - **Calculator, Currency tab:** `api.frankfurter.dev`, for the day's exchange rates.
  - **Containers.** The command `nyxus-distrobox-helper --quick` downloads the system you name: Ubuntu, Debian, Arch and Kali
    from `docker.io`, Fedora from `registry.fedoraproject.org`. With `--create`, it is the server in the image name you give.
  - **SafeSearch.** The helper for parental controls (`nyxus-parental-helper`) can look up `forcesafesearch.google.com`,
    `strict.bing.com`, `restrict.youtube.com` and `safe.duckduckgo.com` through your DNS server. No page in Settings uses it yet.
  - **When you turn it on or ask for it:** virus definitions from `database.clamav.net`; encrypted DNS from Quad9
    (`dns.quad9.net`) or Cloudflare (`cloudflare-dns.com`), with a test lookup of `quad9.net`; speech models from
    `alphacephei.com`; compositor plugins and the shell-only installer from `github.com`; a web search from Start opens
    `duckduckgo.com` in your browser.
  - Links in the apps (help pages, a provider's password page, a package's page) open in your browser when you click them. The
    browser and the apps you install have connections of their own.

  The list was made by reading the source on 22 December 2026, and `tests/test_docs_hygiene.py` compares it with the web
  addresses and server names written there. One that is put together while a program runs, or that a bundled package adds by
  itself, could still be missing.
- Security: Settings ▸ Security (firewall, AppArmor "System Shield", optional encrypted DNS and MAC
  randomisation, a quick malware scan on request). Help: *What is protecting you*.
- Reporting a vulnerability: see [`SECURITY.md`](../SECURITY.md).

## Getting help

1. The **Help** app (F1).
2. Settings ▸ Health (**Super + Shift + H**) for the machine's health, and `nyxus-doctor` in a terminal for a report to attach.
3. Open an issue on the project's GitHub repository (<https://github.com/Joeythekidd/Nyxus-Suxyn>) with what
   you did, what happened, your hardware, and the doctor report. Portability problems are treated as bugs
   ([`CONTRIBUTING.md`](../CONTRIBUTING.md)).
