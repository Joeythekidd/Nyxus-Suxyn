# OVERLAP.md: Lane 1's shared kit vs the parallel pieces committed to redesign/rollout (ff0dbbf..4f0b95b)

Facts and measurements only, no merging. Lane 1 = branch `lane/1-foundation` (base ff0dbbf).
"Theirs" = the 37 commits 14:41-15:xx on `redesign/rollout`, at 4f0b95b.

How I measured:
- Their files were copied read-only into my harness as `RefGlyphIcon`, `RefAppPlate`, `RefCanonEdge` and `RefSurfaceFloor` (pv-lane1/shell). Their Theme tokens that my Theme lacks were written in as their values (edgeGlaze 1.0, floorAlpha 0.95, …).
- Scene `OverlapCompare` (lanes/lane1/harness) renders both side by side, same look, same 2x scale, both looks.
- Pictures: `pv-lane1/proof/OverlapCompare.png` (Glacier) and `OverlapCompare-magma.png` (Magma).
- Line weights from `measure-glyphs.py`, in logical px.

## 0. Theme.qml (theirs replaced it from a stale copy)
- **Lost: 17 tokens.**
  - wStart, gramRowCompact, gramRowBase, gramRowRoomy, gramRowHero;
  - heroScriptMul, tHero, opticalScript;
  - lhHero, lhDisplay, lhTitle, lhHead, lhLabel;
  - plateTop, plateMid, plateFoot, plateEdge.
  - At 4f0b95b, **15 of them are still read 63 times**: StartCard, MenuCard, OsdCard, WidgetColumn, SetRow, SetBanner, Settings, SetPageDisplay, ToastCard.
  - An undefined token is a silent warning, not an error.
  - Rendered in the harness: Settings Home with their Theme logs 34 × `SetRow.qml[125]: Unable to assign [undefined] to int`.
  - The Account and Protection rows (`implicitHeight: Theme.gramRowHero`) collapse to **0 px**, and their text, disc and chip draw over the section label and the next card (`proof/SetHomeLive-theme4f0b95b-magma.png`).
  - The new layout check reports it: 4 faults (`proof/AuditPage-home-theme4f0b95b-magma.qs.log`).
- **floorAlpha 0.90 → 0.95.**
  - Only their `SurfaceFloor` reads `Theme.floorAlpha`. `StartSlab`'s own `floorAlpha` property is a literal 0.90 in both trees, so the 0.95 does not reach any StartSlab.
- **Added: "POLISH PRIMITIVES" tokens.**
  - Timing: `durHover 120`, `durOpen 160`, `openRisePx 6`.
  - Alphas: `hoverWashA = aWash`, `hoverSheenA 0.14`, `pressDimA 0.16`.
  - Focus: `focusRingW 1`, `focusRingGap 2`, `focusRingA = aFocus`, `focusRingHaloA = aRim`.
  - Greeting: `greetGlowA 0.13`.
  - The widget canon as numbers: `edgePaintMid 0.34`, `edgeGlaze 1.0`, `edgeBleed 1.0`, `edgeEdging 0.85`, `edgeMirrorDepth 10`, `edgeMirrorStrength 0.46`, `edgeSeamA 0.45`, `edgeSeamHoverA 0.85`.
  - Colours: `edgeSeam`, `pressDim`; and `hoverWash`, `focusRing`, `focusRingHalo`, `greetGlow`, all from **`plumGlow`**: salmon #ffa07a on Magma, rose #d765a2 on Glacier.
  - Against the grammar's motion table (§7: hover `durQuick` 150, rise `durRise` 340, sink `durSink` 200, `riseDist` 14), these are new, different numbers.
- Lane 1's tokens not in theirs:
  - icon tiers: `iconSmallMax`, `iconMenu`, `iconRow`, `iconIndex`, `aGlyphFaint`;
  - the 24 `inst*` instrument tokens (Lane 5);
  - the 17 lost tokens above, which Lane 1 keeps unchanged.

## 1. System icons: `GlyphIcon` (theirs) vs `SetGlyph` (Lane 1)
| | GlyphIcon | SetGlyph |
|---|---|---|
| Drawing | `NyxIcon`: Canvas, pixel-snapped, square caps, mitre joins | SVG (the menus' and Settings discs' pipeline), round caps |
| Glyph set | the 88 NyxIcons + `mail` | the 88 + 31 added (Wi-Fi levels, off states, mic/mic-off/sound-off as the OSD draws them, headphones, speaker, gamepad, record, stop, fullscreen, window, picker, eject, profiles, film, slides, fog, cloud-sun/moon, storm, logout, flake, chevl/chevu) + the 32 hand-drawn small glyphs and 39 hand-drawn discs (SetDiscArt) |
| Line at 16 px | **1.00 px**, 0 soft-edge pixels (hard) | **1.40 px**, 1 AA pixel each side: the same as the approved menus (`MenuCard`) |
| Default ink, small tier | **`Theme.tealGlow`**: amber on Magma, cyan on Glacier | **`Theme.textBase`**, the ink of the approved menus and of 9c3's table ("Small glyphs: Theme.textBase; accents tealGlow") |
| Disc 32: ground | flat `voidBase` @ 0.70 | radial `surfaceBase` → `voidBase` (the approved discs) |
| Disc 32: ring | 1.5 px, at the outer edge (64 × 64 device px) | 1.1 px, r 29/32 (60 × 60 device px), the st-icons ring |
| Disc 32: glyph | the 16 px painter glyph, **1.00 px** line | the hand-drawn disc where one exists; else the house glyph at about 34 of 64, **2.10 px** line |
| Tier switch | `ring: size > 20`, and a caller may set `ring: false` at any size | fixed at `Theme.iconSmallMax` (20), no override (9d "no exceptions") |
| Unknown name | `gear`, silently | `gear` + a log warning |
| Old Papirus / Adwaita names | the flyout's own `glyphMap` (FlyCard) | resolved inside (`SetIcons.ALIAS`): flyout 59, widgets 16, Start 22, power 6 |

The flyout states, as each draws them (their FlyCard glyphMap → their glyph):

| Flyout name | Theirs (glyphMap → glyph) | SetGlyph |
|---|---|---|
| mic, mic-off, headphones, speaker, all four volume states | `sound` (one speaker) | each its own drawing |
| wifi-0..4, wifi-off | `wifi` | levels drawn faint; off = slashed |
| bt-off | `bt` | slashed |
| dnd | `bell` | `bell-off` (slashed) |
| airplane | `net` (two arrows) | the hand-drawn airplane |
| record | `cam` | `record` |
| stop | `x` | `stop` |
| pad | `grid` | `pad` |
| eject | `up` | `eject` |
| picker | `brush` | `picker` |
| screen | `display` | `screen` |
| power-saver | `battery` | `leaf` |
| balanced | `chip` | `gauge` |

Their own comment: "A state the stroke set has no second drawing for (off, muted) is said by ink and the row's own text."

What the owner would see:
- Small glyphs thinner and crisper, in the accent colour (amber on Magma) instead of the white ink of the approved menus.
- Discs with a smaller, thinner glyph and no hand-drawn icons.
- Muted / off / level states that look the same as on.
- A row of GlyphIcon beside MenuCard's glyphs shows two line weights. A verifier already failed a menu on exactly that (rollout §6, round 3).

A single kit would keep:
- from SetGlyph: the drawing and weights, the textBase ink default, the hand-drawn discs, the state glyphs, the old-name resolution;
- from GlyphIcon: `mail` (worth adding to the house set), and the shorter name if the owner prefers it (an alias costs nothing);
- the `ring: false` escape only if the owner wants an exception to 9d (the open weather-hero question).

## 2. App tier: `AppPlate` icon mode (theirs) vs `SetAppIcon` (Lane 1)
| | AppPlate (`name:` set) | SetAppIcon |
|---|---|---|
| Plate colour | **teal in both looks** (`iceLayer`; its comment: "never lookLayer/tealGlow/voidBase, which follow the look and went brown") | **follows the look** (`plateTop/Mid/Foot/Edge`, ember-lit on Magma), per 9c3 (owner, 2026-11-28 midday: "On Magma they must use the Magma accent tokens") |
| What is inside | for ~24 known apps a **house line glyph** (Files → folder, Settings → gear, Chromium/Firefox → globe, Thunderbird → mail …) in `iceLayer[5]`; others the themed logo | always **the app's own icon file**, chosen by look (`LookIcons.path`: the NYXUS-Magma overlay on Magma); a drawn plate only under an outside logo |
| Missing icon | `Quickshell.iconPath(name, true)` → in qs 0.3.2 that answers `image://icon/<name>` and draws the **"missing" cross** on the plate (seen in OverlapCompare) | `LookIcons.path` → "" → the app's initial on the plate |
| Extras | a contact shadow, a glow wash from the top edge, a top rule, a fine highlight | the top rule (the NYXUS plate's), nothing below it |
| Also | the same file still holds the old etched slab (AppRow container), switched by `name` empty / set | app tier only |

What the owner would see on Magma:
- **Teal plates** among the ember Magma app icons.
- House glyphs instead of the apps' own icons for Files, Settings, Calendar and the rest.

A single kit would keep:
- from SetAppIcon: the by-look rule, the app's own icon, the missing-icon fallback;
- from AppPlate: the contact shadow and glow wash, if the owner wants more depth on a drawn plate. Not in the approved StartCanon plate, so it is a design change, not a fix.

## 3. The floor: `SurfaceFloor` vs `StartSlab { floorOn: true }`
- SurfaceFloor:
  - a `CutRect` (the hard-edged shape: the anti-aliased `CutRectFine` exists because CutRect drew a stepped outline at the corners) at `soften(elevated, 0.95)`, z -1;
  - added under Launcher, MenuCard, ToastCard, OsdCard, SidePanel and PowerMenu.
- MenuCard, ToastCard and OsdCard at 4f0b95b **also keep StartSlab `floorOn: true` (0.90)**: two floors, combined coverage 1 - 0.10 × 0.05 = **0.995**.
- Lane 1 holds the floor in StartSlab: one switch, one alpha (grammar 1c).
  - Its alpha is a literal 0.90 in `StartSlab.qml`; binding it to `Theme.floorAlpha` (value unchanged) is in Lane 1's next kit commit.
  - Then the owner's 0.90 / 0.95 call is one token.
- A single kit would keep one floor: StartSlab's, at Theme.floorAlpha, with whatever value the owner rules.

## 4. The glass edge: `CanonEdge` (+ SurfaceFloor + panelMid 0.34) vs `StartSlab`
- CanonEdge:
  - uses the **bar's** `GlassEdge` + `MirrorEdge` (the files without the 2026-11-27 banding fix) at the widget canon numbers, plus a SmoothRect seam;
  - leaves the paint to the caller (their docs: panelMid at 0.34);
  - has no swell ramp.
- StartSlab: the approved renders' own files (`PaneFine`, `CutRectFine`, `GlassEdgeFine`, `MirrorEdgeFine`, `shaders/fine`), floor, paint, swell .84/.89/.93, edge, mirror, seam. Measured 0.31 % from the approved render on a widget card (rollout §10).
- Measured interior, mean RGB of a 420 × 160 r3 card over the same wallpaper:

  | | top | middle | bottom |
  |---|---|---|---|
  | StartSlab, Magma | (36,31,26) | (18,17,21) | (14,13,16) |
  | CanonEdge stack, Magma | (47,34,24) | (34,24,22) | (30,21,21) |
  | StartSlab, Glacier | (16,14,20) | (4,8,11) | (10,9,15) |
  | CanonEdge stack, Glacier | (19,22,29) | (8,18,23) | (13,18,27) |

- What the owner would see:
  - **10-16 counts brighter and browner on Magma**, flat from top to bottom (no swell darkening toward the foot);
  - bluer and brighter on Glacier;
  - the banding the fine shaders removed.
- A single kit would keep StartSlab. CanonEdge's `hovered` seam brightening (seam to 0.85 on hover, 120 ms) is the one behaviour StartSlab expresses differently: `lifted` raises the pane's light instead.

## 5. Hover: `HoverWash` vs the kit's hover
- HoverWash: `soften(plumGlow, 0.10)` fill + a 1 px `text` @ 0.14 sheen across the top + a press dim (`swellGroundFoot` @ 0.16), all fading over 120 ms.
- Lane 1:
  - SetRow lights its StartSlab (`lifted`) and lays `soften(accent, 0.12)`, instantly;
  - StartCard (Lane 3) uses `soften(lookLayer[0], aWash)` + an `aHover` border;
  - no press dim; no fade.
- What the owner would see: on Magma, HoverWash is salmon (`plumGlow` #ffa07a); SetRow's is the accent (ember). On Glacier, rose vs the glacier accent.
- A single kit would keep one hover component: HoverWash's fade and press dim are things the kit lacks. Its colour must be decided: accent (the kit and the approved menus) or plumGlow.

## 6. Focus: `FocusRing` vs the kit's focus
- FocusRing: 1 px `plumGlow` @ 0.85 + a 1 px halo `plumGlow` @ 0.22, 2 px outside, fading 150 ms.
- Lane 1:
  - SetRow: a 2 px `tokenAccentInteractive` (`lookLayer[0]`) @ 0.85 ring on the card edge;
  - SetField: a 2-hair gap and a 2-hair ring outside the well;
  - SetChoice / SetSlider / SetSwitch / SetButton: each its own.
- A single kit would keep one FocusRing component (theirs is the right shape for it), with the colour and width the owner picks. The kit's controls then use it instead of drawing their own.

## 7. `Presence` (open/close) and `GreetingGlow`
- Presence: fade + 6 px rise over 160 ms, no bounce. Lane 1 has no such component; each surface animates itself.
  - The grammar's numbers differ (§7: rise `durRise` 340 / sink `durSink` 200 / `riseDist` 14).
  - A single kit would keep Presence, with the grammar's numbers or the owner's new ones: one choice.
- GreetingGlow: a soft `plumGlow` @ 0.13 ellipse behind the Start greeting. Lane 3's Start surface, not a shared piece; no Lane 1 counterpart.

## 8. qmldir
- Theirs registers: SurfaceFloor, GlyphIcon, CanonEdge, HoverWash, Presence, FocusRing, GreetingGlow.
  - It also re-registers 18 types that be8bddb had dropped: WidgetColumn, the *Fine set, StartCard / StartSlab, FlyCard, MenuCard, Toast*, Osd*, SetChip / SetDisc / SetIndexRow / SetInstClassic, LookIcons.
- Lane 1 adds SetGlyph and SetAppIcon.

## The one choice, stated as facts
- Lane 1's kit is the one that:
  - matches the approved glass (0.31 %);
  - matches the approved menu glyph weight (1.40 px);
  - follows 9c3 on Magma (plates and glyph ink);
  - keeps every token the tree reads.
- Theirs adds four primitives the kit lacks as shared pieces: HoverWash, FocusRing, Presence and GreetingGlow.
- Theirs also replaces three the kit already has, each measurably different from the approved renders: GlyphIcon, AppPlate, SurfaceFloor + CanonEdge.
