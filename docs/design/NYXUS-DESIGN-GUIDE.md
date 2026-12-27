# Nyxus Human Interface Guidelines

This is the rulebook for anything that appears on a Nyxus screen: apps,
widgets, Settings pages, sheets, menus, toasts. It is written from the real
code in `quickshell/` (read `Theme.qml` and `appkit/` next to it). If this
guide and the code disagree, the code is the truth; fix the guide.

Three promises sit above every other rule:

1. **It looks like Nyxus.** One look, the layered glass signature, nothing flat.
2. **It behaves like a normal computer.** Anything a person would try on
   Windows or macOS (right-click, arrows, Esc, Ctrl+Z, drag) works, down to
   the smallest control.
3. **It tells the truth.** A message says what really happened. Nothing
   destructive happens without asking.

---

## 1. The one look

Nyxus has **one** look, **Black from the Glass**: black glass in five layers
with a little wine in it, white as the light, and one dark wine for the small
things. It is matte. The short guide, [`../DESIGN-GUIDE.md`](../DESIGN-GUIDE.md),
has its values and its shared parts. Earlier looks still exist as branches in
`Theme.qml` (`lookMagma ? ... : ...`, and what `theme_bleed` falls back to);
they are never selected, and nothing new is designed, built or rendered for
them.

### 1.1 The layered signature (protected)

The layered look is the system's signature and must never be flattened,
simplified or "cleaned up":

- the bar (black glass with soft, matte smoke in it),
- the right-hand flyout (`SidePanel.qml`),
- widgets (`Widgets.qml`, `Face*.qml`),
- the etched-crystal tile treatment (`CutRect.qml`, CrystalGem; used by
  `AppCard`, `AppWindow` and others).

Rules that follow from this:

- Every new app, widget, page, panel or component wears the layered glass
  from the start. A flat or off-theme surface is a bug.
- Before touching `Bar.qml`, `SidePanel.qml`, `Widgets.qml`, `shell.qml`,
  `Theme.qml` or `Face*.qml`, diff against the last good version and confirm
  the layering (opacity stacks, tint, blur, layer ordering) is
  byte-for-byte unchanged.
- The live sky stays on.
- Change a signature element only for a real, proven improvement, and mock it
  up and get approval first. Never change something for the sake of change.

### 1.2 Interface colour versus content colour

| Kind | Examples | Where it lives | Follows the look? |
|---|---|---|---|
| Interface | backgrounds, text, edges, controls, icon ink, chips, washes | `Theme` tokens | yes |
| Content | scene art, console and brand logos, true black behind video, wallpaper | one content-palette file of named constants | no |

- No raw colour literals (`"#ff7847"`) in app code. Classify every colour as
  interface (use a `Theme` token) or content (use a named content constant).
- Never recolour content with `Theme`; never use the content palette for
  interface.
- Video always sits on true black. Brand marks stay true to the brand.

### 1.3 Colour tokens you will use most

All from `quickshell/Theme.qml`. Use the token, never the hex.

| Role | Token |
|---|---|
| Window floor / raised surface | `Theme.surface`, `Theme.elevated`, `Theme.void_` |
| Text | `Theme.text`, `Theme.textMuted`, `Theme.textDim` |
| Accent (the mark: selection, primary action) | `Theme.accent` (= `accentSolid`), `accentSolidLow`, `accentSolidHalo`, `accentInk` for type on a solid accent |
| Wine | `Theme.wineLine` (a hairline, an edge), `Theme.wineGraph` (a graph, a meter), `Theme.poolGlass` (a pool under a small thing) |
| Glass | `Theme.glassFill`, `glassFillStrong`, `glassBorder`, `glassGlow` |
| Status | `Theme.ok`, `Theme.warn`, `Theme.danger` |
| Hover / press | `Theme.hoverWash`, `Theme.pressDim` |
| Seam / edge | `Theme.lookSeam`, `Theme.edgeSeam` |

Colour rules:

- **Danger is for errors and destruction only**, never for focus or
  decoration (`Theme.danger` is commented "errors ONLY").
- **Wine is thin.** It belongs on hairlines round a card, small pools and
  graphs. It is never a window's ground, a big fill, an icon or body text.
  Copper is only the hot end of a bar that shows how full something is.
- Never rely on colour alone. Pair it with a word, an icon or a shape (see
  section 9).
- Alpha comes from the ladder (`aFaint` 0.07, `aWash` 0.10, `aRim` 0.22,
  `aHover` 0.35, `aRule` 0.45, `aBorder` 0.55, `aStrong` 0.70, `aFocus`
  0.85, `aSolid` 1.0). Do not invent new opacities.
- High contrast is a setting (`Prefs.highContrast`). `Theme` already
  switches its tokens; do not hard-code a pale-on-pale pairing that high
  contrast cannot rescue.

### 1.4 Type

One family at a time, chosen by job. All faces resolve through `Theme` so a
user's font choice in Settings is honoured. Never name a font in app code.

| Face | Token | Use |
|---|---|---|
| UI | `Theme.fUi` (Inter) | every label, menu row, body string |
| Titles | `Theme.fUiTitle` (Inter Display) | headers and the first thing the eye lands on, 20 px and up |
| Numbers | `Theme.fNum` (JetBrainsMono Nerd Font) | clocks, meters, byte counts, ports: anything that must not reflow |
| Script | `Theme.fScript` | the Start greeting only |
| Tech | `Theme.fTech` (Orbitron) | system-voice marks |

The size ladder. Use the token, never a bare pixel number:

| Token | Base px | Use |
|---|---|---|
| `tJumbo` | 64 | the desk clock chip only |
| `tDisplay` | 30 | hero numbers and headings |
| `tTitle` | 20 | window and page titles |
| `tHead` | 15 | section heads |
| `tBody` | 13 | running text, rows |
| `tLabel` | 12 | field labels, buttons |
| `tCaption` | 10 | captions, key-caps |
| `tMicro` | 9 | the quietest system text |

Sizes are produced by `Theme.typePx(px)`, which multiplies by the user's
font size and the accessibility text scale (0.65 to 2.0). If you need a size
that is not on the ladder, call `Theme.typePx(n)` (never a bare number), and
ask whether the ladder is missing a rung.

Weights are named by job: `wBody` (400, running text), `wLabel` (500, labels
and menu rows), `wStrong` (600, headers, the active tab), `wTitle` (700,
titles and wordmarks).

Tracking: `trackMicro` (1.4) is for the system's own voice (small, uppercase,
wide); `trackTitle` (-0.4) tightens titles; `trackDisplay` (-0.2) is looser
because it is bigger. Never apply negative tracking to a script face.

Text rendering: use `Theme.textCrisp` (curve rendering) where the surrounding
code does. Do not set your own `renderType`.

### 1.5 Motion

One physical system. Exits are faster than entrances: an entrance delivers
information, an exit is only latency. Durations are tokens; each is zeroed
when the user turns on Reduce motion.

| Token | ms | Use |
|---|---|---|
| `durInstant` | 90 | press feedback |
| `durHover` | 120 | hover wash in/out |
| `durQuick` | 150 | focus ring, small state changes |
| `durOpen` | 160 | an open/close fade and rise, no bounce |
| `durSink` | 200 | exits |
| `durBase` | 260 | the default |
| `durRise` | 340 | entrances |
| `durSettle` | 640 | slow settles |
| `durCeremony` | 900 | rare, once-only moments |

Curves (use with `easing.type: Easing.BezierSpline; easing.bezierCurve:`):
`curveRise` for things appearing, `curveSink` for things leaving,
`curveMove` for things travelling, `curveSnap` (a 4% overshoot) **only**
for confirmations the user just caused (a switch committing, a value
landing). Never overshoot anything the user did not just cause. An opening
surface rises `Theme.openRisePx` (6 px).

Never write a bare `duration: 200`. Never animate with a timer. If an
animation matters to understanding (not just decoration), it must still
leave a correct end state when motion is off.

### 1.6 Shape and depth

| Token | px | Use |
|---|---|---|
| `r0` | 0 | where a surface meets the horizon or a screen edge (flush) |
| `r1` | 8 | small controls |
| `r2` | 14 | cards |
| `r3` | 22 | floating panels, sheets, menus |
| `rFull` | 999 | pills |

A surface is rounded only where it is free. Where it meets the bar or a
screen edge it is flush (`r0`).

Edges are one device pixel (`Theme.hair`), not "1 px". Instrument parts use
sizes in multiples of 4 (`px()` snaps to whole device pixels), so a part
looks identical at 1.0x and 1.25x.

Use the shared edge and lighting components rather than drawing your own:
`BoardFrame` and `SetCard` (a card: the wine line with its name in it), `GlassEdge`,
`StartSlab` (the canonical floating glass), `HoverWash`, `Presence`,
`FocusRing`.

---

## 2. Layout, grid and spacing

Spacing is a ladder; use the token.

| Token | px |
|---|---|
| `s1` | 2 |
| `s2` | 4 |
| `s3` | 6 |
| `s4` | 8 |
| `s5` | 12 |
| `s6` | 16 |
| `s7` | 20 |
| `s8` | 24 |
| `s9` | 32 |
| `s10` | 40 |
| `s12` | 48 |

- **Window padding** is `s6` (16) to `s8` (24); sheets pad `s6`.
- **Between sections** use `s9` (32). Sections are told apart by their label
  and that rhythm, never by a box around them.
- **Between related controls** use `s4` or `s5`.
- **Row heights** come from the grammar: `gramRowCompact` 36 (dense lists,
  search results), `gramRowBase` 44 (the default list row), `gramRowRoomy`
  56 (a row with a subtitle), `gramRowHero` 72 (the one row a surface
  leads with). Settings rows are `instRowH` 64 (log/mono rows
  `instRowHMono` 40).
- **Standard widths**: menus `wMenu` 260, dialogs/sheets `wDialog` 440,
  Settings sidebar `instSideW` 232, window title bar `instTitleH` 56.
- **Control heights**: button `instBtnH` 32 (small `instBtnHSm` 24), switch
  44 x 24, status pill 20.
- A list is a list on the floor, not a card (see `AppRail`). A card is for
  one thing that deserves its own surface.
- One accent action per view. If everything is highlighted, nothing is.
- Content is clipped to its window. Any text you place must have an explicit
  width and `elide: Text.ElideRight` (or wrap on purpose). A string that
  overflows its container is a bug.
- Windows have a minimum size (`minimumSize`) at which every control still
  fits. `AppWindow` remembers size per app in
  `~/.config/nyxus/winsize-<key>.json`; do not add your own.

---

## 3. The shared kit

Build with the kit. A control the kit already has is never re-drawn by hand.
Types are registered in `quickshell/qmldir`; the app-level pieces live in
`quickshell/appkit/` and `quickshell/App*.qml`.

### 3.1 Windows and navigation

| Component | What it is |
|---|---|
| `AppWindow` | The one window chrome for every app. Title bar with minimise, maximise, close, and a "?" that opens Help at the app's page (also F1). Double-click the header maximises. Right-click the header opens the window menu (Minimise, Maximise, Move to desktop, Always on top, Close). Hover the maximise button for snap layouts; drag to a screen edge to snap. Remembers size and place. |
| `AppRail` + `AppNav` | The left rail an app navigates by: entries in sections, with `icon`, `label`, `count`, `current`, `cap`. A list on the floor with a hairline on its inner edge. |
| `AppSeg` | A segmented "pick exactly one" choice for a toolbar (Month / Week / Day, Fit / 1:1). Use instead of a run of look-alike buttons. `options`, `value`, `selected(v)`, `small`, `tight`. |
| `AppBar`, `AppCap`, `AppDiv` | Toolbar, small-caps section label, divider. |
| `AppCard`, `AppStat(s)`, `AppSummary` | Instrument cards and readouts. |
| `AppField` | The one-line text field of apps (a `SetField`). |

### 3.2 Menus, sheets and questions

| Component | What it is |
|---|---|
| `MenuCard` / `Menu` / `ContextMenu` | One context-menu card: header naming what was clicked, 36 px rows, a 16 px glyph, a chevron for a submenu, a hint or second action at the right. Keyboard: arrows, Enter, Esc, type-ahead. |
| `AskSheet` (`appkit/`) | The one "are you sure?" sheet: a scrim and a card over the app's own window. Says what will happen (title, body, optional detail and a louder `warn` line) and offers **named choices**, never "OK / Cancel". Esc or a click on the scrim cancels; Enter takes `defaultId`. Focus returns to what had it before. |
| `AppSheet` | The smaller slide-over card for confirm / choose / password in viewers (`primaryDanger` marks a destructive primary). |
| `PrintSheet`, `FieldMenu` | Print and text-field context menu, shared. |

`AskSheet` usage:

```qml
AskSheet { id: ask; anchors.fill: parent; z: 90 }

ask.show({ title: qsTr("End task?"),
           body: qsTr("The program may lose unsaved work."),
           detail: "PID 123",
           choices: [{ id: "term",  label: qsTr("End task") },
                     { id: "kill",  label: qsTr("Force quit"), danger: true }],
           defaultId: "term" },
         function (id) { if (id === "kill") ... })   // id is "" on cancel
```

### 3.3 Controls (`Set*`)

The Set* controls were written for Settings but are the control set for the
whole system.

| Control | Use |
|---|---|
| `SetButton` | An action that happens. Props: `text`, `glyph`, `primary`, `danger`, `ghost`, `small`, `busy`/`busyText`, `doneText`, `confirmText`. A `danger` button **asks twice**: the first click arms it ("Click again to confirm", it relaxes after a moment), the second does the thing. |
| `SetSwitch` | A state that is on or off. 44 x 24 pill. Bind `key:` to save to settings.json, or bind `checked` and answer `toggled`. Has `pending` and `failed` states. |
| `SetChoice` | One value from a known set. Up to `segmentLimit` options (default 4) it draws as segments, above that as a menu. |
| `SetSlider` | A value in a range. `live` for things you judge while you drag (volume, text size), not for things that are expensive to apply. |
| `SetField` | One-line text input. `placeholder`, `invalid`, `numeric` (mono face). |
| `SetRow` | THE repeating pattern: disc, title, one caption line, then value, chip, control, chevron. A row is its own card. |
| `SetCard` | A section: small-caps label, optional summary chip, rows beneath. No box. |
| `SetChip` / `SetPill` | Status: a rounded pill, a dot and a word. `tone` ok / warn / hot / dim. |
| `SetEmpty` | Nothing here yet (or an error). Disc, title, one line of what to do, the action. |
| `SetBanner` | Something went wrong on this page. `kind` warn or error. |
| `SetLink`, `SetKeycap` | Inline link; keycap such as "Ctrl F". |
| `SetTooltip`, `KitTip` | Tooltips (3.4). |
| `FocusRing` | The focus ring for a field (3.4). |

### 3.4 Tooltips and focus

- **Every icon-only control has a tooltip**, and it names the action and its
  key when it has one. Use `KitTip` inside the control:

  ```qml
  HoverHandler { id: hh }
  KitTip { hovered: hh.hovered; text: qsTr("Close"); kbd: "Ctrl+W" }
  ```

  It appears after 550 ms of hover, below the control (`side: "above"` for
  controls at the bottom), centred and nudged back inside the window.
  `SetTooltip` is the drawing underneath (28 px tall, optional key-cap).
- **Focus is always visible.** The keyboard focus ring is `Theme.focusW`
  (2 px, 3 px in high contrast) at `Theme.focusA`. A text field uses
  `FocusRing { anchors.fill: field; active: field.activeFocus }`
  (1 device pixel plus a faint halo, fading over `durQuick`). Never remove a
  focus ring to make something "cleaner".
- Tab order follows reading order. A modal traps focus; when it closes,
  focus returns to what had it before.

### 3.5 Accessible names

Every interactive item sets the accessible role and a name:

```qml
Accessible.role: Accessible.Button
Accessible.name: label.length > 0 ? label : Theme.a11yLabel(this)
Accessible.focusable: true
Accessible.onPressAction: press()
```

`Theme.a11yLabel(item)` walks up to the nearest ancestor with a `title` /
`label` / `text`, which is what a switch, slider or choice sitting inside a
row should use. Icon-only controls must have a name that matches their
tooltip. A purely decorative item is not focusable.

---

## 4. Behaviour every app follows

Nyxus is judged against Windows 11 and macOS: if a person would reasonably try
it there, it must work here. These rules apply to every app, widget and page.

### 4.1 Keyboard

| Key | Does |
|---|---|
| Tab / Shift+Tab | Move focus through controls in reading order |
| Arrows | Move within a list, grid, menu, tab strip or photo set (Left/Right in an image viewer go to the previous/next image) |
| Enter / Space | Activate the focused control; Enter opens the selected item |
| Esc | Cancel the innermost thing (see 4.5) |
| Ctrl+Z / Ctrl+Shift+Z (or Ctrl+Y) | Undo / redo where the app changes things |
| Ctrl+C / X / V, Ctrl+A | The usual |
| Ctrl+F | Find in the app |
| Ctrl+N / O / S / P | New, open, save, print where they apply |
| Ctrl+W, Alt+F4 | Close the window |
| F1 | Help at this app's page (`AppWindow` does this for you) |
| F2 | Rename the selection |
| F5 | Refresh |
| Delete | Move to Trash (or the app's equivalent), with an undo or a confirmation |
| Page Up / Down, Home / End | Scroll, jump |

System shortcuts (Super+Space launcher, Super+A flyout, Super+N pull-down,
Super+L lock, Super+E Files, Super+Tab task view, Print for screenshots,
Super+. emoji and so on) are defined in the Hyprland configuration and listed
in **Settings, Shortcuts**, which is the authority. Super+/ opens the key
cheat sheet. An app must not take a key combination that the system uses.

Every shortcut the app has is listed in the app's Help page and shown in the
tooltip or menu row of the thing it triggers.

### 4.2 Right-click

Right-click shows a context menu everywhere a person would expect one, using
`MenuCard`: on a file, on empty space in a list, on an item in a rail, on a
selected piece of text, on a widget, on the window header, on the desktop and
the bar. The menu names what was clicked, offers the real actions for that
thing (not a generic list), disables (not hides) what is unavailable with a
reason where useful, and is fully usable from the keyboard.

### 4.3 Drag and drop

- Anything that can be moved or copied can be dragged: files between
  folders and windows, text, images, list items to reorder, tabs.
- Show what will happen: a drop highlight on the target, a plain
  "Move" / "Copy" cue, and spring-loaded folders where Files supports them.
- A drop that cannot be accepted says so; it is never silently ignored.
- A drag must also have a keyboard or menu route (Cut/Paste, Move to...).
- Drag is not proof by reading code. It is tested by driving a real pointer
  in the fence (see `docs/dev/BUILDING.md`).

### 4.4 Undo

Anything the app does to the user's stuff that is not obviously confirmed
should be undoable: move, rename, new item, trash, edit. Show a notice with an
Undo action ("Moved 3 items. Undo") and bind Ctrl+Z. Files and the desktop do
this. If something truly cannot be undone, that is a reason to ask first
(4.8), not a reason to skip the notice.

### 4.5 Esc rules

Esc cancels the **innermost** thing and stops there: a text in edit, then a
menu or sheet, then a selection, then (only in viewers and utility windows) the
window.

- `AppWindow` closes on Esc only when nothing inside used it, and only for
  viewers and utility windows.
- **Document and working apps never lose their window to Esc.** Notes,
  Files, Calendar and Reader are opted out (`escKeeps` in `AppWindow.qml`);
  Esc there cancels a field, deselects or closes a sheet. They close with
  Ctrl+W, Alt+F4 or the close button.
- A modal sheet always closes on Esc, and Esc never confirms.

### 4.6 Empty, error and loading states

Every list, page and panel has all three, and each is designed.

- **Empty:** `SetEmpty`. Say what this place is for and what to do next, with
  the action as a button ("No notes yet. Create your first note").
- **Loading:** show that something is happening within about a quarter of a
  second (a spinner or skeleton, not a blank). Long operations show progress
  or a busy button (`SetButton.busy`) and cannot be started twice.
- **Error:** `SetBanner` or an error `SetEmpty`. Say what failed, why in plain
  words, and what the person can do. Never show a raw stack trace or an
  empty window where an error should be.
- **Unavailable:** a disabled control explains itself
  (`unavailableReason` on a `SetRow`; "Needs a network connection").

### 4.7 Real-result copy

A message announces what actually happened, after it happened. The shell's
`Run` singleton exists for this:

```qml
Run.copy(text,
         function ()    { say(qsTr("Copied")); },
         function (why) { say(qsTr("Couldn't copy: %1").arg(why)); });

Run.cmd(["nmcli", "radio", "all", "off"], onOk, onFail);
```

`Run.cmd` starts a command and calls `onOk()` on exit 0 or `onFail(reason)`
otherwise, where the reason is the tool's own last stderr line or
"`<tool>` is not installed". Never use `Quickshell.execDetached` for something
whose result you then announce: it is fire-and-forget, a missing tool or a
failure is invisible, and the screen will lie.

- Never write "Done" or "Saved" before you know.
- Never swallow a failure. "Couldn't check" is not "none found".
- Never silence stderr (`2>/dev/null`) on a check whose result you report.
- A return value is not proof; check the actual effect (file exists, state
  changed) before saying it worked.

### 4.8 Confirm before you destroy

- Destructive or irreversible actions (delete, overwrite, format, reset,
  kill, empty trash, unpair, forget) ask first, using `AskSheet` (or
  `AppSheet`) with a named verb ("Delete 3 files", never "OK").
- A destructive choice is marked `danger` and asks **twice** (the button arms
  on the first press). It is never the default choice, and Enter alone must
  not confirm a destructive action.
- Prefer reversible: Trash instead of delete, a snapshot before a change,
  a backup file before overwrite (`settings.json.bak-...`).
- **Never delete anything without being told to, per time.** This applies
  to code and agents as well as users: no "cleanup" pass removes user files,
  records, logs, models or backups. Say what you would remove and wait.
- Saving never overwrites silently: a new file name or a confirmation.

### 4.9 Settings

If a user would reasonably want to switch or tune a behaviour, it gets an
entry on a Settings page, not a hidden constant. Settings are read through
`Prefs` and written through `SettingsStore` (see `docs/dev/APP-GUIDE.md`).
Settings write on change, apply live where possible, and every page has a way
back to the default.

### 4.10 Depth

Nothing minimal. Every app and widget ships with the fullest useful version
of itself (a Weather app has hourly, a 7-day forecast, multiple places, rain
and wind, not just today's temperature). Restyling alone is not a finished
app. Widgets enrich their *content*; they never touch the signature glass.

---

## 5. Writing style for UI text

Plain, short, specific, in the user's language.

- **Sentence case.** "Move to Trash", not "Move To Trash". Small-caps labels
  are a style applied by the component, not typed in capitals.
- **Say the verb.** Buttons name the action: "Delete 3 files", "Keep
  running", "Force quit", "Save changes". Never "OK", "Yes", "Submit".
  Cancel is "Cancel" (or "Keep it" where cancel is ambiguous).
- **Say what happened, what it means, what to do.** "Couldn't connect to
  home-wifi. The password may be wrong. Check it and try again."
- **No blame, no jargon, no codes.** Not "Error 127", not "Failed".
  Put the technical detail on a second, quieter line (`detail`).
- **Numbers and units** are concrete: "3 files, 4.2 MB", not "some files".
  Use the numeric face for values that change.
- **Ellipsis** (the single character) means "this opens a choice or more
  input" ("Rename...") and nothing else. Use proper typography: real
  apostrophes and ellipses, a non-breaking space before units.
- **Empty and loading text is a sentence**, not a word: "Nothing copied yet.
  Copy something and it will show up here."
- **Tooltips** name the control and give its key: "Close   Ctrl+W". They do
  not repeat the visible label.
- **Titles** name the place, not the technology.
- The system's own voice (small, uppercase, wide-tracked) is for things the
  system says about itself, never for user content.
- No emoji in UI chrome. No exclamation marks except in rare genuine
  celebration.
- Don't ship placeholder text, "Lorem ipsum", or test strings, even
  briefly.

---

## 6. Accessibility

Accessibility is part of the definition of done, not a later pass.

- **Names and roles** on everything interactive (3.5).
- **Keyboard:** everything reachable and operable without a pointer, in a
  sensible order, with a visible focus ring.
- **Text scale:** all type through `Theme.tXxx` / `Theme.typePx` so the
  user's font size and text scale (Settings, Accessibility) apply. Test at
  1.5x: nothing may clip, overlap or become unreachable. Prefer layouts that
  wrap or scroll to fixed sizes.
- **Reduce motion:** motion durations are tokens and are zero under
  `Prefs.reducedMotion`. State changes must still be visible without
  animation.
- **High contrast:** `Theme.highContrast` thickens the focus ring and
  lifts text and surfaces; do not defeat it with hard-coded colours.
- **Contrast:** text on any surface meets 4.5:1 (3:1 for large text and
  icons that carry meaning). `textDim` is for secondary information only.
- **Not colour alone:** state is also a word, icon or shape.
- **Hit targets** are at least 24 px (32 px for primary controls); give small
  glyph buttons a larger hit area than their drawing.
- **Time:** nothing that matters disappears on its own faster than it can be
  read; notices that carry an Undo stay long enough to use it.
- **Sound** is never the only signal.

---

## 7. Internationalisation

- **Every user-visible string** is wrapped in `qsTr("...")`. No concatenated
  sentences: build one translatable sentence with placeholders, since word
  order differs between languages.

  ```qml
  qsTr("%1 min ago").arg(minutes)        // good
  qsTr("Moved ") + n + qsTr(" files")    // bad: cannot be translated
  ```

- **Plurals use `%n`**, never `n === 1 ? ... : ...`:

  ```qml
  qsTr("%n event(s)", "", count)
  ```

- **Dates, times and numbers** use the locale (`Qt.formatDateTime`,
  `Qt.locale()`), never a hard-coded format for display. Respect the user's
  12/24 hour and first-day-of-week settings.
- **Layouts must survive longer text** (German and French run 30 to 40%
  longer) and right-to-left languages: use anchors and layouts, not fixed
  offsets; icons that imply direction mirror.
- **Do not translate**: file paths, command names, brand names, key names in
  a key-cap that are literal.
- Translations live in `quickshell/i18n/` (`nyxus-shell.pot` and the
  per-language `.po` / `.qm` files). A new string with a new meaning gets a
  disambiguation comment.
- Sizes come from `Theme.typePx`, never a bare pixel number (section 1.4),
  because text that scales must still fit.

---

## 8. Do and don't

| Do | Don't |
|---|---|
| `color: Theme.textMuted` | `color: "#c9d0e8"` |
| `font.pixelSize: Theme.tBody` | `font.pixelSize: 13` |
| `duration: Theme.durQuick` | `duration: 150` |
| `anchors.margins: Theme.s6` | `anchors.margins: 15` |
| `SetButton { danger: true; text: qsTr("Delete 3 files") }` | A red custom rectangle labelled "OK" |
| `AskSheet` with named choices and no default on a destructive one | A plain `Dialog` with "Yes / No" |
| `Run.cmd(argv, onOk, onFail)` then say the real result | `execDetached` then show "Done" |
| An empty state with a sentence and a button | A blank panel |
| `Accessible.name` on an icon button, plus a `KitTip` | An unnamed icon |
| `qsTr("%n file(s)", "", n)` | `n + " files"` |
| Esc cancels a field, then a sheet, then deselects | Esc closes the Notes window with unsaved text |
| Trash plus an Undo notice | A permanent delete without asking |
| Wrap text with `elide` or a wrap mode and a width | A label that spills past its card |
| Add a setting for a behaviour people will want to tune | A buried constant |
| Build the whole app with the kit | Re-draw a switch "just for this page" |
| Keep the layered glass on a new surface | A flat, opaque, off-theme panel |
| Test the thing by using it (a real pointer in the fence) | Say "done" because the code looks right |

---

## 9. Before you call it finished

A surface is not finished until it passes this list. One screenshot is not
proof; check the states.

- [ ] Wears the layered look; no raw colour, size, duration or spacing literal.
- [ ] Interface colours are `Theme` tokens; content colours are named constants.
- [ ] Empty, loading, error and unavailable states exist and read well.
- [ ] Works with the keyboard alone; focus is always visible; Esc behaves.
- [ ] Right-click menu where a person would expect one; drag and drop where
      it makes sense; undo for changes.
- [ ] Destructive actions ask first and are not the default.
- [ ] Every message is the real result (`Run`), never assumed.
- [ ] Icon-only controls have a name and a tooltip.
- [ ] Strings are `qsTr`, plurals use `%n`, nothing breaks at 1.5x text or in
      a longer language.
- [ ] Reduce motion and high contrast are respected.
- [ ] Alignment and overflow checked at the minimum window size.
- [ ] Anything the user would tune has a Settings entry.
- [ ] It is the full-featured version of itself, not a thin restyle.
- [ ] Proven by using it, in the real shell or the fence, not by reading code.
