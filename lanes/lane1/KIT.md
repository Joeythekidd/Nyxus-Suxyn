# KIT.md: the shared pieces, and how to use them (Lane 1, 2026-11-28)

Lane 1 owns every file named here. Use them. Do not copy them, patch them in your own worktree, or redraw
what they draw. If one does not do what your surface needs, send the lead a change request (file, what,
why); do not work around it.

## 1. Icons: three tiers, two components, called by NAME

| Tier | When | Component | What it draws |
|---|---|---|---|
| SMALL | a system icon at **20 px or less** (menus, flyout controls, compact rows, the tray-sized glyph in a button) | `SetGlyph { name; size }` | the outline glyph **alone**, no ground, no ring |
| DISC | a system icon **above 20 px** (Settings index 22, Settings rows 32, anything larger) | the **same** `SetGlyph { name; size }` | dark ground, the look's ring, the outline glyph |
| APP | an **application** (pinned tile, app list, a toast's sender, an app chooser) | `SetAppIcon { icon; name; size }` | the look's own app icon on the squircle plate, or a drawn plate under an outside logo, or the initial on a plate |

The tier switch (`Theme.iconSmallMax`, 20) is inside `SetGlyph`. A caller never chooses "ring or not".

### SetGlyph
```qml
SetGlyph { name: "wifi"; size: Theme.iconMenu }                        // 16 px, house ink
SetGlyph { name: "vol-muted"; size: 16; color: Theme.textMuted }       // muted
SetGlyph { name: "folder-documents-symbolic"; size: Theme.iconRow }    // 32 px disc
SetGlyph { name: hit.on ? "check" : "x"; size: 16; color: hit.on ? Theme.ok : Theme.danger }
```
- `name`: any of these
  - a house glyph (`NyxIcons.js`, 88 glyphs): `wifi bell folder gear lock moon sun search power play pause …`;
  - an added house glyph (`SetIcons.EXTRA`): the volume levels in ONE geometry (`sound-off` `sound-low` `sound-mid`
    `sound-high`, and `sound-zero` / `vol-zero`: the bare speaker for 0 %, not muted; round 4: the speaker body ends a clear unit before the first wave, so it stays open at 20 px; the house
    `sound` is redrawn the same way, and `speaker`'s tweeter is a point), `mic` `mic-off` (the OSD's), `bt-off` `bell-off`, `sleep` (moon + z) and `restart` (a circular arrow of the refresh family with the power stem inside, round 4)
    distinct from the night light and refresh, `doc` `sheet` `slides` `file` `copy` `save`, `picker` `media` `soundcard`
    `window` `screen` `record` `stop` `eject` `pad` `video` `film` `headphones` `speaker`, weather `fog` `snowfall` `rain-sun`
    `cloud-sun` `cloud-moon` `storm`, and the Font Awesome subjects (`undo` `history` `eye-off` `sitemap` `bookmark` `rocket`
    `flask` `ban` `marker` `broadcast` `plug` `pie` `database` `frown` `gauge` `leaf` `flake` `logout` `x-circle`
    `check-circle` `right` `fire` `wrench` `menu` `swap` `circle` `user-plus` `user-minus` `chevl` `chevu`);
  - a hand-drawn glyph (`SetDiscArt.js`): `go-home network-wireless folder-download-symbolic …`, and the Wi-Fi levels
    `wifi-0` … `wifi-4`, `wifi-off` (round 3: drawn FROM network-wireless, see the round-3 rules);
  - **the old names your surface used for Papirus / Adwaita files** (`SetIcons.ALIAS`). They resolve to
    the house drawing, so the flyout's `symMap` keys, the widget column's weather names, the Start's
    place names (`"Home"`, `"Downloads"` …), the freedesktop file kinds (`"image-x-generic-symbolic"` …)
    and the power card's names all draw a house glyph. TWO flyout keys draw the house meaning of the word, not the
    flyout's: `"card"` is the house cards and `"down"` the down arrow. The flyout's sound card must pass
    `"audio-card-symbolic"` (or `"soundcard"`) and its down chevron `"chevd"` (a change request to Lane 4); until it
    does, its sound card shows the cards drawing.
  - Every name the flyout (59), widget column (16), Start (19) and power card (6) use resolves. Proof:
    `IconGallery` (PV-TEST PASS, 96 names; 298 names in all resolve, round 2).
  - `SetIcons.names()` lists all names. An unknown name draws the Settings cog (the same drawing as `gear`) and logs
    `SetGlyph: unknown name`.
- `size`: `Theme.iconMenu` (16), 20, `Theme.iconIndex` (22), `Theme.iconRow` (32), or any size.
- `color`: the ink. Default `Theme.textBase`, the house ink: the same as the discs and the menus.
  - Any other **Theme token** draws the whole glyph in that one colour: `Theme.textMuted`, `textDim`,
    `accent`, `tealGlow`, `ok`, `warn`, `danger`, or the label colour of the control it sits in.
  - A two-tone hand-drawn glyph (e.g. "Open with…"'s cyan square) keeps its accent only in the house ink.
- `accent`: the second colour of a two-tone drawn glyph in the house ink. Default `Theme.tealGlow`.
- Measured, in pixels (2x harness, `GlyphMeasure` + `measure-glyphs.py`, both looks identical):
  - small tier line: 1.40 at 16 px, 1.75 at 20 px;
  - disc tier line: 1.44 at 22, 2.10 at 32, 3.14 at 48;
  - ring: 0.9 / 1.1 / 1.7 px;
  - ink equals `Theme.textBase` exactly (#edf1ff Glacier, #fff8f5 Magma);
  - ring colour follows the look (violet at the top on Glacier, ember on Magma);
  - `SetDisc` and `SetGlyph` give identical pixels for the same name.

### SetAppIcon
```qml
SetAppIcon { icon: modelData.icon; name: modelData.name; size: Theme.s10 }   // 40: a tile
SetAppIcon { icon: app.icon; name: app.name; size: Theme.s9 }                // 32: a row, a toast
SetAppIcon { mark: "M"; size: Theme.s9 }                                     // a file's typographic mark
```
- The icon file is chosen by look (`LookIcons.path`): the NYXUS-Magma overlay on Magma.
- The plate is `Theme.plateTop/Mid/Foot/plateEdge`.
- A name no icon theme has gets the letter plate. `LookIcons.path` returns `""` for it since 2026-11-28; it used to answer `image://icon/<name>`, which drew the "missing" cross on a plate.
- It is the Start card's own `AppIcon`, extracted unchanged (the version that passed the both-looks gate).

### Forbidden for icons
- A file path to an icon theme (`/usr/share/icons/...`, `Papirus`, `Adwaita`, `NYXUS-Dark/...svg`) in a surface.
- `Quickshell.iconPath(...)` in a surface: use `SetAppIcon` (apps) or `SetGlyph` (system).
- Tinting a picture to make an icon: `MultiEffect { colorization }`, `shaders/icontint.frag`, a `ColorOverlay`.
- An icon-font character (`Theme.fIcon`, `"\uf..."`) drawn as text.
  - A page that still passes a Font Awesome `glyph:` to SetRow or SetButton is fine: it is mapped, never drawn. Every
    code point any file of the tree passes is in `SetIcons.FA` (`harness/fa-coverage.py` FAILS on one that is not:
    96 code points, 0 unresolved at round 3).
  - New code passes a house name (`icon:`). A button that passes neither draws no icon.
- `NyxIcon { }` in a redesigned surface. It is a second rendering of the same glyphs (pixel-snapped 1 px lines beside the 1.4 px SVG lines), which a verifier failed as "two weights in one menu". Use SetGlyph.
- A colour literal for an icon, or a fill: the system set is outline only (grammar 9d). The ONE allowed fill (owner,
  2026-11-28) is a round dot no wider than 1.5 x the drawing's line: the "i" dot, the "?" dot, the house set's point
  marks (`D x y [r]`: a key, a bullet, an LED, the "!" dot, the pad's buttons, the rocket's window), the Wi-Fi bases,
  the keyhole and the Pictures / wallpaper suns (round 5). `harness/iconaudit.py` lists every fill of every drawing and
  FAILS any other. A small STROKED ring counts too: at the tier line it closes and draws as a blob, so iconaudit's
  CLOSED check (round 5) FAILS every stroked circle whose hole is under 1.0 device px at the tier's smallest size (16 px
  small, 22 px disc) and that draws wider than 1.5x the line. Until round 5 this rule was NOT met: the Wi-Fi base
  (1.88x at 16), the Pictures sun (1.90x), the keyhole (1.68x / 2.03x), the encrypted Wi-Fi base (2.09x), the
  wallpaper sun, the accessibility head, the pad and the rocket closed into blobs (verifier fr4: 29 drawing-tiers).

### Round 2 and 3 rules (verifier rounds 1 and 2)
- **One name, one drawing at both tiers.** Every hand-drawn disc has a small glyph from the SAME drawing (17 st-icons
  discs added to the generator; the NYXUS-Dark discs get a small glyph derived from the disc markup at 4/3). The
  wallpaper, screensaver and run discs are outlines now (no fills).
- **One weight per tier, EVERY stroke** (round 4): every stroke of every drawing is 1.40 px at 16 and 2.10 px at 32
  (the generator sets each stroke-width through every scale on the way; the generated glyphs are 2.19 x 2.56 /
  2.44 x 1.72, the lighter "dense" and "fine" lists EMPTY). `harness/iconaudit.py` checks every stroke and FAILS any
  other width (round 4: 0; at a0ce901 it finds 56 drawing-tiers with finer strokes). The secondary marks that were
  finer (the LED, the USB contacts, the port's pins, the locks, the keyhole, the Pictures sun, the
  magnifier's lens, the bug, the globe, the screensaver ...) are at the tier weight (round 5: the Wi-Fi base, the
  keyhole and the Pictures / wallpaper suns are true dots instead, see the fill rule above). EXEMPT, each as
  the approved StMenuIcons render draws it (lead/fr3 `covw.py` on `.preview-home/shots/StMenuIcons.png`; a frame there
  measures 1.40 px at 16): the two 4-square grids (`applications-all`, `document-open-with-symbolic`) 1.20 / 1.70
  (approved 1.20 at 16); the plus (`list-add-symbolic`) 1.55 / 2.40 (approved 1.55); the terminal's prompt and
  underscore (`utilities-terminal-symbolic`) 1.20 / 1.70 (approved prompt / underscore 1.21 at 16, as verifier fr4
  measured it on StMenuIcons.png; this file said 1.00 until round 5); the
  clipboard's text lines (`edit-paste-symbolic`) 1.20 / 1.70 (approved 1.20 at 16, 1.0-1.1 at 22).
- **Decoration is the look's accent:** the Pictures sun takes `Theme.tealGlow` (grammar 9c3: cyan on
  Glacier, orange on Magma), the disk's LED is a short line in the ink. The palette
  (`preferences-desktop-theme`, `brush`) is the Direction A mockup's drawing since round 4: an outline circle in the
  ink and a 2x2 cluster of small filled dots (1.43x the line) in `violetGlow`, `tealGlow`, `plumGlow` and
  `Theme.iconPaletteDot4` (indigoGlow on Glacier; azureGlow on Magma, where indigoGlow = violetGlow = plum). No drawing uses `Theme.warn` or `Theme.ok` as decoration. `Theme.ok` is used only where the
  mark IS a status: the lock of `network-vpn` / `network-wireless-encrypted` and the tick of `security-high`
  ("secured", as the Direction A mockup draws it). The marks of `security-medium` / `security-low` are in the ink.
- **No sparkles** (round 4): the night light / clear night (`weather-clear-night`; `moon`, `night`,
  `night-light-symbolic`, `weather-clear-night-symbolic`) is a plain outline crescent in the ink at BOTH tiers; its
  accent star closed into a filled star at the tier line. No other drawing has a sparkle; the house `star` is an
  outline five-point star.
- **One optical size in the discs** (round 4): above 20 px every glyph is scaled and centred by `SetIcons.DISC_FIT`
  (generated by `generator/discfit.sh`): its ink covers 0.13 of the box (the approved drawn set: median 0.139, range
  0.09-0.19 measured with rsvg-convert), centred on 70 % bbox centre + 30 % ink centroid; the strokes are divided by the
  scale, so the line stays 2.10 px; limits: ink within 24.0 of the drawing's optical centre (discfit's own measure,
  192 px; the clamp lets it reach 24.3), a point <= 1.5x the line (its size counts every scale() round it), scale 1.00 .. 1.60: a glyph is NEVER drawn smaller than its own size for coverage (shrinking dense ones to 0.75
  closed their gaps and the cog and the globe read filled: Settings Home verifier), it only grows when sparse (bell,
  play, x, chevrons ...); the extent limit brings the wide ones in (Wi-Fi, Bluetooth, home, Pictures ...). Families share one fit (Wi-Fi levels / off, volume levels / muted / zero, mic, bell, bt, eye, shield states),
  so a toggle never changes size; the "off" slash, which runs corner to corner past the base's extent, is shortened
  at the disc tier only (`SetIcons.DISC_SLASH`, round 5) so it too ends 24.0 from the centre. Until round 5 the struck
  discs crossed the ring (bell-off 32.2 units from the centre, wifi-off 30.7, bt-off 30.6, mic-off 28.6; ring inner
  edge 27.9). Measured round 5 from the DISC centre on the exact svgs (512 px, alpha > 0.05): every disc glyph within
  24.49 (network-vpn), so >= 3.4 units clear of the ring's inner edge; iconaudit's RING check FAILS any glyph less than
  1.5 clear. The small tier (<= 20 px) is not fitted. `harness/R4Rings.qml` shows the flyout's
  glyphs in their rings, before / after.
- **One name, one drawing at both tiers** (`harness/tierpairs.py`: 51 identical, 10 differ only in a dot's radius, 0
  different). Round 3: `network-wireless-encrypted` and `network-wired-disconnected` take their small glyph FROM the
  disc drawing (they were separate files with 2 arcs / no plug body / a red X).
- **States keep their own drawings:** the Wi-Fi family is ONE drawing at both tiers (round 3): `wifi` (connected) =
  `network-wireless` = `wifi-4`; `wifi-3` … `wifi-0` the same drawing with the arcs the signal does not reach (and at
  `wifi-0` the base) at `Theme.aGlyphFaint`; `wifi-off` the same drawing with one slash; `wifi-lock` the same arcs with
  the lock. Four volume levels in one geometry, scattered showers != showers, night light != sleep (= suspend, one
  action), restart (circular arrow + power stem) != refresh (circular arrow) != power (ring open at the top + stem), the Settings cog (six teeth and a hub, drawn open since round 4: a clear ring between hub and teeth) != the sun
  (a ring with eight rays), the globe (`preferences-desktop-locale`, `globe`) drawn open (circle, one meridian, equator), and
  `preferences-desktop` is the house window glyph (its NYXUS-Dark disc was a ring with eight rays, the sun again).
- **Shield states** (round 4): `security-high` (the shield and a tick), `security-medium` (the shield and an alert
  mark: a line and its point), `security-low` (the shield and a cross); the same shield, line and ink, both tiers;
  `-symbolic` names too.

## 2. Colour: tokens to use (grammar 9c3, 6c)
- **Ink**:
  - `Theme.text` (body text);
  - `Theme.textBase` (glyph ink, the same in high contrast);
  - `Theme.textMuted` (captions, values);
  - `Theme.textDim` (quiet marks, chevrons at rest).
- **Look accents**:
  - `Theme.accent` (the chosen state);
  - `Theme.tealGlow / indigoGlow / violetGlow / plumGlow / plum` (the ring stops: rose→cyan on Glacier, ember on Magma);
  - `Theme.lookLayer[0..6]` (the look's 7-stop ramp; `Theme.paintLayers.glacier` is the same list);
  - `Theme.lookSeam` (hairlines).
- **Status**:
  - `Theme.ok`, `Theme.warn`, `Theme.danger` (errors and destructive actions; never a focus ring, except that a
    focused destructive `SetButton` keeps its danger ink: settings polish r2-11, a1b3f95).
  - `Theme.paintLayers.magma[n]` is ember in BOTH looks. Only the destructive-button family uses it (owner ruling 2026-08-24, SetButton). Nothing else should.
- **Grounds**: `Theme.surfaceBase`, `Theme.voidBase`, `Theme.elevated`, `Theme.surface`.
- **Alphas**:
  - tints: `Theme.aFaint .07`, `aWash .10`, `aRim .22`, `aHover .35`, `aRule .45`, `aBorder .55`, `aStrong .70`, `aFocus .85`;
  - the two ends: `Theme.aNone 0` (a gradient's clear end drawn by a Canvas or a Rectangle gradient, where 0 was drawn
    before; `aClear .004` stays for CutRect, which needs a non-zero alpha) and `Theme.aSolid 1` (full strength);
  - named single uses: `aGlyphFaint .35` (the unreached part of a level glyph), `aSparkFill .25` (a spark chart's fill);
  - grounds: `gVeil .14`, `gWell .35`, `gSunk .42`, `gDeep .50`, `gSwatch .58`.
  - Mix a token and an alpha with `Theme.soften(token, Theme.aX)`.
- **Neutral tints**: white or black with a ladder alpha (`Qt.rgba(1, 1, 1, Theme.aFaint)`) only where the mockup draws a neutral veil.
- **Forbidden**:
  - `"#rrggbb"`;
  - `Qt.rgba(r, g, b, a)` with a hue;
  - a named colour (`"white"`, `"black"`; `"transparent"` is fine);
  - a bare alpha number;
  - `Theme.paintLayers.magma[...]` outside the destructive family.


## 3. The controls (every one proven with pointer AND keyboard: `harness/KitTest.qml`, 71/71 PV-TEST cases (round 3) both looks)
| Component | Use it for | Properties / signals | Keyboard | Right button |
|---|---|---|---|---|
| `SetRow` | THE Settings row (its own card; a cut caption shows whole in a tooltip after the pointer rests 650 ms on the row; the tooltip sits just below the row (just above it near the window's foot), never on the row; it closes when the pointer leaves, on a click, on a key and when the row scrolls, and comes back after the pointer moves and rests again) | `title`, `sub` (one caption line), `icon` (house name) / `disc` (drawn name), `valueText`, `chip` + `chipTone` (ok/warn/hot/dim), `meter` 0..1, `navigates`, `chevron`, `lead` (custom leading item), `menuRows` (extra menu rows), `minH`, the default slot = its trailing control; `activated()` | Tab (when it navigates), Enter / keypad Enter / Space open, Menu key and Shift+F10 = its menu | Open / your `menuRows` / Copy; on a trailing control without its own menu the ROW's menu |
| `SetCard` | a SECTION: small-caps label, optional summary chip, its rows (no box) | `heading`, `summary` + `summaryTone`, `bare`, `note` (shown only with Prefs.settingsHelp); default slot = rows | n/a | n/a |
| `SetChip` | a status pill | `text`, `tone` ok / warn / hot / dim | n/a | n/a |
| `SetSwitch` | on / off | `checked` (or `key` for settings.json), `toggled(bool)`, `pending`, `failed` | Tab, Space / Enter / keypad Enter | the row's menu |
| `SetChoice` | segmented pill (<= `segmentLimit` options, default 4) or value pill (a drop-down list) | `options` (strings or `{value,label,sub}`), `value` (or `key`), `chosen(value)`, `small` | segmented: Left / Right; value pill: Space / Enter open, Up / Down move, Home / End first / last, PageUp / PageDown a page, Enter pick, Esc close; closed: Up / Down step. A value pill with NO options is plain text (`emptyText`): no pill, no chevron, not a Tab stop | the row's menu |
| `SetSlider` | a value on a track | `from`, `to`, `snap`, `value` (or `key`), `suffix`, `format`, `moved(v)` (while dragging), `released(v)` | Tab, Left / Right and Up / Down step, PageUp / PageDown a tenth of the range, Home / End | the row's menu |
| `SetField` | a text field | `text`, `placeholder`, `invalid`, `numeric`, `maximumLength`, `edited(text)`, `accepted()`, `focusField()` | Tab reaches it with the caret at the END of the value (typing adds, it does not go in front); a click puts the caret where it lands (round 5, ef64cbe: from 6626a66 until then a click into an unfocused field put it at the END; V3Keys caret 6 aimed 6); an idle field (focus moved to another item of its window) shows the START of its value; when its WINDOW loses the keyboard (the right-click menu is its own window; another app) the selection and caret stay, so the menu's Cut / Copy act on them (V4Sel); Enter = accepted; Shift+F10 / the Menu key open its own menu | its own Cut / Copy / Paste / Select all |
| `SetButton` | a command | `text`, `icon` (house name), `primary` (one per card), `ghost`, `small`, `danger` (arms on the first press, acts on the second within 4 s; `confirmText` says what will happen), `busy` (+`busyText`), `doneText`; `clicked()` | Tab, Space / Enter / keypad Enter (twice for danger) | the row's menu |
| `SetIndexRow` | one entry of the Settings index | `disc`, `glyph`, `label`, `count`, `current`, `focusRing` (the index list drives it); `tapped()` | the index LIST owns the keys (arrows) and sets `focusRing` | n/a |
| `SetBanner` / `SetEmpty` | a warning / error line; an empty state | `kind` warn / error, `icon`, `text`, default slot = its one action; `SetEmpty`: `title`, `text`, `error` | its action | n/a |
| `SetAvatar` | the account picture or initials | `size`, `source`, `initials` | n/a | n/a |
| `SetResetRow` | "reset this page" | `what`, `keys`, `cleared()` | as SetRow + SetButton | as SetRow |

NO DISABLED ROWS (grammar 9c): a row that is not available is not shown (`available: false` hides it). A
control that cannot act is not drawn greyed: leave it out. Every control above answers the keyboard.

## 4. The glass: `StartSlab` (the five layers, the approved material)
```qml
StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; level: 1; floorOn: true; ground: Theme.elevated }
```
- Floating surfaces (Start, flyout, Settings, menus, toasts, dialogs): `floorOn: true`. Desktop-level
  (widgets): `floorOn: false`. The floor's alpha is `Theme.floorAlpha` (one value, one place).
- `level` 1 (cards, rows) / 2 (a tip, a card on a card); `lifted: true` raises its light (hover);
  `cornerRadius` r2 (rows, controls) / r3 (panels); put content IN it (default property).
- It draws floor, paint (PaneFine), swell, edge + mirror (GlassEdgeFine, MirrorEdgeFine) and seam with
  the approved renders' own shaders (`shaders/fine/`); every colour from Theme (pools: glassPoolA/B/C).
- Shapes that are not glass: `SmoothRect` (one-device-pixel analytic edge), `CutRectFine` (anti-aliased
  gradient / cut shape). Never `CutRect` (hard, stepped edge) or a hand-built stack of Pane + GlassEdge.

## 5. The layout check: `SetRow.layoutFaults()` / `LayoutAudit.js`
- Measures what is DRAWN: every visible leaf's painted box (text by its painted extent), owned by its row.
- Faults: a part outside its own row's card; a part over another row's card (said by both rows); a
  trailing item not centred on its own row; something no row owns (heading, chip, popup) over a row; a
  row of 0 px (a height that did not resolve).
- Every painted extent counts: text by its painted size, a TextInput / TextEdit by where its characters are, every box
  through all transforms (scale, Scale); a row cut by the viewport is centred on its whole extent; a Text with
  `clip: true` by its box; a Shape by its paths' bounding rect; a Rectangle only when its colour, gradient or a SET
  border is drawn (round 3).
- Nothing is skipped (round 3: the `auditTransient` skip is gone; any item could set it and hide a real overlap). An
  open row tooltip is a popup over the row below it and is reported like any popup; `pending()` says "a tooltip is
  open" for its row, so an audit is taken with the pointer away.
- `SetRow.layoutPending()` / `LayoutAudit.pending(root)`: placeholder text ("Checking…", "Measuring…"),
  pictures and loaders still loading. An audit taken while anything is pending has not seen the page.
- `LayoutAudit.page(root)` checks a whole page (change request to Lane 2 for Settings' `audit()`).
- A clean audit is NOT a pass on its own (owner, 2026-11-28): a pass is a picture a verifier judged.

## 6. Forbidden shortcuts (all lanes)
- Copying a kit file into your surface, or patching one in your worktree. Send a change request.
- Drawing your own row, pill, switch, slider, field, button, chip or glass stack.
- A disabled (greyed) row or control; a control that cannot be reached by Tab or answered by Enter.
- Any colour that is not a Theme token (see §2); any icon not drawn by SetGlyph / SetAppIcon (see §1).
- Timers or animations with their own durations: use `Theme.durQuick / durBase / durRise / durSink`.
