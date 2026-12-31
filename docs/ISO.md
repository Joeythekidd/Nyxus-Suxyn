# The ISO — building it, verifying it, and what it needs

This page is for two different people: someone about to download an image and
write it to a stick, and someone rebuilding one from source. Both need to know
what this build can and cannot promise.

---

## The image

<!-- release:image -->
Version 2.1.0 is the signed image `nyxus-suxyn-2026.12.28-x86_64.iso`: 6.1 GiB (6,503,493,632 bytes), built from commit `3ad5e1f4` with 380 packages on its list.

| File | |
|---|---|
| [`nyxus-suxyn-2026.12.28-x86_64.iso`](https://download.nyxussuxyn.com/v2.1.0/nyxus-suxyn-2026.12.28-x86_64.iso) | the image |
| [`.sha256`](https://download.nyxussuxyn.com/v2.1.0/nyxus-suxyn-2026.12.28-x86_64.iso.sha256), [`.b2`](https://download.nyxussuxyn.com/v2.1.0/nyxus-suxyn-2026.12.28-x86_64.iso.b2) | checksums |
| [`.sig`](https://download.nyxussuxyn.com/v2.1.0/nyxus-suxyn-2026.12.28-x86_64.iso.sig) | the signature |
| [`.buildinfo`](https://download.nyxussuxyn.com/v2.1.0/nyxus-suxyn-2026.12.28-x86_64.iso.buildinfo) | how it was made |

SHA-256: `bf5694d92982e95caae24500b9641dae9d6a20065c43719188ad7f7c22acd890`
<!-- /release:image -->

It is signed with the key whose fingerprint is
`7537EEED1D9FCC210A36B3866E39E1D8D3AE8D40`.
The public key is in this repository, `packaging/keys/nyxus-signing.asc`, so it
does not come from the same place as the image. What the image contains, what
it was tested on and what it does not do yet are in
[`iso-builder/RELEASE-NOTES.md`](../iso-builder/RELEASE-NOTES.md).

You have version 1.0 already? [`UPGRADING.md`](UPGRADING.md) says how to update it instead.

### The image before this one

<!-- release:previous -->
Version 2.0.0 was the image [`nyxus-suxyn-2026.12.27-x86_64.iso`](https://download.nyxussuxyn.com/v2.0.0/nyxus-suxyn-2026.12.27-x86_64.iso): 6.0 GiB (6,465,044,480 bytes), built from commit `7bf2fe25` with 380 packages on its list. SHA-256: `d5cac9cf77cb49d7ac7cc571c75a60b6c3a12b13d4afe004b396d87d96195360`
<!-- /release:previous -->

---

## Minimum requirements

These are measured, not guessed. The method is given so you can disagree with
the numbers on the evidence rather than on feel.

| | Minimum | Recommended |
|---|---|---|
| RAM (live USB) | 4 GB | 8 GB |
| RAM (installed) | 4 GB | 8 GB |
| Disk | 25 GB | 40 GB+ |
| Firmware | UEFI or BIOS/CSM | UEFI |
| Graphics | anything with a KMS driver — Intel, AMD, or NVIDIA | AMD or Intel |
| USB stick | 8 GB | 16 GB |

**Disk.** An installed system is **about 1,330 packages and 14 GiB** (counted in the package
database of the version 1.0 image; later ones are close to it). Add the EFI partition, a journal, a
swap file and somewhere to put your own files, and 25 GB is tight but real. 40 GB is
comfortable. This is not a small distribution and saying it is would waste
somebody's afternoon.

**RAM.** Hyprland and Quickshell together sit at **about 950 MiB** on a running desktop
(170 MiB for the compositor, 780 MiB for the two processes of the shell; resident size after 40
minutes, 23 December 2026). A live session also holds squashfs cache, so 4 GB is the floor and
2 GB will thrash.

**Graphics.** The live image ships the common KMS module set — `i915`, `amdgpu`,
`nouveau`, `nvidia` — specifically so it does not assume the machine it was
built on. `nyxus-hwdetect` picks per machine at first boot.

**NVIDIA limit.** The only NVIDIA driver on the image is `nvidia-open-dkms`,
which supports **Turing (GTX 16xx / RTX 20xx) and newer**. Pre-Turing cards
(Pascal / GTX 10xx, Maxwell / GTX 9xx and older) are **not supported** with the
NVIDIA driver: `nyxus-hwdetect` puts them on `nouveau` (see the PCI-ID check
in `bin/nyxus-hwdetect`), which gives a working but slow desktop.

**Languages.** Right-to-left languages (Arabic, Hebrew, Persian, Urdu) are
**not supported yet**: the layout does not mirror and RTL text is not shaped.
The interface ships English with partial Spanish and French.

**Firmware.** The ISO boots both ways: `uefi.systemd-boot` for UEFI machines
and `bios.syslinux` for older BIOS/CSM ones (`iso-builder/profile/profiledef.sh`
declares both bootmodes, and the `syslinux/` configs and package ship with the
profile). UEFI is what gets tested — the BIOS path is built but not regularly
exercised on real hardware.

**Secure Boot** must be off while you install: the USB is not signed for it. You
can turn it on afterwards with keys of your own, see
[`SECURE-BOOT.md`](SECURE-BOOT.md).

---

## Tested hardware

Honestly: **three laptops, all the author's, plus one virtual machine.**

| Machine | Result |
|---|---|
| A 15-inch gaming laptop: Ryzen 7 260, Radeon 780M, RTX 5050 Mobile, 24 GB RAM, UEFI | The machine it is made on, in daily use |
| A second laptop: Intel Core i7-12700H, RTX 3060, 8 GB RAM | Runs the public 2.0.0 image with an encrypted disk (`docs/from-msi/` has three pictures of it, taken with an earlier look) |
| A third laptop (budget Lenovo): Ryzen 3 7320U, Radeon 610M, 6 GB usable RAM | Runs a 2.1 test image with an encrypted disk (**Reduce motion** in Settings is recommended for the small integrated GPU) |
| QEMU/KVM virtual machine (UEFI/OVMF, virtio-gpu) | Where each image is installed and started (see `iso-builder/RELEASE-NOTES.md`, "Known limitations") |

Nothing else has been tried: no desktop PC, no older NVIDIA card, no handheld. If you
run it somewhere new, that is new information and worth reporting — see
`CONTRIBUTING.md`, where portability problems are explicitly defects rather than
out of scope. [`TEST-MATRIX.md`](TEST-MATRIX.md) has more.

---

## Verifying a download

```
bin/nyxus-iso-verify nyxus-suxyn-<date>-x86_64.iso
```

It reports **two separate answers**, and the distinction matters more than it
looks:

- **Integrity** — the image matches the `.sha256` and `.b2` shipped beside it,
  so the download is not corrupt.
- **Authenticity** — a GPG signature over the image verifies against a key.

A checksum fetched from the same place as the ISO proves only the first.
**Anyone able to replace the image could replace the checksum next to it.** So
the tool never collapses both into one green tick, and when a build is unsigned
it says `authenticity UNKNOWN` rather than implying more than it knows.

Verify by hand if you prefer:

```
sha256sum -c nyxus-suxyn-<date>-x86_64.iso.sha256
b2sum     -c nyxus-suxyn-<date>-x86_64.iso.b2
gpg --verify nyxus-suxyn-<date>-x86_64.iso.sig \
             nyxus-suxyn-<date>-x86_64.iso
```

### Files that travel with the image

| File | What it is |
|---|---|
| `.sha256` | SHA-256, the check everyone already knows how to run |
| `.b2` | BLAKE2, the algorithm pacman and archiso use themselves |
| `.buildinfo` | what the image *is*: commit, stamp, tool versions, package-list digest |
| `.sig` | detached GPG signature — **only present if the build was signed** |

An image published without all four is published with less assurance, and the
release notes should say which are missing instead of leaving it to be noticed.

---

## Signing a build

```
NYXUS_SIGN_KEY=<your-key-id> sudo -E iso-builder/build-iso.sh
```

Unset, the build completes and says plainly that it is not signed. The key is
never stored in this repository and no default key id is baked in, because a
signing key checked into a public repo signs nothing worth trusting.

`NYXUS_SIGN_KEY` signs as root, with root's keyring. A **release** is signed
afterwards instead, by the key holder as themselves, so the release key never
meets root (T-0008):

```
GNUPGHOME=~/.nyxus-signing gpg --detach-sign --armor \
    --local-user 7537EEED1D9FCC210A36B3866E39E1D8D3AE8D40 \
    --output nyxus-suxyn-<date>-x86_64.iso.sig nyxus-suxyn-<date>-x86_64.iso
bin/nyxus-iso-verify nyxus-suxyn-<date>-x86_64.iso
```

The fingerprint is the one in `packaging/keys/FINGERPRINT`.

### The local channel

Four packages come from a local pacman channel (`NYXUS_CHANNEL`, default
`/var/tmp/nyxus-channel`, built by `tools/build-nyxus-channel.sh`): calamares,
the kpmcore it was built against, wlogout and nyxus-media. The build puts the
channel **ahead of `[core]`** in its pacman.conf, so a package the channel
holds wins over Arch's copy of the same name. The channel is trusted without a
signature while the image is built, so the build checks what it holds instead:

- nyxus-media must be the version **this tree** gives
  (`tools/build-nyxus-channel.sh --version-of nyxus-media`), or the build stops:
  a player built from other source is not the player this commit describes;
- a channel folder that someone other than root can write gets a warning; a
  release builds the channel into a folder only root can write;
- every channel package's SHA-256 goes into the build log and into the image's
  `/etc/nyxus-build`, so an installed machine can say exactly what it got.
- after pacstrap, every program and library a channel package installs must
  load **inside the built image** (`ldd` in the image, with the libraries
  pacstrap actually installed), or the build stops and names the file, its
  package and the missing library. A channel package is built once and kept,
  and Arch moves on under it: the first release bake (2026-12-19) carried a
  calamares built against `libkpmcore.so.13` into an image with
  `libkpmcore.so.14`, so the installer could not start. The fix is to move the
  stale package out of the channel folder and run
  `tools/build-nyxus-channel.sh` again, which builds what is missing. Build it
  with a clean environment (`PATH=/usr/bin`): CMake takes the first Python on
  `PATH`, and a `python3.11` in `~/.local/bin` once ended up linked into
  calamares. Calamares is the exception, see the next point.
- the image's kpmcore must be older than 26.12. kpmcore 26.12 renamed the
  filesystem ids it hands the installer ("btrfs" became "Btrfs", "linuxswap"
  became "Linux swap"), and Calamares 3.4.2 and its fstab, grubcfg and
  bootloader steps compare against the old ids. A calamares rebuilt against
  kpmcore 26.12 links and starts, but in the 2026-12-19 rehearsal it refused
  the btrfs default (an install went to ext4), and a btrfs install picked by
  hand got an fstab with a bare `/ btrfs defaults` and none of the `@home`,
  `@snapshots`, `@log`, `@pkg` and `@swap` lines, so the machine could not
  boot. The channel therefore carries Arch's own `kpmcore-26.08.3-1` package
  and its signature (from `/var/cache/pacman/pkg` or archive.archlinux.org)
  beside the calamares built against it. Do not rebuild calamares against a
  newer kpmcore: a newer Calamares that knows the new names lifts this only
  with a btrfs install that boots.
- no installer command (`shellprocess*.conf`) may use a shell variable.
  Calamares expands every `$word` and `${word}` itself before the shell sees
  it, knows only `ROOT`, `USER`, `LANG` and `gs[key]`, and stops the install
  on any other name: the same rehearsal stopped at "Missing variables are:
  rc,rc,rc". `$?` and `$(...)` are not names and pass.
- the image must carry `qt6-imageformats`. The login screen's Earth is an
  animated WebP and its card flies in only once that has loaded; qt6-base
  reads only PNG, JPEG, GIF and ICO. In the 2026-12-19 install without it, the
  installed machine showed the stars and the NYXUS mark and nothing to sign in
  with. The build checks every WebP, TIFF, TGA, ICNS and WBMP picture the
  greeter and a new account ship against the decoders in the built image.

### What an installed machine starts with

- pacman asks `[nyxus]` first once that channel is switched on (it sits above
  `[core]`), and `LocalFileSigLevel = Required`: a package file installed by
  hand must be signed. The first boot makes each account's own package-signing
  key (`nyxus-pkgsign init`, as that account) and has pacman trust it
  (`/etc/nyxus-firstboot.d/07-pkgsign.sh`), so the Store's AUR builds still
  install.
- If the firewall/AppArmor baseline fails during the install, the install goes
  on, but `/var/lib/nyxus/security-baseline-failed` says what failed, when, and
  the exit code. `nyxus-baseline-notice` reads it at every sign-in and says so,
  with a button to Settings > Security, until both are on.
- What is typed in the installer can be typed again wherever it is asked for, on
  any run of the installer and after Back, Cancel or a failure. A page of its own
  comes before each password and says which keyboard types it
  (`/etc/calamares/nyxus/`), and `nyxus-install-keymap follow`
  (`nyxus-live-keymap.service`) sets the live desktop's keyboard for the page the
  installer is on.
- **The account password** is typed with the layout from the keyboard page. The
  installer writes down what the live desktop really typed there, and gives the
  login screen (`/etc/nyxus/login-keyboard.conf`), the new desktop and its lock
  screen that one. A layout that does not work there is US in all of them, and
  the page says so. A layout that cannot type a to z gets US in front of it, and
  the page names the keys that switch (Alt+Shift). Changing the layout later in
  Settings does not change the login screen.
- **The disk passphrase is typed and asked for with a US keyboard.** GRUB asks for
  it before anything of the system runs and knows no other layout, so the
  installer's disk page types US, also after going back to it. With manual
  partitioning and an unencrypted `/boot` the start-up image asks instead of
  GRUB; the mkinitcpio hook `nyxus-us-passphrase` keeps that on US too.
- A very dense screen starts at a readable size (`nyxus-first-scale`). Hyprland's
  own automatic size is not used: it gives 150 % to every ordinary 15-inch 1080p
  laptop. The desktop never gets smaller than the installer and Settings need, so
  a handheld may stay at 100 %, and so does a screen whose reported size cannot be
  true. Pressing Keep in Settings > Display replaces it for good.
- Restore points (`/.snapshots`) are closed to everybody but administrators and
  mounted `nosuid,nodev` (`nyxus-snapshots-private`): they hold whole old
  systems, with old `sudo` and `su` programs in them.
- After a kernel update, hibernating waits for a restart, for the lid and the
  power key too (`94-` and `95-nyxus-hibernate-hold*.hook`): the new kernel cannot
  open a session the old one saved. It starts before the update changes a file, so
  an update that is killed halfway holds it too. A lid that is set to hibernate
  suspends meanwhile; Settings > Power keeps showing, and keeps, what it is set to.
- The bake refuses a picture the system opens by name when the file is empty, cut
  off or something else (`iso-builder/check-picture.py`).

---

## Where the image can actually go

**The images are on a plain HTTPS host**, at the address at the top of this page,
each with its four small files beside it.

**Not a GitHub release.** GitHub caps a single release asset at **2 GiB** and
this image is larger, so that route is closed regardless of preference. The
build warns when it crosses the line rather than letting the discovery happen at
upload time.

If you publish an image of your own, these also work:

1. **A torrent**, with the `.sha256`, `.b2`, `.buildinfo` and `.sig` published in
   the repository — small text files that fit anywhere, next to a large file
   that does not.
2. **Split archive** as a last resort. It works, and it asks every downloader to
   reassemble before they can verify, which is a poor trade.

Whichever you choose, **publish the checksum somewhere other than beside the
image**. For the released images the SHA-256 is in this repository, at the top of this page and
in the [`README`](../README.md): the repository has its own history, so
a change there shows, unless someone rewrites the history as well.

---

## Rebuilding, and what reproducible does not mean here

```
sudo iso-builder/build-iso.sh
```

**`mkarchiso` is not bit-for-bit reproducible, and this build does not claim to
be.** Two runs from the same commit will differ: filesystem ordering, squashfs
compression state and timestamps inside the image are not fully controlled, and
`pacman` resolves package versions from the mirrors *as they are that day*. A
build from last month cannot fetch last month's packages.

What is actually pinned:

- **The version stamp is derived from the commit, not the clock.**
  `SOURCE_DATE_EPOCH` drives the ISO date, falling back to the HEAD commit date.
  The same commit produces the same image name on any machine on any day; it
  used to produce a new one every time you ran it.
- **Every input we control is recorded** in `.buildinfo`: commit, branch,
  whether the tree was dirty, the SHA-256 of the package list, the package
  count, and the `archiso` and `pacman` versions that built it.
- **The resolved package versions are inside the image**, at
  `/arch/pkglist.x86_64.txt`. That file is the ground truth about what a given
  ISO contains:

  ```
  mkdir -p /tmp/iso && sudo mount -o loop,ro nyxus-suxyn-*.iso /tmp/iso
  less /tmp/iso/arch/pkglist.x86_64.txt
  sudo umount /tmp/iso
  ```

So the honest claim is **auditable and repeatable**, not **reproducible**. You
can always determine what an image was made of and rebuild an equivalent one.
You cannot byte-match it, and a build that told you otherwise would be lying.

### The build refuses to finish if

`build-iso.sh` carries a set of guards, and each exists because something once
went wrong:

- the baker's hostname, username, home folder or Wi-Fi secrets leak into the
  image. The build works out who is baking and on which machine
  (`iso-builder/bake-refuse.sh`), so it protects you as well as us. To have it
  refuse more, such as a family name, a town or the latitude and longitude of
  your weather location, put them one per line in
  `~/.config/nyxus/bake-refuse.list`, or in a file that `NYX_BAKE_REFUSE_FILE`
  names. It also stops if it cannot work out who is baking
- a `nyxus-*` binary is referenced but not staged, or spawned by the shell but
  absent from the image
- a third-party command is used but undeclared (`scripts/check-deps.py`)
- the live kernel module set looks like the build machine's hardware instead of
  the common set
- `repo/bin` is missing
- the local channel holds a nyxus-media that is not this tree's (see above)
- a program from the local channel cannot load in the built image (see above)
- the local channel does not come first in the build's pacman.conf, or the
  image's kpmcore is 26.12 or later (see above)
- an installer command uses a name Calamares does not define (see above)
- a picture the login screen, the desktop or a new account ships has no Qt decoder in the
  built image (see above: without one the login card never appears)
- the shipped code opens a picture in `/usr/share/backgrounds/nyxus` that
  `hypr/walls` does not have
- quickshell in the built image was built for another Qt than the image has (see
  below)

### quickshell and Qt

Quickshell is the login screen, the lock screen and the shell. It uses parts of
Qt that Qt changes without notice, so it has to be built for the exact Qt it runs
on. Arch sometimes ships a new Qt days before it rebuilds quickshell, and an
image made in between can crash at the login screen. The build asks the image's
own quickshell (`qs --version -v`) and stops when the two differ. Then either:

- wait until Arch has rebuilt quickshell (its package release goes up), and bake
  again, or
- build quickshell against the new Qt and put it into the local channel, which
  comes first in the build's pacman.conf.

For a test image only, a difference in the last number can be let through by
naming both versions, built one first:
`NYXUS_ALLOW_QT_PATCH_MISMATCH=6.12.0:6.12.1`. Such an image must not be
published.

---

## Writing the stick

```
sudo dd if=nyxus-suxyn-<date>-x86_64.iso of=/dev/sdX bs=4M conv=fsync oflag=direct status=progress
```

`/dev/sdX` is the **whole disk**, not a partition, and `dd` will not ask twice.
Check with `lsblk` first. **Verify the image before writing it**, not after —
a corrupt image writes perfectly happily.

---

## Related

| | |
|---|---|
| [`DEPENDENCIES.md`](../DEPENDENCIES.md) | what the shell needs at runtime, and how that is enforced |
| [`docs/ASSET-MANIFEST.md`](ASSET-MANIFEST.md) | where every bundled image and sound came from |
| [`docs/SECURE-BOOT.md`](SECURE-BOOT.md) | turning Secure Boot on after the install |
| [`docs/V2-HIGHLIGHTS.md`](V2-HIGHLIGHTS.md) | what is new in version 2.0 |
| [`docs/UPGRADING.md`](UPGRADING.md) | from version 1.0 to 2.0, and later updates |
| `bin/nyxus-install-recover` | releases mounts after a failed install |
