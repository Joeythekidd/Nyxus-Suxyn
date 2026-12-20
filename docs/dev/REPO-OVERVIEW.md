# Repository overview (developers)

This page used to be the front of the README. The README is now for people who want to *use* Nyxus Suxyn;
this page is for people who want to read or change the source. File counts are deliberately not quoted here
(they went stale within days); run `git ls-files | cut -d/ -f1 | sort | uniq -c` for current numbers.
Build instructions: [`docs/dev/BUILDING.md`](BUILDING.md) and [`docs/ISO.md`](../ISO.md).

## Repository layout

| Path | What it is |
|---|---|
| `quickshell/` | The shell itself — bar, dock, Start, lock, flyouts, Settings, greeter, the in-development Floor hub, and the QML front ends for the Nyxus apps. the QML files and most of the fragment shaders. |
| `opt/nyxus/` | The Python application-suite backend behind those apps — the Python modules (files browser, notes, calendar, settings pages, crash reporting, doctor/diagnostics, help). Staged to `/opt/nyxus` on the ISO. |
| `bin/` | executables, almost all `nyxus-*` tools (media, brightness, backup, lyrics, diagnostics, wallpaper, updates, ISO verification, …). Staged to `/usr/local/bin` on the ISO and to `~/.local/bin` by `tools/apply-shell.sh`. |
| `libexec/` | privileged helpers staged to `/usr/local/libexec` — the actual root/polkit boundary (account, backup, greeter auth, login-config, package installs, parental controls, sound defaults, update, USB watch, Widevine, welcome). |
| `polkit/` | `.policy` actions authorising the helpers above. |
| `security/` | PAM policy and tmpfiles config for an experimental PIN-at-greeter unlock. The working implementation — and the two HIGH-severity findings against it — lives on the unmerged `wt/pin` branch; see [`SECURITY-REVIEW.md`](../../SECURITY-REVIEW.md). What's here on `main` is inert groundwork: not staged by `build-iso.sh` or `apply-shell.sh` (verified). |
| `engine/` | A standalone C++/Qt6 QML module (`Nyxus.Media`: track library, MPRIS, equaliser, a real spectrum analyser) plus a standalone player, built with CMake. Not yet imported by `quickshell/` and not staged by the ISO build (verified — no reference in `iso-builder/build-iso.sh`). |
| `desktop/` | One `.desktop` launcher (`nyxus-media.desktop`). Not currently staged by the ISO build or `apply-shell.sh` (verified). |
| `hypr/` | Hyprland compositor config, `hypridle`/`hyprlock` config, a retired `hyprpaper.conf` (superseded by `awww`/`swww`), and `hypr/walls/` — the shipped wallpaper set. |
| `installer/` | Calamares branding only — slideshow, Qt stylesheet, logo. It does not build or install anything by itself. |
| `iso-builder/` | The ArchISO profile and `build-iso.sh`, the bake script. See [`BUILDING.md`](BUILDING.md) and [`docs/ISO.md`](../ISO.md). |
| `scripts/` | build-time and developer checks: dependency auditing (`check-deps.py`), asset/licence auditing (`check-assets.py`), shader compilation, GTK CSS validation, and the other gates `build-iso.sh` runs before it will finish. |
| `tools/` | Deploy/update/preflight for an existing system (`apply-shell.sh`, `update-shell.sh`, `preflight-shell.sh`), ISO-adjacent helpers (`nyxus-bake`, `bake-iso-container.sh`), and the wallpaper generator (`wallgen/`). |
| `personal/` | The owner's personal overlay (hub app, release-board TV tools, home steward). Never staged into the ISO; see `personal/README.md`. |
| `machines/` | Per-machine files for specific laptops (udev, systemd, hypr shards). Not part of the generic image. |
| `gtk-3.0/`, `gtk-4.0/` | GTK theming — dark defaults and accent overrides, staged to `/etc/skel/.config` on the ISO. |
| `qt5ct/`, `qt6ct/` | Matching Qt theming for Qt apps outside GTK. |
| `ghostty/` | Default terminal config and palette. |
| `kitty/`, `alacritty/` | Alternate terminal configs, themed the same way. |
| `rofi/` | Legacy launcher and cheat-sheet configs kept for fallback/reference; Quickshell Start (`Super+Space`, `Super+Shift+D`) and the shell shortcut sheet (`Super+/`) are the active surfaces. |
| `wlogout/` | Legacy logout/power-menu theme kept for reference; `Super+Shift+E` opens Quickshell's `PowerMenu.qml`. |
| `dunst/`, `swaync/` | Notification-daemon themes kept for reference. **Neither runs by default** — Quickshell's own `NotificationServer` (`quickshell/Sys.qml`) owns the notifications bus and backs Settings → Notifications directly. |
| `btop/`, `cava/` | System-monitor and audio-visualiser themes/config — `cava/shaders/` supplies some of the fragment shaders. |
| `icons/` | Three bundled themes: `NYXUS-Dark` and `NYXUS-Magma` (icons), `NYXUS-Aurora` (cursors). |
| `fonts/` | Bundled font(s) under `fonts/nyxus/`. |
| `sounds/` | `sounds/nyxus/` — generated UI sound stingers. |
| `docs/` | The showcase page (`index.html` + `assets/`) and the project documentation linked from [`README.md`](../../README.md). |

---

## Working on the shell

Reload with `qs ipc call nyxus reload`.

**Shader changes need more than a reload.** Edit the `.frag`, rebuild with
`quickshell/shaders/build.sh` (or `scripts/build-shaders.sh` to rebuild and
cross-check all of them), copy both files, then `SIGTERM` the Quickshell
process — `reload` does not pick up a rebuilt `.qsb`.

Run `tools/apply-shell.sh --preflight-only` before deploying to validate
GPU, Hyprland/Quickshell versions, PipeWire, and monitor assumptions.

