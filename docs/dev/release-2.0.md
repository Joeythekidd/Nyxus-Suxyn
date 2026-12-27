# The text of the 2.0 release on GitHub

This is the text for the release page of `v2.0.0`, for whoever publishes it ([`../RELEASING.md`](../RELEASING.md) has the
steps). Everything below the line goes into the release as it is. The four facts in capitals are not known before the image
is baked: take them from `docs/release.json` after `tools/check-public-pages.py --fill`, where the README gets the same ones.

- `IMAGE-NAME`: the name of the image file
- `IMAGE-SIZE`: its size
- `IMAGE-SHA256`: its SHA-256
- `CHANNEL-ADDRESS`: the address of the update channel

Title of the release: **Nyxus Suxyn 2.0.0**

---

## You have version 1.0? Read this first

Version 1.0 does not get 2.0 by itself. Its Nyxus updates were switched off in the image, so you switch them on once and then
update. You keep your files, your apps and your settings.

1. **Switch the update channel on.** The two commands are in
   [`docs/UPGRADING.md`](https://github.com/Joeythekidd/Nyxus-Suxyn/blob/main/docs/UPGRADING.md#1-switch-the-channel-on).
   The channel is at `CHANNEL-ADDRESS`.
2. **Update:** type `nyxus-update` in a terminal, and again until it ends with "up to date".
3. **Use the updated desktop:** the same page has the one command, then restart the computer.
4. **Change your passwords.** Version 1.0 left the password files readable for every program on the computer. The update closes
   them, but a password that could be read should be changed.

Copy your important files to another disk before you start. If you would rather install again, the image below does that.

## What is new

The short list. The whole one is in
[`docs/V2-HIGHLIGHTS.md`](https://github.com/Joeythekidd/Nyxus-Suxyn/blob/main/docs/V2-HIGHLIGHTS.md), and
[`CHANGELOG.md`](https://github.com/Joeythekidd/Nyxus-Suxyn/blob/main/CHANGELOG.md) has the longer list.

- **Updates of Nyxus itself.** Settings > Updates now brings new versions of the desktop, the apps, the wallpapers and the look.
  Each package is signed. Nothing installs by itself. On a system installed from the image, a restore point is made first.
- **One look, everywhere.** Black glass in five layers, with a little wine in it and a thin pale rim. Pure white icons in the bar,
  Start, the apps, the folders and Settings; the logos of other makers keep their own colours. A dark wine marks the small
  things, and bars that show how full something is fade from dark wine into copper. A warning is amber, real trouble is red.
- **Calendar has a new layout,** with the month as the centre and a rail at the right. **Settings** has the same four window
  buttons as every app.
- **A centerpiece on every page that has something to show.** Twelve of the apps, and Condition, and more than twenty pages of Settings open with one
  drawing that says how things stand: the printer with a bar for each ink, the drive and how full it is, the day around the world.
- **Made for 4K:** twelve new wallpapers, a new clock screensaver, and a star sky with round stars and the odd shooting star.
- **Windows:** Snap Assist and Snap Groups, Quick Look on the desktop and in Start, touchpad gestures you can switch on.
- **Security:** fingerprint and PIN for the lock screen, a Security Center with twelve checks, a travel mode you can read first
  and undo, and screen capture that asks you.
- **Your things are kept:** backups that really run daily, a restore that goes into a new folder, apps that do not lose their
  lists when a file is damaged, and settings that stay when the desktop is installed again.
- **Notices that are true:** a printer that needs something, a low battery, the internet going away and coming back, a backup
  that did not run, a pulled drive, a full disk. Each is said once and taken back when it is no longer so.

## What does not work yet

- It is early software. It was tried in a virtual machine and on its author's own laptops, and nowhere else.
- Secure Boot must be off while you install. You can switch it on afterwards with keys of your own.
- The 4K work was checked in rendered pictures, not yet on a real 4K screen. Fingerprint unlock was not tried with a real reader.
- NVIDIA cards older than the GTX 16 and RTX 20 series run on the open driver. Right-to-left languages are not supported.
- The interface is English.

## Get it

- **The image:** `IMAGE-NAME` (IMAGE-SIZE), with `IMAGE-NAME.sha256` and `IMAGE-NAME.sig` beside it.
- **SHA-256:** `IMAGE-SHA256`
- **Check it before you use it.** The signature proves it is the image that was built. The public key is
  [`packaging/keys/nyxus-signing.asc`](https://github.com/Joeythekidd/Nyxus-Suxyn/blob/main/packaging/keys/nyxus-signing.asc):

  ```bash
  sha256sum -c IMAGE-NAME.sha256
  gpg --import nyxus-signing.asc      # once
  gpg --verify IMAGE-NAME.sig IMAGE-NAME
  ```

  The key's fingerprint is `7537EEED1D9FCC210A36B3866E39E1D8D3AE8D40`. The public key is
  [`packaging/keys/nyxus-signing.asc`](https://github.com/Joeythekidd/Nyxus-Suxyn/blob/main/packaging/keys/nyxus-signing.asc).
- **Install it:** write the image to a USB stick of 8 GB or more, switch Secure Boot off, start the PC from the stick and open
  **Install Nyxus Suxyn**. The three steps are in the
  [README](https://github.com/Joeythekidd/Nyxus-Suxyn#install-it-yourself). You need an x86-64 PC with UEFI, 4 GB of RAM and
  25 GB of disk.
- **Pictures and clips:** [NyxusSuxyn.com](https://nyxussuxyn.com/)

Made by Joseph Anthony, with the help of AI. The code is GPL-3.0-or-later. Shared as it is, without warranty: it installs an
operating system and changes how the computer starts, so back up first.
