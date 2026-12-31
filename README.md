# Nyxus Suxyn

**A complete desktop operating system on Arch Linux, built to hold up: updates you can take back, a disk that is encrypted from the start, and a desktop that comes back by itself after a crash. All of it in one look, black glass with a little wine in it.**

[![The Nyxus Suxyn desktop: a starry sky, a column of widgets on the right, and the bar along the bottom with its white icons](docs/assets/shot-desktop.jpg)](docs/assets/shot-desktop.jpg)

**[Watch the film](https://nyxussuxyn.com/#film)** (4:12, with sound): the whole desktop, from the first light to the lock screen,
with its security at work and a benchmark on a real laptop. It plays on the project's own page, and nothing is loaded before you press play.

Nyxus Suxyn is a complete Linux desktop operating system: Arch Linux, the Hyprland Wayland compositor, a desktop shell of its own
written with Qt 6 and Quickshell (bar, Start menu, lock screen, Settings, widgets), 17 apps of its own and a Calamares installer, all
baked into a bootable ISO. You can also lay the shell over an Arch + Hyprland system you already have.

I've been building this since April 2026, using my own skills + AI. It grew out of an earlier build, NyX OS. This version was started in
August 2026, and the public code starts with version 2.0, on December 27, 2026.

**[Install it](#install-it-yourself)** · **[Website](https://nyxussuxyn.com/)** · **[What it has](#what-it-has)** · **[Benchmarks](#bare-metal-benchmarks-msi)** · **[How it is made](#how-it-is-made)** · **[Security](SECURITY.md)** · **[User guide](docs/USER-GUIDE.md)** · **[Help out](#help-out)**

## More than looks

The glass is what you see first. This is what works underneath it:

1. **An update you don't like can be undone.** On a system installed from the image, a restore point is made before and after
   each one, and you can take back just that update.
2. **A power cut in the middle of an update.** We cut the power seven times during a kernel update, in a virtual machine. It came back to
   the desktop by itself each time. A fresh install from the 2.1.1 image has this from its first start.
3. **If the program that draws the desktop crashes, it starts again.** Your other programs keep running, and Nyxus offers to reopen its
   own windows.
4. **Your disk is encrypted unless you say no.** The installer has it ticked from the start. A firewall, AppArmor and signed packages
   come with it, and there is no telemetry.
5. **Shield keeps watch.** It looks at downloads, programs that start by themselves, open ports and USB devices. It only watches, it never
   runs as root, and nothing leaves your computer.
6. **Every system job has its own permission.** There are 66 named jobs, and saying yes to one does not open the others.
7. **It runs on real computers.** Three laptops so far, with more than 370 tests behind it and a [benchmark](#bare-metal-benchmarks-msi) from a real one.
8. **Nothing goes in on trust.** One person's own skills and AI build it, so each change is tested, checked on its own, and looked at once
   more. From December 18 to 28, 2026, 99 of 227 changes were sent back at least once before they went in.

## What it has

| | |
|---|---|
| **Files** | Folders, drives, archives and trash, with a card that says what a folder holds and how full the drive is |
| **Media** | Songs, albums, playlists and radio, a 10-band equalizer with presets, and a bar that draws what is playing |
| **Mail, Calendar, Notes** | Any IMAP account; a month with the day beside it; notes with the finished page next to the text |
| **Photos** | A library, albums and an editor for crop, light and colour that keeps the original |
| **System Monitor, Hardware** | Load, heat, memory, fans, battery and the busiest programs, live |
| **Settings** | 58 pages in one app, with a search that knows them all |
| **Weather, Clock** | The hours and the week in front of the sky they describe; world time, alarms, timers and a stopwatch |
| **Store** | Programs from Arch, Flathub and the AUR in one place |
| **Text Editor, Reader, Archive, Calculator, Screenshot, Help** | The small ones that are always needed |
| **Terminal** | Ghostty, in the colours of the desktop |
| **Desktop** | Seven widgets in three styles, 4K wallpapers, two screensavers and a lock screen with the Earth in real daylight |
| **Accessibility** | Text up to 130%, high contrast, less motion, less transparency, filters for three kinds of colour blindness, zoom with Super + Alt + scroll, an on-screen keyboard, mono sound and the Orca screen reader. All on one page in Settings |
| **Gaming** | Game Mode (Super + Alt + G) silences notifications, sets blur, shadows and animations aside, and asks for full power. When it ends, your own settings come back. GameMode, MangoHud and gamescope are included. Steam is in the Store |
| **A second kernel** | The long-term kernel is installed beside the newest one |
| **A way back** | Btrfs and Snapper keep a restore point for each update, and you can undo just that update. The boot menu lists the restore points too |
| **Protection** | LUKS2 disk encryption, a firewall, AppArmor, signed packages, Secure Boot with your own keys, no telemetry |

## What it is built with

| | |
|---|---|
| **Arch Linux** | The base: the kernel, the drivers and the packages |
| **Hyprland** | The Wayland compositor that places and draws the windows |
| **Qt 6 and Quickshell** | The desktop shell and the apps, written in QML, with shaders for the glass, the sky and the smoke in the bar |
| **C++20** | The media engine: library, playback, equalizer and the analysis of the sound |
| **Python and Bash** | The system tools behind the pages |
| **Btrfs and Snapper** | Snapshots before and after an update |
| **LUKS2, TPM2, Secure Boot** | The locks on the disk and on the start (TPM2 with a PIN: in the server installer, from 2.1) |
| **PipeWire and Easy Effects** | The sound, and what shapes it |
| **Polkit** | 66 named jobs for the system, each with a permission of its own |
| **Calamares and archiso** | The installer, and the tool that makes the image |
| **Rust** | [Nyxus Twin](#new-in-version-21), a project of its own that is in development: standard library only, no outside crates |

Every change passes three separate stages: build and test, an independent check, and a last check before it goes in.
From December 18 to 28, 2026, 227 pieces of work went in, and 99 of them were sent back at least once first. The board that keeps
this order is ours too: [Nyxus Control Hub](https://github.com/Joeythekidd/Nyxus-Control-Hub), free and open source.

## New in update 2.1.1

Faster apps (Calendar opens in less than half the time), separate screen-off and sleep times on battery, and Shield's security alerts in
Settings and on the Ctrl+Alt+Del screen. Already on 2.1.0? Go to Settings > Updates. No reinstall needed. New here? [Download](#install-it-yourself) the 2.1.1 image.

[What's new](https://nyxussuxyn.com/news/#v211) · [The full list](CHANGELOG.md)

Noticed something, or have an idea? [Tell us](#help-out). The more we know, the better it gets for everyone.

## New in version 2.1

**Out now:** [download it](#install-it-yourself). There are pictures on the [News](https://nyxussuxyn.com/news/) page, and the whole
list is in [`CHANGELOG.md`](CHANGELOG.md).

- **Encryption by default.** The installer starts with full-disk LUKS2 encryption ticked. The server installer can tie the disk
  to the computer's TPM2 chip, with a PIN.
- **Shield, a guardian** (`nyxus-shieldd`). From sign-in on it watches downloads, autostart entries, open ports and USB devices.
  It only watches, it never runs as root, and nothing leaves the computer. Nine kernel settings are stricter too, and SSH takes keys only.
- **Kernel updates that survive a power cut.** We cut the power seven times during an update, on an encrypted disk in a virtual
  machine. Four of the cuts hit the repair itself. Each time the computer came back to the desktop by itself.
- **A faster start.** The boot image holds only the drivers this computer needs: on one Intel laptop it went from 154 MB to 83 MB.
  The boot menu stays hidden for one second, and Esc opens it.
- **A night sky in the terminal.** Shooting stars behind your words, and a pinned header with the NYXUS swirl, if you like.
- **Six wallpapers drawn in characters**, all in 4K, small pieces of the same sky in the corners of the apps, and a constellation in Settings.
- **New presets for the 10-band equalizer** (Deep Bass, Bass Max, Club / Trap, Balanced, Vocal Clarity, Podcast / Speech, Late Night, Flat),
  automatic headroom and a peak limiter.

**Known fault, repaired in 2.1.1.** On laptops with Intel graphics, System Monitor could show the graphics chip busier than it is.

**In development: Nyxus Twin.** A project of its own, in pure Rust without outside crates. It rehearses an update on a throwaway,
offline copy of a system before the real one is touched. It is in its first stage and not part of 2.1.

**Licence.** Code and the artwork released with 2.0 are open source under `GPL-3.0-or-later`. New artwork from v2.1 onward, along with the Nyxus and Nyxus Suxyn names and logos, remain all rights reserved.
See [Licence](#licence).

## Bare-Metal Benchmarks (MSI)

Version 2.1, measured on December 28, 2026 on a real laptop: an MSI with an Intel Core i7-12700H, an RTX 3060, 8 GB of
memory and an NVMe drive, the whole disk encrypted with LUKS2. The test runs in [the film](https://nyxussuxyn.com/#film), at 3:24.

| | Measured | |
|---|---|---|
| **Start** | 3.01 s | From the start of userspace to `graphical.target`. The firmware, the boot menu and the kernel run before that and are not in it |
| **At rest** | 3.6% CPU | Median of six 10 s samples (3.2 to 4.0%): nothing open, 144 Hz screen on, the smoke in the bar moving. About 0.5% with the screen off |
| **Graphics at rest** | 57% of the Intel chip | Most of it is the smoke, worked out live. Reduce motion in Settings holds it still and brings this close to zero |
| **While recording** | 5.8% CPU | A 1080p recording (VAAPI), System Monitor and the terminal running. The Intel chip is at 82% then |
| **Writing** | 1.2 GB/s | 512 MiB of random data through LUKS2 and Btrfs, until the drive has it. Median of three |
| **Reading** | 2.9 GB/s | From the drive itself, past the memory. Median of three |
| **Hyprland's answer** | 0.2 ms | Median of 100, asked over its own socket |
| **Memory at rest** | 3.5 of 7.4 GiB | Nothing open, after eight hours of running. The Nyxus shell holds 1.2 GiB of it |
| **Boot image** | 154 MB → 83 MB | With only the drivers one Intel laptop needs, new in 2.1. The start above still used a larger one |
| **Desktop killed** | Back in 5.8 s | `kill -9` on the desktop shell while a job ran in a terminal. It came back by itself and the job never stopped. [Watch it](https://nyxussuxyn.com/built/#crash) |
| **Power cuts** | 7 of 7 survived | On an encrypted disk, in a virtual machine and not on this laptop |

## Installed on real hardware

Three laptops run Nyxus Suxyn, each installed from a Nyxus image, not only a virtual machine:

| Laptop | Inside | Nyxus since | Installed from |
|---|---|---|---|
| **MSI Stealth GS77** | Core i7-12700H, Intel graphics and RTX 3060, 8 GB | April 2026, first as NyX OS | The public 2.0.0 image, with the disk encrypted. The benchmark above is this one |
| **Alienware 15** | Ryzen 7 260, Radeon 780M and RTX 5050, 24 GB | September 2026 | An early image of September 2026, updated since. Nyxus is made on it, every day |
| **Lenovo IdeaPad 1** | Ryzen 3 7320U, Radeon 610M, 6 GB usable | December 28, 2026 | A 2.1 test image, with the disk encrypted |

The smoke in the bar is hard work for a small graphics chip like the IdeaPad's. Reduce motion in Settings holds it still.

What do you run it on? Tell us, ask anything or show your setup in the **[discussions](https://github.com/Joeythekidd/Nyxus-Suxyn/discussions)**.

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
| [![Settings, Printers and scanners: a drawing of the printer with a bar for each of its four inks](docs/assets/shot-settings-printers.jpg)](docs/assets/shot-settings-printers.jpg) | [![Files on a folder of wallpapers, with what the folder holds and how full the drive is at the top, a planet's edge drawn in characters in the corner](docs/assets/shot-files.jpg)](docs/assets/shot-files.jpg) | [![Clock on its World clock page: the time, an arc of the day with the cities on it, and a row for each city, a half moon drawn in characters in the corner](docs/assets/shot-clock.jpg)](docs/assets/shot-clock.jpg) |
| Settings → Printers & scanners | Files | Clock |
| [![Media, its home page with albums and playlists](docs/assets/shot-media.jpg)](docs/assets/shot-media.jpg) | [![Calendar on the month, with two events and the day at the side, a moon drawn in characters in the corner](docs/assets/shot-calendar.jpg)](docs/assets/shot-calendar.jpg) | [![Photos with a picture open for editing: crop, light, colour and filters](docs/assets/shot-photo-editor.jpg)](docs/assets/shot-photo-editor.jpg) |
| Media ([hear it](https://nyxussuxyn.com/#apps)) | Calendar | Photos, editing a picture ([watch a whole edit](https://nyxussuxyn.com/#photo-edit)) |
| [![Weather on an invented town: the sky behind the page, the hours, the week and the rain to come](docs/assets/shot-weather.jpg)](docs/assets/shot-weather.jpg) | [![System Monitor: the processor's curve with a bar for each thread, memory, storage, temperatures and alerts, a black hole drawn in characters behind the cards](docs/assets/shot-system-monitor.jpg)](docs/assets/shot-system-monitor.jpg) | [![The Store on its home page, with a featured app and collections, a planet drawn in characters in the corner](docs/assets/shot-store.jpg)](docs/assets/shot-store.jpg) |
| Weather | System Monitor | Store |
| [![Hardware on an invented computer: its parts, their load and their heat, with lines that move, a planet drawn in characters behind the gauges](docs/assets/shot-hardware.jpg)](docs/assets/shot-hardware.jpg) | [![Start, open over the desktop with its search box and the pinned apps](docs/assets/shot-start.jpg)](docs/assets/shot-start.jpg) | [![The lock screen: the Earth beside the time and the password field](docs/assets/shot-lock.jpg)](docs/assets/shot-lock.jpg) |
| Hardware | Start | Lock screen |

### One picture, from almost black

[![One picture of a mountain lake at night, before on the left, almost black, and after on the right, with blue in the shadows and gold on the peaks](docs/assets/film-photo-edit.jpg)](https://nyxussuxyn.com/#photo-edit)

Before on the left, after on the right, edited in the Photos app that comes with the system. **[Watch the whole edit](https://nyxussuxyn.com/#photo-edit)**
(1:09, with sound). It is saved as a copy, and the original stays as it was.

### The widgets, in three styles

| Classic | Open | Board |
|---|---|---|
| [![Classic: cards of black glass with a clock with hands, a sticky note and a calendar](docs/assets/shot-widgets-classic.jpg)](docs/assets/shot-widgets-classic.jpg) | [![Open: the time, the weather, a taped note, a picture and two events stand on the starry sky without any card, beside a thin line](docs/assets/shot-widgets-open.jpg)](docs/assets/shot-widgets-open.jpg) | [![Board: the same widgets in quiet cards of black glass on one grid](docs/assets/shot-widgets-board.jpg)](docs/assets/shot-widgets-board.jpg) |

The same desktop three times, with Clock, Weather, Sticky note, Calendar and Photos switched on. Classic takes more room, so its
column runs on below and scrolls. Vitals and Now Playing are the other two. You change the style in Settings → Desktop widgets.

### Settings, four pages one after another (the picture moves)

![Settings moving through four of its pages: Storage, Weather, Display and Terminal, each with its own picture of space drawn in characters](docs/readme/moving-settings.webp)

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
  blur. The stars lie in seven layers, each turned by its own angle, so no pattern shows. Each twinkles at its own pace, in two
  waves set apart by the golden ratio. Between them the
  picture is exact black: on an OLED screen those pixels are off.
- **The black glass** ([`mbglass.frag`](quickshell/shaders/mbglass.frag)). For each pixel it works out how much dark glass you are
  looking through, and takes light away by the Beer-Lambert law, the one that makes deep water dark. It stands still, so it costs
  nothing until something changes.
- **The blacks and the wine** ([`Theme.qml`](quickshell/Theme.qml)). Black is not a color, it is light that is missing. Onyx
  (`#050407`) is for the deep places and Jet (`#0E0C11`) for sheets and tiles, both under half a percent of the light of white.
  The wine is not painted on: three soft pools of light, rose, darker rose and a breath of teal, are
  [added inside the glass](quickshell/shaders/sept/bleed.frag), one over the other. The thin lines are one tone, `#701848`. It is in no
  rainbow: no single wave of light has it. The screen sends red, some blue and almost no green, and your eye makes the wine.
- **One look everywhere**. The bar, Start, the widgets, the lock screen, Settings and the apps are written with Quickshell, from
  the same parts, and more than 600 files read the look from that one `Theme.qml`. The sign-in screen is
  [built out of the desktop's own files](scripts/install-greeter.sh).
- **The smoke in the bar** ([`Swirl.qml`](quickshell/Swirl.qml) and 11 shaders). A real fluid: the Navier-Stokes
  equations, the same ones engineers use to study air flowing over a wing, in a small 2D version solved live on the graphics card in ten
  stages, with 22 rounds of pressure in every step, in time with your screen. It began as a port of Pavel Dobryakov's open WebGL
  fluid simulation, and was rebuilt again and again. One version bent light through the smoke; it was built, measured and
  removed, because smooth black has nothing in it to bend. The last change took the shine off and made the smoke matte.
- **The music** ([`BarSpectrum.qml`](quickshell/BarSpectrum.qml)). A Fourier transform takes the sound apart
  about 94 times a second. 384 levels of it stand behind your apps, drawn in one go. This is
  the third version: the first had bars that were too wide, the second was too stiff and would have taken about a whole
  processor core.
- **The music player** ([`Media.qml`](quickshell/Media.qml)). The record turns at 33⅓ rounds a minute, only while the music
  plays. The bars are measured from the sound. The equalizer makes room before it lifts the bass, and a limiter guards the peaks.
  Words follow the song, and it was tried with 30,000 songs.
- **The planet at start-up** ([`render-earth-v6.py`](boot/render-earth-v6.py)). A script turns one still picture into ninety
  frames, with the desktop's own stars around it. The same planet is there while the computer starts, while you sign in and
  while the desktop loads.
- **The Earth on the lock screen** ([`LockEarth.qml`](quickshell/LockEarth.qml)). Tell Weather your place, and the
  globe faces it. Every minute the line between day and night moves on with the real sun. The ground and the city lights are
  NASA's, and the clouds come from weather satellites.
- **Your password draws a constellation** ([`StarTrack.qml`](quickshell/StarTrack.qml)). On the lock screen each letter becomes a star, and a
  line joins it to the last. The stars know how many letters there are, never which. It fits the name: Nyx is the Greek night,
  Erebus, her husband, the darkness. Nyx and the end of Erebus make Nyxus. Read it backwards, and you get Suxyn.
- **Hemera** ([`nyxus-hemera`](bin/nyxus-hemera)). The virus scanner carries the name of their daughter, the day. She uses ClamAV, locks
  what she finds in a vault, and asks you. She never deletes anything on her own.
- **The Moon on the lock screen** ([`LockMoon.qml`](quickshell/LockMoon.qml), off until you switch it on). Nobody drew the
  crescent. It is a ball with the craters NASA measured, lit from where the sun is, so tonight's phase comes out by itself.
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
  started again, and if a new copy will not start, the last one that worked is used. Your other programs keep running.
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

| [![A still from the film of Nyxus Suxyn](docs/assets/film-nyxus-2.jpg)](https://nyxussuxyn.com/#film) | [![A still from the Control Hub film: the board with its build lanes, messages and tasks](docs/assets/film-control-hub.jpg)](https://nyxussuxyn.com/control-hub/#film) | [![A still from the Pocket film: the board on a phone](docs/assets/film-pocket.jpg)](https://nyxussuxyn.com/pocket/#film) |
|---|---|---|
| **[Nyxus Suxyn](https://nyxussuxyn.com/#film)** (4:12), with what v2.1 brings. Real desktop, demo computer; the security scenes are the released 2.1.0 in a virtual machine, the benchmark is a real MSI laptop. The Earth in it is a time-lapse. The [film of 2.0](https://www.youtube.com/watch?v=itlI8ZPJXSk) is on YouTube. | **[Nyxus Control Hub](https://nyxussuxyn.com/control-hub/#film)** (0:58). Nyxus's multi-stage engineering control board for isolated builds, independent verification gates, and release governance. Real program, demo project. | **[Nyxus Pocket](https://nyxussuxyn.com/pocket/#film)** (0:48). The same board on a phone. Real program, demo project. |

[Control Hub](https://nyxussuxyn.com/control-hub/) and [Pocket](https://nyxussuxyn.com/pocket/) are a
[project of their own](https://github.com/Joeythekidd/Nyxus-Control-Hub), free and open source. More films are on the
[YouTube channel (`@NyxusSuxyn`)](https://www.youtube.com/@NyxusSuxyn).

From before 2.0, and in an older look: the [tour of version 1.0](https://youtu.be/qmyNnICf97c) (1:07) and the
[first Control Hub tour](https://youtu.be/duV3TDRZ49k) (0:44).

**Status: early software.** It has been tested in a QEMU/KVM virtual machine (UEFI) and on its
author's [three laptops](#installed-on-real-hardware), and nowhere else (`iso-builder/RELEASE-NOTES.md`, "Known limitations"). Expect rough edges
on other hardware, and please report them.

**Secure Boot must be off to install**: the USB image is not signed for it. Once the system is installed,
`nyxus-secureboot` sets it up with keys of your own and you switch it on in the firmware;
[`docs/SECURE-BOOT.md`](docs/SECURE-BOOT.md) has the steps and says what Secure Boot does and does not check. **Disk encryption:** the installer's automatic
partitioning has **Encrypt system** ticked, which locks the disk with a passphrase (LUKS2).

**Not supported yet:** NVIDIA cards older than Turing (GTX 16xx / RTX 20xx is the oldest that gets the NVIDIA
driver; older ones run on the open `nouveau` driver), and right-to-left languages (Arabic, Hebrew, Persian,
Urdu). The interface is English, with more languages to come.

## Install it yourself

You need an x86-64 PC with UEFI, 4 GB of RAM or more, 25 GB of disk (40 GB is comfortable) and an 8 GB USB
stick. See [`docs/ISO.md`](docs/ISO.md) for the full requirements.

### 1. Download the ISO and verify it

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

Check it before you write it to a stick. From a checkout of this repository, with the files above in one folder:

<!-- release:tool -->
```bash
gpg --import packaging/keys/nyxus-signing.asc   # once
bin/nyxus-iso-verify path/to/nyxus-suxyn-2026.12.31-x86_64.iso
```
<!-- /release:tool -->

A checksum that comes from the same place as the image proves only that the download is not corrupt. The
detached signature proves it is the image that was built. You do not need this repository to check it. With
the `.iso`, `.iso.sha256`, `.iso.sig` and the public key in one folder:

<!-- release:check -->
```bash
sha256sum -c nyxus-suxyn-2026.12.31-x86_64.iso.sha256      # integrity
gpg --import nyxus-signing.asc      # once
gpg --fingerprint 7537EEED1D9FCC210A36B3866E39E1D8D3AE8D40 # must match a fingerprint you got from a second source
gpg --verify nyxus-suxyn-2026.12.31-x86_64.iso.sig nyxus-suxyn-2026.12.31-x86_64.iso
```
<!-- /release:check -->

The public key is in this repository as [`packaging/keys/nyxus-signing.asc`](packaging/keys/nyxus-signing.asc).
`bin/nyxus-iso-verify` runs the same checks and says plainly whether the result is integrity only or integrity plus authenticity. Details: [`docs/ISO.md`](docs/ISO.md#verifying-a-download).

### 2. Write it to a stick and start from it

Writing erases the stick, and `/dev/sdX` must be the whole stick, not a partition. Check with `lsblk` first.

<!-- release:write -->
```bash
sudo dd if=nyxus-suxyn-2026.12.31-x86_64.iso of=/dev/sdX bs=4M conv=fsync oflag=direct status=progress
```
<!-- /release:write -->

GNOME Disks ("Restore Disk Image") or Rufus in DD mode also work. Turn Secure Boot off in the firmware, then
start the PC from the stick (a firmware boot-menu key, often F12). A virtual machine with UEFI works too, and
needs no stick.

### 3. Open Install Nyxus Suxyn

The live desktop starts by itself; nothing is written to your disk until you double-click
**Install Nyxus Suxyn** and confirm. "Erase disk" wipes the whole disk you select and sets it up with Btrfs;
**Encrypt system** is ticked there and locks the disk with a passphrase: write it down, there is no other way in. Untick it if you do not want that. After the install, restart, remove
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

## Help out

Nyxus Suxyn is free. If you like it and want to help, here is what helps the most:

- **Try it** and tell me how it runs on your computer.
- **Found a bug?** [Open an issue](https://github.com/Joeythekidd/Nyxus-Suxyn/issues). Say which computer you have and what you did right before it happened.
- **Found a security problem?** Please report it privately: [`SECURITY.md`](SECURITY.md) says how.
- **Got an idea or a question?** Post it in [Discussions](https://github.com/Joeythekidd/Nyxus-Suxyn/discussions).
- **Tell a friend**, or give it a star.
- **Recommend it on DistroWatch.** Nyxus Suxyn is currently on the DistroWatch waiting list. If you've tried it and enjoyed it, clicking
  Recommend next to Nyxus Suxyn on the [waiting list](https://distrowatch.com/dwres.php?resource=links#new) helps move it toward a full listing.

Every bug you report makes it better for the next person. Thank you!

## Licence

Code and the first-party artwork released with version 2.0 are under the GNU General Public License, version 3 or later (GPL-3.0-or-later); see
[`LICENSE`](LICENSE) and [`docs/ASSET-MANIFEST.md`](docs/ASSET-MANIFEST.md) for the exceptions it records.
Copyright (C) 2026 Joseph Anthony.

First-party artwork new in v2.1 onward (such as the six 4K character wallpapers and new v2.1 cosmic art), together with the names "Nyxus" and "Nyxus Suxyn" and their logos, are all rights reserved and are not covered by that licence: a
modified version needs a name and branding of its own. `LICENSE` has the details, and the notices of third-party code.

Made by Joseph Anthony, with the help of AI.

Shared as-is, without warranty. The ISO and installer install an operating system and modify the boot
chain: use them deliberately, and back up first.
