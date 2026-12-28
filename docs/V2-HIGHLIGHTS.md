# Nyxus Suxyn v2.0: what is new

What is new or better since version 1.0, in short. Where 1.0 already had a feature, only the change is listed.

**You have version 1.0?** It does not get this by itself, because its Nyxus updates were switched off.
[`UPGRADING.md`](UPGRADING.md) has the steps from 1.0 to 2.0. To install it new, start with [`ISO.md`](ISO.md).

[One look, and a picture on every page](#one-look-and-a-picture-on-every-page) · [Made for 4K](#made-for-4k) · [Windows, search and gestures](#windows-search-and-gestures) · [Game Mode](#game-mode) ·
[Unlock and security](#unlock-and-security) · [Your files, updates and power](#your-files-updates-and-power) ·
[New tools](#new-tools) · [Apps](#apps) · [Known gaps](#known-gaps)

## One look, and a picture on every page

- **Black layered glass.** Every window and card is cut from the same black glass, in five layers, with a little wine in it and a
  thin pale rim.
- **Pure white icons.** Apps, folders, files, devices and the rooms of Settings are drawn by one hand, in pure white. A device has
  its own picture (a laptop, a printer, a memory stick, headphones), and a state has its own sign (Wi-Fi on or off, sound,
  battery). On an icon, colour is kept for what is happening now: green on a battery that is charging, amber for a warning or a
  low battery, rose for what is off or wrong, and blue and the sun's amber for the weather. The logos of other makers keep their own colours, except Chromium's and Chrome's, which are white.
- **Bare white signs in the dock.** Nyxus's own apps stand in the bar as white signs without a tile.
- **A dark wine for the small things.** Bars that show how full something is fade from dark wine into copper. A warning is amber,
  real trouble is red.
- **One outline for the keyboard.** Wherever the keyboard is, the same outline shows it.
- **Settings has the same four window buttons as every app**, and a white dot in the corner of the row you are on.
- **Widgets in three styles.** Clock, Vitals, Sticky note, Calendar, Weather, Now Playing and Photos come as cards of black glass
  (Classic), as words on the wallpaper beside a thin line (Open), or as quiet cards on one grid (Board). One click in Settings >
  Desktop widgets changes them all. A new account starts with Classic.
- **Calendar has a new layout.** The month is the centre. The day, what comes next and the coming holidays stand in a rail at the
  right.
- **A centerpiece in the apps.** Twelve of the apps, and Condition, open with one drawing at the top that shows how things stand: Files shows the
  folder and how full the drive is, Clock the day around the world. The others are Media, Calculator, Photos, Reader, Hardware,
  Store, System Monitor, Screenshot, Text Editor and Help, and Condition.
- **A centerpiece on the pages of Settings.** More than twenty pages have a drawing of their own. Printers & scanners draws the
  printer with a bar for each ink it reports, Storage the drives, USB the stick and its parts.

## Made for 4K

- **Twelve new wallpapers**, each 3840×2400: ringed planets, twin moons, a nebula, the Pillars of Creation, a black hole, a
  spiral galaxy, a supernova, a meteor shower, a banded giant, a glass bridge. They are in Settings > Wallpaper.
- **The Starlight sky** on the desktop now draws its stars as small round points on a 4K screen, and now and then a shooting star
  crosses it. With Reduce motion or the battery saver on, there are none.
- **A new screensaver:** OLED Obsidian Clock, only the time and the date on pure black. The one from version 1.0 is
  still there as Classic Headliner Sky. To choose one, open Settings and search for *screensaver*.
- **Nyxus 4K icons** are the new default set: 151 icons for apps, folders, devices, files and states, and 72 one-colour versions,
  drawn as vectors. [`ICONS-4K.md`](ICONS-4K.md) shows the set.
- **Living Paint**, the smoke that moves in the bar, is black with a soft dark wine in its body: matte, no bright thread.

## Windows, search and gestures

- **Snap Assist.** After you snap a window, Nyxus offers your other windows for the space that is left. You can switch this off.
- **Snap Groups.** Windows snapped side by side come back together, and Task View shows them as one card.
- **Quick Look** now also works on the desktop and in Start's results: press Space on a file. It shows every page of a PDF, moves
  animated pictures, and plays music and video.
- **Search in Start** usually finds a new file within seconds, forgives a typing mistake, and converts currencies with the rates
  that the Calculator last fetched.
- **Touchpad gestures** have switches in Settings > Mouse & touchpad. New are three fingers up for Task View, three down for the
  desktop, four sideways for the next workspace, and a four-finger pinch for Start. These are off until you switch them on.
- **Clipboard history:** a pause now lasts after a restart, until you turn recording on again. An entry you choose is pasted into
  the window you came from.

## Game Mode

Game Mode (Super+Alt+G) now also asks for the performance power profile. It uses a variable refresh rate only for full-screen
windows. When you switch it off, it puts back the options it changed.

## Unlock and security

- **Fingerprint and PIN** can unlock the lock screen, if you set them up in Settings > Security. Fingerprint needs a reader. They
  are an addition to your password, not a replacement.
- **Security Center.** Settings > Security gives this computer a score from 0 to 100 from twelve checks, such as the firewall,
  disk encryption and open ports, and says in plain words what to improve. A check it could not make is marked as such.
- **Travel / Lockdown Mode** is a script with five measures for a hotel or an airport. You can read it first, and undo it.
- **A guardian that watches from sign-in.** `nyxus-shieldd` tells you about a new open port, a new program that starts by itself, a
  USB device it has not seen, or a suspicious download. It reports and does not block. It starts when you sign in.
  `systemctl --user mask --now nyxus-shieldd` ends that.
- **Screen capture** now goes through Hyprland's permissions: a program that is not on its list has to be allowed by you. This is
  not a wall. The list holds the screenshot and recording tools that Nyxus uses, and other programs can start those.
- **The Store** refuses to remove the packages on its list of what the system needs, such as the kernel, the boot menu and the
  desktop itself.
- **Fewer passwords.** Brightness, keyboard light, power profile and fan need none while you are signed in at the computer.
- **Encrypted DNS** is tested before Settings says that it is on. A browser with its own DNS setting goes its own way.
- **The lock screen's weather** shows the place saved in Weather, or one you typed in its settings file. It no longer has the
  weather service work out where you are.

[`SECURITY-V2.md`](SECURITY-V2.md) and [`SHIELD-DAEMON.md`](SHIELD-DAEMON.md) explain the details and the limits.

## Your files, updates and power

- **Updates of Nyxus itself.** Settings > Updates now brings new versions of the desktop, the apps, the wallpapers and the look,
  not only those of Arch Linux. Each one is signed. Nothing installs by itself. On a system installed from the image, a restore point is made first.
- **Your settings stay.** Installing the desktop over an Arch system again keeps your screens, shortcuts, window rules, sleep times
  and terminal settings.
- **The password files are closed.** Version 1.0 left them readable for every program on an installed computer. The update repairs
  that and asks you to change your passwords.
- **Updates, backups and restores** go on when you close Settings. While packages are being changed, Nyxus asks the computer not
  to sleep or shut down.
- **A restore** goes into a new folder, `~/Restored` and the date, unless you choose the old places. There, a file that is replaced
  is kept for 30 days, and you can undo the restore.
- **Daily backups** now run once you switch them on; version 1.0 had the switch but not the timer behind it. Nyxus also remembers
  the identity of the drive you choose, so that another stick with the same name is not taken for it.
- **Rolling the system back** in Settings now keeps the current passwords, the saved Wi-Fi networks and most of the data that
  services keep in `/var/lib`.
- **Trash, Mail, Settings and Reader** take more care: emptying the Trash does not follow links out of it, Mail names the account
  before it deletes for good, a damaged settings file is kept as a copy, and Reader keeps the books you marked.
- **Locking** with Super+L, the lid or a Lock button works even when the service that watches for idle time has stopped.
- **On battery**, when nobody uses it and nothing keeps it awake, the screen goes off after 5 minutes and the computer sleeps
  after 20.
- **Alarms and timers** ring in Do Not Disturb and Quiet Hours too.
- **A new screen resolution** that you do not confirm is now taken back even if you leave the page or close Settings.
- **Networks:** when a Wi-Fi password has changed or a VPN wants one, Nyxus asks you for it.
- **Notices that are true, once.** Nyxus tells you when a printer needs something, a battery is low, the internet went away or
  came back, a backup did not run, a drive was pulled out or the disk is nearly full. Each is said once, and taken back when it
  is no longer so.
- **What you made is kept.** Media, Mail, Files, Reminders and Clock write their lists in a way that a full disk, a power cut or
  a damaged file does not empty them. Mail keeps its accounts and saved passwords when one of its files can not be read.
- **Every account** made on an installed computer gets its home folders, runs the same desktop, and gets the same updates.
- **An update that is cut off** can be started again, and it brings the whole look with it, not only the programs.

## New tools

- **Font Studio**, in Settings > Fonts & text size: the live preview now follows the sharpness settings too, and there are
  four presets for how sharply they are drawn:
  4K Retina Crisp, 32-Inch TV High-Contrast, Balanced Default and Smooth Apple-Style. [`FONT-STUDIO.md`](FONT-STUDIO.md) has tips.
- **Phone Organizer** copies photos and videos from a phone, a camera or a card into dated folders. It skips what you already
  have, only reads from the phone, and can undo an import. It has a button in Settings > Phone. The guide is [`PHONE-ORGANIZER.md`](PHONE-ORGANIZER.md).
- **Keyboard Clean Mode:** `nyxus-clean-mode` switches the built-in keyboard and the touchpad off for 60 seconds so that you can
  wipe them. It leaves the power button alone.
- **What changed?** The Condition app lists settings that changed and packages that were updated before a problem, and offers to
  take a change back where that is safe. They are hints, not proof.
- **Accessibility:** the colour filters now shift the colours you cannot tell apart into ones you can, and the screen reader
  comes back after you sign in.

## Apps

- **Weather** now fills the whole window with a moving sky that follows the forecast: a clear day, a clear night, broken clouds,
  overcast, rain, a storm, snow or fog. The eye button shows any of them. Pressure and UV have dials.
- **Mail, Notes, Calendar, Photos and Archive** have a new look, with the most important thing first.
- **Files** has a strip at the foot that shows how full the drive is, and a badge for each type of file in the folder: press one
  to choose those files. **Media** can play lists of thousands of songs, and takes its light from the album cover. A very large library or queue no
  longer holds the rest of the desktop up while it loads.
- **Store** says on its first page how many updates are waiting and how big they are. **System Monitor**, **Clock** and
  **Screenshot** have a new look too.
- **Printers:** you can choose the driver and remove a printer in Settings > Printers & scanners. The page shows the ink and
  the paper trays of a printer that reports them.
- **On the desktop**, an app's icon starts the app. In the bar, the icons are always in view.

## Known gaps

- The 4K work was checked in rendered pictures, not yet on a real 4K screen.
- Fingerprint unlock has not been tried with a real reader, and the touchpad gestures not on a real touchpad.
- Keyboard Clean Mode and the guardian are commands. They have no button yet.
- On a laptop with two graphics chips, a screen that you plug in after signing in can stay dark. Nyxus now tells you why.
- Secure Boot must be off while you install.

## From a terminal

None of these needs root:

```sh
nyxus-fonts status                                 # the fonts in use, and what suits each screen
nyxus-screensaver --preview --style obsidian-clock # show one now, save nothing
nyxus-clean-mode --dry-run                         # what would be switched off; changes nothing
nyxus-clean-mode                                   # 60 seconds to wipe the keyboard
nyxus-shield status                                # the security score
nyxus-shield lockdown --plan --out ~/lockdown.sh   # write the travel script; it runs nothing
nyxus-shieldd once                                 # one look by the guardian
nyxus-phone-organizer scan                         # what is new on the phone; copies nothing
```

The code, and the artwork released with 2.0, are `GPL-3.0-or-later` ([`LICENSE`](../LICENSE)). Artwork new since 2.0 is all rights
reserved, and `LICENSE` names it. Some shaders build on small parts by David Hoskins and Pavel Dobryakov
under the MIT licence. Other people's work in this repository is listed in [`ASSET-LICENCES.md`](ASSET-LICENCES.md), and
[`BUILDING.md`](BUILDING.md) is the place to start with the source.
