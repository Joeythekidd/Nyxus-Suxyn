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
  - an added house glyph (`SetIcons.EXTRA`): `wifi-0 wifi-1 wifi-2 wifi-off bt-off bell-off mic mic-off
    sound-off sound-low headphones speaker pad record stop screen window picker eject leaf gauge film fog
    cloud-sun cloud-moon storm logout flake`;
  - a hand-drawn glyph (`SetDiscArt.js`): `go-home network-wireless folder-download-symbolic …`;
  - **the old names your surface used for Papirus / Adwaita files** (`SetIcons.ALIAS`). They resolve to
    the house drawing, so the flyout's `symMap` keys, the widget column's weather names, the Start's
    place names (`"Home"`, `"Downloads"` …), the freedesktop file kinds (`"image-x-generic-symbolic"` …)
    and the power card's names all work unchanged.
  - Every name the flyout (59), widget column (16), Start (19) and power card (6) use resolves. Proof:
    `IconGallery` (PV-TEST PASS, 93 names).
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

(Sections 3 to 5, the controls, the glass and the layout check, follow in the end-of-run hand-back.)
