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
  - an added house glyph (`SetIcons.EXTRA`, round 2): level families in ONE geometry (`wifi-0` … `wifi-4`, `wifi-off`;
    `sound-off` `sound-low` `sound-mid` `sound-high`), `mic` `mic-off` (the OSD's), `bt-off` `bell-off`, `sleep` (moon + z) and
    `restart` (power + arrow) distinct from the night light and refresh, `doc` `sheet` `slides` `file` `copy` `save`, `picker`
    `media` `soundcard` `window` `screen` `record` `stop` `pad` `video` `film`, weather `fog` `snowfall` `rain-sun` `cloud-sun`
    `cloud-moon` `storm`, and the Font Awesome subjects (`undo` `history` `eye-off` `sitemap` `bookmark` `rocket` `flask` `ban`
    `marker` `broadcast` `plug` `pie` `database` `frown` `gauge` `leaf` `flake` `logout` `chevl` `chevu`);
  - a hand-drawn glyph (`SetDiscArt.js`): `go-home network-wireless folder-download-symbolic …`;
  - **the old names your surface used for Papirus / Adwaita files** (`SetIcons.ALIAS`). They resolve to
    the house drawing, so the flyout's `symMap` keys, the widget column's weather names, the Start's
    place names (`"Home"`, `"Downloads"` …), the freedesktop file kinds (`"image-x-generic-symbolic"` …)
    and the power card's names all work unchanged.
  - Every name the flyout (59), widget column (16), Start (19) and power card (6) use resolves. Proof:
    `IconGallery` (PV-TEST PASS, 96 names; 298 names in all resolve, round 2).
  - `SetIcons.names()` lists all names. An unknown name draws `gear` and logs `SetGlyph: unknown name`.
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
  - A page that still passes a Font Awesome `glyph:` to SetRow or SetButton is fine: it is mapped, never drawn.
  - New code passes a house name.
- `NyxIcon { }` in a redesigned surface. It is a second rendering of the same glyphs (pixel-snapped 1 px lines beside the 1.4 px SVG lines), which a verifier failed as "two weights in one menu". Use SetGlyph.
- A colour literal for an icon, or a fill: the system set is outline only (grammar 9d).

### Round 2 rules (verifier round 1)
- **One name, one drawing at both tiers.** Every hand-drawn disc has a small glyph from the SAME drawing (17 st-icons
  discs added to the generator; the NYXUS-Dark discs get a small glyph derived from the disc markup at 4/3). The
  wallpaper, screensaver and run discs are outlines now (no fills).
- **One weight per tier:** 1.40 px at 16, 2.10 px at 32 (airplane, the magnifier and the power disc brought to it); the
  two 4-square grids stay at 1.2 / 1.7 on purpose (the dense-glyph compensation the generated set also makes).
- **Decoration is the look's accent:** the night star and the Pictures sun take `Theme.tealGlow` (grammar 9c3), the
  palette's four dabs four stops of the look's ring; no drawing uses `Theme.warn` or `Theme.ok` as decoration.
- **States keep their own drawings:** five Wi-Fi levels and four volume levels in one geometry each, scattered showers
  != showers, night light != sleep (= suspend, one action), restart != refresh.
- Flyout names that mean something else in the house set: pass `"audio-card-symbolic"` (or `"soundcard"`) for the
  sound card and `"chevd"` for the down chevron; `"card"` and `"down"` are the house card and down arrow.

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
  - `Theme.ok`, `Theme.warn`, `Theme.danger` (errors only, never focus).
  - `Theme.paintLayers.magma[n]` is ember in BOTH looks. Only the destructive-button family uses it (owner ruling 2026-08-24, SetButton). Nothing else should.
- **Grounds**: `Theme.surfaceBase`, `Theme.voidBase`, `Theme.elevated`, `Theme.surface`.
- **Alphas**:
  - tints: `Theme.aFaint .07`, `aWash .10`, `aRim .22`, `aHover .35`, `aRule .45`, `aBorder .55`, `aStrong .70`, `aFocus .85`;
  - grounds: `gVeil .14`, `gWell .35`, `gSunk .42`, `gDeep .50`, `gSwatch .58`.
  - Mix a token and an alpha with `Theme.soften(token, Theme.aX)`.
- **Neutral tints**: white or black with a ladder alpha (`Qt.rgba(1, 1, 1, Theme.aFaint)`) only where the mockup draws a neutral veil.
- **Forbidden**:
  - `"#rrggbb"`;
  - `Qt.rgba(r, g, b, a)` with a hue;
  - a named colour (`"white"`, `"black"`; `"transparent"` is fine);
  - a bare alpha number;
  - `Theme.paintLayers.magma[...]` outside the destructive family.


## 3. The controls (every one proven with pointer AND keyboard: `harness/KitTest.qml`, 56/56 both looks)
| Component | Use it for | Properties / signals | Keyboard | Right button |
|---|---|---|---|---|
| `SetRow` | THE Settings row (its own card; a cut caption shows whole in a tooltip popup after 650 ms) | `title`, `sub` (one caption line), `icon` (house name) / `disc` (drawn name), `valueText`, `chip` + `chipTone` (ok/warn/hot/dim), `meter` 0..1, `navigates`, `chevron`, `lead` (custom leading item), `menuRows` (extra menu rows), `minH`, the default slot = its trailing control; `activated()` | Tab (when it navigates), Enter / keypad Enter / Space open, Menu key and Shift+F10 = its menu | Open / your `menuRows` / Copy; on a trailing control without its own menu the ROW's menu |
| `SetCard` | a SECTION: small-caps label, optional summary chip, its rows (no box) | `heading`, `summary` + `summaryTone`, `bare`, `note` (shown only with Prefs.settingsHelp); default slot = rows | n/a | n/a |
| `SetChip` | a status pill | `text`, `tone` ok / warn / hot / dim | n/a | n/a |
| `SetSwitch` | on / off | `checked` (or `key` for settings.json), `toggled(bool)`, `pending`, `failed` | Tab, Space / Enter / keypad Enter | the row's menu |
| `SetChoice` | segmented pill (<= `segmentLimit` options, default 4) or value pill (a drop-down list) | `options` (strings or `{value,label,sub}`), `value` (or `key`), `chosen(value)`, `small` | segmented: Left / Right; value pill: Space / Enter open, Up / Down move, Enter pick, Esc close; closed: Up / Down step | the row's menu |
| `SetSlider` | a value on a track | `from`, `to`, `snap`, `value` (or `key`), `suffix`, `format`, `moved(v)` (while dragging), `released(v)` | Tab, Left / Right step, Home / End | the row's menu |
| `SetField` | a text field | `text`, `placeholder`, `invalid`, `numeric`, `maximumLength`, `edited(text)`, `accepted()`, `focusField()` | Tab reaches it; Enter = accepted | its own Cut / Copy / Paste / Select all |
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
  through all transforms (scale, Scale); a row cut by the viewport is centred on its whole extent; a hover tooltip
  (`auditTransient`) is not a row's part.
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
