# The pictures and clips, and what each must show

Every file in `docs/assets/`, for whoever takes it again. The names stay: the pages, the tests and the web site use them.

- **Take them with `docs/dev/take-pictures.py`**, from the tree that is being released: `python3 docs/dev/take-pictures.py
  --tree TREE --out DIR`. It starts a sealed session for each row: a demo user called Robin with a home in daily use, one morning
  (26 December 2026, 10:05), no network, an invented town with its forecast, and the invented computer of `docs/dev/demo-hardware.py`,
  which every app reports in the same way. It writes the files in the sizes below. `--list` names the rows it takes and the ones it does not.
  Nothing of a real person, account, place or computer may be in one, and no two pictures may contradict each other.
  On a busy computer it waits for an app that is still loading, and a row whose app never did what was asked is reported
  as `NOT AS ASKED` and counts as failed: look at every picture all the same.
- **Size:** a whole screen is 1920×1200 (the desktop and the lock screen 2560×1440), an app window or the middle of the screen 1600×1000, the bar 1920×92, a
  column of widgets 726 wide and as high as its last whole card, the still of a film 1920×1080. System Monitor, Hardware and the walk through
  Settings are 2400×1376, their clips 2000×1146, and a close-up has twice the pixels of its place in the window, which the front page names in
  `data-at`. A clip is a silent MP4 of at most 3 MB, a film an MP4 with sound of at most 17 MB. No metadata. A picture that shows less than its
  row says is not done.
- **Taken for 2.1** (28 December 2026): the desktop, the bar, the pages of Settings, Hardware, System Monitor, the walk through Settings, and the
  apps that carry a picture in characters in their corner. The rest was taken for 2.0 and has not changed since.
- **Where they come from:** by the script, every row below but these. The clips and stills of System Monitor, Hardware, the
  widgets and the walk through Settings, and `shot-lock.jpg`, and the clip and still of the bar with music are cut from the takes of the film, made in the same session on a 4K screen.
  `shot-login.jpg` is the shipped sign-in screen in that session, with a stand-in where the password is checked.
  `shot-curtain.jpg` is a screen of the finished image, installed in an empty virtual machine at 1920×1200.
  `clip-earth.mp4` is drawn by `docs/dev/draw-boot-clip.py` from the boot theme's own files. `craft-black-glass.jpg` and
  `craft-star-zoom.png` are older; what they show has not changed since. `clip-real-idle.mp4` and its still `clip-real-idle.jpg`
  are recorded directly on a real bare-metal laptop (12th Gen Intel Core i7-12700H, 8 GB RAM), unedited, with no sound. So are
  `clip-msi-benchmark.mp4` and its still, on the day 2.1 came out.
- **Killed on the same laptop**: `docs/built/clip-msi-crash.mp4` and its still, 28 December 2026, 10:07 PM, a recording of the
  laptop's own screen (wf-recorder). `kill -9` ends the desktop shell while a job counts in a terminal; it is back after 5.8 seconds.
  No cuts, nothing sped up. The picture moves closer for some seconds, which keeps the town in the clock widget out of it. Two
  other tries that evening took 5.9 seconds, and 7.7 when it was killed again after about a minute.
- **While System Monitor is filmed the computer really works**: its load is that of the session itself. The processor's time spent on
  anything outside the session is not shown to it as the demo user's.
- **When a page's words describe a picture** (the `alt` text and the line under it), change them together with the picture.
- `tools/check-public-pages.py --pictures` says which ones are older than what they show. It reads the last column: when one of
  those files changed after the picture was committed, the picture is old. `--release` fails while one is.

Two pages use them: `docs/index.html`, the front page, which shows, and `docs/details/index.html`, Every detail, which explains. A section
below is one of Every detail; "front" means the front page as well, or only.

## The desktop

| File | Must show | Section | What it depends on |
|---|---|---|---|
| `shot-first-desktop.jpg` | The desktop right after the first sign-in: the live sky and the bar with its icons, no window, no widget. The still for `clip-sky.mp4`. | The look | `quickshell/Headliner.qml` `quickshell/shaders/headliner.frag` `quickshell/Bar.qml` |
| `shot-desktop.jpg` | The whole screen of a 4K computer, 2560×1440: the sky, the widgets in the column (Classic), the bar awake with its white icons. | front, the README | `quickshell/Headliner.qml` `quickshell/shaders/headliner.frag` `quickshell/Bar.qml` `quickshell/BarSpectrum.qml` `quickshell/Widgets.qml` `quickshell/WidgetColumn.qml` |
| `shot-boot.jpg` | The first frame of the boot theme. Byte for byte `grub-splash.jpg`: copy it, do not photograph it. | Power on, front | `boot/plymouth/nyxus-earth/grub-splash.jpg` |
| `shot-login.jpg` | The sign-in screen: the NYXUS mark, the black-glass card with the demo user, the planet below. | Power on, front | `quickshell/greeter/Greeter.qml` `quickshell/greeter/GreeterChrome.qml` `quickshell/greeter/greetbleed` |
| `shot-lock.jpg` | The lock screen: the Earth with the Americas in morning light, the time, the card with the weather of the next hours, the card with the password field. | Power on, front | `quickshell/Lock.qml` `quickshell/LockEarth.qml` `quickshell/LockWeather.qml` |
| `shot-science-glass.jpg` | Quick settings from close by: the tiles of black glass, cut from a picture of the side panel. | front | `quickshell/shaders/mbglass.frag` `quickshell/MbPool.qml` `quickshell/FlyCard.qml` |
| `shot-science-stars.jpg` | A piece of the sky, three times enlarged, drawn by the shader alone with the desktop's own values. | front | `quickshell/shaders/headliner.frag` `quickshell/Headliner.qml` |
| `shot-science-earth.jpg` | The Earth, cut from `shot-lock.jpg`. | front | `quickshell/LockEarth.qml` `quickshell/shaders/lockearth.frag` |
| `shot-science-moon.jpg` | The Moon, a little less than half lit, drawn large by the lock screen's shader alone. | front | `quickshell/LockMoon.qml` `quickshell/shaders/lockmoon.frag` |
| `shot-science-media.jpg` | Now Playing from close by, cut from `shot-media-now.jpg`. | front | `quickshell/MediaNow.qml` `quickshell/MediaDisc.qml` |
| `shot-curtain.jpg` | The sign-in curtain: the planet alone under the stars. | Power on | `quickshell/LoginCurtain.qml` |
| `shot-welcome.jpg` | Welcome, step 1 of 8, "Before anything else". | Power on | `quickshell/Welcome.qml` |
| `shot-welcome-wallpaper.jpg` | Welcome, step 5, "Pick a wallpaper", with eight wallpapers in the grid, 4K ones among them. | Power on | `quickshell/Welcome.qml` `quickshell/wallpaper-set.list` |
| `shot-welcome-privacy.jpg` | Welcome, step 6, "Your privacy", with its three switches as a new account has them. | Privacy | `quickshell/Welcome.qml` `quickshell/PrivacyChoice.qml` |
| `shot-tour.jpg` | The tour, stop 1 of 7: the desktop dimmed, Start lit, the small card. | Power on | `quickshell/Tour.qml` `quickshell/Bar.qml` |
| `shot-settings-appearance.jpg` | Settings > Appearance, the top of the page, with the card "Black from the glass" and the switch White app icons. | The look, Settings | `quickshell/SetPageAppearance.qml` `quickshell/SetCard.qml` `quickshell/Settings.qml` |
| `shot-settings-wallpaper.jpg` | Settings > Wallpaper: the live sky in use, named Starlight, the strip of pictures, the count of pictures. | The look, Settings | `quickshell/SetPageWallpaper.qml` `quickshell/wallpaper-set.list` `quickshell/Settings.qml` |
| `shot-widgets-classic.jpg` | The column in the style Classic, close up: Clock and Sticky note, each a card with the wine line round it. The picture ends where a card ends. The still for `clip-widgets-classic.mp4`. | Widgets, front | `quickshell/WidgetColumn.qml` `quickshell/WidgetInst.qml` `quickshell/WidgetPhotos.qml` |
| `shot-widgets-open.jpg` | The same column in the style Open, on the wallpaper without cards: Clock, Weather, Sticky note, Photos with one of the demo pictures. The still for `clip-widgets-open.mp4`. | Widgets, front | `quickshell/WidgetColumn.qml` `quickshell/WidgetOpen.qml` `quickshell/WidgetPhotos.qml` |
| `shot-widgets-board.jpg` | The same column in the style Board, on one grid. The still for `clip-widgets-board.mp4`. | Widgets, front | `quickshell/WidgetColumn.qml` `quickshell/WidgetBoard.qml` `quickshell/WidgetPhotos.qml` |
| `shot-settings-widgets.jpg` | Settings > Desktop widgets: the two switches and the three styles, Classic in use. | Widgets, Settings | `quickshell/SetPageWidgets.qml` `quickshell/SetCard.qml` `quickshell/Settings.qml` |
| `shot-settings-privacy.jpg` | Settings > Privacy, headed "Nobody is watching or listening", camera and microphone idle. | Privacy, Settings | `quickshell/SetPagePrivacy.qml` `quickshell/SetCard.qml` `quickshell/Settings.qml` |
| `shot-bar.jpg` | The bar at full width with the pointer on it and music playing, the icons white and the dock's own apps as bare signs without tiles. | Bar | `quickshell/Bar.qml` `quickshell/BarSpectrum.qml` `quickshell/BarSeam.qml` |
| `shot-bar-music.jpg` | The bar with music and no pointer near it: the icons, the name of the song and the spectrum behind them. The still for `clip-bar-music.mp4`, and its first picture. | Bar, front | `quickshell/Bar.qml` `quickshell/BarSpectrum.qml` |
| `shot-bar-swirl.jpg` | The bar with no music and the pointer on it, the living paint behind the apps: black smoke with a soft dark wine body and a dimmer plum round it, matte, no bright thread. The still for `clip-bar-swirl.mp4` and `clip-bar-pointer.mp4`. | Bar, front | `quickshell/Bar.qml` `quickshell/Swirl.qml` `quickshell/shaders/swirl_*.frag` |
| `shot-start.jpg` | Start, open over the desktop, with the pinned apps as white icons (other makers' logos in their own colours), the quick folders and the search box. | Apps, front | `quickshell/Launcher.qml` `quickshell/StartCard.qml` |
| `shot-weather.jpg` | Weather on an invented place, Harbor Town: the sky of the hour, the figures round it and the hours to come, each card with the wine line. | Apps, front | `quickshell/Weather.qml` `quickshell/BoardFrame.qml` |
| `shot-system-monitor.jpg` | System Monitor with its graphs filled, 2400×1376, on the demo computer: its parts, sizes, temperatures, battery and running time. The load is the session's own. | Apps, front | `quickshell/Sysmon.qml` `quickshell/BoardFrame.qml` `docs/dev/demo-hardware.py` |
| `shot-monitor-load.jpg` | System Monitor from close by: the processor's load and its curve. The still for `clip-monitor-load.mp4`. | front | `quickshell/Sysmon.qml` `quickshell/BoardFrame.qml` |
| `shot-monitor-rest.jpg` | From close by: memory, graphics, storage and network. The still for `clip-monitor-rest.mp4`. | front | `quickshell/Sysmon.qml` `quickshell/BoardFrame.qml` |
| `shot-monitor-heat.jpg` | From close by: heat and limits. The still for `clip-monitor-heat.mp4`. | front | `quickshell/Sysmon.qml` `quickshell/BoardFrame.qml` |
| `shot-hardware.jpg` | Hardware, its Overview, 2400×1376, on the invented computer of `docs/dev/demo-hardware.py`, with its lines filled. No real part, name or number. | New in 2.0, Apps, front | `quickshell/Hardware.qml` `docs/dev/demo-hardware.py` |
| `shot-hardware-cpu.jpg` | Hardware, its page of the processor, whole, with every line filled. The front page goes close to it. | front | `quickshell/Hardware.qml` `docs/dev/demo-hardware.py` |
| `shot-hardware-cores.jpg` | That page from close by: the load, its curve, and a line for each of sixteen threads. The still for `clip-hardware-cores.mp4`. | front | `quickshell/Hardware.qml` `docs/dev/demo-hardware.py` |
| `shot-hardware-power-page.jpg` | Hardware, its page of the battery, whole. | front | `quickshell/Hardware.qml` `docs/dev/demo-hardware.py` |
| `shot-hardware-power.jpg` | That page from close by: the charge, the watts and the battery's health. The still for `clip-hardware-power.mp4`. | front | `quickshell/Hardware.qml` `docs/dev/demo-hardware.py` |
| `shot-store.jpg` | The Store, its first page, on a computer that is up to date: OBS Studio featured, the count of apps, the collections. | Apps, front | `quickshell/Store.qml` |
| `shot-mail.jpg` | Mail before an account is set up. | Apps | `quickshell/Mail.qml` |
| `shot-files.jpg` | Files on the Pictures folder: two folders and twelve pictures, with the centerpiece at the top (what the folder holds, how full the drive is). | Apps, front | `quickshell/Files.qml` `quickshell/BoardFrame.qml` |
| `shot-notes.jpg` | Notes in split view, open on an invented note, Island weekend, with the list of eight notes. | Apps, front | `quickshell/Notes.qml` |
| `shot-help.jpg` | Help, its home page, with the apps of the book as white icons. | Apps | `quickshell/Help.qml` |
| `shot-clock.jpg` | Clock, the World clock page, with five cities. | Apps, front | `quickshell/ClockApp.qml` `quickshell/BoardFrame.qml` |
| `shot-calculator.jpg` | Calculator at its own size, 400×720, with the sky round it: the Standard keypad with a sum worked out. | Apps | `quickshell/Calculator.qml` |
| `shot-flyout.jpg` | The side panel (the Control Center), open at the upper right, with music playing, a volume and a network that has been measured. | Apps | `quickshell/SidePanel.qml` `quickshell/FlyCard.qml` |
| `shot-media.jpg` | Media, its home page, 2400×1500, while a song plays: 18 invented songs in six albums, with their covers. | Apps, the README | `quickshell/Media.qml` `quickshell/MediaHome.qml` |
| `shot-media-now.jpg` | Media, its page Now Playing in the look Vinyl, 2400×1500, while a song plays: the cover with the record halfway out, the spectrum, what comes next. | front, the story | `quickshell/Media.qml` `quickshell/MediaNow.qml` |
| `shot-photos.jpg` | Photos with one picture open. | Apps, front | `quickshell/Viewer.qml` |
| `shot-photo-editor.jpg` | Photos editing a picture: the crop frame and the seven tools, with Crop open. | Apps, front | `quickshell/Viewer.qml` `quickshell/ViewerEdit.qml` |
| `shot-calendar.jpg` | Calendar on December 2026: the month grid in the centre, and at the right the rail with the day, its four invented events and the upcoming holidays. | Apps, front | `quickshell/CalendarApp.qml` `quickshell/BoardFrame.qml` |
| `shot-editor.jpg` | Text Editor with a short Python file open. | Apps | `quickshell/Editor.qml` |
| `shot-reader.jpg` | Reader with the user guide of a new account open. | Apps | `quickshell/Reader.qml` `quickshell/firstrun-user-guide.pdf` |
| `shot-archive.jpg` | Archive with a small ZIP file open. | Apps | `quickshell/Archive.qml` |
| `shot-settings-printers.jpg` | Settings > Printers & scanners: the printer drawn with a bar for each of its four inks, and one scanner. | New in 2.0 | `quickshell/SetPagePrinters.qml` `quickshell/SetCard.qml` `quickshell/Settings.qml` |
| `shot-settings-storage.jpg` | Settings > Storage: the drive and how full it is. | Settings | `quickshell/SetPageStorage.qml` `quickshell/SetCard.qml` `quickshell/Settings.qml` |
| `shot-settings-usb.jpg` | Settings > USB & removable devices: three devices on the line, one stick with two parts. | Settings | `quickshell/SetPageUsb.qml` `quickshell/SetCard.qml` `quickshell/Settings.qml` |
| `shot-settings-notifications.jpg` | Settings > Notifications, headed "Nothing is waiting". | Settings | `quickshell/SetPageNotifications.qml` `quickshell/SetCard.qml` `quickshell/Settings.qml` |
| `shot-settings-walk.jpg` | The first of the four pages in `clip-settings-walk.mp4`, 2400×1376: its still. | Settings, front | `quickshell/Settings.qml` `quickshell/SetPageStorage.qml` `quickshell/AppCornerArt.qml` |

## The clips

| File | Must show | Section | What it depends on |
|---|---|---|---|
| `clip-earth.mp4` | The boot theme's loop of ninety frames, twice, drawn by the theme's own script. | Power on, front | `boot/plymouth/nyxus-earth` `boot/render-earth-v6.py` |
| `clip-sky.mp4` | Six seconds of a 960×600 piece of the live sky at its real size, with nothing in front of it. | The look | `quickshell/Headliner.qml` `quickshell/shaders/headliner.frag` |
| `clip-settings-walk.mp4` | Eleven seconds: four pages of Settings (Storage, Weather, Display, Terminal), each once it has loaded, with its picture in characters at the upper right and the constellation at the lower left, one fading into the next and the last into the first. | Settings, front | `quickshell/Settings.qml` `quickshell/SetPageStorage.qml` `quickshell/AppCornerArt.qml` `quickshell/appkit/CornerArtPlaces.js` |
| `clip-system-monitor.mp4` | Fourteen seconds of System Monitor, whole, its curves moving. It ends as it begins, like every clip below. | front | `quickshell/Sysmon.qml` `quickshell/BoardFrame.qml` |
| `clip-monitor-load.mp4` | The same moments from close by: the processor. | front | `quickshell/Sysmon.qml` `quickshell/BoardFrame.qml` |
| `clip-monitor-rest.mp4` | The same moments from close by: memory, graphics, storage, network. | front | `quickshell/Sysmon.qml` `quickshell/BoardFrame.qml` |
| `clip-monitor-heat.mp4` | The same moments from close by: heat and limits. | front | `quickshell/Sysmon.qml` `quickshell/BoardFrame.qml` |
| `clip-hardware.mp4` | Fourteen seconds of Hardware's Overview, whole. | front | `quickshell/Hardware.qml` `docs/dev/demo-hardware.py` |
| `clip-hardware-cores.mp4` | Fourteen seconds of the processor's page from close by. | front | `quickshell/Hardware.qml` `docs/dev/demo-hardware.py` |
| `clip-hardware-power.mp4` | Fourteen seconds of the battery's page from close by. | front | `quickshell/Hardware.qml` `docs/dev/demo-hardware.py` |
| `clip-widgets-classic.mp4` | Eight seconds of the whole column in the style Classic, longer than its still, at twelve pictures a second: the seconds hand and the figures move. | front | `quickshell/WidgetColumn.qml` `quickshell/WidgetInst.qml` |
| `clip-widgets-open.mp4` | Eight seconds of the whole column in the style Open, longer than its still, at twelve pictures a second: the seconds hand and the figures move. | front | `quickshell/WidgetColumn.qml` `quickshell/WidgetOpen.qml` |
| `clip-widgets-board.mp4` | Eight seconds of the whole column in the style Board, longer than its still, at twelve pictures a second: the seconds hand and the figures move. | front | `quickshell/WidgetColumn.qml` `quickshell/WidgetBoard.qml` |
| `clip-start-search.mp4` | Thirteen seconds: three words typed into Start's search, the list following each letter. | Apps, front | `quickshell/Launcher.qml` `quickshell/StartCard.qml` |
| `clip-photo-editor.mp4` | Nine seconds: Photos editing a picture, five sliders moving one after another. | Apps, front | `quickshell/Viewer.qml` `quickshell/ViewerEdit.qml` |
| `clip-bar-pointer.mp4` | Nine seconds, no music: the bar at rest with its icons, then the pointer comes down and glides along it. | Bar | `quickshell/Bar.qml` |
| `clip-bar-music.mp4` | Nine seconds of the bar with no pointer near it, while music plays. | Bar, front | `quickshell/Bar.qml` `quickshell/BarSpectrum.qml` |
| `clip-bar-swirl.mp4` | Eight seconds, no music: the pointer glides along the bar and back, and the paint trails after it. | Bar, front | `quickshell/Bar.qml` `quickshell/Swirl.qml` `quickshell/shaders/swirl_*.frag` |
| `clip-real-idle.mp4` | Twenty-three seconds, unedited, no sound, on a real bare-metal laptop (12th Gen Intel Core i7-12700H, 8 GB RAM): live desktop with five-layer glass, Navier-Stokes bar swirls and System Monitor holding 4–5% CPU (avg 4%) and 3.7 GiB memory (0 swap) while recording at 1080p. | On real hardware (front) | `quickshell/Sysmon.qml` `quickshell/Bar.qml` `quickshell/Swirl.qml` |
| `clip-real-idle.jpg` | A still of `clip-real-idle.mp4`, 1920×1080. | On real hardware (front) | `docs/assets/clip-real-idle.mp4` |
| `clip-msi-benchmark.mp4` | Twenty seconds, no sound, of the benchmark on the same real laptop (28 December 2026): System Monitor on the left, and in front of it a terminal that prints the start, the load at rest and while recording, the encrypted disk and Hyprland's answer. | Bare-Metal Benchmarks (front), How it's built | `quickshell/Sysmon.qml` `quickshell/Bar.qml` `quickshell/Swirl.qml` |
| `clip-msi-benchmark.jpg` | A still of `clip-msi-benchmark.mp4`, 1920×1080, with every result on it. | Bare-Metal Benchmarks (front), How it's built | `docs/assets/clip-msi-benchmark.mp4` |

## The films (their stills also in `README.md`)

Three finished films, each beside a still. The page loads a film only when somebody presses play. They were cut from sessions
like the ones above, to a soundtrack made for them by a script; the scripts are not in this repository. Look at every
scene for a name, a place or a figure of a real person or computer before one is replaced.

The two small films show programs of another repository, Nyxus Control Hub, so nothing in this one can tell that they have
grown old, and the last column names only the films themselves. Look at them again when the board or Pocket changes there.

| File | Must show | Section | What it depends on |
|---|---|---|---|
| `film-nyxus-2.mp4` | Version 2.0 and what v2.1 adds, in 4:12: start-up, sign-in, the desktop, the smoke in the bar, the three styles of the widgets, Start, six wallpapers drawn in characters, the terminal, Files and five more apps, Settings, Media and its equalizer, System Monitor, Hardware, Photos, cards of text, the security scenes (the installer, the locked disk, Shield and a harmless test file, the firewall, the security score: the released 2.1.0 image in a virtual machine, waiting left out), a benchmark recorded on a real MSI laptop (Intel Core i7-12700H, 8 GB RAM; about two and a half seconds of waiting left out, a bar with the results laid over the foot), a card with the three laptops, the Earth as a time-lapse, the lock screen. | The film | `quickshell/WidgetColumn.qml` `quickshell/shaders/swirl_*.frag` `boot/plymouth/nyxus-earth/grub-splash.jpg` |
| `film-nyxus-2.jpg` | A still of it, 1920×1080. | The film, the README | `docs/assets/film-nyxus-2.mp4` |
| `film-control-hub.mp4` | Nyxus Control Hub on an invented project, 58 seconds. | The board | `docs/assets/film-control-hub.mp4` |
| `film-control-hub.jpg` | A still of it, 1920×1080. | The board, the README | `docs/assets/film-control-hub.mp4` |
| `film-app-photos.mp4` | The Photos app being used, 40 seconds, 1080p at 60 frames, with a piano piece of our own. | The front page | the Photos app in a demo session; the picture is `hypr/walls/nyxus-ringed-eclipse-4k.png` |
| `film-app-photos.jpg` | A still of it, 1920×1080. | The front page | `docs/assets/film-app-photos.mp4` |
| `film-app-media.mp4` | The Media app being used, 45 seconds, 1080p at 60 frames, with the sound of the player itself, recorded in the same session. | The front page | the Media app (`quickshell/Media.qml`) in a demo session; the bands and covers are invented, the beat is our own |
| `film-app-media.jpg` | A still of it, 1920×1080. | The front page | `docs/assets/film-app-media.mp4` |
| `film-photo-edit.mp4` | One picture edited in the Photos app from start to finish, 69 seconds, 1080p at 60 frames, with music. | The front page | the Photos app (`quickshell/Viewer.qml` `quickshell/ViewerEdit.qml`) in a demo session; the picture is Tatra Nocturne, a wallpaper that comes with the system |
| `film-photo-edit.jpg` | Before and after in one picture, 1920×1080: the left half of the film at 0:00.5 and the right half at 0:02.5. | The front page, the README | `docs/assets/film-photo-edit.mp4` |
| `film-pocket.mp4` | Nyxus Pocket on a phone, on the same kind of invented project, 48 seconds. | The phone | `docs/assets/film-pocket.mp4` |
| `film-pocket.jpg` | A still of it, 1920×1080. | The phone, the README | `docs/assets/film-pocket.mp4` |

## The moving desktop and the Earth of the front page, in `docs/live/`

`docs/live.js` draws the opening of the front page and its Earth in the reader's browser. The shader code in it is the system's own, translated line for
line from `quickshell/shaders/` (`tests/test_show_page.py` compares the two). These are the pieces it lays over and under that. Without
the script, or with less motion asked for, the front page shows the stills instead.

| File | Must show | Page | What it depends on |
|---|---|---|---|
| `live/horizon.webp` | The lower edge of the boot theme's first frame, on black: what the front page opens with. | front | `boot/plymouth/nyxus-earth/grub-splash.jpg` |
| `live/horizon.mp4` | The same edge in motion, the boot theme's loop. | front | `boot/plymouth/nyxus-earth` |
| `live/bar-glass.webp` | The bar's glass without what lies on it. | front | `quickshell/Bar.qml` |
| `live/bar-left.webp` | The bar's Start button and icons at the left. | front | `quickshell/Bar.qml` |
| `live/bar-right.webp` | The bar's signs at the right. | front | `quickshell/Bar.qml` |
| `live/clock-classic.webp` | The Clock widget's card in the style Classic, without its hands and words, which the page writes. | front | `quickshell/WidgetInst.qml` |
| `live/clock-board.webp` | The same in the style Board. | front | `quickshell/WidgetBoard.qml` |
| `live/sticky-open.webp` | The Sticky note widget in the style Open. | front | `quickshell/WidgetOpen.qml` |
| `live/sticky-board.webp` | The same in the style Board. | front | `quickshell/WidgetBoard.qml` |
| `live/photos-classic.webp` | The Photos widget in the style Classic. | front | `quickshell/WidgetPhotos.qml` |
| `live/photos-open.webp` | The same in the style Open. | front | `quickshell/WidgetPhotos.qml` |
| `live/photos-board.webp` | The same in the style Board. | front | `quickshell/WidgetPhotos.qml` |
| `live/earth.webp` | The Earth of the lock screen as a still, for browsers that do not draw it. | front | `quickshell/shaders/lockearth.frag` |
| `live/earth-day.webp` | NASA Blue Marble, made smaller. | front | `quickshell/textures/earth-day.jpg` |
| `live/earth-night.webp` | NASA Black Marble, made smaller. | front | `quickshell/textures/earth-night.jpg` |
| `live/earth-cloud.webp` | One day's clouds, from the composite the lock screen uses (`quickshell/textures/NOTICE-earth.txt`), softened. | front | `quickshell/textures/NOTICE-earth.txt` |

## The craft pages, in `docs/craft/`

The glass and the stars are the shaders' own output, the wallpapers are the files made smaller.

| File | Must show | Page | What it depends on |
|---|---|---|---|
| `craft-black-glass.jpg` | The glass shader, turned up: a raised body on the left, a recess on the right. | Glass and swirls | `quickshell/shaders/mbglass.frag` |
| `craft-star-zoom.png` | Two pieces of the starfield eight times life size: at 1080p and at 4K. | Living sky and 4K | `quickshell/shaders/starlight*.frag` |
| `craft-wall-signature.jpg` | The wallpaper Signature, 960×600. | Living sky and 4K | `hypr/walls/nyxus-signature-4k.png` |
| `craft-wall-twin-moons.jpg` | The wallpaper Twin Moons, 960×600. | Living sky and 4K | `hypr/walls/nyxus-twin-moons-4k.png` |
| `craft-wall-velvet-nebula.jpg` | The wallpaper Velvet Nebula, 960×600. | Living sky and 4K | `hypr/walls/nyxus-velvet-nebula-4k.png` |
| `craft-wall-horizon-crescent.jpg` | The wallpaper Horizon Crescent, 960×600. | Living sky and 4K | `hypr/walls/nyxus-horizon-crescent-4k.png` |
| `craft-wall-pillars.jpg` | The wallpaper Pillars, 960×600. | Living sky and 4K | `hypr/walls/nyxus-pillars-4k.png` |
| `craft-wall-black-hole.jpg` | The wallpaper Black Hole, 960×600. | Living sky and 4K | `hypr/walls/nyxus-black-hole-4k.png` |
| `craft-wall-spiral-galaxy.jpg` | The wallpaper Spiral Galaxy, 960×600. | Living sky and 4K | `hypr/walls/nyxus-spiral-galaxy-4k.png` |
| `craft-wall-supernova-veil.jpg` | The wallpaper Supernova Veil, 960×600. | Living sky and 4K | `hypr/walls/nyxus-supernova-veil-4k.png` |
| `craft-wall-cosmos-v2.jpg` | The wallpaper Cosmos, 960×600. | Living sky and 4K | `hypr/walls/nyxus-cosmos-v2-4k.png` |
| `craft-wall-banded-giant.jpg` | The wallpaper Banded Giant, 960×600. | Living sky and 4K | `hypr/walls/nyxus-banded-giant-4k.png` |
| `craft-wall-glass-bridge.jpg` | The wallpaper Glass Bridge, 960×600. | Living sky and 4K | `hypr/walls/nyxus-glass-bridge-4k.png` |
| `craft-wall-ringed-eclipse.jpg` | The wallpaper Ringed Eclipse, 960×600. | Living sky and 4K | `hypr/walls/nyxus-ringed-eclipse-4k.png` |

## Two files that are not screenshots

| File | Must show | Where | What it depends on |
|---|---|---|---|
| `social-cover.png` | The share picture, 1280×640: the desktop on a screen twice as wide as it is high, with the name and "Version 2.1" over it. The page names it as `og:image`; it is also the picture to set as the repository's social preview. | the head of both pages | `docs/assets/shot-desktop.jpg` |
| `../readme/moving-settings.webp` | The README's moving picture, in `docs/readme/`: `clip-settings-walk.mp4` as an animated WebP, 1000 px wide, under 5 MB. | the README | `docs/assets/clip-settings-walk.mp4` |
