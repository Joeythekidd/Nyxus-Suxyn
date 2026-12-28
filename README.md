# Nyxus Suxyn

**A desktop operating system on Arch Linux with one look of its own: black layered glass with a little wine in it, pure white icons, and a dark wine accent on the small things.**

[![The Nyxus Suxyn desktop: a starry sky, a column of widgets on the right, and the bar along the bottom with its white icons](docs/assets/shot-desktop.jpg)](docs/assets/shot-desktop.jpg)

**[Watch the 2.0 film](https://nyxussuxyn.com/#film)** (2:19, with sound): from the first light to the lock screen. It plays on the
project's own page, and nothing is loaded before you press play.

It is built from the Hyprland compositor, a shell written in Quickshell (bar, Start menu, lock screen, Settings, widgets),
17 apps of its own (Files, Media, Notes, Calendar, Mail, Calculator, System Monitor, Help and more) and a Calamares
installer, all baked into a bootable ISO. You can also lay the shell over an Arch + Hyprland system you already have.

## Latest Engineering & Security Updates (v2.1)

- **Full-disk LUKS2 encryption ON by default** during install, plus **TPM2 PIN & Secure Boot** support.
- **Live Shield Security Guardian (`nyxus-shieldd`)** watching downloads, autostart entries, and listeners at sign-in, backed by **9 hardened kernel sysctls** and **key-only SSH (`10-nyxus-keyonly.conf`)**.
- **Power-cut-safe kernel updates** — proven **7 out of 7** hard power cuts on encrypted disks (including 4 cuts mid-repair) booting straight back to the desktop with zero data loss.
- **Nyxus Twin (Pure Rust, zero external crates)** — offline VM update verification that tests real kernels, rebuilt initramfs images, and service stability before updates touch your system.
- **Hardware-only fast boot** — drops unused GPU drivers from the boot image (shrinking Intel initramfs from 154 MB to 83 MB) plus a clean **1-second hidden GRUB** straight into the Nyxus planet splash.
- **Cosmic Terminal & Signature Visuals** — shooting-star Ghostty scene with pinned header, curated Files-grade ASCII corner art across signature apps & Settings (with full-size sidebar constellation), and **6 new 4K dot-matrix cosmic wallpapers**.
- **Pro 10-Band Audio EQ** — built-in presets (Deep Bass, Bass Max, Club/Trap, Balanced, Vocal Clarity, Late Night, Flat) with auto-headroom and true-peak limiter.
- **Real-hardware demo videos** are coming soon to [`@NyxusSuxyn`](https://www.youtube.com/@NyxusSuxyn) on YouTube.

## New in version 2.0

- **One look everywhere**: black glass in five layers, with a little wine in it and a thin pale rim. A dark wine marks the small
  things. Bars that show how full something is fade from dark wine into copper. A warning is amber, real trouble is red.
- **Pure white icons**, the same in the bar, Start, the apps, the folders and Settings. The logos of other makers keep
  their own colours, except Chromium's and Chrome's, which are drawn in white too. In the dock, Nyxus's own apps are bare white signs without a tile.
- **The bar's swirls** are soft, matte smoke in black and dark wine.
- **A thin line of dark wine** runs round the cards in Settings, Weather, System Monitor, Hardware and Condition, with the card's
  name set into it. In Start, the quick panel, Media and the Store it runs beside the name of each section.
- **Widgets in three styles.** Seven widgets, and one click dresses them all: cards of black glass, words on the wallpaper beside
  a thin line, or quiet cards on one grid. [They are pictured below](#the-widgets-in-three-styles).
- **Calendar has a new layout**: the month is the centre, and the day, what comes next and the coming holidays stand in a rail at the right.
- **Settings has the same four window buttons as every app**, a white dot in the corner of the row you are on, and one outline
  that shows where the keyboard is.
- **A centerpiece on every page that has something to show**: twelve of the apps, and Condition, and more than twenty pages of
  Settings open with one drawing that says how things stand.
- **Updates of Nyxus itself**, signed. Nothing installs by itself. On a system installed from the image, a restore point is made first.
- **Made for 4K**: twelve new wallpapers, a new clock screensaver, a new icon set.
- **Notices that are true**, said once: a printer that needs something, a low battery, a full disk, a pulled drive.

The whole list is in [`docs/V2-HIGHLIGHTS.md`](docs/V2-HIGHLIGHTS.md). **Upgrading from an earlier version?**
See [`docs/UPGRADING.md`](docs/UPGRADING.md).

| | | |
|---|---|---|
| [![Settings, Printers and scanners: a drawing of the printer with a bar for each of its four inks](docs/assets/shot-settings-printers.jpg)](docs/assets/shot-settings-printers.jpg) | [![Files on a folder of wallpapers, with what the folder holds and how full the drive is at the top](docs/assets/shot-files.jpg)](docs/assets/shot-files.jpg) | [![Clock on its World clock page: the time, an arc of the day with the cities on it, and a row for each city](docs/assets/shot-clock.jpg)](docs/assets/shot-clock.jpg) |
| Settings → Printers & scanners | Files | Clock |
| [![Media, its home page with albums and playlists](docs/assets/shot-media.jpg)](docs/assets/shot-media.jpg) | [![Calendar on the month, with two events and the day at the side](docs/assets/shot-calendar.jpg)](docs/assets/shot-calendar.jpg) | [![Photos with a picture open for editing: crop, light, colour and filters](docs/assets/shot-photo-editor.jpg)](docs/assets/shot-photo-editor.jpg) |
| Media | Calendar | Photos, editing a picture |
| [![Weather on an invented town: the sky behind the page, the hours, the week and the rain to come](docs/assets/shot-weather.jpg)](docs/assets/shot-weather.jpg) | [![System Monitor: the processor's curve with a bar for each thread, memory, storage, temperatures and alerts](docs/assets/shot-system-monitor.jpg)](docs/assets/shot-system-monitor.jpg) | [![The Store on its home page, with a featured app and collections](docs/assets/shot-store.jpg)](docs/assets/shot-store.jpg) |
| Weather | System Monitor | Store |
| [![Hardware on an invented computer: its parts, their load and their heat, with lines that move](docs/assets/shot-hardware.jpg)](docs/assets/shot-hardware.jpg) | [![Start, open over the desktop with its search box and the pinned apps](docs/assets/shot-start.jpg)](docs/assets/shot-start.jpg) | [![The lock screen: the Earth beside the time and the password field](docs/assets/shot-lock.jpg)](docs/assets/shot-lock.jpg) |
| Hardware | Start | Lock screen |

### The widgets, in three styles

| Classic | Open | Board |
|---|---|---|
| [![Classic: cards of black glass with a clock with hands, a sticky note and a calendar](docs/assets/shot-widgets-classic.jpg)](docs/assets/shot-widgets-classic.jpg) | [![Open: the time, the weather, a taped note, a picture and two events stand on the starry sky without any card, beside a thin line](docs/assets/shot-widgets-open.jpg)](docs/assets/shot-widgets-open.jpg) | [![Board: the same widgets in quiet cards of black glass on one grid](docs/assets/shot-widgets-board.jpg)](docs/assets/shot-widgets-board.jpg) |

The same desktop three times, with Clock, Weather, Sticky note, Calendar and Photos switched on. Classic takes more room, so its
column runs on below and scrolls. Vitals and Now Playing are the other two. You change the style in Settings → Desktop widgets.

### Settings, five pages one after another (the picture moves)

![Settings moving through five of its pages: Appearance, Wallpaper, Storage, Printers and scanners, and USB, each with its own drawing at the top](docs/readme/moving-settings.webp)

More pictures and short clips are on the show page, **[NyxusSuxyn.com](https://nyxussuxyn.com/)** (the same page is in this
repository as [`docs/index.html`](docs/index.html)). [How it's built](https://nyxussuxyn.com/built/) shows what is
inside, layer by layer, and [Security](https://nyxussuxyn.com/security/), [Help](https://nyxussuxyn.com/help/) and
[News](https://nyxussuxyn.com/news/) have pages of their own.

The pictures were made in December 2026 from the shell in this repository, by [`docs/dev/take-pictures.py`](docs/dev/take-pictures.py):
a closed demo session with a demo user and no network. Nothing in them is retouched. The names, the files, the printer,
the drives, the town and the computer in Hardware are invented. In System Monitor the names and sizes of the parts are
invented too; the load, the heat, the fans, the battery, the running time and the kernel are those of the laptop they were
taken on.

## How it is made

Almost nothing you see moving is a film. It is worked out while you look, and the notes on how, with the attempts that
failed, are in the source. The size of it: 17 apps, 58 Settings pages, 7 desktop widgets, 80 shader files and more than
370 tests.

**What you see**

- **The sky** ([`headliner.frag`](quickshell/shaders/headliner.frag)). Every star is a hard point of light, with no glow and no
  blur. The stars lie in layers that never line up, so no pattern shows, and each twinkles at its own pace. Between them the
  picture is exact black: on an OLED screen those pixels are off.
- **The black glass** ([`mbglass.frag`](quickshell/shaders/mbglass.frag)). For each pixel it works out how much dark glass you are
  looking through, and takes light away by the same law that makes deep water dark. It stands still, so it costs nothing until
  something changes.
- **The smoke in the bar** ([`Swirl.qml`](quickshell/Swirl.qml) and 11 shaders). A real fluid, solved on the graphics card in ten
  stages, with 22 rounds of pressure in every step, in time with your screen. It was rebuilt again and again. One version bent
  light through the smoke; it was built, measured and removed, because smooth black has nothing in it to bend. The last change
  took the shine off and made the smoke matte.
- **The music** ([`BarSpectrum.qml`](quickshell/BarSpectrum.qml)). 384 levels of sound behind your apps, drawn in one go. This is
  the third version: the first had bars that were too wide, the second was too stiff and would have taken about a whole
  processor core.
- **The planet at start-up** ([`render-earth-v6.py`](boot/render-earth-v6.py)). A script turns one still picture into ninety
  frames, with the desktop's own stars around it. The same planet is there while the computer starts, while you sign in and
  while the desktop loads.
- **The Earth on the lock screen** ([`LockEarth.qml`](quickshell/LockEarth.qml)). The ground and the city lights are NASA's, the
  daylight is where the sun is this minute, and the clouds come from weather satellites.
- **Weather** ([`weather_atmos.frag`](quickshell/shaders/weather_atmos.frag)). One shader holds eight kinds of weather, and a change
  slides from one to the next.

**What you use**

- **Settings** ([`Settings.qml`](quickshell/Settings.qml)). 58 pages in one app, with a search that knows them all.
- **The apps.** Seventeen, written for this desktop from the same parts, so they look alike and share their keys. They are not
  small: Calendar, Notes and Weather are each over 3,000 lines.

**What keeps it standing**

- **The lock** ([`nyxus-lock-guard`](bin/nyxus-lock-guard)). It never locks an account that has no password, because nobody could
  open it again. If the lock screen does not answer that it is ready, a second, plainer lock takes over.
- **The supervisor** ([`nyxus-shell-supervisor`](bin/nyxus-shell-supervisor)). If the desktop's program crashes or hangs, it is
  started again, and if a new copy will not start, the last one that worked is used. Your windows stay where they were.
- **The image and its updates.** Built with archiso, installed with Calamares, with signed packages. On a system installed from the
  image, a snapshot is taken before and after each update, and you can undo just that one. Each job that touches the system has a
  permission of its own.

[**Glass and swirls**](https://nyxussuxyn.com/craft/glass-and-swirls.html) lets you stir the fluid in your
browser, step through its ten stages, take the glass apart and read how the swirl came to be. Three more pages cover the
[sky](https://nyxussuxyn.com/craft/living-sky-and-4k.html), the
[windows and Settings](https://nyxussuxyn.com/craft/window-craft-and-settings.html) and the
[safety net](https://nyxussuxyn.com/craft/safety-and-architecture.html).

## Watch it

Each film stands on a page of the project, as a file beside it and not in an outside player, and starts only when you press play.

| [![A still from the 2.0 film](docs/assets/film-nyxus-2.jpg)](https://nyxussuxyn.com/#film) | [![A still from the Control Hub film: the board with its build lanes, messages and tasks](docs/assets/film-control-hub.jpg)](https://nyxussuxyn.com/control-hub/#film) | [![A still from the Pocket film: the board on a phone](docs/assets/film-pocket.jpg)](https://nyxussuxyn.com/pocket/#film) |
|---|---|---|
| **[Nyxus Suxyn 2.0](https://nyxussuxyn.com/#film)** (2:19), also [on YouTube](https://www.youtube.com/watch?v=itlI8ZPJXSk). Real desktop, demo computer. The Earth in it is a time-lapse. | **[Nyxus Control Hub](https://nyxussuxyn.com/control-hub/#film)** (0:58). Nyxus's multi-stage engineering control board for isolated builds, independent verification gates, and release governance. Real program, demo project. | **[Nyxus Pocket](https://nyxussuxyn.com/pocket/#film)** (0:48). The same board on a phone. Real program, demo project. |

[Control Hub](https://nyxussuxyn.com/control-hub/) and [Pocket](https://nyxussuxyn.com/pocket/) are a
[project of their own](https://github.com/Joeythekidd/Nyxus-Control-Hub), free and open source. Upcoming
real-hardware demo videos are coming soon to the [YouTube channel (`@NyxusSuxyn`)](https://www.youtube.com/@NyxusSuxyn).

From before 2.0, and in an older look: the [tour of version 1.0](https://youtu.be/qmyNnICf97c) (1:07) and the
[first Control Hub tour](https://youtu.be/duV3TDRZ49k) (0:44).

**Status: early software.** It has been tested in a QEMU/KVM virtual machine (UEFI) and on its
author's own laptops, and nowhere else (`iso-builder/RELEASE-NOTES.md`, "Known limitations"). Expect rough edges
on other hardware, and please report them.

**Secure Boot must be off to install**: the USB image is not signed for it. Once the system is installed,
`nyxus-secureboot` sets it up with keys of your own and you switch it on in the firmware;
[`docs/SECURE-BOOT.md`](docs/SECURE-BOOT.md) has the steps and says what Secure Boot does and does not check. **Disk encryption:** the installer's automatic
partitioning offers **Encrypt system**, which locks the disk with a passphrase (LUKS2).

**Not supported yet:** NVIDIA cards older than Turing (GTX 16xx / RTX 20xx is the oldest that gets the NVIDIA
driver; older ones run on the open `nouveau` driver), and right-to-left languages (Arabic, Hebrew, Persian,
Urdu). The interface is English, with more languages to come.

## Install it yourself

You need an x86-64 PC with UEFI, 4 GB of RAM or more, 25 GB of disk (40 GB is comfortable) and an 8 GB USB
stick. See [`docs/ISO.md`](docs/ISO.md) for the full requirements.

### 1. Download the ISO and verify it

<!-- release:image -->
Version 2.0.0 is the signed image `nyxus-suxyn-2026.12.27-x86_64.iso`: 6.0 GiB (6,465,044,480 bytes), built from commit `7bf2fe25` with 380 packages on its list.

| File | |
|---|---|
| [`nyxus-suxyn-2026.12.27-x86_64.iso`](https://download.nyxussuxyn.com/v2.0.0/nyxus-suxyn-2026.12.27-x86_64.iso) | the image |
| [`.sha256`](https://download.nyxussuxyn.com/v2.0.0/nyxus-suxyn-2026.12.27-x86_64.iso.sha256), [`.b2`](https://download.nyxussuxyn.com/v2.0.0/nyxus-suxyn-2026.12.27-x86_64.iso.b2) | checksums |
| [`.sig`](https://download.nyxussuxyn.com/v2.0.0/nyxus-suxyn-2026.12.27-x86_64.iso.sig) | the signature |
| [`.buildinfo`](https://download.nyxussuxyn.com/v2.0.0/nyxus-suxyn-2026.12.27-x86_64.iso.buildinfo) | how it was made |

SHA-256: `d5cac9cf77cb49d7ac7cc571c75a60b6c3a12b13d4afe004b396d87d96195360`
<!-- /release:image -->

Check it before you write it to a stick. From a checkout of this repository, with the files above in one folder:

<!-- release:tool -->
```bash
gpg --import packaging/keys/nyxus-signing.asc   # once
bin/nyxus-iso-verify path/to/nyxus-suxyn-2026.12.27-x86_64.iso
```
<!-- /release:tool -->

A checksum that comes from the same place as the image proves only that the download is not corrupt. The
detached signature proves it is the image that was built. You do not need this repository to check it. With
the `.iso`, `.iso.sha256`, `.iso.sig` and the public key in one folder:

<!-- release:check -->
```bash
sha256sum -c nyxus-suxyn-2026.12.27-x86_64.iso.sha256      # integrity
gpg --import nyxus-signing.asc      # once
gpg --fingerprint 7537EEED1D9FCC210A36B3866E39E1D8D3AE8D40 # must match a fingerprint you got from a second source
gpg --verify nyxus-suxyn-2026.12.27-x86_64.iso.sig nyxus-suxyn-2026.12.27-x86_64.iso
```
<!-- /release:check -->

The public key is in this repository as [`packaging/keys/nyxus-signing.asc`](packaging/keys/nyxus-signing.asc).
`bin/nyxus-iso-verify` runs the same checks and says plainly whether the result is integrity only or integrity plus authenticity. Details: [`docs/ISO.md`](docs/ISO.md#verifying-a-download).

### 2. Write it to a stick and start from it

Writing erases the stick, and `/dev/sdX` must be the whole stick, not a partition. Check with `lsblk` first.

<!-- release:write -->
```bash
sudo dd if=nyxus-suxyn-2026.12.27-x86_64.iso of=/dev/sdX bs=4M conv=fsync oflag=direct status=progress
```
<!-- /release:write -->

GNOME Disks ("Restore Disk Image") or Rufus in DD mode also work. Turn Secure Boot off in the firmware, then
start the PC from the stick (a firmware boot-menu key, often F12). A virtual machine with UEFI works too, and
needs no stick.

### 3. Open Install Nyxus Suxyn

The live desktop starts by itself; nothing is written to your disk until you double-click
**Install Nyxus Suxyn** and confirm. "Erase disk" wipes the whole disk you select and sets it up with Btrfs;
tick **Encrypt system** there if you want the disk locked with a passphrase. After the install, restart, remove
the stick, and sign in. A short setup wizard runs once. For Secure Boot afterwards, see
[`docs/SECURE-BOOT.md`](docs/SECURE-BOOT.md).

### Upgrading from an earlier version

You do not have to install again — follow the step-by-step upgrade guide in [`docs/UPGRADING.md`](docs/UPGRADING.md).

### Already on Arch with Hyprland?

Install only the shell on top of your system. Nothing here pipes a download into a shell: you fetch the
source, look at it, and run it yourself.

```bash
git clone https://github.com/Joeythekidd/Nyxus-Suxyn.git ~/src/Nyxus-Suxyn
cd ~/src/Nyxus-Suxyn
git log -1 --format='%H %an %ad'      # note the commit; compare it with the one the maintainer announced
less tools/apply-shell.sh             # read what it will do
tools/apply-shell.sh --preflight-only # diagnose, change nothing
tools/apply-shell.sh                  # deploy; makes a rollback snapshot first
```

`apply-shell.sh` mostly changes user-level configuration (`~/.config/quickshell`, `~/.config/hypr`, GTK
themes) and does not touch the boot chain. It does also install two system pieces: the privileged helpers
(`libexec/`) into `/usr/local/libexec` and the polkit actions (`polkit/actions/*.policy`) into
`/usr/share/polkit-1/actions`. For those it must be able to become root. When it cannot, it stops and changes
nothing: run `sudo -v` first, or leave the two pieces out with `--user-only`.
Without those two pieces the privileged Settings controls (accounts, firewall, backup, updates) do not work.
What you set yourself stays: screens, your shortcuts and window rules, sleep times, terminal settings. The script
names every file of yours that it kept, merged or replaced. What it replaces goes to
`~/.local/share/nyxus/shell-bak-<timestamp>/` with a `RESTORE.txt` that holds the undo command (it covers the user
config, not the two system locations); when a step fails it puts everything back by itself. The stack it expects is listed in
[`DEPENDENCIES.md`](DEPENDENCIES.md).

## Using it

Press **Super + Space** for the Start menu, **Super + I** for Settings, **F1** for Help in any app, and
**Super + /** for the shortcut sheet. The built-in **Help** app is the manual for everyday use;
[`docs/USER-GUIDE.md`](docs/USER-GUIDE.md) covers install, first run, updates, recovery, privacy and getting
help in one page.

## Documentation

| | |
|---|---|
| [`docs/USER-GUIDE.md`](docs/USER-GUIDE.md) | Install, first run, updates, recovery, privacy, getting help |
| [`docs/V2-HIGHLIGHTS.md`](docs/V2-HIGHLIGHTS.md) | What is new in version 2.0 |
| [`docs/UPGRADING.md`](docs/UPGRADING.md) | From version 1.0 to 2.0, and later updates |
| [`docs/ISO.md`](docs/ISO.md) | Requirements, tested hardware, verifying a download |
| [`iso-builder/RELEASE-NOTES.md`](iso-builder/RELEASE-NOTES.md) | What a release contains, and its known limitations |
| [`DEPENDENCIES.md`](DEPENDENCIES.md) | What the shell-only install expects |
| [`SECURITY.md`](SECURITY.md) | Security model and how to report a vulnerability |
| [`docs/SECURE-BOOT.md`](docs/SECURE-BOOT.md) | Turning Secure Boot on after the install, with keys of your own |
| [`CONTRIBUTING.md`](CONTRIBUTING.md) | Scope, conventions, and when to fork instead |
| [`docs/dev/BUILDING.md`](docs/dev/BUILDING.md), [`docs/dev/REPO-OVERVIEW.md`](docs/dev/REPO-OVERVIEW.md) | Building from source; what is where |
| [`docs/ASSET-MANIFEST.md`](docs/ASSET-MANIFEST.md) | Where every bundled image, sound and icon came from |

## Licence

Code and first-party artwork are under the GNU General Public License, version 3 or later (GPL-3.0-or-later); see
[`LICENSE`](LICENSE) and [`docs/ASSET-MANIFEST.md`](docs/ASSET-MANIFEST.md) for the exceptions it records.
Copyright (C) 2026 Joseph Anthony.

The names "Nyxus" and "Nyxus Suxyn" and their logos are the project's marks and are not covered by that licence: a
modified version needs a name of its own. `LICENSE` has the details, and the notices of third-party code.

Created by Joseph Anthony.

Shared as-is, without warranty. The ISO and installer install an operating system and modify the boot
chain: use them deliberately, and back up first.
