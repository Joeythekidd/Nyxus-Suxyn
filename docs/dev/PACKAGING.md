# Packaging and the ISO

Nyxus reaches a machine two ways: as an **ISO** (live image plus Calamares
installer) and as **packages** from the signed `[nyxus]` pacman repository
that updates keep current. This page covers both. Day-to-day source flow is
in `MAINTAINING.md`; the commands the shell needs are in `DEPENDENCIES.md`.

## 1. The packages (`packaging/`)

Each directory holds a `PKGBUILD` (and an `.install` script where needed).
They share `packaging/common.sh` and are built from `git archive` of a
committed tree. The committed PKGBUILDs carry `pkgver=0` on purpose; the real
version is stamped at release time from git.

| Package | What it installs | Depends on |
|---|---|---|
| `nyxus-shell` | The Quickshell config (`quickshell/`) as the system default shell | `quickshell`, `python`, `nyxus-tools` |
| `nyxus-apps` | The application suite and helpers under `/opt/nyxus` | `python`, `python-gobject`, `gtk4`, `libadwaita`, `nyxus-tools` |
| `nyxus-tools` | The `nyxus-*` command-line tools, privileged helpers, polkit actions | `bash`, `python`, `polkit`, `pacman-contrib`, `fakeroot`, `binutils` |
| `nyxus-settings-defaults` | Skel settings, user units, systemd presets, polkit rules | `systemd`, `polkit`, `nyxus-tools` |
| `nyxus-hyprland056` | Interim pin of Hyprland 0.56.2 in `/opt` with `/usr/local/bin` wrappers | `hyprland`, `highway`, `brotli` |
| `nyxus-keyring` | The pacman repository signing key (`packaging/keys/`) | `pacman` |
| `quickshell` | Quickshell 0.3.2 rebuilt against the installed Qt (see below) | Qt 6 set |

`common.sh` provides `nyxus_copy_tree SRC DST`, which copies a repository
directory into the package while leaving out bytecode, `.git`, `*.bak*`,
`*.orig`, `*.rej` and `*~`, preserving executable bits and symlinks.

### Quickshell and Qt

Quickshell uses Qt **private** API, so it only works with the exact Qt it was
built against. When Arch updates Qt before it rebuilds `quickshell`, every
new `qs` prints "Quickshell was built against Qt X but the system has updated
to Qt Y" and can crash, which means no shell, lock or login screen.
`bin/nyxus-qt-guard` (called by `nyxus-autoupdate`) holds the Qt set back
while that is the case, and `packaging/quickshell/` rebuilds quickshell for the
installed Qt so the hold can lift. Read `packaging/quickshell/README.md`
before touching it. It is Arch's PKGBUILD with three marked `nyxus:` changes
(a `pkgrel` of 1.1, an optional `NYXUS_DEPS_ROOT` so it builds without root, an
empty `GIT_REVISION`).

## 2. Releasing: `tools/nyxus-release`

```sh
tools/nyxus-release [--repo DIR] [--only PKG]... [--force] [--allow-dirty] [--publish] [--dry-run]
```

In order: (1) versions come from git as `<N>.<YYYYMMDD>` where N is the
number of commits that touched that package's paths, so an unchanged package
keeps its version and is not rebuilt; (2) the source is `git archive HEAD`
(uncommitted edits are never released); (3) a changelog is made from `git
log` of the package's paths; (4) `makepkg --sign` with the Nyxus packaging
key; (5) `repo-add --sign` into `DIR/x86_64/nyxus.db`; (6) a signed
`nyxus.changelog.json`; (7) `--publish` rsyncs the repo to the host
(never with `--delete`, over a private network only).

Old package files are kept in the repository so pacman can downgrade; nothing
is deleted. The signing key lives **outside** the repo (`$NYXUS_SIGNING_HOME`).
Public key material is in `packaging/keys/` (`nyxus.gpg`, `nyxus-signing.asc`,
`nyxus-trusted`, `nyxus-revoked`, `FINGERPRINT`) and is installed by
`nyxus-keyring`. On an installed system, snapshots (snap-pac) are the
rollback.

## 3. The ISO (`iso-builder/`)

`iso-builder/build-iso.sh` bakes `nyxus-suxyn-YYYY.MM.DD-x86_64.iso` (volume
label `NYXUS_SUXYN`) from the archiso `profile/` using `packages.x86_64`. Read
`iso-builder/README.md` first; the points that matter:

- **Any machine:** the live image uses the stock Arch `linux` kernel, the
  full `linux-firmware`, a generic monitor line (`monitor = , preferred,
  auto, 1`) and does not bake the builder's hostname, user, Wi-Fi, weather
  coordinates, personal notes or hardware-specific initramfs modules. The live
  user is `nyx`; Calamares creates the real user. `nyxus-hwdetect` and
  `nyxus-hwcaps` run on the **target** at install and first boot.
- **The bake refuses to lie.** It fails if a `nyxus-*` binary the shell
  references is not staged, if the baker's own identifying data reaches the
  image, or if the module set looks like the build machine's.
- `iso-builder/profile/` is the archiso profile (`airootfs/`, `efiboot/`,
  `syslinux/`, `pacman.conf`, `profiledef.sh`, `packages.x86_64`).
- `iso-builder/homebase/` builds the separate Home Base server image.
- `tools/build-nyxus-channel.sh` builds the AUR-only packages the ISO needs
  into a local pacman repository first (the profile's `pacman.conf` enables
  only core, extra and multilib).
- `tools/bake-iso-container.sh` and `tools/nyxus-bake` wrap the bake.
- `iso-builder/RELEASE-NOTES.md` and `docs/RELEASE-CHECKLIST.md` are the
  release record and the checklist; `docs/ISO.md` describes the image.
- Do not bake a new ISO unless a fresh install is planned or it is asked for.
  Normal changes reach machines through the repository and updates.

## 4. `required-commands.txt`

`iso-builder/required-commands.txt` declares every third-party command the
shell launches:

```
<command>  <package>  <tier>  <what breaks without it>
```

| Tier | Meaning | Count today |
|---|---|---|
| `hard` | The shell spawns it with no fallback. The ISO must not build without its package in `packages.x86_64`. | 26 |
| `base` | Provided by the `base` meta-package (coreutils, util-linux, ...). Written down, not assumed. | 16 |
| `optional` | Every call site checks `command -v` first; the feature hides itself. | 20 |

When you add a `Process` (or `Run.cmd`) that uses a tool the system does not
already guarantee:

1. add the line to `required-commands.txt` with the right tier and a plain
   sentence on what breaks;
2. for `hard`, add the package to `iso-builder/packages.x86_64` (and
   `nyxus-shell` / `nyxus-tools` `depends` if appropriate);
3. run `scripts/check-deps.py` (it also runs in `scripts/check-all.sh` and
   the ISO build);
4. in QML, run it through `Run.cmd` so a missing tool produces a real message.

Counts above were read from the file on 2026-12-02 and will drift; run
`scripts/check-deps.py --list` for the current declaration.
