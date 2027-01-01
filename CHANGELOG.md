# Changelog

Newest first. How a release is made: [`docs/RELEASING.md`](docs/RELEASING.md).

## 2.1.1 <!-- release:date -->(2026-12-31)<!-- /release:date -->

An update for everyone on 2.1.0. It comes through the signed update channel (Settings > Updates), so there is nothing to install
again. For new installations there is a 2.1.1 image.

### Update (2027-01-01)

- **Files:** A copy or move now runs in its own session and keeps going if the shell restarts, instead of stopping after the first few items. Files finds the transfer again when it returns, shows how it ended, and Cancel still stops it cleanly. Delivered through Settings > Updates (`nyxus-shell 1201.20270101-1`).

### Faster

- Calendar opens more than twice as fast: 0.95 s instead of 2.60 s until the month is complete, and 1.97 s instead of 3.74 s on a
  busy computer (one laptop with a Ryzen 7 260, software drawing).
- Condition, Hardware, Weather and Mail open faster too, and so does Photos when the computer is busy. What nobody sees yet is
  loaded after the window.
- System Monitor reads the slow sensors of some Dell laptops less often, which costs less processor time.

### Repaired: the desktop

- An invisible layer at the top of the screen could take clicks meant for the window under it, Electron apps among them. The
  title bars and the pull-down edge now take only the clicks that are theirs.
- The smoke in the bar no longer freezes. A safety stop could switch on and never switch off again; that is fixed. As a backup, the bar
  also starts the smoke again if it ever stands still.
- Game Mode ends properly when you turn Do Not Disturb off by hand. Notes that are over leave the screen.

### Repaired: what the computer says about itself

- Network speed was far too low on connections with a name of six letters or more, such as `enp2s0` or `wlp3s0`: packets were
  counted instead of bytes.
- System Monitor shows how hard an Intel graphics chip works, not how long it was awake. This was the known fault of 2.1.0.
- With several NVIDIA cards, each reading belongs to its own card. A graphics chip that sleeps no longer shows an old temperature.

### Security and reliability

- What the Shield guardian finds stands in Settings > Security, and on the Ctrl+Alt+Del screen.
- The repair after a cut-off kernel update can use a kernel that is already downloaded. An AppArmor rule was in its way.
- In the 2.1.1 image: the protection against a power cut during a kernel update is there from the first start (until now it came
  with the first update), and the installer no longer cuts off the text in the passphrase boxes.

### New in Settings

- Settings > Power: times of their own for screen off and sleep while on battery.
- Search in Settings finds the new battery and guardian controls.

### Store

- Apps whose developer Flathub has verified carry a "Verified" badge on Home, in Updates and in Search.
- When something cannot be uninstalled because the system protects it, the Store says so, and says which package.
- Uninstall from Start also works when the Store has not been open yet.

### Apps

- Photos keeps your edits when a save does not work.
- Media reads the tags of FLAC and WAV files better.
- Mail no longer risks its list of accounts when the file cannot be read for a moment.
- Text Editor keeps special spaces and line marks as they are, does not damage a file whose encoding it cannot read, and Replace
  works on the text as it is now.
- Calculator fits into a short window. In Files, Esc closes an open sheet, and the keyboard focus can be seen.
- Notes says so when a note cannot be saved. A new USB device is announced once, not twice.
- A backup of your settings leaves out files that belong to Nyxus itself.

## 2.1.0 (2026-12-28)

What it has that 2.0.0 does not.

**Known fault:** on laptops with Intel graphics, System Monitor can show the graphics chip busier than it is. Repaired
in 2.1.1.

### Licence

- Nyxus Suxyn's own code, and the artwork released with 2.0.0, stay under `GPL-3.0-or-later`.
- First-party artwork new since 2.0.0, such as the six 4K character wallpapers, is all rights reserved
  (`LicenseRef-Nyxus-Artwork`). `LICENSE` names the files.
- The names "Nyxus" and "Nyxus Suxyn" and their logos are not licensed: a fork needs a name and a logo of its own.
  Third-party components keep their own licences.

### Security hardening

- **Encrypt system** now starts ticked by default in the installer; you can still untick it during install.
- The server installer's `--tpm2` option requires a TPM2 PIN by default (`--tpm2-with-pin=yes`), allowing PIN-free
  unlock only when Secure Boot is verified on.
- The Shield guardian (`nyxus-shieldd`) ships with its user systemd unit and preset so it starts automatically at
  sign-in.
- Nine kernel hardening sysctls (`99-nyxus-hardening.conf`) and an early-sorting key-only SSH configuration
  (`10-nyxus-keyonly.conf`, disallowing password and root sign-in) are baked into the image.

### Boot, recovery and performance

- Power-cut-safe kernel updates: automatic recovery and a GRUB boot-menu guard (packaged in `nyxus-tools`) detect a
  cut-off kernel update and fall back to a working kernel or restore point instead of leaving an unbootable system.
- Hidden GRUB boot menu with a 1-second timeout (`GRUB_TIMEOUT_STYLE=hidden`, `GRUB_TIMEOUT=1`) so normal starts go
  straight to the Nyxus splash; press or hold **Esc** to open the menu.
- Hardware-only initramfs generation: installed `mkinitcpio` presets omit the explicit `-c` override so `conf.d`
  drop-ins apply and only this computer's drivers are packed into the start-up image for faster boot.

### Look and terminal

- Cosmic ASCII scene and an optional pinned header in Terminal (`Settings > Terminal > Header`), plus cosmic corner art
  behind Nyxus app windows and twenty Settings pages.
- Six wallpapers drawn in characters, all in 4K.
- The smoke in the bar looks the same and is less work for the graphics chip.

### Sound

- New presets for the 10-band equalizer, automatic headroom and a peak limiter.

## 2.0.0 (2026-12-26)

What it has that 1.0.0 does not. The short version is [`docs/V2-HIGHLIGHTS.md`](docs/V2-HIGHLIGHTS.md). From 1.0.0 you can update:
[`docs/UPGRADING.md`](docs/UPGRADING.md).

### Updates

- Nyxus has an update channel, and it is on from the start. In 1.0.0 it was switched off, so that image has to have it
  switched on once by hand.
- The wallpapers, the look (icons, cursors, sounds, fonts) and the settings for new accounts are packages now, so an update
  brings new ones.
- `nyxus-recover` can put the desktop back from its packages.
- Installing the desktop over an existing system again keeps the settings you made yourself: screens, shortcuts, window
  rules, sleep times, terminals.

### Windows and desktop

- After you snap a window, your other windows are offered for the space left over. Windows snapped side by side stay
  together as a snap group.
- Search in Start picks up new files by itself.
- Quick Look, the preview on Space that Files had, also opens from Start and from the desktop, and plays music and video.
- A pause of the clipboard history now lasts through a restart.
- Condition > Changes lists the settings you changed, with an undo or the page where you can change it back, and what
  changed shortly before something broke.
- Settings finds scanners as well as printers.
- Touchpad gestures can be switched on and off in Settings.
- Game mode puts your own settings back when it ends. It now sets the power profile, and variable refresh only for
  full-screen windows.

### Look

- One look everywhere: black glass in five layers, with a little wine in it and a thin pale rim.
- Twelve new 4K wallpapers, and a new icon set that is now the default. Its icons are pure white. The logos of other makers
  keep their own colours; Chromium's and Chrome's are white, as the rest of the bar.
- In the dock, Nyxus's own apps are bare white signs without a tile.
- Programs made with Qt, the browser and its new-tab page, btop, the boot menu and the mouse pointer wear
  the same black, white and wine. The blue, violet and copper they had are gone.
- So do the plain menus and the simple lock screen that step in when the shell can not draw its own. That lock screen
  also reads all of its colours again; six of them had no value.
- So do the two installer pages that say which keyboard types a password. Their warning is red now, no longer orange.
- If you update from 1.0.0: the browser's new-tab page is a new extension, so sites you pinned there have to be pinned
  again.
- A dark wine marks the small things. Bars that show how full something is fade from dark wine into copper. A warning is
  amber, real trouble is red.
- A card has a thin dark wine line round it with its name set into the line: in System Monitor, Hardware, Condition,
  Weather and on every Settings page. A section with no card round it has the same line after its name, in Start, the
  quick panel, Store, Media, Clock, Mail, Calculator, Archive and Help. The picture on an empty screen stands on that line. Nothing is laid
  over the glass.
- The terminal is pitch black with white text and a white cursor. A new one opens under the name NYXUS in large letters, with
  processor, memory and uptime. `NYXUS_BANNER=0` in `~/.bashrc` switches that header off.
- One outline shows where the keyboard is, the same everywhere.
- The alien is gone: the ALIEN mark with its sounds, the lock screen scene The Ocular, and the figure on the desktop. If you
  had one of them on, you get the NYXUS mark and sounds and the lock screen that looks at the Earth from orbit.
- The widgets on the desktop come in three styles: Classic, with cards of black glass, Open, with words on the wallpaper beside a
  thin line, and Board, with quiet cards on one grid. One click in Settings > Desktop widgets changes them all. A new account
  starts with Classic.
- Photos is the seventh widget. It shows a picture a day from your Pictures folder.
- Two screensavers to choose from: the star sky of 1.0.0 and a new clock on pure black.
- The Starlight sky has shooting stars, and so does the default screensaver style.
- Living paint, the smoke in the bar, is black with a soft dark wine in its body. It is matte: no bright thread runs along it.
- System Monitor's graphs have a soft wine light under the line.
- The accent is white or a dark wine, High contrast is the same black look made stronger, and the older Classic Start menu is
  no longer offered. A setting saved for one of the older colours reads as white.
- The desktop sky, and when the screensaver starts, are set on Settings > Wallpaper.
- The bar's swirls start bolder and slower than in 1.0.0, and the music visualiser is stronger. What you chose yourself stays.
- The apps and the icons in the bar stay in view. In 1.0.0 they were hidden until the pointer reached the bar.

### Apps

- Settings > Fonts & text size has new sections: a fuller live preview, Sharpness and Pairings.
- The Phone Organizer copies photos and videos straight off a phone into dated folders. 1.0.0 could import them from a
  phone's backup.
- Settings > Security shows a security score and what was measured on this computer to get it.
- Calendar has a new layout: the month is the centre, and the day, what comes next and the coming holidays stand in a rail
  at the right.
- Settings has the same four window buttons as every app, and a white dot in the corner of the row you are on.
- New work on Mail, Notes, Calendar, Files, Media, Photos, Weather, Archive, Store, System Monitor, Clock,
  Screenshot and Settings.
- The command `nyxus-clean-mode` switches the built-in keyboard and touchpad off for a minute so you can wipe them. It
  is started in a terminal; there is no button for it yet.

### Lock screen

- Unlock with an optional PIN or a fingerprint. The password always works.

### Safety and privacy

- The password files can be read by the administrator only. On a computer installed from 1.0.0 every program could read
  them. The update repairs that and tells you at sign-in: change your passwords then. A build that gets this wrong stops.
- A program that is not on the allowed list is asked about before it copies the screen. This is one layer of
  protection, not a wall.
- A program that types through a virtual keyboard of the desktop (Wayland) is asked about first, unless it is on the
  allowed list. This does not cover a keyboard made at system level (uinput), and it is off in Safe Mode.
- Updates are not cut off when Settings closes or the computer is told to restart, and the Store refuses to remove
  what the desktop needs.
- Brightness, keyboard light, power mode and fan changes no longer ask for a password.

### Fixed

- Emptying the Trash no longer follows links out of it.
- Restoring from a restore point keeps current passwords and saved networks.
- Alarms ring through Do Not Disturb.
- Right-click works on the bare desktop when a still wallpaper is set.
- A song title, author, file name, process name or command line that looks like HTML is shown as it is written, not
  drawn as a web page, in the lists, details and buttons of Media, Reader, Notes, Archive, Photos, Files, System
  Monitor and the restore point browser.
- Changing one screen, or unplugging one, no longer leaves a hole between screens whose layout you have not saved, and
  no longer moves the first one to the far end.

## 1.0.0 (2026-12-20)

Image `nyxus-suxyn-2026.12.20-x86_64.iso`. It took the place of the first image, 2026.12.19. See
[`iso-builder/RELEASE-NOTES.md`](iso-builder/RELEASE-NOTES.md) for what it contains and how it was tested, and
[`docs/ISO.md`](docs/ISO.md) for the download, checksums and signature.
