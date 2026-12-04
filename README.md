# Nyxus Suxyn

**A complete Arch-based Linux desktop distribution** — Hyprland compositor,
a Quickshell shell built from scratch, two full themes, and a Calamares
installer, all baked into a bootable ISO.

Not a theme pack. Not a dotfiles dump. `quickshell/` is 220 QML files and
42 GPU fragment shaders; `bin/` and `opt/nyxus/` are ~300 supporting programs;
`iso-builder/` turns all of it into an image you can hand to someone else.

**Live page:** <https://joeythekidd.github.io/Nyxus-Suxyn/>

[![ICE desktop](docs/assets/ice-desktop.jpg)](docs/assets/ice-desktop.jpg)

## Who this is for

People who want a hand-built, opinionated Hyprland desktop — not a
configuration framework, not a distro-agnostic dotfiles repo. It ships as a
full installable system (ISO + Calamares) *and* as a shell you can lay over
an existing Arch + Hyprland install. If you want to swap the compositor, the
bar toolkit or the icon set, this project says so plainly:
[`CONTRIBUTING.md`](CONTRIBUTING.md) calls that a fork, not a pull request.

## What makes it distinct

- **Two complete looks, not a colour slider.** ICE (pale glacier and plum)
  and MAGMA (volcanic glass and ember) each reach every surface — bar, dock,
  lock screen, launcher, flyouts, Settings, widgets, wallpaper and shaders.
  One toggle in **Settings → Appearance** writes palette, swirl, sky mode
  and wallpaper base together, so the look can't desynchronise, and the
  choice survives logout and reboot.
- **A shader-driven shell.** Live GPU dock reflections (`Reflection.qml`,
  `shaders/mirror.frag`), a fluid-sim swirl (`shaders/swirl_*.frag`, a real
  Navier–Stokes solve), a starlight sky, and an audio-reactive spectrum
  visualizer driven by real PipeWire audio — 42 fragment shaders across
  `quickshell/shaders/` and `cava/shaders/`.
- **A full application suite**, not just a bar: Files, Notes, Calendar,
  Calculator, Reader, Viewer, system monitor, Settings, Store, Weather and
  Help, plus a media player with real MPRIS control (`quickshell/*.qml`
  fronting 71 Python modules in `opt/nyxus/`).
- **An ISO that refuses to lie about itself.** `iso-builder/build-iso.sh`
  fails the build if a `nyxus-*` binary the shell references isn't staged,
  if the baker's own hostname/username/Wi-Fi/coordinates leak in, or if the
  live kernel module set looks like the build machine instead of a generic
  one. See [Build from source](#build-from-source).
- **Portable by construction, not by luck.** Paths resolve the invoking
  user's home rather than a hardcoded account, and hardware detection
  (`nyxus-hwdetect`, `nyxus-hwcaps`) runs at install time on the target
  machine, not the build machine.

---

## Screenshots

Every image below is a real capture in [`docs/assets/`](docs/assets/), one
theme per column.

| | ICE | MAGMA |
|---|---|---|
| Desktop | ![ICE desktop](docs/assets/ice-desktop.jpg) | ![MAGMA desktop](docs/assets/magma-desktop.jpg) |
| Bar & dock | ![ICE bar](docs/assets/ice-bar.jpg) | ![MAGMA bar](docs/assets/magma-bar.jpg) |
| Flyout | ![ICE flyout](docs/assets/ice-flyout.jpg) | ![MAGMA flyout](docs/assets/magma-flyout.jpg) |
| Lock screen | ![ICE lock](docs/assets/ice-lock.jpg) | ![MAGMA lock](docs/assets/magma-lock.jpg) |
| Settings | ![ICE settings](docs/assets/ice-settings.jpg) | ![MAGMA settings](docs/assets/magma-settings.jpg) |
| Media player | ![ICE media](docs/assets/ice-media.jpg) | ![MAGMA media](docs/assets/magma-media.jpg) |

More captures — greeter, Start, widgets, Appearance, the spectrum
visualizer — are in [`docs/assets/`](docs/assets/), along with short
clips of things a still frame can't show: the dock's live reflections
([`borders.webm`](docs/assets/borders.webm)), the flyout
([`flyout.webm`](docs/assets/flyout.webm)), the swirl dye
([`swirl.webm`](docs/assets/swirl.webm)), and a live ICE↔MAGMA switch
([`themeswitch.webm`](docs/assets/themeswitch.webm)).

*The in-development Floor hub (arcade/theatre/music) wears both theme layers
at once and has no committed screenshot yet — see
[`docs/FLOOR-LOOK.md`](docs/FLOOR-LOOK.md).*

---

## Install

### Get the ISO

The current build:

| | |
|---|---|
| File | `nyxus-suxyn-2026.09.18-x86_64.iso` |
| Size | 5,486,188,544 bytes (5.49 GB) |
| SHA-256 | `c403dc0d1f3462fd61a9e2f4ca6baddf8d81f1fb4b15fd855fe1acb1a3c9375f` |
| Volume label | `NYXUS_SUXYN` |
| Boot | Hybrid ISO — UEFI and BIOS/CSM, verified byte-for-byte against a flashed USB |

**This exact image is not attached anywhere as a download yet.** GitHub caps
a single release asset at 2 GiB and this image is more than double that, so
a GitHub Release isn't an option — see
[`docs/ISO.md`](docs/ISO.md#where-the-image-can-actually-go) for the
distribution routes under consideration (torrent, a plain HTTPS host).
Until a link exists, build it yourself below, or verify a copy you already
have against the checksum above:

```bash
sha256sum nyxus-suxyn-2026.09.18-x86_64.iso
# must read c403dc0d1f3462fd61a9e2f4ca6baddf8d81f1fb4b15fd855fe1acb1a3c9375f

bin/nyxus-iso-verify nyxus-suxyn-2026.09.18-x86_64.iso   # integrity + signature, if signed
```

Then write it to a stick (`/dev/sdX` is the **whole disk**, check with
`lsblk` first):

```bash
sudo dd if=nyxus-suxyn-2026.09.18-x86_64.iso of=/dev/sdX bs=4M status=progress oflag=sync
```

Full requirements, tested hardware and verification detail:
[`docs/ISO.md`](docs/ISO.md).

### Build from source

```bash
sudo pacman -S archiso   # provides mkarchiso, if not already installed
sudo iso-builder/build-iso.sh
```

This is what the script actually does, read out of
[`iso-builder/build-iso.sh`](iso-builder/build-iso.sh) and
[`iso-builder/README.md`](iso-builder/README.md):

- Stages `bin/`, `libexec/`, `opt/nyxus/`, `quickshell/`, `hypr/`, the GTK
  trees and the other per-app config directories into the profile's
  `airootfs`, plus the Calamares branding from `installer/`.
- Works in `/var/tmp/suxyn-iso` by default (not `/tmp`, deliberately — `/tmp`
  is tmpfs and a multi-gigabyte build there can OOM the machine).
- Derives the version stamp from the HEAD commit date (`SOURCE_DATE_EPOCH`),
  so the same commit produces the same ISO name on any machine, any day.
- **Fails the build** rather than shipping it quietly broken, if:
  - any `nyxus-*` command the shell spawns isn't declared in
    `iso-builder/required-commands.txt` (`scripts/check-deps.py`), or is
    declared but not actually staged under `/usr/local/{bin,sbin,libexec}`;
  - the build host's own hostname, username, Wi-Fi credentials or personal
    coordinates would leak into the image;
  - the live kernel module set looks like the build machine's hardware
    instead of the common Intel/AMD/NVIDIA set every unknown PC needs.
- Runs `mkarchiso -v -w "${WORKDIR}/work" -o iso-builder/out "${STAGE}"` to
  produce the image, then writes `.sha256`, `.b2` (BLAKE2) and a
  `.buildinfo` beside it (commit, package-list digest, tool versions), and
  a detached GPG `.sig` if `NYXUS_SIGN_KEY` is set.
- Is **auditable and repeatable, not bit-reproducible** — `mkarchiso` and
  `pacman`'s mirror state see to that. `docs/ISO.md` explains exactly what
  is and isn't pinned, and how to read the resolved package list back out
  of a built image.

Output lands in `iso-builder/out/` (gitignored — these images are multiple
gigabytes and must never be committed).

### On an existing Arch + Hyprland system

For a machine that already has `git` and the
[stack this expects](DEPENDENCIES.md):

```bash
curl -fsSL https://joeythekidd.github.io/Nyxus-Suxyn/get.sh | bash
```

That clones to `~/src/Nyxus-Suxyn` and runs a pre-flight diagnostic. To then
deploy to the current user (a timestamped backup is made first):

```bash
~/src/Nyxus-Suxyn/tools/apply-shell.sh
```

This installs the shell **and** the `bin/` tools to `~/.local/bin`. It warns
if that directory isn't on your `PATH`.

Prefer to inspect first? Clone by hand and run the pieces yourself:

```bash
git clone --depth 1 https://github.com/Joeythekidd/Nyxus-Suxyn.git ~/src/Nyxus-Suxyn
~/src/Nyxus-Suxyn/tools/apply-shell.sh --preflight-only   # diagnose, change nothing
~/src/Nyxus-Suxyn/tools/apply-shell.sh                    # deploy, with rollback snapshot
```

### Update / rollback

```bash
~/src/Nyxus-Suxyn/tools/update-shell.sh          # fast-forward pull + redeploy
~/src/Nyxus-Suxyn/tools/update-shell.sh --check  # check only, change nothing
```

Every deploy snapshots the previous `~/.config/quickshell` and
`~/.config/hypr` to `~/.local/share/nyxus/shell-bak-<timestamp>/`, with a
`RESTORE.txt` written beside it containing the exact commands to undo it.

---

## Hardware

Developed on an Alienware 15 (DA15265 — Ryzen 7 260, Radeon 780M +
RTX 5050 Mobile, UEFI, `eDP-1` 1920×1200 @ 165 Hz), and confirmed a second
time on an MSI laptop (`docs/from-msi/`). Two machines, both the author's —
see [`docs/ISO.md`](docs/ISO.md#tested-hardware) for exactly what has and
hasn't been tried. Machine-specific values ship commented out with generic
fallbacks; hardware detection runs at install time on the target, not the
build host. If something still assumes the author's laptop, that's a bug —
`CONTRIBUTING.md` says so explicitly.

---

## Repository layout

| Path | What it is |
|---|---|
| `quickshell/` | The shell itself — bar, dock, Start, lock, flyouts, Settings, greeter, the in-development Floor hub, and the QML front ends for the Nyxus apps. 220 `.qml` files, ~105,000 lines, 33 of the repo's 42 fragment shaders. |
| `opt/nyxus/` | The Python application-suite backend behind those apps — 71 modules (files browser, notes, calendar, settings pages, crash reporting, doctor/diagnostics, help). Staged to `/opt/nyxus` on the ISO. |
| `bin/` | 223 executables, 219 of them `nyxus-*` tools (media, brightness, backup, lyrics, diagnostics, wallpaper, updates, ISO verification, …). Staged to `/usr/local/bin` on the ISO and to `~/.local/bin` by `tools/apply-shell.sh`. |
| `libexec/` | 11 privileged helpers staged to `/usr/local/libexec` — the actual root/polkit boundary (account, backup, greeter auth, login-config, package installs, parental controls, sound defaults, update, USB watch, Widevine, welcome). |
| `polkit/` | 17 `.policy` actions authorising the helpers above. |
| `security/` | PAM policy and tmpfiles config for an experimental PIN-at-greeter unlock. The working implementation — and the two HIGH-severity findings against it — lives on the unmerged `wt/pin` branch; see [`SECURITY-REVIEW.md`](SECURITY-REVIEW.md). What's here on `main` is inert groundwork: not staged by `build-iso.sh` or `apply-shell.sh` (verified). |
| `engine/` | A standalone C++/Qt6 QML module (`Nyxus.Media`: track library, MPRIS, equaliser, a real spectrum analyser) plus a standalone player, built with CMake. Not yet imported by `quickshell/` and not staged by the ISO build (verified — no reference in `iso-builder/build-iso.sh`). |
| `desktop/` | One `.desktop` launcher (`nyxus-media.desktop`). Not currently staged by the ISO build or `apply-shell.sh` (verified). |
| `hypr/` | Hyprland compositor config, `hypridle`/`hyprlock` config, a retired `hyprpaper.conf` (superseded by `awww`/`swww`), and `hypr/walls/` — the shipped wallpaper set. |
| `installer/` | Calamares branding only — slideshow, Qt stylesheet, logo. It does not build or install anything by itself. |
| `iso-builder/` | The ArchISO profile and `build-iso.sh`, the bake script. See [Build from source](#build-from-source). |
| `scripts/` | 20 build-time and developer checks: dependency auditing (`check-deps.py`), asset/licence auditing (`check-assets.py`), shader compilation, GTK CSS validation, and the other gates `build-iso.sh` runs before it will finish. |
| `tools/` | Deploy/update/preflight for an existing system (`apply-shell.sh`, `update-shell.sh`, `preflight-shell.sh`), ISO-adjacent helpers (`nyxus-bake`, `bake-iso-container.sh`), and the wallpaper generator (`wallgen/`). |
| `tools/house/` | Optional, machine-local TV extras. `nyxus-neon-tv` opens the 4K Neon Abyss WebGL light show on the Vizio with **Super+Ctrl+L** (toggle); **1–3** changes palette, **H** hides labels. Five neon environments include an original, scalable psychedelic-fantasy garden, and the show follows Nyxus's existing PipeWire playback-beat feed (no microphone or second analyzer). It is on-demand, never autostarts, and is not included in the ISO. |
| `gtk-3.0/`, `gtk-4.0/` | GTK theming — dark defaults and accent overrides, staged to `/etc/skel/.config` on the ISO. |
| `qt5ct/`, `qt6ct/` | Matching Qt theming for Qt apps outside GTK. |
| `ghostty/` | Default terminal config and palette. |
| `kitty/`, `alacritty/` | Alternate terminal configs, themed the same way. |
| `rofi/` | App launcher and the `Super+/` shortcut cheat sheet. |
| `wlogout/` | Logout/power menu, bound to `Super+Shift+E`. |
| `dunst/`, `swaync/` | Notification-daemon themes kept for reference. **Neither runs by default** — Quickshell's own `NotificationServer` (`quickshell/Sys.qml`) owns the notifications bus, and `hypr/hyprland.conf` documents that the `dunst` autostart line was deliberately removed at bake time (verified). `swaync` is still installed as the Settings → Notifications busctl backend. |
| `btop/`, `cava/` | System-monitor and audio-visualiser themes/config — `cava/shaders/` supplies 9 of the 42 fragment shaders. |
| `icons/` | Three bundled themes: `NYXUS-Dark` and `NYXUS-Magma` (icons), `NYXUS-Aurora` (cursors). |
| `fonts/` | Bundled font(s) under `fonts/nyxus/`. |
| `sounds/` | `sounds/nyxus/` — generated UI sound stingers. |
| `docs/` | The showcase page (`index.html` + `assets/`) and the project documentation in the table below. |

---

## Documentation

| File | What |
|---|---|
| [`DEPENDENCIES.md`](DEPENDENCIES.md) | The stack this expects before deploy, and what's enforced vs. assumed |
| [`docs/ISO.md`](docs/ISO.md) | Building the ISO, verifying a download, tested hardware, where an image can be published |
| [`docs/ASSET-MANIFEST.md`](docs/ASSET-MANIFEST.md) | Every bundled image, sound and icon — where it came from and its licence |
| [`docs/FLOOR-LOOK.md`](docs/FLOOR-LOOK.md), [`docs/FLOOR-BUILD.md`](docs/FLOOR-BUILD.md), [`docs/FLOOR-LIBRARY.md`](docs/FLOOR-LIBRARY.md) | Design lock, rendering approach, and library layout for the in-development Floor (arcade/theatre/music) hub |
| [`docs/ARCADE-CENTER.md`](docs/ARCADE-CENTER.md) | Build plan for a dedicated arcade-cabinet session on top of the same shell |
| [`docs/AUDIT-20260914.md`](docs/AUDIT-20260914.md) | A full build audit as of one specific revision (`fc08af3`, 2026-09-14) — a snapshot, not a live inventory |
| [`docs/RELEASE-CHECKLIST.md`](docs/RELEASE-CHECKLIST.md) | The release engineering log: numbered findings, fixes and verifications on the road to a releasable ISO |
| [`CONTRIBUTING.md`](CONTRIBUTING.md) | Scope, conventions, and how to adapt or fork it |
| [`SECURITY.md`](SECURITY.md) | Security model and how to report a vulnerability |
| [`SECURITY-REVIEW.md`](SECURITY-REVIEW.md) | Findings against the unmerged experimental PIN-unlock branch |
| [`LICENSE`](LICENSE) | MIT — code, and the first-party artwork catalogued in the asset manifest |

Some of the documents above describe a specific revision rather than the
live tree (noted inline where that's the case) — they're kept because the
measurement they record is still true of *that* commit, not because they
describe today's file counts.

---

## Working on the shell

Reload with `qs ipc call nyxus reload`.

**Shader changes need more than a reload.** Edit the `.frag`, rebuild with
`quickshell/shaders/build.sh` (or `scripts/build-shaders.sh` to rebuild and
cross-check all of them), copy both files, then `SIGTERM` the Quickshell
process — `reload` does not pick up a rebuilt `.qsb`.

Run `tools/apply-shell.sh --preflight-only` before deploying to validate
GPU, Hyprland/Quickshell versions, PipeWire, and monitor assumptions.

### A note on the comments

This codebase keeps long narrative headers explaining *why* a thing is the
way it is, including the traps that were hit getting there. They are not
clutter — several are the only reason a subtle bug was found at all. If you
change something they describe, update the story. See
[`CONTRIBUTING.md`](CONTRIBUTING.md) for the conventions this is expected
to follow.

---

## Licence and credits

Code and first-party artwork are **MIT** — see [`LICENSE`](LICENSE).

MIT is a software licence and says nothing about artwork, so
[`docs/ASSET-MANIFEST.md`](docs/ASSET-MANIFEST.md) traces every bundled
image, sound and icon to how it was produced (generated by a script in this
repo, hand-authored, or AI-generated) rather than assuming a bare licence
file covers all of it. Two things it flags that are worth repeating here:

- A handful of `cava/shaders/*.frag` files came from upstream `cava`
  (MIT) with no licence header of their own. A sixth, `eye_of_phi.frag`,
  carried an upstream comment crediting a Shadertoy source under terms
  (CC BY-NC-SA) that are not compatible with this repository's licence; it
  has been removed from the tree (it was never referenced by any Nyxus
  config).
- Fonts (`Inter`, `JetBrains Mono Nerd Font`, `Adwaita Sans`/`Mono`) and the
  icon/cursor themes' inherited fallbacks (`Papirus-Dark`, `Adwaita`,
  `hicolor`) are referenced by name, not distributed — they're separate
  packages under their own licences.

Built by Joseph "Nyxus" Sierengowski.

---

## Disclaimer

Shared as-is under the MIT licence — see the
[warranty and liability terms](LICENSE). `tools/apply-shell.sh` replaces
**user-level** shell configuration on a machine that already runs the
stack, after taking a backup; it does not touch the boot chain. The ISO
builder and Calamares installer *do* install an operating system and
modify the boot chain — use them deliberately. Review any script before
running it with `curl | bash`.
