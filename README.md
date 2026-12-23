# Nyxus Suxyn

A desktop operating system built on Arch Linux: the Hyprland compositor, a shell written in Quickshell
(bar, Start menu, lock screen, Settings, widgets), a suite of apps (Files, Media, Notes, Calendar, Mail,
Calculator, System Monitor, Help and more), and a Calamares installer, all baked into a bootable ISO.
It is also usable as a shell you lay over an existing Arch + Hyprland install.

[![The Nyxus Suxyn desktop: a starry sky, a column of widgets on the right and the bar along the bottom](docs/assets/shot-desktop.jpg)](docs/assets/shot-desktop.jpg)

It has one look, called **Black from the glass** in Settings: panels of dark plum glass, black pools that
hold the content, and white as the light. More pictures are on the show page,
**<https://joeythekidd.github.io/Nyxus-Suxyn/>** (the same page is in this repository as
[`docs/index.html`](docs/index.html)).

## Watch it

- **Nyxus Suxyn v1.0 tour (1:07):** <https://youtu.be/qmyNnICf97c>
- **Nyxus Control Hub v2 (0:44):** <https://youtu.be/duV3TDRZ49k>
- **YouTube channel:** <https://www.youtube.com/@NyxusSuxyn>

Explore the showcase pages: **[Nyxus Suxyn OS](https://joeythekidd.github.io/Nyxus-Suxyn/)** ·
**[Nyxus Control Hub](https://joeythekidd.github.io/Nyxus-Suxyn/control-hub/)** ·
**[Nyxus Pocket](https://joeythekidd.github.io/Nyxus-Suxyn/pocket/)**.

| | |
|---|---|
| [![The sign-in screen: a card of black glass over a dark planet](docs/assets/shot-login.jpg)](docs/assets/shot-login.jpg) | [![The lock screen, with the Earth](docs/assets/shot-lock.jpg)](docs/assets/shot-lock.jpg) |
| The sign-in screen | The lock screen |
| [![Settings, the Appearance page](docs/assets/shot-settings-appearance.jpg)](docs/assets/shot-settings-appearance.jpg) | [![Settings, the Privacy page](docs/assets/shot-settings-privacy.jpg)](docs/assets/shot-settings-privacy.jpg) |
| Settings → Appearance | Settings → Privacy |

The pictures were made on 19 December 2026 from the shell in this repository, running in a closed demo
session with a demo user and no network. Nothing in them is retouched. The music in the first one is a test
tune, and the track name and cover are stand-ins.

The show page also says how the desktop is built and checked: who built it, the tests, the two gate scripts,
the three checks every change passes before it is merged, and the signatures on the packages and the image.

**Status: early software.** It has been tested in a QEMU/KVM virtual machine (UEFI) and on its
author's own laptops, and nowhere else (`iso-builder/RELEASE-NOTES.md`, "Known limitations"). Expect rough edges
on other hardware, and please report them.

**Secure Boot must be off to install**: the USB image is not signed for it. Once the system is installed,
`nyxus-secureboot` sets it up with keys of your own and you switch it on in the firmware;
[`docs/SECURE-BOOT.md`](docs/SECURE-BOOT.md) has the steps and says what Secure Boot does and does not check. **Disk encryption:** the installer's automatic
partitioning offers **Encrypt system**, which locks the disk with a passphrase (LUKS2). The
`2026.12.20` image carries it, and the Earth boot animation too.

**Not supported yet:** NVIDIA cards older than Turing (GTX 16xx / RTX 20xx is the oldest that gets the NVIDIA
driver; older ones run on the open `nouveau` driver), and right-to-left languages (Arabic, Hebrew, Persian,
Urdu). The interface is English, with more languages to come.

## Install it yourself

You need an x86-64 PC with UEFI, 4 GB of RAM or more, 25 GB of disk (40 GB is comfortable) and an 8 GB USB
stick. See [`docs/ISO.md`](docs/ISO.md) for the full requirements.

### 1. Download the ISO and verify it

Version 1.0 is the signed `2026.12.20` image: 6.0 GiB, built from commit `65741de1` with 381 packages on its list.

> **Security note for 1.0:** the 1.0.0 image left the password file readable by every account on the computer. To
> fix it, open a terminal and run:
>
> ```bash
> sudo chmod 600 /etc/shadow /etc/gshadow /etc/shadow- /etc/gshadow-
> ```
>
> Then change your password with `passwd`. If other people use the computer, they should change theirs too.
> Version 2.0 fixes this.

| File | |
|---|---|
| [`nyxus-suxyn-2026.12.20-x86_64.iso`](https://pub-b961991a9740490ebfaf231561724448.r2.dev/v1.0.0/nyxus-suxyn-2026.12.20-x86_64.iso) | the image |
| [`.sha256`](https://pub-b961991a9740490ebfaf231561724448.r2.dev/v1.0.0/nyxus-suxyn-2026.12.20-x86_64.iso.sha256), [`.b2`](https://pub-b961991a9740490ebfaf231561724448.r2.dev/v1.0.0/nyxus-suxyn-2026.12.20-x86_64.iso.b2) | checksums |
| [`.sig`](https://pub-b961991a9740490ebfaf231561724448.r2.dev/v1.0.0/nyxus-suxyn-2026.12.20-x86_64.iso.sig) | the signature |
| [`.buildinfo`](https://pub-b961991a9740490ebfaf231561724448.r2.dev/v1.0.0/nyxus-suxyn-2026.12.20-x86_64.iso.buildinfo) | how it was made |

SHA-256: `b7778ef33869cdf454941a6ebde44124a23150a2cf6c82042742325a248a0fa0`

Check it before you write it to a stick. From a checkout of this repository, with the files above in one folder:

```bash
gpg --import packaging/keys/nyxus-signing.asc   # once
bin/nyxus-iso-verify path/to/nyxus-suxyn-2026.12.20-x86_64.iso
```

A checksum that comes from the same place as the image proves only that the download is not corrupt. The
detached signature proves it is the image that was built. You do not need this repository to check it. With
the `.iso`, `.iso.sha256`, `.iso.sig` and the public key in one folder:

```bash
sha256sum -c nyxus-suxyn-2026.12.20-x86_64.iso.sha256      # integrity
gpg --import nyxus-signing.asc                             # once
gpg --fingerprint 7537EEED1D9FCC210A36B3866E39E1D8D3AE8D40 # must match a fingerprint you got from a second source
gpg --verify nyxus-suxyn-2026.12.20-x86_64.iso.sig nyxus-suxyn-2026.12.20-x86_64.iso
```

The public key is in this repository as [`packaging/keys/nyxus-signing.asc`](packaging/keys/nyxus-signing.asc).
`bin/nyxus-iso-verify` runs the same checks and says plainly whether the result is integrity only or integrity plus authenticity. Details: [`docs/ISO.md`](docs/ISO.md#verifying-a-download).

### 2. Write it to a stick and start from it

Writing erases the stick, and `/dev/sdX` must be the whole stick, not a partition. Check with `lsblk` first.

```bash
sudo dd if=nyxus-suxyn-2026.12.20-x86_64.iso of=/dev/sdX bs=4M conv=fsync oflag=direct status=progress
```

GNOME Disks ("Restore Disk Image") or Rufus in DD mode also work. Turn Secure Boot off in the firmware, then
start the PC from the stick (a firmware boot-menu key, often F12). A virtual machine with UEFI works too, and
needs no stick.

### 3. Open Install Nyxus Suxyn

The live desktop starts by itself; nothing is written to your disk until you double-click
**Install Nyxus Suxyn** and confirm. "Erase disk" wipes the whole disk you select and sets it up with Btrfs;
tick **Encrypt system** there if you want the disk locked with a passphrase. After the install, restart, remove
the stick, and sign in. A short setup wizard runs once. For Secure Boot afterwards, see
[`docs/SECURE-BOOT.md`](docs/SECURE-BOOT.md).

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
`/usr/share/polkit-1/actions`. It does that only if you run it as root or `sudo` works without a password;
otherwise it installs nothing there and prints the exact `sudo install ...` commands for you to read and run.
Without those two pieces the privileged Settings controls (accounts, firewall, backup, updates) do not work.
The user-level snapshot goes to `~/.local/share/nyxus/shell-bak-<timestamp>/` with a `RESTORE.txt` that holds
the undo commands (it covers the user config, not the two system locations). The stack it expects is listed in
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

Shared as-is, without warranty. The ISO and installer install an operating system and modify the boot
chain: use them deliberately, and back up first.
