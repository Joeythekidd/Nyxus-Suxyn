# Dependencies

Nyxus Suxyn ships two ways, and they need different things from you.

**Installed from the ISO**, every dependency on this page is already there.
`iso-builder/packages.x86_64` requests them and the build refuses to finish if
one is missing — see *The enforced list* below.

**Applied to an existing Arch system** with `tools/apply-shell.sh`, you supply
them. That path replaces user-level shell configuration on a machine that
already has a working Wayland desktop; it does not install packages for you.

## Core (hard requirements)

| Component | Package / binary | Used for |
|---|---|---|
| Compositor | `hyprland` (0.56.x) | everything |
| Shell | `quickshell` (`qs`) | bar, lock, Settings, widgets |
| Terminal | `ghostty` | default terminal |
| Audio server | `pipewire` + `wireplumber` | sound, media routing |
| Session lock | `hyprlock` (fallback) / Quickshell lock | locking |
| Idle daemon | `hypridle` | idle pipeline (lock/suspend triggers) |
| Wallpaper | `awww` (or `swww`) | still backgrounds; `hyprpaper` is retired — see `hypr/hyprpaper.conf` |

## The enforced list

Every third-party command the shell launches is declared in
**`iso-builder/required-commands.txt`**, with the package that provides it and
one line saying what breaks without it. Three tiers:

| Tier | Meaning |
|---|---|
| `hard` | Spawned with no fallback. Missing means a feature silently does nothing. |
| `base` | Guaranteed by the `base` meta-package (`timeout`, `lsblk`, `hostnamectl`, …). Written down rather than assumed. |
| `optional` | Every call site checks with `command -v` first, so the feature hides itself on purpose. |

`scripts/check-deps.py` enforces that file in both directions: each declared
package must appear in `packages.x86_64`, **and** each command the QML spawns
must be declared. `iso-builder/build-iso.sh` runs it, so adding a `Process`
without declaring what it needs stops the build rather than shipping a dead
feature.

```
scripts/check-deps.py            # what the ISO will contain
scripts/check-deps.py --local    # what THIS machine has, before apply-shell.sh
scripts/check-deps.py --list     # the whole declaration, grouped by tier
```

This list used to live here as prose, which is why `gio` went undeclared: it
arrived as a dependency of GTK, worked on the developer's machine, and nothing
would have noticed until it stopped arriving.

Other helpers the *configs* use, which are not spawned by the shell and so are
not in the manifest: `wpctl` · `pactl` · `dbus-update-activation-environment` ·
`gsettings` · `dex` (autostart) · `easyeffects` · `kdeconnectd` +
`kdeconnect-indicator`.

## Fonts and themes (referenced by gtk-3.0 / gtk-4.0 / ghostty)

`Inter` · `JetBrains Mono Nerd Font` · `adw-gtk3-dark` ·
`NYXUS-Dark` icon theme · `NYXUS-Aurora` cursor theme

The two `NYXUS-*` themes live on the built image, not in this repository;
`gsettings` falls back to the system defaults where they are absent.

## Nyxus-specific binaries

**These are in this repository.** `bin/` holds 217 files: 214 `nyxus-*`
entries plus the main `nyxus` command and two support modules. It is the source
of truth for them. `iso-builder/build-iso.sh` stages the directory wholesale
into `/usr/local/bin`, and `tools/apply-shell.sh` installs it into
`~/.local/bin`, so a new tool ships without anyone editing a list.

`libexec/` holds the eleven **privileged** helpers that install to
`/usr/local/libexec`: `nyxus-account-helper`, `nyxus-backup-helper`,
`nyxus-greet-auth`, `nyxus-loginconfig-helper`, `nyxus-parental-helper`,
`nyxus-pkg-helper`, `nyxus-sound-system-default`, `nyxus-update-helper`,
`nyxus-usbwatch-helper`, `nyxus-welcome-helper` and `nyxus-widevine-helper`.
The shell calls them by absolute path because they are the privilege boundary.
They are staged by the same two scripts — the ISO builder installs them
directly, and `apply-shell.sh`, which is otherwise root-free, elevates only for
these and prints the exact command if it cannot.

Until 2026-09-17 nothing staged them at all; they existed on the author's disk
and every bake inherited them silently. The referenced-binary guard in
`build-iso.sh` now covers `/usr/local/{bin,sbin,libexec}` and runs *after*
staging, so a reference with nothing behind it fails the bake.

This section used to say they were *not* in the repository and had to be
collected from the developer's machine. That was true once and stopped being
true; every name it listed — `nyxus-bootstrap`, `nyxus-shell-supervisor`,
`nyxus-sound`, `nyxus-lock-guard`, `nyxus-weather` and the rest — is tracked
here now.

`build-iso.sh` guards this two ways: every `/usr/local/bin/nyxus-*` path
mentioned anywhere in `iso-builder/` must be staged, and every `nyxus-*`
command the QML spawns must exist in the image.

## Installer

`iso-builder/` builds the ISO; `installer/` holds the Calamares branding it
uses (slideshow, stylesheet, logo). Both need `calamares` on the image, which
`packages.x86_64` requests as a binary package.

`bin/nyxus-install-recover` ships alongside it to release mounts after a failed
install, because Calamares has no rollback of its own.

---

**Tip:** run `tools/apply-shell.sh --preflight-only` (or
`tools/preflight-shell.sh`) to check GPU, Hyprland/Quickshell, PipeWire, and
monitor assumptions before deploying.
