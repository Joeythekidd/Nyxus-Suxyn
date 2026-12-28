# Nyxus 4K icon theme

`icons/nyxus-4k/` is a FreeDesktop icon theme for the whole system: apps, places, devices, status, actions and
mimetypes in one look. Its display name is **Nyxus 4K**; the name toolkits use is the folder name, `nyxus-4k`.

Every icon is a hand-written SVG. There is no bitmap in the theme, so one file is sharp at 16 px in a menu and at
any size a 4K or 8K screen asks for.

## What is in it

| Folder | Grid | Drawn | Alias names | Look |
|---|---|---|---|---|
| `scalable/apps/` | 256 | 30 | 33 | Near-black glass squircle with one thin white rim, pure white glyph |
| `scalable/places/` | 256 | 17 | 14 | White folders (back at half strength), emblem cut out in black; bin and server drawn as objects |
| `scalable/devices/` | 256 | 17 | 20 | The same squircle, pure white hardware glyph |
| `scalable/status/` | 64 | 55 | 14 | Glyph only, white; a colour only for a warning, for charging and for real weather; full level sets |
| `scalable/actions/` | 64 | 17 | 2 | Glyph only, white; amber and rose for the warning and the error sign |
| `scalable/mimetypes/` | 256 | 15 | 62 | White sheet with a folded corner at half strength, the type's mark cut out in black |
| `symbolic/status/` | 64 | 55 | 14 | One flat colour, fill only: the recolourable twin of each status icon |
| `symbolic/actions/` | 64 | 17 | 2 | The same for each action icon |

- **151 colour icons** drawn, plus **72 symbolic twins**: 223 SVG files.
- **145 alias names** (161 relative links, as the status and action aliases exist in both trees). An
  alias is a link to a drawn file in the same folder, never a copy.
- `index.theme` declares all eight folders. `Inherits=NYXUS-Dark,hicolor`: a name not drawn here is looked for in
  the tree's older full theme first.

The 18 `Icon=` names the repository's own desktop entries use (`nyxus-files`, `nyxus-sysmon-gtk`, `nyxus-control`,
`nyxus-viewer`, `nyxus-launcher`, `nyxus-help` and the rest) all resolve in `scalable/apps/`.

### Alias names

- **apps:** `accessories-calculator` → `nyxus-calculator`, `accessories-camera` → `nyxus-camera`, `accessories-text-editor` → `nyxus-editor`, `applets-screenshooter` → `nyxus-screenshot`, `chromium-browser` → `chromium`, `document-viewer` → `nyxus-reader`, `file-manager` → `nyxus-files`, `google-chrome` → `chromium`, `help-browser` → `nyxus-help`, `image-viewer` → `nyxus-viewer`, `internet-mail` → `nyxus-mail`, `internet-web-browser` → `nyxus-browser`, `mail-client` → `nyxus-mail`, `multimedia-audio-player` → `nyxus-music`, `multimedia-video-player` → `nyxus-media`, `nyxus-control` → `nyxus-control-hub`, `nyxus-sysmon-gtk` → `nyxus-sysmon`, `office-calendar` → `nyxus-calendar`, `preferences-desktop` → `nyxus-settings`, `preferences-desktop-font` → `nyxus-fonts`, `preferences-system` → `nyxus-settings`, `system-file-manager` → `nyxus-files`, `system-help` → `nyxus-help`, `system-software-install` → `nyxus-store`, `system-software-update` → `nyxus-updates`, `terminal` → `nyxus-terminal`, `text-editor` → `nyxus-editor`, `utilities-file-archiver` → `nyxus-archive`, `utilities-system-monitor` → `nyxus-sysmon`, `utilities-terminal` → `nyxus-terminal`, `web-browser` → `nyxus-browser`, `x-office-calendar` → `nyxus-calendar`
- **places:** `folder-download` → `folder-downloads`, `folder-image` → `folder-pictures`, `folder-projects` → `folder-code`, `folder-remote` → `folder-cloud`, `folder-sound` → `folder-music`, `folder-vault` → `folder-locked`, `folder-video` → `folder-videos`, `inode-directory` → `folder`, `network-workgroup` → `network-server`, `user-bookmarks` → `folder-starred`
- **devices:** `audio-card` → `audio-speakers`, `audio-headset` → `audio-headphones`, `computer-laptop` → `computer`, `display` → `video-display`, `drive-removable-media-usb` → `drive-removable-media`, `media-flash-sd-mmc` → `media-flash`, `media-removable` → `drive-removable-media`, `microphone` → `audio-input-microphone`, `smartphone` → `phone`
- **status:** `battery-caution` → `battery-level-20`, `battery-empty` → `battery-level-0`, `battery-full` → `battery-level-100`, `battery-full-charging` → `battery-charging`, `battery-good` → `battery-level-80`, `battery-low` → `battery-level-40`, `network-wireless-disconnected` → `network-wireless-offline`, `notification-disabled` → `notifications-disabled`, `preferences-system-notifications` → `notifications`
- **actions:** `edit-find` → `system-search`, `emblem-default` → `emblem-ok`
- **mimetypes:** `application-x-shellscript` → `text-x-script`, `application-zip` → `application-x-archive`, `audio-mpeg` → `audio-x-generic`, `font-ttf` → `font-x-generic`, `image-jpeg` → `image-x-generic`, `image-png` → `image-x-generic`, `package-x-generic` → `application-x-archive`, `text-plain` → `text-x-generic`, `text-x-python` → `text-x-script`, `video-mp4` → `video-x-generic`, `x-office-document` → `text-x-generic`

## Design system

**Material.** Pure white on near-black glass (T-0185, 2026-12-24; the owner picked it from six pictures: "lets go with
the pure white on the dark black glass system wide", and wrote: "Use pure white monochrome icons everywhere", colour
"strictly for live status").

- **White is `#FFFFFF`, flat.** No pearl, no silver, no lavender foot, no gradient across a glyph, no bevel, no glow,
  no sheen and no shadow under a part.
- **A second part is the same white at half strength** (`stop-opacity="0.5"`, or `opacity` on a status path): a
  folder's back, a sheet's fold, the far cloud, an unlit signal step.
- **A mark on a white body is cut out in the tile's black, `#08070A`**: the lines on a sheet, a folder's emblem, a lens.
- **No colour of its own.** No app, folder, file type or device keeps a meaning colour (the green shield and the amber
  zip are white now), and there is no plum anywhere in the theme.

| Tone | Value | Used for |
|---|---|---|
| White | `#FFFFFF` | Every glyph; idle, on and navigation states |
| Emerald | `#03F287` | Something is happening now: the level and bolt of a battery that is charging |
| Amber | `#FFBB12` | Look out: a low battery, a guard that is partly on, the warning sign; the sun and the bolt of real weather |
| Rose | `#FF5793` | Off or wrong: every slash and cross, the empty battery, the error sign |
| Sapphire | `#31A6FF` | The rain and snow of a real weather reading, nothing else |

On is not a colour: Wi-Fi, Bluetooth, a battery that is not charging, a guard that is up and a tick are white. Icon
colours are fixed in the files; they are content colour and do not follow the look.

**The tile** of an app or a device is three parts, bottom to top:

1. a soft contact shadow under the tile;
2. the body, a true squircle (one cubic curve per quarter, no straight edge), `#121014` at the top to `#040304` at
   the foot;
3. one rim, 2.5 units wide and drawn inside the edge, white at 0.5 at the top, 0.1 in the middle and 0.12 at the foot.

Until T-0185 the plate had six parts (a silver bloom, a cut face, a bevel band) and a graphite twin for devices, and
each glyph had its own shadow; until T-0183 it was plum-black.

**Two grids.** Colour art (apps, places, devices, mimetypes) is drawn on `viewBox="0 0 256 256"`. Status and
action icons are drawn on `viewBox="0 0 64 64"`, where one unit is a quarter pixel at 16 px.

**Only paths and gradients.** No filter, mask, clip path, text, CSS, script, bitmap or link appears in any file.
Renderers differ in how much of those they draw, and text depends on installed fonts. With them left out, the
same file gives the same picture through librsvg (GTK) and QtSvg (the shell): measured on 2026-12-22 over the 170
files the theme had that day, at 128 px on a dark ground, the two renders differ by at most 0.56 of 255 on average per file.

**Symbolic twins.** Every status and action icon has a `-symbolic` twin in `symbolic/`: fill-only paths in one
colour (`#FFFFFF`), with strokes already turned into outlines. GTK recolours such an icon to the text colour. Parts
with a meaning carry the class GTK knows: `success`, `warning` or `error`.

**Level sets.** Wi-Fi has five signal steps, a "nothing joined" state and an "off" state; battery has eleven
levels (0 to 100 in steps of 10), each also while charging; volume has muted and three levels. Inactive steps stay
visible, dimmed to 0.4, so the outline does not jump as the level changes and the fan still reads at 16 px (they
stood at 0.26 until 2026-12-23, which was too faint on the bar).

**Off, muted, nothing joined** (2026-12-23). A state that is "off" is the sign dimmed under a slash at full
strength, the same slash in every such icon: `bluetooth-disabled`, `network-wireless-disabled` (Wi-Fi switched
off), `audio-volume-muted`, `microphone-sensitivity-muted`, `notifications-disabled`. Wi-Fi that is on with no
network joined is `network-wireless-offline` (also named `network-wireless-disconnected`): the fan dimmed, no arc
lit, and a cross at full strength beside it, so it cannot be taken for a signal. `network-wireless-signal-none` is
a joined network with no signal: the fan alone, dimmed. Until that day "off" and "muted" carried a small cross that
did not read at 16 px, and Wi-Fi off used the `offline` picture.

**Battery while charging** (2026-12-23). `battery-level-0-charging` to `battery-level-100-charging` are the same
body and the same level bar as off the cable, the bar at full strength, and a bolt: one path with the even-odd
rule, bar first, bolt second. The bolt never stands on the bar's end. From 50 % it is in the middle of the bar and
cut out of it (dark in the bar); up to 40 % it is in the middle of the empty part, in the bar's tone, clear of the
bar. At 0 and at 100 % that is the middle of the body. So the bar's end is drawn exactly as off the cable, and a
20 % step moves it by 2.6 px at 24 px, with or without the cable. The colour file and its twin are the same
outline; the bar is emerald above 20 and amber at 20 and under, the bolt of the empty battery amber.

Two earlier drawings of the same day were dropped. The first dimmed the bar to 0.3 behind a large bolt: in one
colour on the bar that left 2.1:1 between the bar and the empty body, and 20 to 100 % looked alike. The second
kept the bolt on the body's middle at every level, cut out where the bar covered it and in ink where it did not:
at 40 % the ink bolt read as more bar, and 40 and 60 % could not be told apart at 24 px. `battery-charging` (also
`battery-full-charging`) is the plain "on the cable" sign with no level.

**Bluetooth.** The rune, as one outline: a stem, two points on the right and two arms on the left, every slope 45
degrees. Where strokes meet, the corner is a sharp point; the two free arm ends are round, like every stroke end
in the set. The stem lies between two whole units (28 and 33), so at 16 px it fills one pixel column and stays
sharp. Off is the same rune, dimmed, under a slash that lies on the rune's own falling stroke, so the picture does
not move when the state changes.

## Using it

It is the desktop's icon theme: `gtk-3.0/settings.ini`, `gtk-4.0/settings.ini`, `qt5ct` and `qt6ct` name it, and the
image installs it. To use it on another desktop, for one user:

```sh
# 1. put the theme where toolkits look (-a keeps the alias links as links)
mkdir -p ~/.local/share/icons
cp -a icons/nyxus-4k ~/.local/share/icons/
gtk-update-icon-cache -f ~/.local/share/icons/nyxus-4k   # optional: faster GTK lookups

# 2. GTK 3 and GTK 4
gsettings set org.gnome.desktop.interface icon-theme 'nyxus-4k'
#    or: gtk-icon-theme-name=nyxus-4k in ~/.config/gtk-3.0/settings.ini and ~/.config/gtk-4.0/settings.ini

# 3. Qt 5 and Qt 6 (qt5ct / qt6ct): under [Appearance] in ~/.config/qt6ct/qt6ct.conf and qt5ct.conf
#    icon_theme=nyxus-4k

# 4. Quickshell follows the Qt icon theme. To pin it for the shell alone:
#    QS_ICON_THEME=nyxus-4k   in the shell's environment
```

For every user, install to `/usr/share/icons/nyxus-4k`.

A name this theme does not draw is looked for in `NYXUS-Dark`, the tree's older full theme, then in what that
theme inherits, then in `hicolor`, where installed apps keep their own icons. On 2026-12-22 `NYXUS-Dark` drew 120
names this theme does not, `document-open`, `go-next` and `window-close` among them.

Measured that day with Qt 6.12 and GTK 3.24, the two themes alone in one folder: those names resolve through
`nyxus-4k` to the `NYXUS-Dark` file in both toolkits, and a made-up name resolves in neither. With
`Inherits=hicolor` alone, as the theme first had it, Qt found none of them, and GTK showed a small built-in
picture for some and nothing for the rest. So `NYXUS-Dark` has to be installed beside this theme.
`tools/apply-shell.sh` and the image build copy every folder under `icons/`, which keeps the two together.

## Where the shell draws it

Since 2026-12-23 the shell shows this theme in these places. One rule decides each, and it lives
in `quickshell/LookIcons.qml`.

| Place | What is drawn | How |
|---|---|---|
| Bar: app tiles and their mirrors | `scalable/apps/` and `scalable/devices/` art | `MatteTile.qml` and `TileFall.qml` ask `LookIcons.ownTile(name)` and place the file by `LookIcons.fit(url, size)`, so a tile and its mirror are the same file at the same size |
| Start: the apps | the same | the same `MatteTile.qml` |
| Bar: brightness, Wi-Fi, Bluetooth, volume, battery | the colour status icon, in the strong tones | `Vitals.qml` names the sign (`LookIcons.wifiName`, `volumeName`, `batteryName`), `LookIcons.Sign` paints it |
| Bar: the drive chip, and a tray item that names a device | the device's drawing without its dark plate | `Bar.qml`, by `LookIcons.thingName(icon name)` and `LookIcons.thing(name, lit)` |
| Control Center and its flyouts: the small glyphs | the same colour sign for a thing or a state; the one-colour twin, in the card's ink, for a button | `FlyCard.qml`'s `Glyph`, by `LookIcons.signName(house name)`, painted by `LookIcons.Sign` |
| Volume and brightness pop-up | the same colour sign | `OsdCard.qml`, painted by `LookIcons.Sign` |
| Files: grid, list and columns | `scalable/places/` and `scalable/mimetypes/` art | `LookIcons.entryArt(entry)` names the picture (by `LookIcons.own`), each view shows the file |

- **Art as the file is.** An app, device, folder or sheet picture is shown by one plain image: no plate, pool,
  shadow or effect is added, since the file carries its own. `fit` sizes an app plate (212 of 256 units, drawn 4
  units high) to the shell's own plate (460 of 512), on whole pixels: a 40 px tile shows a 44 px picture.
- **A tile takes an app or a device, nothing else.** `ownTile` answers for `scalable/apps/` and
  `scalable/devices/` only. A folder or a sheet as an app's icon stays a small picture on the shell's own plate:
  the shell gives `application-x-executable` to a pinned app with no icon and to a window with no app id, and a bare
  sheet in place of a tile would break the row. Files asks `own`, which answers for all four kinds.
- **Tile and mirror show the same picture, also when a file is missing.** If the theme file of a house app is
  not there or will not load (an older or damaged copy of the theme in the home folder), the tile draws the
  shell's own template plate for that app, and the mirror draws that same plate (`LookIcons.plateSvg`, one builder
  for both). An app whose icon name no theme draws is a letter on the tile and the same letter in the mirror.
  Every picture in the mirror is switched by opacity: the mirror is a hidden capture, and a node that turns
  `visible` later is not drawn there. That also gives a mirror to an outside app whose icon is found a moment
  after the start (the shell's default icon, say), where the mirror showed an empty plate.
- **Settings' pictures are tiles of this family** (T-0184, 2026-12-24; the owner: the large pictures in colour beside
  white small ones looked unfinished). Every room's tile, page head, device card and picture choice that shows a thing
  is drawn by `quickshell/SetHeroArt.qml` as an app icon is built:
  - the tile is `quickshell/art-plate.svg`, the tile of the theme's files part for part and nothing else, shown at
    the size and place an app's file has (`tests/test_t0184_settings_family.py` holds it to `nyxus-settings.svg`);
  - the glyph is painted on it from `quickshell/SetHeroArt.js` (`glyph(kind, state, …)`: a list of paths, on the
    256 grid, centred on 128,124 inside 56..204): solid shapes and 10-unit outlines in white `#FFFFFF`, second parts
    in the same white at half strength, cuts in the tile's black `#08070A`; flat, with no shadow under a part;
  - there is no accent colour in any of them (T-0185; the owner asked for "removing the orange accent on Startup apps
    and the blue accent on Browser"). Until then the net was sapphire, "all good" emerald, "look out" amber and sound
    rose;
  - the live state is drawn into the glyph, so the shape says it: a level fills, "not connected" is the glyph at
    reduced strength, "off" is the glyph dimmed under a slash, a count is a small disc at the top right;
  - an app of the system (`nyxus-…`) is its own file there and gets no second tile;
  - the Magma look keeps the house line drawings it had, on no tile.
  Nothing is animated and nothing is loaded late: the tile is a file of the shell, the glyph is painted once per state.
- **Small signs come from one source** (2026-12-23, the owner: "anywhere those little icons are they will be the same
  throughout my system"; white since T-0185). A sign that stands for a thing or a state is the theme's status icon,
  and one painter draws it wherever it stands: `LookIcons.Sign { name; ink; box }`, an inline part of `LookIcons.qml`.
  The same file holds what the painter needs, and nothing else in the shell names a colour for a sign:
  - `strong`: the five tones of the table above, the same values the theme's files use (until T-0185 it held six
    tones of three stops each, made stronger than the files' by a rule).
  - `tints`: every colour status icon as up to three filled groups `[path, opacity, even-odd, tone]`, and `things`:
    every device without its plate. Both sit between `T0165:TABLES:BEGIN` and `END`; `tests/test_t0165_icon_tables.py`
    holds them to the theme's files (`--write` rebuilds the block), holds `strong` to the palette, and redraws each one
    to compare.
  - Nothing is loaded from disk, there is no texture, no effect and no animation: a sign is sharp at any scale and
    right in the first frame. The pointer lifts a tone a third of the way to white (`lit`); white stays white.
  - **A button's glyph stays one ink.** The names in `scalable/actions/` (power, lock, search, the player's buttons)
    are controls: the painter fills their one-colour twin in the surface's ink, as before. So does a sign on a
    coloured fill (`plain`).
  - **"White app icons"** (Appearance) turns every sign back to the one-colour twin in the surface's ink, and the tray
    to what each app sends. Magma keeps its house drawings.
  - **A state is never told by colour alone.** Off, muted and "nothing joined" carry their slash or cross, the levels
    their arcs, waves and bar, the empty battery its mark, and a low battery its number beside it.
- **The tray** (2026-12-23). A tray item whose icon NAME means a device the theme draws is the theme's sign of it: the
  input method's `input-keyboard-symbolic` is the keyboard, KDE Connect's `kdeconnectindicatordark` the phone
  (`LookIcons.thingName`; letters an input method sends as a picture stay). An item that sends a plain one-colour
  picture (white, grey or black pixels and no hue, read once per picture) shows the app's own coloured icon, found by
  its desktop entry: the entry whose file name, window class or name is the item's word (`Discord_status_icon_1` is
  "discord"). A picture with any colour in it (an unread dot, a recording light), an item that asks for attention, an
  item with no entry, with two entries that disagree, or whose app icon will not load, stays what the app sends. All
  of it at full strength at rest; it stood at 78 %.
- **What the bar's signs say.** Wi-Fi: off (`network-wireless-disabled`), on with nothing joined
  (`network-wireless-offline`; this is also what a computer on a cable or without an adapter shows), or the
  strength of the joined network in four steps. Battery: the step at or under the charge, in steps of 10 %, so
  the bar never shows more than there is (99 % is drawn as 90, 39 % as 30, under 10 % the empty body with its
  mark); while charging, the same bar and a bolt that keeps off the bar's end. Volume: three steps, or muted. The Control Center
  and the pop-up show the same signs for the same states. All of them are white while things are in order. In colour:
  the battery's bar and bolt emerald while it charges, its bar amber at 20 % and under, the empty battery rose; every
  slash and cross rose; what is off, white dimmed to 0.4 under its slash.
- **Right from the first frame.** The same block lists the name of every drawn colour icon by folder. With the
  theme's place read once at start (`index.theme` under `~/.local/share/icons` or `/usr/share/icons`), `path()`
  answers before the folders have been listed, and gives the same answer after.
- **What keeps its old drawing.** A name the theme does not draw (a browser's own logo, say), every glyph the
  theme has no twin for (Night Light, Airplane, Hotspot and the like), the discs above 20 px, and the Files
  sidebar and toolbar.
- **On the Magma look nothing of this applies.** `own`, `ownTile` and every sign function answer "nothing" there,
  so Magma is drawn as it was before 2026-12-23: the Magma overlay's app art or the shell's etched tile (Mail
  included, which the overlay does not draw), the house line glyphs for Wi-Fi, Bluetooth, volume, brightness and
  the battery on the bar and in the Control Center, and the house glyphs in Files. The bar's mirrors switch as
  they did (`asWas` in `TileFall.qml`) and `path()` answers when it did (with the folder listing, not ahead of
  it), so a Magma mirror shows what it showed: the overlay's art, and nothing under a tile whose art is found
  late (Mail, the shell's default icon). One thing differs on both looks, a
  repair of an older fault: the mirror of an app with no drawable icon shows the tile's letter (it showed a grid
  sign).
- **A tile used as a button plate** (`MatteTile` with no icon name, the Files toolbar) never asks the theme.

## Things to know

- **Bluetooth** is the Bluetooth rune (owner's call, 2026-12-22). The first version drew a device between two
  pairs of waves, and that read as "vibrate". The outline is this theme's own geometry, not a traced or copied
  file. The rune is a trademark of Bluetooth SIG, Inc. and stands here only for that function, as it does in other
  desktop icon sets. `chromium` (and `google-chrome`) is a plain ring, hub and three arms in white, own geometry, there so the browser is not the one blue tile on the bar (T-0208). The theme carries no other brand or maker logo.
- `dialog-warning`, `dialog-error` and `emblem-ok` live in `scalable/actions/`. Lookup is by name, so the folder
  does not matter to an app.
- The status and action icons are white, drawn for dark surfaces such as the shell. On a light surface
  they are faint: use the symbolic twins there, which the toolkit recolours. Where GTK asks for `name-symbolic`,
  it gets the twin.
- The app, place, device and mimetype icons carry their own dark body and read on light and dark grounds alike.

## Checking it

```sh
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest tests/test_nyxus_4k_icons.py
```

The test reads `index.theme`, parses every SVG, checks the grids, the names, the alias links and the symbolic
twins, looks for personal words, and holds the counts in the table above to what is on disk. It also checks that
the theme named first in `Inherits=` is in the tree and draws names this one lacks, and holds the two Bluetooth
icons to the rune's shape: straight edges, upright or at 45 degrees, no wave.
