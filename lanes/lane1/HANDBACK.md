# LANE 1 (FOUNDATION) HANDBACK — part 1: theme binding + the shared icon drawing (+ the layout check)

Branch `lane/1-foundation` (worktree `msi:~/.nyxus/agent-state/scratch/suxyn-build/lanes/lane1`), base `ff0dbbf`.
Harness `msi:~/.nyxus/agent-state/scratch/suxyn-build/pv-lane1`. Proof copies are in `pv-lane1/proof/`.

## Commits
| sha | what |
|---|---|
| `a66d7a8` | layout-audit: `SetRow.layoutFaults()` now measures what is DRAWN (`LayoutAudit.js`); `layoutPending()` |
| `bec1628` | icons: `SetGlyph` (system icon, both tiers, by name) and `SetAppIcon` (app tier); `SetIcons` EXTRA + ALIAS; `LookIcons` missing-icon fix; icon tokens in Theme |
| `ea958bf` | kit: SetButton glyphs through SetGlyph; SetSpark fill on the alpha ladder |

## How lanes call the icons (full text: `lanes/lane1/KIT.md` §1)
- System icon, any size: `SetGlyph { name: "<name>"; size: <px>; color: <Theme token, optional> }`. At 20 px and under it draws the glyph alone; above 20 it draws the disc. The caller never chooses.
- App icon: `SetAppIcon { icon: app.icon; name: app.name; size: Theme.s10 }`.
- Your old names already work. Every name these surfaces used resolves to a house drawing (IconGallery PV-TEST PASS, 96 names):
  - the flyout's `symMap` keys;
  - the widget column's weather names;
  - the Start's place names ("Home", "Downloads"…) and the freedesktop file kinds;
  - the power card's lock / sleep / hibernate / logout / restart / shutdown.
  - Two flyout keys must be renamed, because the house set already uses those names for other drawings: `"down"` → `"chevd"` (chevron) and `"card"` (sound card) → `"chip"`.

## Evidence
- `proof/IconGallery.png`, `proof/IconGallery-magma.png` are the 2x **before | after** sheet for the owner.
  - Each of the 96 names is shown as: the file the surface loads today (tinted), then SetGlyph at 16, 20 and 32 (disc).
  - Rendered in both looks. Grammar 9b rule 3 needs his approval of this sheet before a live icon is replaced.
- `proof/IconTiers*.png` shows the three tiers on the approved glass, both looks:
  - every ink (textBase, textMuted, textDim, accent, tealGlow, ok, warn, danger);
  - the app tier (house icon, outside logo, letter plate, broken link, file marks).
- `proof/GlyphMeasure.{ice,magma}.txt` (measured in device px at 2x; logical px below):

  | Tier | Size | Line | Ring |
  |---|---|---|---|
  | Small | 16 | 1.40 | none |
  | Small | 20 | 1.75 | none |
  | Disc | 22 | 1.44 | 0.9 |
  | Disc | 32 | 2.10 | 1.1 |
  | Disc | 48 | 3.14 | 1.7 |

  - Ink equals Theme.textBase exactly: (237,241,255) on Glacier, (255,248,245) on Magma.
  - The ring is violet at the top on Glacier and ember (255,125,64) on Magma.
  - `SetDisc` and `SetGlyph` give identical numbers for the same name.
- Regression: 9 scenes × 2 looks, base `ff0dbbf` against this tree (`shots/base`, `shots/now`, `rmse.py`).
  - 17 of 18 renders: 0 px different.
  - StartLive Glacier: 716 px different. That is run-to-run noise: the same files rendered twice differ by 506 px in the same region.
- Layout check: `proof/LayoutAuditTest-OLD/NEW-magma.*`.
  - OLD SetRow: all five broken rows report no fault.
  - NEW: all five are reported; 10/10 PV-TEST PASS.
  - AuditPage (new check) over SetHomeLive home / display / network: 14 / 5 / 9 rows, 0 false faults.

## Theme binding: what is left, by lane (CHANGE REQUESTS)
Sources:
- the lead's `colour-sweep.md`;
- my greps for icon tinting, icon fonts, `iconPath`, `NyxIcon`, and look-fixed palette use. `paintLayers.glacier[n]` follows the look (Theme swaps it); only `paintLayers.magma[n]` is fixed ember.

### Lane 1 (mine): done or justified
- The literal colours in my files are converted:
  - SetSpark: bare 0.25 → aRim;
  - SetIcons.js: `#000000` removed.
- `SetIcons.js:190` (NYXUS-Dark path) is removed: it was dead code.
- `LookIcons.qml:24,27` stay. They are the house Magma overlay's own folders, read once to know which names that theme draws. This IS the shared app-tier lookup; no surface names a file.
- SetTile, SetStone, SetNavItem, SetHubDock, SetTab, SetChromeBtn, SetTooltip are loaded by nothing (0 users), so I did not convert them.
- OPEN, mine: the fine pane shader's crown highlight is a literal cool white `vec3(0.82, 0.88, 1.00)` (`shaders/fine/pane.frag.qsb`).
  - It draws a cool 2 px top light on every redesigned surface on Magma too.
  - I found its exact source: `scratch/polish-1127/p27-dither/tree/shaders/pane.frag` compiles byte-identical to the committed qsb.
  - To bind it: a `crownTint` uniform plus a Theme token. Glacier keeps (0.82, 0.88, 1.00) exactly; the Magma value is a visible change on every passed surface.
  - So it waits for your word (see OWNER below).

### Lane 2 (Settings)
1. `Settings.qml:1069`, search hits: a Font Awesome character is drawn as text (`font.family: Theme.fIcon`). Replace the Text with
   `SetGlyph { Layout.preferredWidth: 18; name: SetIcons.pick("", hit.modelData.glyph, hit.modelData.label, ""); size: Theme.iconMenu; color: Theme.textMuted }`.
2. `Settings.qml:747`: change `NyxIcon { name: "x"; size: 16 }` to `SetGlyph { name: "x"; size: Theme.iconMenu; color: <same colour> }`.
3. `Settings.qml:1127`: `Qt.rgba(0, 0, 0, 0.45)` → `Qt.rgba(0, 0, 0, Theme.aRule)` (neutral scrim, ladder alpha).
4. `SetPageCursor.qml:206`: `Qt.rgba(0, 0, 0, 0.85)` → `Qt.rgba(0, 0, 0, Theme.aFocus)`.
5. `SetPageStartup.qml:160`: `Quickshell.iconPath(name, true)` → `LookIcons.path(name)`. This gives the look's icon and "" for a missing one; iconPath's check is ignored in qs 0.3.2.
6. `SetPageDrives.qml:402,404,420,537` use `paintLayers.magma[0|5]`: ember in both looks. Unless that is the destructive family on purpose, use `Theme.warn` / `Theme.danger`.
7. `Settings.qml:204` `magmaMark` = `paintLayers.magma[5]` (fixed ember). Same question.
8. `Settings.qml:538-563` `audit()`: replace the body with
   `var r = LayoutAudit.page(win.contentItem); return JSON.stringify({ rows: r.rows, width: Math.round(win.width), height: Math.round(win.height), faults: r.faults, pending: r.pending });`
   and add the import `import "LayoutAudit.js" as LayoutAudit`. page() also checks headings, summary chips, SetCard backgrounds and instrument faces, and says what is still loading.

### Lane 3 (Start)
1. `StartCard.qml:109-140`, `:382` (LookGlyph: Adwaita files + MultiEffect colorization), `:459-460`, `:1007`:
   - replace the body of `LookGlyph` with `SetGlyph { anchors.centerIn: parent; name: lg.file; size: lg.size; color: lg.tint }`;
   - pass NAMES instead of file paths: the place name itself ("Home", "Downloads", "Documents", "Pictures", "Projects", "Desktop", "Music", "Videos"; any other folder → "folder-symbolic"), the file kinds ("image-x-generic-symbolic", "audio-x-generic-symbolic", "video-x-generic-symbolic", "package-x-generic-symbolic", "x-office-document-symbolic", "x-office-spreadsheet-symbolic", "x-office-presentation-symbolic", "text-x-generic-symbolic"), "preferences-system-symbolic", "system-lock-screen-symbolic";
   - delete `symbolicDir`.
   - Your §5 asks: "Projects" is the hand-drawn folder-projects glyph; presentation is the new `slides` glyph; Videos is `film` (a film strip, not `cam`).
   - Also drawn as text: the magnifier "⌕" → `SetGlyph { name: "search" }`, "‹" → `"chevl"`, "›" → `"chev"`.
2. `StartCard.qml` `component AppIcon` (l.301-370): replace it with `SetAppIcon { icon; name; mark; size }` (the same code, extracted).
3. `StartCard.qml:978` and `Launcher.qml:2682`: a mask rectangle `color: "black"` → `Theme.voidBase` (only alpha counts in a mask).
4. `Launcher.qml:558-563, 898, 928-953, 2745-2746, 2762, 2815-2816` draw Font Awesome characters. Where any of these is still drawn on the redesigned Start, use `SetGlyph { name: SetIcons.faGlyph(<char>) }`. `Launcher.qml:83` `magmaInteractive` = `paintLayers.magma[0]` (fixed ember).

### Lane 4 (flyout, menus, toasts, OSD, dialogs, widgets, app chrome)
1. `FlyCard.qml:39-105` + `component Glyph` (l.~228-256, the Image + icontint ShaderEffect):
   - replace the component body with `SetGlyph { anchors.fill: parent; name: g.name; size: g.size; color: g.color }`;
   - delete `symDir`, `symMap` and `sym()`;
   - rename the calls `"down"` → `"chevd"` and `"card"` → `"chip"`.
2. `WidgetColumn.qml:290-330`: the same.
   - OWNER CALL: the weather card's 48 px condition icon. Under SetGlyph it becomes a 48 px DISC (grammar 9d: above 20 is the disc, no exceptions). The approved FxWidgetColumn shows a bare FILLED Papirus cloud. Keep the file until he rules.
   - `:267`, `:558`: `Qt.rgba(1,1,1,0.08|0.07)` → `Qt.rgba(1, 1, 1, Theme.aFaint)` (neutral, ladder alpha).
3. `PowerCard.qml` (your branch): the `symMap` Papirus paths → `SetGlyph { name: "lock" | "sleep" | "hibernate" | "logout" | "restart" | "shutdown" }`.
4. `OsdGlyph.qml`: its three extra glyphs are now in the house set. SetIcons.EXTRA `mic`, `mic-off`, `sound-off` are the same commands, with one difference: the mic-off slash is `P 4,3 20,21`, as yours.
   - `OsdGlyph` → `SetGlyph` gives one rendering. Check the size: OsdCard's `glyphSize` above 20 would turn it into a disc.
5. One rendering per surface: `NyxIcon` → `SetGlyph` (same name, size, colour) in:
   - `MenuCard.qml:535`;
   - `ToastCard.qml:403`;
   - `AppWindow.qml:413, 434, 492`;
   - `AppNav.qml:68`;
   - `AppRow.qml:58`.
   - MenuCard's own `SetIcons.smArtUrl` / `glyphSmUrl` Images are the same pipeline and may stay, or become SetGlyph.
6. `PullDown.qml:244, 501`, `TogglePill.qml:324, 371, 382`, `SliderRow.qml:43`: Font Awesome text → SetGlyph (`SetIcons.faGlyph(ch)` maps it).
7. `Osd.qml:143` `markHot` = `paintLayers.magma[5]` (fixed ember in both looks): `Theme.danger` or the destructive family? `appkit/AskSheet.qml:141` is already fixed by you (Theme.warn).

### Lane 5 (apps)
1. Icon by path or iconPath:
   - `Files.qml:2168, 2396` (Drag.imageSource), `:2927`; `TaskView.qml:662, 687`; `CrystalGem.qml:47`: apps → `SetAppIcon`, or `LookIcons.path()` where only a URL is needed (a drag image).
   - `ArcadeLibrary.qml:159`, `ArcadeWheel.qml:114` (`floor-art/controllers/*.svg`) are app artwork, not icons: no change.
2. Font Awesome text → SetGlyph: `Files.qml:1584-1966` (toolbar marks, a FA→name table already exists at :1584), `:2102`, `:2358`; `Clipboard.qml:188, 294`; `EmojiPicker.qml:334`.
3. NyxIcon → SetGlyph: `Weather.qml` (2), `ClockApp.qml` (2), `Store.qml` (1), `Screenshot.qml` (1).
4. Look-fixed `paintLayers.magma[...]`: `MeterRow`, `CellMeter`, `CellSpark`, `Sysmon`, `UsbDock`, `Notes`, `CalendarApp`, `AppPreview`, `Viewer`, `TaskView`, `Store`, `Screenshot`, `ReminderFace`, `RecordHud`, `Reader`, `Media`, `MediaCrest`, `Help`, `Hardware`, `ClockApp`, `Clipboard`, `Brain`, `Archive`, `ArcadeLibrary`.
   - Grep each for `.magma[`. Each one is either the danger family on purpose or a Magma colour shown on Glacier.
5. `FrostedGlassCard.qml:48-59`: MultiEffect colorization with `root.rim / root.accent`. Check that those are tokens.

## Interaction tested (harness, QtTest)
- Layout check: a real pointer resting on a cut-caption row (`mouseMove`, 1.2 s).
- Every glyph name resolving: IconGallery PV-TEST.
- SetKitTest 18/18 PASS in both looks on this tree (new SetRow, SetButton, SetIcons).
- NOT tested: any surface using SetGlyph (none is switched yet); the live MSI; the Alienware.

## DECIDED FOR YOU
1. **"Off" glyphs** are the drawing plus one slash, as the approved OSD mic-off. **Level glyphs** (Wi-Fi 0-2, low volume) draw the unreached part faint (`Theme.aGlyphFaint` 0.35).
2. New glyphs, all in the house language:
   - `hibernate` → `flake` (a snowflake);
   - `logout`: a door with an arrow;
   - profiles: power-saver → `leaf`, balanced → `gauge`, performance → `bolt`;
   - `Videos` → `film`;
   - presentation → `slides`.
3. Two old flyout names are **not aliased**, because they would hide the house glyphs of the same name. `down` is the house down-arrow, `card` is the house card; the flyout renames its two calls.
4. `LookIcons.path` returns "" for a name no theme draws. The Start already falls back to the letter plate on "". Before, a missing app icon showed the theme's crossed "missing" disc on a plate.

## OWNER / BLOCKED
1. Grammar 9b rule 3: the before/after sheet (`proof/IconGallery*.png`) needs his approval before Lanes 3 and 4 replace live icons.
2. Weather 48 px icon: a disc (9d) or a bare outline glyph (an exception to 9d). SetGlyph has no bare-large mode, by the rule.
3. Magma pane crown: the cool 2 px top light on every redesigned panel (above). Do we keep it, or make it warm on Magma?
4. (Withdrawn in part 2: I was wrong here.) There is ONE destructive family in the kit. SetButton's danger draws `Theme.danger` red, the same as the menus. Its `markDanger` / `markDangerCap` properties (`paintLayers.magma`) are leftovers that nothing reads.
5. SetRow's hover tip NEVER shows. Its Timer sets `shown` in onTriggered, and onRunningChanged clears it at once. Lead: do not change yet.


---

# PART 2 (end of run): the layout check, the kit proven, OVERLAP, tokens

## Commits after part 1 (branch `lane/1-foundation`)
| sha | what |
|---|---|
| `9fb4404` | theme: 24 `inst*` tokens for Lane 5 (FaceKit's per-look literals). Values unchanged; TokenDump checks all 24 in both looks |
| `5646aa1` | layout-audit: a row of 0 px is a fault; a row reports another row's parts over its card |
| `d58723c` | OVERLAP.md: this kit vs the parallel pieces on redesign/rollout 4f0b95b, measured |
| `52b399f` | kit: StartSlab's floor alpha reads `Theme.floorAlpha` (it was a literal 0.90; 0 px change) |
| `f125a11` | kit: every control works from the keyboard and the pointer (KitTest 56/56, both looks); 4 dead ends fixed |
| `b4f8c03` | glass: GlassEdgeFine's three colour pools are tokens (`glassPoolA/B/C`); at most 1 count in a few hundred pixels |
| `8ec1f26` | harness: KitGallery |
| (this) | KIT.md sections 3-6, this hand-back |

## Job 3: the shared components, proven
- **KitTest** (`harness/KitTest.qml`): 56 checks, PASS in Magma and Glacier.
  - Logs: `pv-lane1/proof/KitTest*.qs.log`.
  - It drives every control with the pointer and the keyboard: toggle, choose, drag, track click, wheel, type, Enter, right-click menu, Tab reachability, focus ring and hover.
  - Focus ring and hover are proven by PIXELS: the control's box plus 8 px, grabbed before and after, must differ.
- First run: 53/56, and three test flaws hid more. **Real dead ends found and fixed (all in my files):**
  1. **Value pill list**: Space opened the list, and then no key could move in it, pick from it or close it. Now Up / Down / Enter / Esc work; closed, Up / Down step the value.
  2. **No Settings text field was reachable by Tab** (a TextInput is outside the Tab chain by default).
  3. **Right-click on a switch / button / slider / choice in a row did nothing.** The row now opens its menu; a text field keeps its own menu.
  4. **An ON switch had no hover feedback.** Now one rung up under the pointer in both states. Rest values unchanged.
  5. Keypad Enter did not activate a button.
- **KitGallery** (`proof/KitGallery*.png`): every control in every state a property can set, both looks.
  - States shown: the glass levels, rows, chips, banners, segmented and value pills (one open), switches, sliders, fields (placeholder, numeric, invalid), buttons (plain, main, ghost, small, glyph, busy, done), destructive at rest and ARMED, index rows.
- Regression after every kit change: SetKitTest 18/18 both looks; LayoutAuditTest 10/10; SetHomeLive ×3, FlyLive, MenuLive, ToastLive, WidgetLive both looks 0 px different. The exceptions:
  - the glass-pool binding (≤1 count, QColor's 16-bit channels feeding the dither);
  - a caret blink in SheetLive.
- NOT measured against StSettingsHome / StartCanon (the lead: those frames are being replaced).

## The three known open points
1. **Three-button dialog buttons smaller:** not SetButton.
   - Lane 4 found the cause: AskSheet set `small: true`.
   - SetButton's sizes are `Theme.instBtnH` 32 and `instBtnHSm` 24, so small IS shorter, as designed.
2. **The Settings window's cool inner edge.** Facts I could check without touching the live session:
   - Everything the Settings window draws itself (StartSlab: PaneFine, GlassEdgeFine, MirrorEdgeFine) takes its colours from look-bound tokens, with ONE exception: the PaneFine crown, a literal cool white (0.82, 0.88, 1.0) × 0.42 on the top 2 px. That is the top edge only.
   - The Files window (AppWindow: the bar's GlassEdge + a `lookSeam` hairline) has no cool literal.
   - The compositor (MSI live config: `~/.config/hypr/lua/init.lua` → nyxus-cometfire), read-only:
     - `col.active_border` is ice cyan / pale glacier `rgba(7fe8ff)` / `rgba(b7e6f2)` at 45° in BOTH looks;
     - the focused window's shadow is ice cyan `rgba(7fe8ff3d)`, range 18, offset 0 6;
     - `rounding 18` (power 2.0), while the shell windows' own corner is r3 = 22.
     - Every window gets these, which matches "Files measures the same".
   - The approved renders had no compositor. So the cool edge is most likely the compositor's glacier border and bloom, plus the 4 px corner mismatch, plus (top only) the crown.
   - NOT proven: proving it needs a live capture with those options read (`hyprctl getoption decoration:shadow:color`, `general:col.active_border`), which is the lead's to do. Nothing changed.
3. **Plate ground lightness on Magma against the approved plate:** not measured, because StartCanon is being replaced.
   - Measured instead: SetAppIcon's plate tokens on Magma are `plateTop #563b16`, `plateMid #2b1f13`, `plateFoot #0d0b0a`, `plateEdge` tealGlow @ 0.10 (`proof/IconTiers-magma.png`).

## Found on the way (for the lead)
- **redesign/rollout 4f0b95b's Theme.qml breaks Settings Home** (`proof/SetHomeLive-theme4f0b95b-magma.png`).
  - 15 dropped tokens are still read 63 times.
  - The Account and Protection rows resolve to 0 px and draw over the next card; 34 × "Unable to assign [undefined] to int" in SetRow.
  - The new check reports it: `proof/AuditPage-home-theme4f0b95b-magma.qs.log`.
- **LookIcons.path()** returned `image://icon/<name>` for an unknown app (qs 0.3.2 ignores `check`). Fixed in bec1628. Their AppPlate has the same bug.
- **SetRow's hover tip never shows** (Timer onRunningChanged clears what onTriggered set). Not changed, by order.

## CHANGE REQUESTS (in addition to part 1)
- **Lane 2:** `Settings.qml` audit() → `LayoutAudit.page()` (part 1, item 8). Lane 2 should re-run its 54 pages with the new check after the data lands (`pending` empty).
- **Lane 4:**
  - nothing new;
  - their DlgTest stand-in DiagnosticBus needs `logButton`, as mine now has (harness only).

## DECIDED FOR YOU (part 2)
1. The value pill's list takes the keyboard (Up / Down / Enter / Esc), and Up / Down step the value when the list is closed, as a native drop-down does.
2. A right-click on a row's switch / button / slider / choice opens the row's menu (it did nothing). A text field keeps its own menu.
3. An on switch brightens under the pointer (fill 0.85 → 1.0); an off switch's ground goes aRim → aHover.
4. The glass pool colours and StartSlab's floor alpha are Theme tokens with unchanged values.

## NOT TESTED (said plainly)
- Anything on the live MSI or the Alienware (never touched).
- A real pointer or keyboard: QtTest events in the fenced harness only.
- Screen readers and touch.
- The value pill's list near the bottom of a window (the flip-up path).
- Danger disarm after 4 s.
- The new SetGlyph in any surface (no surface uses it yet).
- Settings pages other than Home / Display / Network under the new layout check.

## OWNER / BLOCKED (part 2)
1. Approve the icon before/after sheet (part 1).
2. The weather card's 48 px icon: a disc or an exception to 9d.
3. The pane crown on Magma (cool white).
4. Who owns the live tree (OVERLAP.md): one kit, with HoverWash / FocusRing / Presence taken in (their colour: plumGlow or the accent?).
5. The floor value: 0.90 (grammar 1c, measured) or 0.95 (their commit says "owner"). It is now one token.
6. BorderPulse rim tokens: not added (lead, by the owner's word).
