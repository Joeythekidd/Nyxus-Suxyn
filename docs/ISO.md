# The ISO — building it, verifying it, and what it needs

This page is for two different people: someone about to download an image and
write it to a stick, and someone rebuilding one from source. Both need to know
what this build can and cannot promise.

---

## Status: there is no published image yet

`iso-builder/out/` is empty and nothing has been uploaded anywhere. Everything
below is the procedure that makes publishing possible, written before the first
release rather than after it, because a checksum invented afterwards is a
checksum nobody can check against anything.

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

**Disk.** The package list resolves to a dependency closure of **1365 packages**
totalling **≈13 GiB installed** (`pacman -Si` over the closure of
`iso-builder/packages.x86_64`). Add the EFI partition, a journal, a swap file
and somewhere to put your own files, and 25 GB is tight but real. 40 GB is
comfortable. This is not a small distribution and saying it is would waste
somebody's afternoon.

**RAM.** Hyprland and Quickshell together sit at **≈660 MiB resident** on a
running desktop (235 MiB compositor, 426 MiB shell, measured). A live session
also holds squashfs cache, so 4 GB is the floor and 2 GB will thrash.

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

---

## Tested hardware

Honestly: **two laptops, both the author's, plus one virtual machine.**

| Machine | Result |
|---|---|
| Alienware 15 DA15265 — Ryzen 7 260, Radeon 780M + RTX 5050 Mobile, UEFI | primary development machine |
| A second laptop | Confirmed (`docs/archive/from-msi/`) |
| QEMU/KVM virtual machine (UEFI/OVMF, virtio-gpu) | Tested (see `iso-builder/RELEASE-NOTES.md`, "Known limitations") |

Nothing else has been tried. Not an Intel laptop, not a
desktop with a discrete AMD card, not a machine with a single display. If you
run it somewhere new, that is new information and worth reporting — see
`CONTRIBUTING.md`, where portability problems are explicitly defects rather than
out of scope.

---

## Verifying a download

```
bin/nyxus-iso-verify nyxus-suxyn-2026.09.16-x86_64.iso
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
sha256sum -c nyxus-suxyn-2026.09.16-x86_64.iso.sha256
b2sum     -c nyxus-suxyn-2026.09.16-x86_64.iso.b2
gpg --verify nyxus-suxyn-2026.09.16-x86_64.iso.sig \
             nyxus-suxyn-2026.09.16-x86_64.iso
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

---

## Where the image can actually go

**Not a GitHub release.** GitHub caps a single release asset at **2 GiB** and
this image is larger, so that route is closed regardless of preference. The
build warns when it crosses the line rather than letting the discovery happen at
upload time.

Workable options, in rough order of effort:

1. **A torrent**, with the `.sha256`, `.b2`, `.buildinfo` and `.sig` published in
   the repository — small text files that fit anywhere, next to a large file
   that does not.
2. **Any plain HTTPS host** you control.
3. **Split archive** as a last resort. It works, and it asks every downloader to
   reassemble before they can verify, which is a poor trade.

Whichever is chosen, **publish the checksum somewhere other than beside the
image**. In this repository is ideal: it has its own history, and tampering with
it leaves a commit.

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

- the baker's hostname, username, Wi-Fi secrets or weather coordinates leak into
  the image
- a `nyxus-*` binary is referenced but not staged, or spawned by the shell but
  absent from the image
- a third-party command is used but undeclared (`scripts/check-deps.py`)
- the live kernel module set looks like the build machine's hardware instead of
  the common set
- `repo/bin` is missing

---

## Writing the stick

```
sudo dd if=nyxus-suxyn-2026.09.16-x86_64.iso of=/dev/sdX bs=4M status=progress oflag=sync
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
| `bin/nyxus-install-recover` | releases mounts after a failed install |
