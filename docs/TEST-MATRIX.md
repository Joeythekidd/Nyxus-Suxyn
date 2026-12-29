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
| 1.0.0 | Installed from start to finish with "Erase disk", Encrypt system, Btrfs and a swap file; then the disk unlock, the boot animation, the sign-in screen and the desktop | Not recorded | Earlier builds of the same source on the author's laptops |
| 1.0.0, then updated to 2.0.0 | Done on December 24, 2026, from a private copy of the update channel, up to the sign-in and the 2.0 desktop: [`UPGRADING.md`](UPGRADING.md#what-was-tried) | | |
| 2.1.0 | Installed from the published image on December 28, 2026, from start to finish with "Erase disk", Encrypt system and Btrfs; then the disk unlock, the boot animation, the sign-in screen and the desktop. Shield, the firewall and AppArmor were running after the first sign-in, and Shield reported a test file dressed up as a PDF | Checksums, signature and contents checked | The MSI below runs the shell of 2.1, updated from 2.0.0; the IdeaPad was installed from a 2.1 test image of the same day, with Encrypt system and Btrfs |
| 2.0.0 (image of December 26, 2026) | Installed from start to finish with "Erase disk" on Btrfs; then the sign-in screen, Setup Assistant and the desktop; updated from a private copy of the update channel, restarted and signed in again | Started from the image to the live desktop; not installed | Installed on December 27, 2026 on the MSI below, with Encrypt system and Btrfs: the unlock, the sign-in and the desktop |

## The computers

| Computer | What it is |
|---|---|
| Alienware 15 | Ryzen 7 260, Radeon 780M and NVIDIA RTX 5050 Mobile, UEFI. Installed from an image of September 2, 2026 and updated since. Nyxus is made on it and used on it every day. |
| MSI Stealth GS77 12UE | Core i7-12700H, Intel graphics and NVIDIA RTX 3060 Mobile, 8 GB, UEFI. Installed from the public 2.0.0 image, disk encrypted. It runs the shell of 2.1 now. |
| Lenovo IdeaPad 1 15AMN7 | Ryzen 3 7320U, Radeon 610M, 5.5 GiB usable memory, UEFI. Installed on December 28, 2026 from a test image of 2.1, disk encrypted. |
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
