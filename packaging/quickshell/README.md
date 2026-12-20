# quickshell — local rebuild for a new Qt

Quickshell runs the Nyxus shell, the lock screen and the greeter, and it uses
Qt **private** API. That API is only stable within one exact Qt version. When
Arch moves `qt6-base`/`qt6-declarative` to a new version (6.12.0 -> 6.12.1 on
2026-11-25) before it rebuilds `quickshell`, every new `qs` prints
`Quickshell was built against Qt X but the system has updated to Qt Y` and may
crash. That means no shell, no lock and no login screen.

`nyxus-autoupdate` now holds the Qt set back while this is the case
(`bin/nyxus-qt-guard`). This folder rebuilds quickshell for the installed Qt
so the hold can lift.

`PKGBUILD` is Arch's (gitlab.archlinux.org/archlinux/packaging/packages/quickshell,
tag 0.3.2-1) with three changes, all marked `nyxus:`:
- `pkgrel=1.1`. pacman sees it as newer than Arch's `-1` and older than Arch's
  next rebuild (`-2`), so the next real Arch rebuild replaces it by itself.
- An optional `NYXUS_DEPS_ROOT` for the two header-only makedepends (`cli11`,
  `vulkan-headers`), so it builds without root.
- An empty `GIT_REVISION`.

## Rebuild (as the desktop user, no root)

```sh
W=~/.nyxus/agent-state/scratch/qs-rebuild; mkdir -p $W && cp PKGBUILD $W/ && cd $W
# makedepends: cli11 cmake ninja qt6-shadertools spirv-tools vulkan-headers wayland-protocols
#  - installed?  ->  nice -n 19 env CMAKE_BUILD_PARALLEL_LEVEL=2 makepkg -f
#  - cli11/vulkan-headers missing and no root: fetch them from a mirror,
#    check them with gpgv --keyring /etc/pacman.d/gnupg/pubring.gpg, extract
#    them to $W/deps (tar --force-local; the vulkan file name has a colon), then:
NYXUS_DEPS_ROOT=$W/deps CMAKE_BUILD_PARALLEL_LEVEL=2 nice -n 19 makepkg -d -f
```
Bump `pkgrel` (1.1 -> 1.2) for each new local rebuild of the same `pkgver`.
On the MSI use `-j2` and nice 19, because it runs hot.

## Test before installing (headless, the live shell is not touched)

```sh
mkdir x && tar -C x -xf quickshell-*-x86_64.pkg.tar.zst
x/usr/bin/quickshell --private-check-compat && echo "Qt match"        # old build: exit 1
QS_BIN=$PWD/x/usr/bin/quickshell QS_QML_IMPORT=$PWD/x/usr/lib/qt6/qml \
  ~/Nyxus-Suxyn/tests/qs-loadtest.sh <copy of ~/.config/quickshell>   # must PASS (it fails on the Qt warning)
QS_BIN=... QS_QML_IMPORT=... ~/Nyxus-Suxyn/tests/qs-loadtest.sh <copy of /usr/share/nyxus-greeter> --mode shell
```

## Install / roll back (root, while the session is UNLOCKED)

```sh
sudo pacman -U quickshell-0.3.2-1.1-x86_64.pkg.tar.zst
nyxus-shell-restart                      # refuses while locked; then check Super+L
# rollback (one step): the old Arch package, kept in the pacman cache
sudo pacman -U /var/cache/pacman/pkg/quickshell-0.3.2-1-x86_64.pkg.tar.zst && nyxus-shell-restart
```
The greeter picks up the new binary at the next logout or boot. Keep a TTY
(Ctrl+Alt+F3) and the greeter's fallback chain in mind.
