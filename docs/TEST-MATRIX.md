# What has been tested, and where

For somebody who wants to know what "tested" means here before trusting a computer to it. **What is not on this page has not been
recorded as tested.**

## On every change

- `scripts/check-all.sh` and `quickshell/scripts/check-all.sh`: the code parses, the linters find nothing new, no personal data is
  in the tree, the look follows its rules.
- `scripts/run-tests.sh`: every test in the tree, each in an empty home folder, with stand-ins for `sudo` and the like.
- Changed windows are drawn without a screen, in a sealed session, and looked at. That shows load errors, layout and colour. It
  cannot show real hardware: radios, sleep, a second screen, switching graphics chips.

A second person or program that did not write the change repeats these checks from a clean copy.

## On every image

The steps are in [`RELEASING.md`](RELEASING.md), and the results of each image in its release notes,
[`iso-builder/RELEASE-NOTES.md`](../iso-builder/RELEASE-NOTES.md). A result for one image says nothing about the next.

| Image of version | Virtual machine, UEFI | Virtual machine, BIOS | Real computer |
|---|---|---|---|
| 1.0.0 | Installed from start to finish with "Erase disk", Encrypt system, Btrfs and a swap file; then the disk unlock, the boot animation, the sign-in screen and the desktop | Not recorded | Earlier builds of the same source on the two laptops below |
| 1.0.0, then updated to 2.0.0 | Done on December 24, 2026, from a private copy of the update channel, up to the sign-in and the 2.0 desktop: [`UPGRADING.md`](UPGRADING.md#what-was-tried) | | |
| 2.0.0 (image of December 26, 2026) | Installed from start to finish with "Erase disk" on Btrfs; then the sign-in screen, Setup Assistant and the desktop; updated from a private copy of the update channel, restarted and signed in again | Started from the image to the live desktop; not installed | Not installed on one yet; the desktop itself runs on the first laptop below |

## The computers

| Computer | What it is |
|---|---|
| First laptop | Ryzen 7 260, Radeon 780M and NVIDIA RTX 5050 Mobile, UEFI. Nyxus is made on it and used on it every day. |
| Second laptop | An Intel processor. Nyxus runs on it. |
| Virtual machine | QEMU/KVM with UEFI (OVMF). Where images are installed. |

## Not recorded as tried on a real device

- Unlocking with a fingerprint reader.
- The new touchpad gestures.
- The 4K wallpapers, icons and sky on a real 4K screen (they were checked in drawn pictures).
- A sign-in page of a public Wi-Fi network.
- A desktop PC, a handheld, an NVIDIA card older than the GTX 16xx, a computer that starts through BIOS.

## Add a result

You ran Nyxus on something else? Open an issue with the computer, the version (Settings > About), what worked and what did not, and the
report of `nyxus-doctor`. Look through that report before you post it.
