# Nyxus Suxyn

**A desktop operating system on Arch Linux, with its own shell, its own apps and its own Settings, drawn from layered black glass over a live field of stars.**

[![The Nyxus Suxyn desktop: live stars behind dark plum glass, clock and vitals widgets on the right, the bar along the bottom](docs/assets/desktop.webp)](docs/assets/desktop.webp)

There is no GNOME or KDE underneath. Hyprland places the windows. Everything you look at, click or read is this project: the bar, Start, the widgets, the title bars, the lock and login screens, more than twenty apps, and a Settings app with 60 pages.

It started in April 2026 as **Nyxus**, Joseph Sierengowski's security-focused Arch build. In September 2026 he forked it into **Suxyn** and rebuilt the desktop around one look.

[Why it matters](#why-it-matters) · [The look](#the-look) · [How it's built](#how-its-built) · [Apps](#apps) · [Try it](#try-it) · [Status](#status) · [Project web page](https://joeythekidd.github.io/Nyxus-Suxyn/)

---

## Why it matters

Linux usually asks you to choose. Tiling window managers are fast and beautiful, and you configure them by editing text files. Full desktops give you settings and right-click menus, and they look like everybody else's. Suxyn is one system that does both jobs.

### It tiles, and it is also a normal desktop

Out of the box, windows float. They have title bars with minimise, maximise and close, you drag them where you want, and the desktop has icons and a right-click menu. Press **Super + Alt + T** and the same session becomes a tiling window manager. Press it again and it goes back.

| You want to | You do |
|---|---|
| Move or resize a window | Drag its title bar or its edge |
| Snap it to a half or a quarter | **Super + arrows**, with **Shift** or **Ctrl** for the corners |
| Pick from six snap layouts | Rest the pointer on the maximise button |
| See every window and desktop | **Super + Tab** for Task View, then drag a window onto another desktop |
| Switch windows | **Alt + Tab** |
| Tile everything | **Super + Alt + T** |
| Get a menu for the thing under the pointer | Right-click it: files, widgets, the bar, title bars, the desktop |

### Every setting has a page

You should not need a terminal to own a computer. Settings has **60 pages in 12 categories**, with one search box over all of them.

[![Settings, Network and internet: Wi-Fi, networks in range, wired and VPN](docs/assets/settings-network.webp)](docs/assets/settings-network.webp)

| Category | Pages | What is in it |
|---|---:|---|
| System | 11 | Display, sound, notifications, power, idle, storage, drives, window behaviour, workspaces, sessions, health |
| Bluetooth & devices | 7 | Bluetooth, phone, printers, USB, mouse, keyboard, shortcuts |
| Network & internet | 2 | Wi-Fi, wired, VPN, sharing |
| Personalization | 7 | Appearance, wallpaper, lock screen, fonts, cursor, widgets, bar |
| Apps | 12 | Installed apps, startup, the Store, and a page for each of eight core apps |
| Accounts | 2 | Your account, online accounts |
| Time & language | 2 | Date and time, language and region |
| Accessibility | 1 | Vision, motion, hearing and interaction |
| Privacy & security | 6 | Security, privacy, app permissions, firewall, screen sharing, Secure Boot |
| Updates & backup | 4 | Updates, backup and rollback, recovery, reset |
| About | 2 | This machine and its hardware |
| Developer | 4 | Services, logs, test benches |

The firewall page opens and closes ports. The display page sets refresh rate, scale and colour profiles. The updates page takes a restore point before it installs anything. On many Linux setups those are three different command-line tools.

None of these ideas is new on its own. Windows and macOS have deep settings, and Linux has excellent tiling. Having both in one hand-built desktop is the part you rarely get.

---

## The look

One look runs through the whole system: near-black glass with a deep plum inside it, soft white text, and a single white light that falls on every surface from the top left. No window or app is meant to bring its own colours.

[![Settings, Display: resolution, refresh rate, scale and colour](docs/assets/settings-display.webp)](docs/assets/settings-display.webp)

---

## How it's built

The shell is written in QML on [Quickshell](https://quickshell.org), and the visuals are GLSL fragment shaders compiled for Qt. This repository holds 69 shader sources for the shell. The effects below are written for this project, not taken from an effects library.

### The stars

[![The star field at actual size: single hard points of light on black, with plum glass behind](docs/assets/stars.webp)](docs/assets/stars.webp)

The background is a live shader modelled on the fibre-optic starlight ceiling in a Rolls-Royce. A fibre tip is a hard point of light, not a photographed star, so there is no bloom and there are no spikes.

- **One star, one pixel.** Each star's centre is snapped to a pixel centre. At the reference size its eight neighbours stay exactly black.
- **Five layers, no visible grid.** Stars sit on five lattices with cells 31 to 157 pixels wide, each rotated by a different angle. A hash decides which cells hold a star and where it sits inside the cell.
- **Every star twinkles alone.** Each one has its own phase and rate, from two sine waves whose ratio is irrational, so the pattern never visibly repeats.
- **It is cheap.** One draw call, with no textures and no stored frames. The twinkle maths runs only for the tiny share of pixels that are inside a star. When the sky isn't on screen, its clock stops.

In these screenshots the stars sit over a full-screen piece of the same plum glass the widgets are made of. That layer is optional (`sky_glass` in the settings file, off on a new install). Without it the stars sit on pure black. The lock screen and screensaver use the same star shader.

Source: [`shaders/headliner.frag`](quickshell/shaders/headliner.frag), [`HeadlinerSky.qml`](quickshell/HeadlinerSky.qml), [`Headliner.qml`](quickshell/Headliner.qml)

### The swirls

[![The bar at rest, with smoke-coloured swirls moving through the glass](docs/assets/bar-swirls.webp)](docs/assets/bar-swirls.webp)

The smoke moving through the bar is a fluid simulation. It solves the Navier–Stokes equations on the GPU with the standard "stable fluids" method, so it curls around your pointer the way ink does in water.

```text
splat → curl → vorticity → divergence → clear → pressure ×22
      → subtract gradient → advect velocity → advect dye → display
```

- **Nine shaders, run in a chain.** Each pass writes a texture the next one reads. Vorticity confinement feeds the small eddies back in, which is why you get filaments and spirals and not a soft blur.
- **A small solver for any size of surface.** Velocity is solved at 96 pixels on the short side and dye at 224 by default. Only the last pass runs at full resolution.
- **It steps 60 times a second** at the default quality, even on a 165 Hz screen. Stepping faster would cost more and look the same.
- **It can rest.** Set Motion to "On hover" in Settings > Personalization > Appearance, and the solver switches off 12 seconds after you stop touching it.

The same engine can drive the **living wallpaper**. Pick a galaxy picture and only its spiral arms move, stirred by your cursor. Everything else in the picture stays still.

Source: [`Swirl.qml`](quickshell/Swirl.qml), [`shaders/swirl_*.frag`](quickshell/shaders), [`LiveWall.qml`](quickshell/LiveWall.qml)

### Music in the bar

[![The bar while music plays: a white spectrum line with notes drifting above it](docs/assets/bar-visualizer.webp)](docs/assets/bar-visualizer.webp)

When music plays, the swirls give way to a spectrum line across the whole bar, with notes drifting through the glass and the lyrics, when there are any, in time with the song.

- **It listens to the sound itself.** The engine reads raw audio from PipeWire, so it works with any player, a browser or a game.
- **It finds real beats.** It analyses the sound about 94 times a second, splits it into bands tuned to human hearing, and detects new notes with the published SuperFlux method.
- **It predicts the next one.** A phase-locked loop follows the tempo, so the visuals can land on the beat and not just after it.
- **Silence is silence.** If nothing is playing, nothing pretends to.

Lyrics come from a file beside the song if you have one. Looking them up online at [LRCLIB](https://lrclib.net) is off until you turn it on.

Source: [`nyxus-beat-engine`](quickshell/nyxus-beat-engine), [`Beat.qml`](quickshell/Beat.qml), [`BarSpectrum.qml`](quickshell/BarSpectrum.qml), [`FogMusic.qml`](quickshell/FogMusic.qml)

### The login Earth

[![The login screen: the NYXUS wordmark, a glass sign-in card, and a silver planet turning below](docs/assets/login-earth.webp)](docs/assets/login-earth.webp)

Power on, and a silver planet turns at the foot of the screen under a field of stars. The boot screen and the login screen are drawn as one scene. The first frame of the login matches the boot screen, so the picture carries over. Then the wordmark rises and the sign-in card flies in.

- **The planet is rendered ahead of time**, as a 90-frame loop at 25 frames a second. Python scripts in this repository draw the boot and login versions from the same source, so they match.
- **The stars are live.** They use the same shader as the desktop, with an occasional shooting star from a second shader.
- **The card is real glass.** It blurs the actual stars and planet behind it.
- **It is built to fail safely.** If this screen cannot load, the login falls back to ReGreet, then tuigreet, then agreety.

The **lock screen** has a different Earth, computed live. It uses NASA day and night imagery, the real position of the Sun for the line between day and night, and recent satellite cloud pictures. It redraws once a minute, so it costs almost nothing while you are away.

Source: [`greeter/Greeter.qml`](quickshell/greeter/Greeter.qml), [`boot/render-earth-v6.py`](boot/render-earth-v6.py), [`LockEarth.qml`](quickshell/LockEarth.qml), [`shaders/lockearth.frag`](quickshell/shaders/lockearth.frag)

### The glass

<img align="right" width="300" src="docs/assets/widgets.webp" alt="The clock and vitals widgets: two cards of dark plum glass with white readings">

A panel here is not a dark rectangle with some transparency. It is a stack, drawn from back to front:

1. **Floor.** An opaque base, so text behind a window never shows through it.
2. **Pane.** The body of the glass, with pools of plum light inside it.
3. **Swell.** A slow ramp from top to bottom that gives the sheet a curve.
4. **Edge.** A thin lit rim that follows the shape exactly.
5. **Mirror.** A faint reflection just inside the rim.

Two more things make it read as one material:

- **One light.** A single shader lights every surface from the top left. Those edges catch white and the far edges fall into plum.
- **Black glass.** Darker areas, like the well behind a reading, are modelled as thick glass. The shader works out how far your view travels through the slab and darkens it to match (Beer–Lambert absorption), so the rim is the deepest part.

Ramps this dark show bands on most screens, so the shaders add a tiny amount of dither to keep them smooth. All of it uses colours from one file, [`Theme.qml`](quickshell/Theme.qml).

Source: [`StartSlab.qml`](quickshell/StartSlab.qml), [`MbGlass.qml`](quickshell/MbGlass.qml), [`shaders/mbglass.frag`](quickshell/shaders/mbglass.frag), [`shaders/sept/`](quickshell/shaders/sept)

<br clear="right">

### The rest of the system

| Part | What it is built with |
|---|---|
| Windows and input | [Hyprland](https://hyprland.org), with the session set up in [`hypr/`](hypr) |
| Shell and apps | QML on Quickshell and Qt 6: about 226,000 lines in 677 files |
| Background work | 36 Python helpers, so file and network work stays out of the interface |
| Media playback | A C++ engine on Qt 6 with its own equaliser, loudness levelling and analyser, in [`engine/`](engine) |
| Admin tasks | Small root helpers in [`libexec/`](libexec), each behind its own polkit permission |
| Updates and rollback | pacman, with btrfs snapshots taken by snapper first |
| Installer image | archiso and Calamares, in [`iso-builder/`](iso-builder) |

---

## Apps

| Calculator | Clock | Screenshot |
|---|---|---|
| [![Calculator](docs/assets/app-calculator.webp)](docs/assets/app-calculator.webp) | [![Clock, on the Timers page](docs/assets/app-clock.webp)](docs/assets/app-clock.webp) | [![Screenshot tool](docs/assets/app-screenshot.webp)](docs/assets/app-screenshot.webp) |
| Standard, scientific, programmer, unit conversion, dates and graphs | World clock, alarms, timers, stopwatch and focus sessions | Region, window, screen or scrolling capture, copy text from a picture, screen recording |

[![Help: a searchable manual built into the desktop](docs/assets/app-help.webp)](docs/assets/app-help.webp)

*Help is a searchable manual of 55 pages. Press **F1** in any app.*

Also built in: Files, Notes, Calendar, Mail, Weather, Media, Photos, Reader, Editor, Archive, Store, Monitor, Hardware, Clipboard, and Brain (a local AI chat that needs your own [Ollama](https://ollama.com) install). They are at different stages. The screenshots here show only parts that are finished.

---

## Try it

> [!IMPORTANT]
> This is early software. It has been tested on the author's own two laptops and in a virtual machine. Back up first.

### On a machine that already runs Arch and Hyprland

This installs the shell over your current setup. Read the script before you run it.

```bash
git clone https://github.com/Joeythekidd/Nyxus-Suxyn.git ~/src/Nyxus-Suxyn
cd ~/src/Nyxus-Suxyn
less tools/apply-shell.sh               # see what it will do
tools/apply-shell.sh --preflight-only   # check your machine, change nothing
tools/apply-shell.sh                    # install; your old config is saved first
```

You need the packages listed in [`DEPENDENCIES.md`](DEPENDENCIES.md). The script does not install them.

- **What it replaces:** your user configuration for Quickshell, Hyprland, GTK, Qt, the terminal and the launcher. It does not touch the boot process.
- **How to undo it:** the old Quickshell and Hyprland config is saved in `~/.local/share/nyxus/shell-bak-<timestamp>/`, and `RESTORE.txt` there has the exact commands.
- **What needs admin rights:** the helpers behind accounts, firewall, backup and updates. If `sudo` would ask for a password, the script prints those commands for you to run yourself. Until you do, those Settings pages cannot make changes.

### As a full system

There is no public ISO download yet. You can build the image yourself on an Arch machine:

```bash
sudo pacman -S archiso
sudo iso-builder/build-iso.sh
```

It needs a 64-bit PC, 4 GB of memory and 25 GB of disk, with 8 GB and 40 GB recommended. Secure Boot must be off, and the automatic partitioning does not encrypt the disk. Read [`docs/ISO.md`](docs/ISO.md) first for requirements, tested hardware and how to check an image.

### First keys to know

**Super + Space** opens Start · **Super + I** opens Settings · **Super + /** lists every shortcut · **F1** opens Help · **Super + V** shows clipboard history

---

## Status

Suxyn runs every day on its author's laptop. It is not finished.

Progress is measured against a list of **486 things a complete desktop OS should do**. Counting a partly finished item as half, it is **48% complete**. On 11 December 2026:

| | Finished | Partly | Not yet | Complete |
|---|---:|---:|---:|---:|
| The 98 essentials | 57 | 29 | 12 | **73%** |
| All 486 | 160 | 147 | 179 | **48%** |

**Being worked on now:** a simpler glass, where each panel is one unbroken sheet and the content is printed straight onto it. It is not in this version yet.

**Not there yet:** a public ISO, disk encryption in the automatic installer, Secure Boot, right-to-left languages, and complete translations (Spanish and French are partial). NVIDIA cards older than the GTX 16 series run on the slower open driver.

---

## Documentation

| Read this | For |
|---|---|
| [`docs/USER-GUIDE.md`](docs/USER-GUIDE.md) | Install, first run, updates, recovery, privacy |
| [`docs/ISO.md`](docs/ISO.md) | Building and checking the image, tested hardware |
| [`docs/BUILDING.md`](docs/BUILDING.md) | From a fresh clone to a passing build |
| [`docs/dev/REPO-OVERVIEW.md`](docs/dev/REPO-OVERVIEW.md) | What every folder is for |
| [`docs/dev/APP-GUIDE.md`](docs/dev/APP-GUIDE.md) | Writing an app or a Settings page |
| [`CONTRIBUTING.md`](CONTRIBUTING.md) | Conventions, and when to fork instead |
| [`SECURITY.md`](SECURITY.md) | Security model and how to report a problem |

## Licence

Code and first-party artwork are [MIT](LICENSE). Third-party pieces keep their own licences: the bundled fonts, the Hyprland notices, and the NASA imagery, which is public domain. [`docs/ASSET-MANIFEST.md`](docs/ASSET-MANIFEST.md) lists where every image, sound and icon came from, including the few that were made with an AI image generator.

Built by Joseph A. Sierengowski, working with AI coding agents.
