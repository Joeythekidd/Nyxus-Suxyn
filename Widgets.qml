// Nyxus Suxyn — the desktop widgets (WIP-140 §4, v4 · TRK-3042).
//
// Six chips on the desktop: clock, vitals, sticky note, calendar, weather,
// now-playing.
//
// ── FOUR RULINGS ON THE MATERIAL, EACH SUPERSEDING THE FACE NOT THE PHOTO ──
// All four are recorded here on purpose. A ruling that changes must leave
// its predecessor legible, or the next reader re-derives the reversal from
// nothing and re-makes the mistake it was guarding against.
//
//   2026-08-20 · THE ICE LOCK (superseded for these six cards)
//     Owner: chrome is glacier ice objects, "not a glass Pane + GlassEdge
//     veil" and not a `Theme.sweep0` `#0aa2d6` fill. Under it sat a
//     MEASUREMENT, not a preference: WIP-259 photographed exactly that
//     treatment on exactly these cards and it read as A DARK BOX ON THE
//     WALLPAPER. From 08-20 until 08-24 this file drew its own opaque ice
//     plate on a `Canvas` — `Theme.elevated` face, glacier[4] seam,
//     glacier[6] crown hairline.
//
//   2026-08-24 · THE FLYOUT RULING (superseded for the FACE, 08-25)
//     Owner, verbatim: "the widgets still dont look like the flyout from
//     clicking on the clock on the bottom bar". That took the Clock popup's
//     EDGE onto a still-opaque `Theme.elevated` face, with `GlassEdge.body`
//     held at 0. The Clock popup's own `body: 1` measures L 7.6 vs these
//     cards' L 16.8 — copying that body wholesale IS WIP-259.
//
//   2026-08-25 · MATCH START (TRK-3042; crown superseded by TRK-3056)
//     Owner, 09:26: widgets are an opaque ice slab (`Theme.elevated`
//     `#071318`) while Start is dark black glass. The face now takes
//     Start's recipe (`Launcher.qml` Pane `id: card`): `fill: Theme.panelMid`
//     (alpha 0.34), a swellGround Rectangle UNDER the paint
//     (Top/Mid/Foot 0.84 / 0.89 / 0.93), `GlassEdge.body` still **0**.
//     Crown was the wave 7/8 6 px sheen + 3 px lip (owner 10:03 took
//     that strip off). Turning `body` on is still the dark-box photograph.
//     ⚠ READ THAT SENTENCE AS THE COMPLAINT IT IS (TRK-3606). "widgets
//     are an opaque ice slab" is the owner describing the DEFECT he was
//     looking at, not a requirement that they be opaque — the ruling is
//     the clause after it, dark black glass like Start. A 2026-08-31
//     brief quoted this line as an opacity ruling and asked for the
//     faces to be sealed; doing that re-makes exactly what he
//     complained about here.
//
//   2026-08-25 · STRIP THE CROWN (current · TRK-3056)
//     Owner 10:02/10:03: dark glass is good. The whitish strip on top of
//     every plate is the 6 px glacier[6] `#eefcff` iceSheen + 3 px iceLip.
//     Those two Rectangles are gone. Keep panelMid + swellGround +
//     GlassEdge.body 0. GlassEdge edging (bar language faint sheen) stays.
//
// WHAT SURVIVES EVERY REVERSAL: WIP-259's photograph. It was a measurement
// and it is still true, so it is the acceptance bar rather than a
// prohibition — the test is not "has a Pane", it is "reads like Start
// AND does not read as a dark box", and the second half is still a
// NUMBER. `WidgetChip`'s material block carries how that is satisfied
// (short version: Start's FACE, `GlassEdge.body` held at 0 — the popup's
// own face measures L 7.6 to these cards' 16.8, so copying `body: 1`
// wholesale is what would have re-made WIP-259). Before/after luminance
// per card for the 08-24 edge pass: docs/proof/widgets-pane-0824/.
//
// ── WHAT v2 CHANGED, AND WHY ────────────────────────────────────────────
// Owner 2026-08-24: "they're plain as can be right now … make them so
// they're more useful and wanted to be used. make them real widgets."
//
// The defect was never the material. It was that six cards wore ONE
// treatment and each showed one or two facts, while the data they wanted
// was already published one property away:
//
//   · `Sys.qml` publishes cpuPercent, memPercent/memText, gpuPercent/Text,
//     diskPercent/Text, netPercent/Text, tempC/tempText, fanPercent/Text
//     and uptimeText — LIVE, at zero added cost, because `BorderPulse.qml`
//     latches `Sys.ambientVitals` true at shell start and has since
//     2026-08-09. The vitals chip read TWO of them (battery, volume).
//   · `MonthCalendar.qml` is a finished Monday-first month grid reading the
//     same `Reminders` store — the calendar chip printed one date string.
//   · `nyxus-lock-weather` caches `cond`, `sub` and real `sunrise`/`sunset`
//     minutes. The weather chip read `big` and `line`, and `line` RESTATES
//     `big` ("23°" over "Sunny · 23°C"), which VOICE_AND_COPY §0 rule 5
//     bans outright.
//   · `MediaSource.qml` (TRK-2600..2604) is the canonical MPRIS view and
//     carries position, length, seek and a source label. This file was
//     still calling `Sys.player` directly.
//   · `MediaGlyph.qml` (TRK-2605) is "the one icon family, as geometry",
//     and its own header names Nerd Font private-use transport codepoints
//     as the violation it exists to end. This file drew U+F048 / U+F04B /
//     U+F04C / U+F051 / U+F001. They are gone.
//
// So v2 changes LAYOUT, DENSITY, CONTENT and HIERARCHY and does not touch
// the material: same `Theme.elevated` face, same glacier[4] seam, same
// glacier[6] crown, same `Theme.r2`. HANDOFF names these chips as the
// reference for solids and a reference that moves is not one.
//
// ⚠ v3 is what moved the EDGE onto the shared `Pane`/`GlassEdge`/
// `MirrorEdge` stack. v4 (TRK-3042) moved the FACE off the opaque
// `Theme.elevated` slab onto Start's dark glass (swell under `panelMid`).
// Anything citing this file as the reference for an opaque ice plate or
// a hand-drawn ice seam should cite `SetIceFace`/`TaskFace` instead.
//
// ── SIZED TO CONTENT, NOT TO A MAGIC NUMBER (the TRK-2903 discipline) ───
// Every chip but the note now derives `chipH` from its body's
// `implicitHeight`. The Clock popup shipped a fixed 600 px that measured
// 35% empty on an ordinary day; these shipped fixed 84/96/112/130 px and
// were empty for the same reason. The note keeps a fixed height on purpose
// — it is a scroll area, and a box that grows as you type is not one.
//
// Design rules inherited from the plan, no exceptions:
//   · BOTTOM layer — windows always cover widgets; Task View ignores them.
//   · Every widget is its own small PanelWindow sized to its chip. This is
//     deliberate: an invisible full-screen surface already ate every click
//     on this desktop once (4c3661e), and a window that is exactly its
//     visible chip cannot repeat that class of bug.
//   · OFF by default (Prefs.widgetsEnabled) — a feature that costs cycles
//     forever ships switched off (the WIP-132 lesson).
//   · Nothing polls while hidden: every Timer is gated on its window's
//     visibility binding.
//   · The weather chip READS nyxus-lock-weather's cache. It never fetches —
//     a widget is a view of a store an app owns (two fetchers is how the
//     eww build rotted).
//   · Interactive only where the action is real. Every tap target here
//     opens a surface that exists (`Bus.openFlyoutAt` sections are the
//     SidePanel's own keys) or drives a transport the player says it
//     supports. Nothing is decorative.
//   · Still owed from the plan: drag + snap placement — positions are
//     Settings-owned numbers, and the `Prefs.widget_*` schema is untouched
//     by this pass (`SetPageWidgets.qml` reads it).
//
// © 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick
import QtQuick.Layouts
import "WidgetPlace.js" as WP

Scope {
    id: root

    // ── WIDGET THEMES (2026-11-20 · widget-themes-20261120.html) ────────
    // shell.qml hands the session lock in, so a themed face's ambient motion
    // stands down under the lock (the lock surface covers the desktop; a
    // face animating behind it is cost with no picture).
    property bool locked: false
    // The LEFT column (Clock → SYSTEM) moves `Prefs.widgetThemeShift` left
    // as one group whenever either of its cards wears a themed face, so the
    // 12 px gutter between the columns survives the wider themed cards.
    readonly property bool leftThemed: (wClock.shown && wClock.themed)
                                       || (wVitals.shown && wVitals.themed)

    // ── COLLISION-SAFE PLACEMENT (redesign-build-1125) ──────────────────
    // Free (user-placed) chips keep their saved x/y, which go stale when the
    // widget style / card size changes (instrument cards are 336 wide and
    // taller than the classic ones the numbers were saved for). `resolved`
    // runs WidgetPlace.resolve over the visible free chips' un-dragged base
    // rects: chips that collide (or leave the screen) are nudged to the
    // nearest free slot in their column, chips that do not are untouched.
    // `persistTimer` then writes the corrected numbers back once sizes have
    // settled, so the fix survives restarts and the file is not stale again.
    readonly property var allChips: [wClock, wVitals, wSticky, wCal, wWeather, wPlaying]
    readonly property bool anyDragging: {
        for (var i = 0; i < allChips.length; i++) if (allChips[i].dragging) return true
        return false
    }
    readonly property var resolved: {
        var items = [], scr = null
        for (var i = 0; i < allChips.length; i++) {
            var c = allChips[i]
            if (!c.shown || !c.screen) continue
            scr = c.screen
            items.push({ slug: c.slug, x: c.baseX, y: c.baseY, w: c.chipW, h: c.paintedH })
        }
        if (!scr) return ({})
        return WP.resolve(items, { W: scr.width, bottom: scr.height - Theme.chromeH,
                                   minX: Prefs.widgetIconReserved, minY: Theme.s8,
                                   gutter: Theme.s8 })
    }
    readonly property bool sizesSettled: {
        for (var i = 0; i < allChips.length; i++) {
            var c = allChips[i]
            if (c.shown && c.themed && c.faceH <= 0) return false
        }
        return true
    }
    property bool bootDone: false
    Timer { interval: 4000; running: true; onTriggered: root.bootDone = true }
    onResolvedChanged: persistTimer.restart()
    Timer {
        id: persistTimer
        interval: 2500
        onTriggered: {
            if (root.anyDragging || !root.sizesSettled) { restart(); return }
            var keys = {}, n = 0
            for (var i = 0; i < root.allChips.length; i++) {
                var c = root.allChips[i], r = root.resolved[c.slug]
                console.log("widgets: place " + c.slug + " shown=" + c.shown + " free=" + c.free + " base=" + c.baseX + "," + c.baseY
                            + " slot=" + (r ? r.x + "," + r.y : "-") + " placed=" + c.placedX + "," + c.placedY
                            + " size=" + c.chipW + "x" + c.paintedH)
                if (!c.free || !r || !r.moved) continue   // auto-column chips are never persisted
                keys["widget_" + c.slug + "_x"] = r.x + c.growX
                keys["widget_" + c.slug + "_y"] = r.y
                n++
            }
            if (n > 0) SettingsStore.setValues(keys)
        }
    }

    component WidgetChip: PanelWindow {
        id: chip
        required property string slug

        // Hide this widget / Reset position / Widget settings. Hide writes the
        // same `widget_<slug>` switch Settings > Desktop widgets owns, so the
        // two always agree; Reset clears the saved spot so the chip goes back to
        // its place in the column.
        function openChipMenu() {
            var slug = chip.slug;
            Menu.openAtPointer([
                { label: qsTr("Hide this widget"), action: function () {
                    SettingsStore.setValue("widget_" + slug, false);
                } },
                { label: qsTr("Reset position"), action: function () {
                    SettingsStore.clearValues(["widget_" + slug + "_x",
                                               "widget_" + slug + "_y",
                                               "widget_" + slug + "_placed"]);
                } },
                { separator: true },
                { label: qsTr("Widget settings"), action: function () {
                    Bus.openSettings("widgets");
                } }
            ], chip.screen, slug.charAt(0).toUpperCase() + slug.slice(1), 0, 0);
        }
        // The classic chip's size, exactly as every card set it before the
        // theme pass. A themed face replaces both: 336 wide (the 348 layer
        // less 6 px each side) and as tall as the face says it is.
        property int classicW: 240
        property int classicH: 96
        readonly property int chipW: chip.themed ? Prefs.widgetThemedW : chip.classicW
        readonly property int chipH: chip.themed && chip.faceH > 0 ? chip.faceH : chip.classicH
        default property alias content: inner.data

        // ── THE FACE (widget themes) ─────────────────────────────────────
        // "classic" is the card exactly as it shipped — no Loader, no new
        // item, no new binding on its paint path. Any other style loads
        // faces/<style>/<slug>.qml, a VIEW: it reads this chip's properties
        // (`host`) and the singletons they already read, and never starts a
        // poller of its own. If a face file fails to load, the chip falls
        // back to its classic body rather than showing an empty card.
        readonly property string faceStyle: Prefs.widgetStyleFor(chip.slug)
        readonly property bool themed: chip.faceStyle !== "classic"
                                       && faceLoader.status !== Loader.Error
        readonly property int faceH: faceLoader.item ? Math.ceil(faceLoader.item.implicitHeight) : 0
        // The column group shift, set on the LEFT column's cards only.
        property int columnShift: 0
        property bool sessionLocked: false
        // What every face reads Sys through (the face lab hands a stand-in).
        readonly property var sys: Sys
        // Ambient motion: the setting, never under reduced motion, never
        // while hidden, locked, or covered by a fullscreen window on this
        // screen. Off, a face redraws only when a value changes.
        readonly property bool fullscreenCovered: {
            var mon = chip.screen ? Hyprland.monitorFor(chip.screen) : null;
            var ws = mon ? mon.activeWorkspace : null;
            return !!(ws && ws.hasFullscreen === true);
        }
        readonly property bool motionOn: chip.themed && Prefs.widgetMotion && !Prefs.reducedMotion
                                         && chip.visible && !chip.sessionLocked
                                         && !chip.fullscreenCovered

        // ── THE Z-ROLE · `Pane.qml`'s ladder, picked per card ────────────
        // 0 chrome · 1 inline · 2 swell · 3 modal. A desktop widget is
        // NEVER 3: a modal is a surface that has taken the screen, and
        // these are objects lying on it. The owner's other sentence in the
        // same 08-24 conversation was "but not everywhere" — six cards
        // wearing one heavy rim is the same defect v2 was sent to fix,
        // moved one layer out. Each caller picks its rung and says why.
        property int zRole: 1
        // The living border (ReactiveEdge) — mood is CPU band, lift is the
        // music beat. It goes ONLY on the two cards whose subject is
        // literally one of those two things. A sticky note does not have a
        // workload.
        property bool living: false
        // A card at the same rung as another, held one notch back in its
        // edging and its reflection. The ladder has four rungs and this
        // set needs a half-step between them.
        property bool quiet: false

        // `shown` is the LOGICAL visibility (layout reads this); `visible` is
        // that minus the one-tick re-map, which must never reach the layout.
        property bool shown: Prefs.widgetsEnabled && Prefs.widgetOn(slug) && !Prefs.arcadeMode
        visible: chip.shown && !chip.remapping
        screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null

        // ── RE-MAP ON RELAYOUT (redesign-build-1125, live finding) ───────
        // A layer surface's position is its layer-shell MARGIN, and on the
        // owner's live Hyprland a margin change after the surface is mapped
        // did NOT move it: the resolver correctly moved SYSTEM/STICKY (it
        // persisted y 456 -> 504) while the sticky surface stayed at 456 and
        // still overlapped the weather card. Surfaces created with the right
        // margin are always right, so when the resolver moves a chip AFTER it
        // is on screen (a card grew once its data arrived) the window is
        // unmapped for one short tick and mapped again with the new margin.
        // Drag is unaffected (the resolver slot does not change during one).
        property bool remapping: false
        property string mappedKey: ""
        readonly property string effKey: (chip.slot ? chip.slot.x : chip.baseX) + "," + (chip.slot ? chip.slot.y : chip.baseY)
        // Boot churn (settings file loading, faces sizing) is absorbed
        // silently; after that a moved chip is re-mapped once its position
        // has been stable for 600 ms.
        onEffKeyChanged: {
            if (chip.dragging || chip.remapping) return
            if (!chip.shown || !root.bootDone) { chip.mappedKey = chip.shown ? chip.effKey : ""; return }
            remapTimer.restart()
        }
        onShownChanged: if (chip.shown) chip.mappedKey = chip.effKey
        Component.onCompleted: if (chip.shown) chip.mappedKey = chip.effKey
        Timer {
            id: remapTimer
            interval: 600
            onTriggered: {
                if (chip.remapping) { chip.mappedKey = chip.effKey; chip.remapping = false; remapTimer.interval = 600; return }
                if (!chip.shown || chip.dragging || chip.effKey === chip.mappedKey) return
                console.log("widgets: re-map " + chip.slug + " " + chip.mappedKey + " -> " + chip.effKey)
                chip.remapping = true
                remapTimer.interval = 150
                remapTimer.restart()
            }
        }
        anchors { top: true; left: true }

        // ── THE BLOOM PAD · why this window is bigger than its card ──────
        // `Pane`'s bloom is drawn OUTSIDE the pane (`anchors.margins:
        // -bloomPx` on its ShaderEffect), so a window sized exactly to the
        // card clips the glow off and the surface loses the halo that is
        // half of what makes the Clock popup read as lit. Clock.qml solves
        // it by padding the window and insetting the pane; this does the
        // same, and then pulls the layer-shell margin back by the pad so
        // the VISIBLE card stays on the exact pixel `placedX` / `placedY`
        // put it on. X is the Settings number minus a single boardShift
        // so the two columns move as one group (Install column stays
        // free). Y is the Settings number unless that would overlap the
        // chip above in the same column — then it is that chip's bottom
        // plus Theme.s8. TRK-2939 baked sticky at y=620 for a ~292 px
        // vitals; live vitals is 332 px, so the baked Y overlapped
        // (TRK-3075). Do not bake a new Y. Content height moves.
        //
        // Independent per-chip clamp (`min(x, screen.width - chipW)`) is
        // forbidden: on a screen narrower than the 2-col board it stacks
        // clock and calendar on the SAME x. The board is one group — every
        // chip subtracts the same boardShift, and ICON_RESERVED (grid_x 16
        // + ICON_W 96 + pad 24) keeps the first desktop-icon column free.
        //
        // ⚠ TRK-3646 — THE ARITHMETIC MOVED TO `Prefs.qml`, UNCHANGED. It did
        // not move for tidiness: `SkyForeground.qml` (the near half of the
        // layered wall, a `WlrLayer.Bottom` surface at the chips' own level)
        // has to cap its wl_surface at THIS number or it could cover a chip,
        // which is the exact defect TRK-3605 had just fixed. A second copy of
        // that edge in the new file is the class audit item 24 exists for. So
        // there is one declaration and two readers, and `boardShift` /
        // `placedX` below still compute exactly what they computed before —
        // same +300+48, same 136, same min/max shape.
        readonly property int stackGutter: Theme.s8
        readonly property int boardShift: Prefs.widgetBoardShift(screen ? screen.width : 0)
        // ── A COLUMN IS ONE COLUMN · X and the rhythm come from the ROOT ──
        // Every card takes its X, and every stacked card takes its Y, from
        // the column it is declared in — never from its own stored number.
        // Two reasons, and the second one is the whole reason this pass
        // exists:
        //
        //  1. Flush edges are not decoration. Three widths and three left
        //     edges do not read as a column, and this set had both.
        //  2. **The stored numbers are stale on every machine that has
        //     already run.** `Prefs` reads `~/.config/nyxus/settings.json`,
        //     and the adapter defaults only fill keys that file does NOT
        //     carry. The owner's live file carries all twelve
        //     (`widget_sticky_x: 1232`, `widget_sticky_y: 668` — TRK-2939's
        //     baked pair), so a fix that only moved the Prefs defaults would
        //     have changed nothing on his desktop and everything in a
        //     screenshot of a fresh HOME. Measured here, not assumed: the
        //     nested capture with only the defaults moved put the note back
        //     in the LEFT column, painted over SYSTEM's lower rows —
        //     TRK-3209's photograph, arriving by a new road.
        //
        // Nothing writes these keys — `SetPageWidgets.qml` toggles the six
        // booleans and nothing else, and drag placement is still owed — so
        // the per-chip X/Y were never a user preference, only a bake. The
        // arrangement is a LAYOUT decision and it lives here, in the
        // `stackAfter` chain, which is the one place that cannot go stale.
        readonly property var columnRoot: {
            var head = chip
            var p = chip.stackAfter
            while (p) { head = p; p = p.stackAfter }
            return head
        }
        readonly property int columnX: Prefs.widgetX(chip.columnRoot.slug)
        readonly property int columnTopY: Prefs.widgetY(chip.columnRoot.slug)
        property int dragDX: 0
        property int dragDY: 0
        readonly property bool free: Prefs.widgetPlaced(slug)
        readonly property int growX: chip.themed ? Math.round((Prefs.widgetThemedW - chip.classicW) / 2) : 0
        property bool dragging: false
        // Saved rect of a free chip, on-screen clamped, with no drag and no
        // collision handling. The resolver (root.resolved) starts from this.
        readonly property int baseX: {
            if (!chip.free)
                return chip.columnX - chip.boardShift - chip.growX - chip.columnShift
            var maxX = (chip.screen ? chip.screen.width : 0) - chip.chipW
            return Math.max(Prefs.widgetIconReserved,
                            Math.min(Prefs.widgetX(chip.slug) - chip.growX,
                                     Math.max(Prefs.widgetIconReserved, maxX)))
        }
        readonly property int baseY: {
            var y = chip.free ? Prefs.widgetY(chip.slug)
                              : Math.max(0, chip.stackedY - chip.columnLift)
            var maxY = chip.availBottom - chip.paintedH
            return Math.max(chip.boardTopMin, Math.min(y, Math.max(chip.boardTopMin, maxY)))
        }
        // The resolver's answer for this chip (auto-column chips take part
        // too: nowplaying stacks off the AUTO chain and may land on a free
        // chip). Undefined until the resolver has run.
        readonly property var slot: root.resolved[chip.slug]
        readonly property int placedX: {
            var x = (chip.slot ? chip.slot.x : chip.baseX) + chip.dragDX
            if (!chip.free)
                return x
            var maxX = (chip.screen ? chip.screen.width : 0) - chip.chipW
            return Math.max(Prefs.widgetIconReserved, Math.min(x, Math.max(Prefs.widgetIconReserved, maxX)))
        }

        // ── THE BOTTOM FENCE · why a column can move as a group (TRK-3230) ──
        // Owner 08-27, looking at his own desktop: "the bottom one overlaps
        // the bar." The note ran INTO the chrome zone at the foot of the
        // screen. Y had a floor (stack under the chip above) and no
        // CEILING, so a column whose cards grew simply grew off the bottom.
        //
        // The clearance is DERIVED, never a baked offset for today's bar.
        // `Bar.qml` pins `exclusiveZone: Theme.chromeH` explicitly and
        // unconditionally — that one token IS the reserved height, and it is
        // deliberately independent of the bar's `implicitHeight` (the
        // dissolve grows the surface and must not grow the zone). So the
        // usable desktop is `screen.height - Theme.chromeH`, and if the
        // chrome zone ever changes the fence follows it with no edit here.
        // A per-chip clamp is forbidden for the same reason the per-chip X
        // clamp is: pulling ONE card up drives it into the card above, which
        // is the TRK-3209 photograph (the note painted over SYSTEM's lower
        // rows). The column is one group and lifts by one amount, computed
        // from the LAST VISIBLE card in it and capped so the column head
        // never leaves the top of the screen.
        //
        // The chain therefore runs on `stackedY` (unclamped) and never on
        // `placedY`: `placedY` depends on the lift, the lift depends on the
        // tail's `stackedY`, and routing the chain through `placedY` would
        // close that into a binding loop.
        property var stackAfter: null
        // The deepest card in this chip's column. Every chip in a column
        // names the same tail so all of them lift together.
        property var columnTail: null
        readonly property int boardTopMin: Theme.s8
        // The bar's reserved zone, and the only number in this file that
        // comes from another surface. Not `Theme.barHeight` (52) — that is
        // the Start hit target inside the chrome, not what the compositor
        // holds back.
        readonly property int barReserved: Theme.chromeH
        readonly property int availBottom: (screen ? screen.height : 0) - barReserved

        // ── PAINTED HEIGHT · THE CYCLE THIS USED TO CLOSE ────────────────
        // Was:  Math.max(chipH, implicitHeight - 2 * Theme.bloomPad)
        //
        // MEASURED on his 1920x1200 screen, 2026-09-08, from `hyprctl layers`
        // (the two rectangles are the layer surfaces, card = surface + padT):
        //     calendar  card y 120  h 239  ->  weather card top 383   OK
        //     weather   card y 383  h 125  ->  note    card top 476
        //                                      note SHOULD start at 532
        // The note ran 56 px UP INTO the weather card and the weather card's
        // rounded bottom was drawn through the note's `NOTE` / `Notes` header
        // row -- photographed at `docs/proof/audit-0908/`. 56 px is exactly
        // the weather card's empty-to-populated growth: `wxBody` is ~45 px
        // tall while the chip waits for `~/.cache/nyxus/lockweather` and
        // ~101 px once the reader returns, i.e. `chipH` 69 -> 125. The note
        // was laid out against the weather card's FIRST-FRAME height and
        // never moved when the card grew, while the weather WINDOW did grow
        // (its surface is 173 = 125 + two bloom pads). So `chipH` was live
        // and `paintedH` -- the number the column is laid out from -- was not.
        //
        // The reason is a cycle, and it runs through the `max`'s second term:
        //     paintedH -> implicitHeight -> padT -> placedY -> columnLift
        //              -> columnOverflow -> TAIL chip's stackedY -> paintedH
        // `columnOverflow` reads the tail's `stackedY`, and the tail's
        // `stackedY` reads this chip's `paintedH`. The block above worried
        // about exactly this ("routing the chain through `placedY` would
        // close the lift's binding loop") and then closed it anyway by the
        // back door. QML resolves a cycle by dropping one of its bindings,
        // and the one it dropped froze this value at the first frame.
        //
        // The second term was never once the larger of the two anyway: with
        // `implicitHeight: chipH + padT + Theme.bloomPad` and
        // `padT: Math.min(Theme.bloomPad, placedY)` it is
        // `chipH + padT - Theme.bloomPad`, and `padT <= Theme.bloomPad`
        // makes that `<= chipH` for every value either can take. No chip in
        // this file sets `implicitHeight` itself (grep it), so the `max` was
        // dead arithmetic that bought nothing and cost the cycle.
        //
        // The card's height is `chipH`, which depends only on the card's own
        // content -- nothing downstream of `placedY` can reach it now.
        // Modelled before/after in a throwaway Quickshell instance with these
        // exact numbers: with the old expression the engine warns
        // "Binding loop detected for property stackedY"; with this one it
        // does not, and the note lands at 532 the moment the weather card
        // grows to 125.
        readonly property int paintedH: chipH

        // Where the card WOULD sit with only the stack applied. One gutter
        // between neighbours, always — the old `max(storedY, floor)` kept
        // whichever baked number happened to be larger, which is why the
        // Calendar→Weather gap was 69 px while Clock→SYSTEM was 24.
        //
        // A hidden chip reserves nothing, and it does not hold the top of
        // the column either: before TRK-3230, turning SYSTEM off still
        // pushed the note down past where SYSTEM would have been.
        readonly property int stackedY: {
            var prev = chip.stackAfter
            while (prev && !prev.shown)
                prev = prev.stackAfter
            if (prev)
                return prev.stackedY + prev.paintedH + chip.stackGutter
            return chip.columnTopY
        }
        // How far the column overruns the fence, measured on the last card
        // in it that actually paints.
        readonly property int columnOverflow: {
            if (!chip.screen)
                return 0
            var tail = chip.columnTail ? chip.columnTail : chip
            while (tail && !tail.shown)
                tail = tail.stackAfter
            if (!tail)
                return 0
            return Math.max(0, tail.stackedY + tail.paintedH - chip.availBottom)
        }
        // Capped so the lift can never push the head off the top edge. If a
        // column is taller than the whole usable desktop the head wins and
        // the overrun stays visible — an honest overflow beats a card
        // silently rendered at a negative Y.
        readonly property int columnLift: Math.min(
            columnOverflow, Math.max(0, columnTopY - boardTopMin))
        readonly property int placedY: {
            var y = (chip.slot ? chip.slot.y : chip.baseY) + chip.dragDY
            var maxY = chip.availBottom - chip.paintedH
            return Math.max(chip.boardTopMin, Math.min(y, Math.max(chip.boardTopMin, maxY)))
        }
        readonly property int padL: Math.min(Theme.bloomPad, placedX)
        readonly property int padT: Math.min(Theme.bloomPad, placedY)
        margins {
            top: placedY - padT
            left: placedX - padL
        }
        implicitWidth: chipW + padL + Theme.bloomPad
        implicitHeight: chipH + padT + Theme.bloomPad
        exclusiveZone: 0
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.namespace: "nyxus-widget-" + slug
        // Start types because `Launcher.qml` sets OnDemand and grabs focus
        // while the menu is open. These chips default to None so a vitals
        // tap does not steal keys from the focused window. The sticky note
        // is the one chip that is a text field — it opts in via wantsKeys.
        // Exclusive here would take every key for as long as widgets are
        // on, which is the WIP-130 invisible-overlay class.
        property bool wantsKeys: false
        WlrLayershell.keyboardFocus: wantsKeys ? WlrKeyboardFocus.OnDemand
                                               : WlrKeyboardFocus.None

        // Input is the card, not the padded window. Without this the bloom
        // pad is a 24 px invisible collar that eats desktop clicks around
        // every widget — the same trap Clock.qml and Flyout.qml document,
        // and a cousin of the full-screen surface that ate every click on
        // this desktop once (4c3661e).
        mask: Region {
            x: face.x; y: face.y; width: face.width; height: face.height
        }

        // ── THE MATERIAL · four rulings, the photograph kept ────────────
        //
        // 2026-08-20, the ice lock. The owner: chrome is glacier ice
        // objects, "not a glass Pane + GlassEdge veil" and not a
        // `Theme.sweep0` `#0aa2d6` fill. That ruling had a MEASUREMENT
        // under it, not a preference: WIP-259 photographed a Pane +
        // GlassEdge + MirrorEdge widget card and it read as A DARK BOX ON
        // THE WALLPAPER. So this component drew its own opaque ice plate
        // on a Canvas — `Theme.elevated` face, glacier[4] seam, glacier[6]
        // crown hairline — from 08-20 until 08-24.
        //
        // 2026-08-24, the owner, verbatim: "the widgets still dont look
        // like the flyout from clicking on the clock on the bottom bar".
        // That reversed the 08-20 lock for THESE six cards: Clock popup
        // EDGE on a still-opaque `Theme.elevated` face. The Clock popup
        // sets `body: 1`, and its face measures L 7.6 against this card's
        // 16.8 — the popup is the DARKER object. GlassEdge's own header
        // says `body` is for a surface that has no body of its own and
        // that stacking it on one that does is "a dark card on a dark
        // card, which is the failure this build already had once". That
        // failure IS WIP-259. POLISH then put TRK-3003's 1 px glacier[6]
        // hairline on that opaque face.
        //
        // 2026-08-25, owner 09:26 (TRK-3042): widgets are an opaque ice
        // slab (`Theme.elevated` `#071318`) while Start is dark black
        // glass. Match Start WITHOUT turning `GlassEdge.body` on — WIP-259
        // photographed body-on-wallpaper widgets as a dark box, and
        // copying `body: 1` wholesale would re-make it.
        //
        // HOW THAT IS HONOURED. Sampled off the real Clock popup by
        // region: left rim #839198 (H200, ice) → right rim #6c4960
        // (H320.6, plum) → foot #663e58. That gradient is `_gradient.sweep`
        // dispersed around the perimeter by `shaders/pane.frag` — a RIM,
        // not a fill. `#891955` is a legal palette member (`_chrome.border`,
        // `_gradient.sweep[4]`, `_paint_layers.rose[4]`); the role its own
        // token forbids is FILL, and nothing here fills with it.
        //
        // Face is Start dark glass. `GlassEdge.body` is still 0. The
        // 6 px iceSheen + 3 px iceLip crown is gone (owner 10:03 /
        // TRK-3056). GlassEdge edging stays.
        //
        //   · `Pane` with `fill: Theme.panelMid` (alpha 0.34) — Start's
        //     own body (`Launcher.qml` `id: card`). Not `Theme.elevated`.
        //   · A swellGround `Rectangle` UNDER the paint (early child,
        //     before GlassEdge / content): Top/Mid/Foot 0.84 / 0.89 / 0.93,
        //     `radius: Theme.r2`. Same stops as Start. No swirl Loader
        //     (Start's is `active: false` anyway).
        //   · `GlassEdge` with **`body: 0`**. This is the WIP-259 line.
        //     Glaze, Lip, Sheen, Bleed, MirrorEdge and ReactiveEdge all
        //     stay: they are light IN the pane and they raise the face.
        //   · No 6 px glacier[6] iceSheen / 3 px iceLip. Owner 10:03:
        //     that was the whitish strip on top of every plate. Do not
        //     restack it. GlassEdge's own faint sheen (edging) stays.
        //
        // The acceptance bar is "reads like Start AND does not read as a
        // dark box". The 08-24 edge pass is in docs/proof/widgets-pane-0824/.
        property bool hovered: false
        // 2026-11-27, the polish pass. `pressed`: a card that is one big
        // button (Clock, SYSTEM) answers the press through the same rim light
        // hover already uses. `scrollHold`: set by a ChipScroll while the
        // pointer is on a list that can scroll, so a drag there scrolls the
        // list instead of moving the card.
        property bool pressed: false
        property bool scrollHold: false

        // The content inset. Named because v2's chips derive their height
        // from their body and the arithmetic has to agree with the anchor
        // margin below, in one place rather than six.
        readonly property int pad: Theme.s5

        // ── 0 · THE FLOOR IS THE HEADLINER, AND IT IS NOT DRAWN HERE ────
        // RULED 2026-08-29 (TRK-3401). This chip carries layers 1-4 and no
        // explicit floor, and that is a decision, not a gap.
        //
        // WHAT THIS COMPONENT IS, stated plainly because the question was
        // asked and the obvious guess is wrong: `WidgetChip` is not a toggle
        // and not a button inside a widget. It IS the desktop widget CARD —
        // a `PanelWindow` on `WlrLayer.Bottom`, six of them (clock, vitals,
        // sticky, calendar, weather, nowplaying). It has NO latched state of
        // any kind; its only states are `hovered` and `living`. The
        // latch/swirl model lives in `SwirlChip.qml` and `Pane.livingPaint`
        // and is worn by SidePanel rows — a different component family. So
        // "gate the floor on latch state, the way the swirl is gated" has
        // nothing here to gate on, and the mirror worry — a floor popping in
        // and out on a frequently-tapped control — cannot arise either.
        //
        // WHY NO FLOOR. Windows always cover widgets (see the design rules in
        // this file's header). A Bottom-layer surface therefore has NOTHING
        // behind it but the desktop ground itself — the Headliner sky, or the
        // wallpaper. `SetSlab.qml`'s defect (TRK-3310) is backdrop
        // transmittance through a surface that floats over your WINDOWS, and
        // that defect cannot occur on this component at all.
        //
        // So the floor buys nothing here, and it costs the one thing the
        // glass can actually transmit. Transmittance at the crown is
        // (1 - 0.34) x (1 - 0.84) = 10.6%, and on this surface that is the
        // starfield showing through the pane. Compositing the stack over the
        // sky lands the crown at ~#010305; over a `Theme.elevated` floor it
        // is #020507 — one to two counts per channel, below what the eye
        // resolves on a near-black ground, and the owner's own reference
        // capture brackets BOTH (it measures widget interiors at
        // #020306…#030e14). Paying a visible loss for an invisible gain is
        // the wrong trade.
        //
        // ⚠ A CORRECTION, recorded rather than quietly dropped: an earlier
        // draft of this note claimed the 10.6% was "the living paint, the
        // subject of TRK-3395..3398". That was wrong. `paintPlumHorizon` is
        // read by `SwirlChip.qml` and nothing else, and commit b72ed65e is
        // BarSeam's display pass plus the control paint — neither is what
        // sits behind a widget. What sits behind a widget is the Headliner.
        //
        // THE INVARIANT THIS RULING RESTS ON is the layer, and only the
        // layer: `WlrLayershell.layer: WlrLayer.Bottom`, set below. If a chip
        // is ever promoted to Top or Overlay it gains a real backdrop, the
        // TRK-3310 defect becomes possible, and it needs a floor that day —
        // either `Theme.elevated` or a `SkyBehind` (which is what the Start
        // menu, Clock, flyout and crest use, and which is NOT free: it is a
        // screen-size sky per surface, gated on `live` for exactly that
        // reason, WIP-245).
        //
        // ── TRANSMITTANCE, MEASURED · TRK-3603/3604 (2026-08-31) ────────
        // The 10.6% above is arithmetic. It has now been photographed, on
        // the SYSTEM vitals card, same rect, same nested session, ground
        // painted by swaybg at wlr level 0 with no sky surface present:
        // over pure black the card reads p5 3.14 / mean 28.75, over pure
        // WHITE p5 16.50 / mean 45.02. So the face transmits 5.2% at its
        // darkest fifth and 6.38% on the mean — inside the 10.6% crown /
        // 4.6% foot bracket this note derives, and the derivation is
        // therefore sound. Against `suxyn-violet-rapture`, whose mean Y
        // behind this card is 76.21, that 6.38% is +1.07 at p5 and +4.86
        // on the mean, and the card's internal contrast (p95 - p5) does
        // not fall at all: 178.57 over black, 180.01 over the wallpaper.
        // Numbers and captures: docs/proof/widgetglass-0831/.
        //
        // ⚠ THE INVARIANT IS NOT ONLY THE LAYER. The paragraph above says
        // the ruling rests on `WlrLayer.Bottom` "and only the layer". That
        // is incomplete, and the missing half is the one that moved: the
        // trade also assumed WHAT IS BEHIND IS NEAR-BLACK. It survives a
        // bright wallpaper — 6.38% of it is a count or five — but it would
        // not survive a bright surface introduced UNDER these chips at the
        // same level. Re-measure before assuming, do not re-derive.
        //
        // AND IT IS NOT WHERE THE WIDGETS WASH OUT. Measured the same
        // night on the same rect: with `sky_mode: "voyage"` +
        // `voyage_enabled: false` the Starlight surface — Bottom layer,
        // same level as these chips — lands ABOVE the cards and paints its
        // nebula over them, taking the range from 178.57 to 128.96 over a
        // BLACK ground (the wallpaper is not involved) and 121.26 over
        // the wallpaper. The shipped `sky_mode: "headliner"` does not do
        // this (180.06). That is 87% of the loss, it is a stacking order
        // and not a material, and it is NOT fixable in this file:
        // `WlrLayer.Bottom` is already the highest rung a surface can hold
        // without covering the owner's windows. See TRK-3605.
        Pane {
            id: face
            // ── the widgets step back for the flyout ────────────────────
            // The flyout opens at the right screen edge, which is where this
            // deck lives, so it lands on the chips and leaves their readouts
            // half-covered. Owner's call (2026-09-07): fade them.
            //
            // ⚠ ON THE FACE, NOT ON THE CONTENT. Fading only the inner column
            // left the empty glass FRAMES hanging there — six lit outlines
            // around nothing, which read worse than the overlap did. The face
            // is the glass, so fading it takes the frame with it.
            //
            // ⚠ OPACITY, NOT `visible`, on the window itself: a chip is a
            // layer-shell PanelWindow on WlrLayer.Bottom, and hiding one tears
            // the surface down and rebuilds it on the way back — heavier, and
            // visibly late. The surface stays; the glass fades.
            // Owner 2026-09-07, second pass: DIM, not hide. Fading them all
            // the way out made the deck vanish and reappear, which he noticed
            // and asked about; at 0.22 the chips read as sitting BEHIND the
            // panel instead of being half-covered by it, and you can still
            // glance a value while the panel is open.
            opacity: Bus.flyoutOpen ? 0.22 : 1
            visible: opacity > 0.01
            Behavior on opacity {
                NumberAnimation {
                    duration: Theme.durBase
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Theme.curveMove
                }
            }
            x: chip.padL
            y: chip.padT
            width: chip.chipW
            height: chip.chipH
            elevation: chip.zRole
            fill: Theme.panelMid
            radius: Theme.r2
            // A themed face draws its own ground (FaceSlab); the glass
            // material stands down rather than painting under it.
            bare: chip.themed
            // Hover is expressed as LIGHT, never as a second outline colour
            // (Pane.qml §4.4: "Never a blue outline"). `focusLevel` widens
            // and lifts the same dispersive rim that is already there, so a
            // hovered card is the same object under more light.
            focusLevel: chip.pressed ? 0.80 : (chip.hovered ? 0.45 : 0)
            Behavior on focusLevel {
                NumberAnimation { duration: Theme.durQuick }
            }

            // Start dark glass: swell under panelMid, before GlassEdge /
            // content. Same Top/Mid/Foot as Launcher.qml `id: card`.
            // ABOVE the card's Pane: a rounded gradient here would paint
            // over the cut corner, so the chamfer would be erased on all six
            // desktop widgets rather than merely missed.
            CutRect {
                visible: !chip.themed
                anchors.fill: parent
                radius: Theme.r2
                gradTop:  Theme.swellGroundTop
                gradMid:  Theme.swellGroundMid
                gradFoot: Theme.swellGroundFoot
            }

            // ── LAYERED GLASS UNDER A THEMED FACE (widgets-merge 2026-11-22) ──
            // A themed card's Pane is `bare` (golden line above) so it paints
            // no material of its own. WidgetGlass.qml re-draws the SAME glass
            // pieces the classic chip uses — Pane material, swell ground,
            // GlassEdge, MirrorEdge, outline — with identical arguments, under
            // the face art, only while a themed face is showing. Nothing above
            // is edited; classic never sees visible: chip.themed.
            WidgetGlass {
                visible: chip.themed
                anchors.fill: parent
                hovered: chip.hovered
                zRole: chip.zRole
                quiet: chip.quiet
            }

            HoverHandler { onHoveredChanged: chip.hovered = hovered }

            GlassEdge {
                visible: !chip.themed
                anchors.fill: parent
                radiusTL: Theme.r2; radiusTR: Theme.r2
                radiusBR: Theme.r2; radiusBL: Theme.r2
                // ⚠ ZERO, and the comment block above is the whole reason.
                // This is the one property that turns this card back into
                // WIP-259's dark box. Start's card is also 0.
                body: 0
                wash: 0
                // A chip is a smaller piece of the same glass, so the Lip
                // and Sheen come down a notch — GlassEdge's own note on
                // `edging`.
                edging: chip.quiet ? 0.70 : chip.zRole === 0 ? 0.70 : 0.85
            }
            MirrorEdge {
                visible: !chip.themed
                radiusTL: Theme.r2; radiusTR: Theme.r2
                radiusBR: Theme.r2; radiusBL: Theme.r2
                // The popup runs depth 14 / 0.62 at 320 px and r3. These
                // cards are smaller and rounder-cornered, and a quiet card
                // is quiet in its reflection too.
                depth: 10
                strength: chip.quiet ? 0.34
                        : chip.zRole === 0 ? 0.34
                        : chip.zRole === 1 ? 0.46 : 0.58
            }
            Loader {
                anchors.fill: parent
                active: chip.living
                sourceComponent: ReactiveEdge {
                    radiusTL: Theme.r2; radiusTR: Theme.r2
                    radiusBR: Theme.r2; radiusBL: Theme.r2
                    baseStrength: 0.22
                    // TRK-3652 - no resting outer halo, same as every
                    // floating pane (TRK-3649). Exactly two chips reach
                    // this Loader, `living: true`: wVitals (the SYSTEM
                    // card) and wPlaying. That is why the owner saw the
                    // band on "the system one" and nowhere else among the
                    // widgets after the pane fixes landed - every other
                    // chip draws no ReactiveEdge at all, so it had nothing
                    // to switch off. The LIVING BORDER IS UNTOUCHED: the
                    // rim line still carries the CPU-band mood at 0.22 and
                    // the halo still blooms on a beat, from 0 instead of
                    // from a permanent 8 px.
                    haloAtRest: false
                }
            }

            // ── 4 · THE SEAM (TRK-3372) ─────────────────────────────
            // 1 px, Theme.lookSeam — the last of the canonical five, and the
            // one this card did not have. `SetSlab.qml` draws it on every
            // Settings surface and `widget_face()` on every GTK card, both
            // deriving the value from THIS component as the reference; the
            // reference itself was leaning on `Pane`'s dispersive rim,
            // which is ELEVATION (§4.3, "elevation is light") and not the
            // seam. They are different cues doing different jobs, and the
            // whole build had one of them everywhere except here.
            //
            // Same alphas as SetSlab so a widget and a Settings card are
            // the same object: 0.45 at rest, 0.85 lifted. Hover stays
            // LIGHT — `focusLevel` on the Pane above is what widens, and
            // this rides with it rather than replacing it.
            // The widget's OUTLINE — the one line the eye follows around
            // the corner, so a rounded hairline on a cut card is the most
            // visible way to get this wrong.
            CutRect {
                visible: !chip.themed
                anchors.fill: parent
                radius: Theme.r2
                color: "transparent"
                borderWidth: Theme.lookOutlineW
                borderColor: Theme.soften(Theme.lookSeam,
                                          chip.hovered ? 0.85
                                          : (Theme.lookMagma ? 0.62 : 0.45))
                Behavior on borderColor {
                    ColorAnimation { duration: Theme.durQuick }
                }
            }

            // ── the widgets step back for the flyout ────────────────
            // The flyout opens at the right screen edge, which is where this
            // deck lives, so it lands on top of the chips and leaves their
            // readouts half-covered. Owner's call (2026-09-07): fade.
            //
            // ⚠ OPACITY, NOT `visible`. A chip is a layer-shell PanelWindow
            // on WlrLayer.Bottom; hiding one tears the surface down and
            // rebuilds it on the way back, which is both heavier and visibly
            // late. The surface stays, its content fades.
            //
            // Bound to the flag SidePanel already maintains on every open and
            // close, so there is no second source of truth to drift.
            Item {
                id: inner
                anchors.fill: parent
                anchors.margins: chip.themed ? 0 : chip.pad
                // The themed face. Inactive (and so absent) on classic.
                Loader {
                    id: faceLoader
                    anchors.fill: parent
                    active: chip.faceStyle !== "classic"
                    source: chip.faceStyle !== "classic"
                            ? Qt.resolvedUrl("faces/" + chip.faceStyle + "/" + chip.slug + ".qml") : ""
                    onLoaded: faceLoader.item.host = chip
                }
            }

            DragHandler {
                id: grab
                enabled: !chip.scrollHold
                target: null
                acceptedButtons: Qt.LeftButton
                cursorShape: Qt.SizeAllCursor
                // Sticky keeps the field; drag from empty chrome / header.
                grabPermissions: PointerHandler.CanTakeOverFromItems
                                 | PointerHandler.ApprovesTakeOverByAnything
                onActiveChanged: {
                    chip.dragging = grab.active;
                    if (grab.active)
                        return;
                    var nx = Math.round((chip.placedX + chip.growX) / 24) * 24;
                    var ny = Math.round(chip.placedY / 24) * 24;
                    var keys = {};
                    keys["widget_" + chip.slug + "_x"] = nx;
                    keys["widget_" + chip.slug + "_y"] = ny;
                    keys["widget_" + chip.slug + "_placed"] = true;
                    SettingsStore.setValues(keys);
                    chip.dragDX = 0;
                    chip.dragDY = 0;
                }
                onTranslationChanged: {
                    if (!grab.active)
                        return;
                    chip.dragDX = grab.translation.x;
                    chip.dragDY = grab.translation.y;
                }
            }

            // Right-click on any widget: the small menu a regular desktop gives
            // a gadget. Handlers only; no change to how a widget looks.
            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: chip.openChipMenu()
            }
        }
    }

    // ── the shared small parts ───────────────────────────────────────────
    // Three of these existed six times inline, in six slightly different
    // weights, which is half of why the chips read as one flat treatment:
    // no chip had a HEADER, so every chip was a body.

    // The section head. Uppercase micro Inter with the shell's standing
    // micro tracking — the same typographic label the Start rail, the
    // flyout sections and MonthCalendar's weekday row already speak in.
    // §0 rule 1: uppercase here is typographic, not textual.
    // 2026-11-27, the polish pass: the title and the trail are two faces (Inter
    // and the numeral face). They are put on ONE baseline and both are placed
    // on whole pixels (a row layout centres each by its own box, and a
    // layout's baseline mode parks text on a fraction of a pixel).
    component ChipHead: Item {
        id: head
        property string title: ""
        property string trail: ""
        // A state light, off unless the chip has state to report. See the
        // success ruling in the Vitals block below for why this is the only
        // green in this file.
        property bool pip: false
        property color pipColor: Theme.success.body
        Layout.fillWidth: true
        implicitHeight: Math.ceil(headTitle.implicitHeight)
        Rectangle {
            visible: head.pip
            x: 0
            y: Math.round((head.height - 7) / 2)
            width: 7; height: 7; radius: 3.5
            color: head.pipColor
            Behavior on color { ColorAnimation { duration: Theme.durBase } }
        }
        Text {
            renderType: Theme.textCrisp
            id: headTitle
            x: head.pip ? 7 + Theme.s3 : 0
            y: 0
            text: head.title
            color: Theme.textDim              // 8.60:1 on Theme.elevated
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Theme.wStrong
            font.letterSpacing: Theme.trackMicro
        }
        Text {
            renderType: Theme.textCrisp
            id: headTrail
            visible: text.length > 0
            x: Math.round(head.width - implicitWidth)
            y: root.onBase(headTitle, headTrail)
            text: head.trail
            color: Theme.textMuted            // 12.26:1 on Theme.elevated
            font.family: Theme.fNum
            font.pixelSize: Theme.tMicro
            font.features: ({ "tnum": 1 })
        }
    }

    // A hairline between a head and its body. ALPHA, therefore a seam and
    // not a state (`_tokens.edges.seams.idle._role`) — seams are exempt
    // from the 3:1 mark floor by that ruling, which is why this is the one
    // element here with no ratio quoted against it.
    //
    // 2026-11-27, the polish pass: the hairline is ETCHED. A 1 px cut (dark)
    // with its lit lower lip (the old seam, same colour and strength), both
    // fading out over the last few pixels at either end so the rule melts
    // into the glass instead of stopping at the padding. Two static
    // rectangles; nothing animates.
    component ChipRule: Item {
        id: rule
        Layout.fillWidth: true
        Layout.preferredHeight: 2
        implicitHeight: 2
        height: 2
        Rectangle {
            width: rule.width; height: 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.00; color: Theme.soften(Theme.void_, 0.0) }
                GradientStop { position: 0.08; color: Theme.soften(Theme.void_, 0.55) }
                GradientStop { position: 0.92; color: Theme.soften(Theme.void_, 0.55) }
                GradientStop { position: 1.00; color: Theme.soften(Theme.void_, 0.0) }
            }
        }
        Rectangle {
            y: 1
            width: rule.width; height: 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.00; color: Theme.soften(Theme.lookSeam, 0.0) }
                GradientStop { position: 0.08; color: Theme.soften(Theme.lookSeam, 0.34) }
                GradientStop { position: 0.92; color: Theme.soften(Theme.lookSeam, 0.34) }
                GradientStop { position: 1.00; color: Theme.soften(Theme.lookSeam, 0.0) }
            }
        }
    }

    // TRK-3762. This was a Canvas drawing a 1.4 px `glacier[5]` polyline —
    // the flattest object in the widget deck and, by rule 4, a colourblind
    // one: a processor at 8% and one at 96% drew the same picture in the
    // same cyan. It is now the shared segmented-cell field, so the history
    // carries its own load bands and this deck speaks the same language as
    // Monitor's graphs and the owner's reference images.
    //
    // ⚠ THE BODY IS ONE LINE ON PURPOSE. `CellSpark` is the one definition
    // (its Cairo twin is `nyxus_cells.cell_field`); re-cutting the geometry
    // here is how `nyxus_media.py` ended up with a second glass recipe that
    // TRK-3275/TRK-3371 had to delete. The alias exists only so the ~6 call
    // sites in this file keep their name.
    //
    // It is also cheaper than what it replaces: the Canvas rasterised the
    // whole strip in software on every samples change, per chip, several
    // times a minute. Retained Rectangles do that work once and then nothing.
    // the trend line, restored (owner 2026-09-07)
    // d3e96c6f counted these into lit cells. He reversed it: a graph is a
    // LINE. This is the pre-d3e96c6f Canvas verbatim, with `banded` kept as
    // an accepted no-op so the battery chip that opts out still loads.
    component ChipSpark: Canvas {
        id: spark
        property var samples: []
        property bool banded: true      // accepted, inert -- see MeterRow
        property color stroke: Theme.lookPale
        Layout.fillWidth: true
        implicitHeight: 16
        onSamplesChanged: requestPaint()
        onWidthChanged: requestPaint()
        onStrokeChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var s = spark.samples || [];
            if (s.length < 2 || width < 8 || height < 4)
                return;
            var mx = 1;
            for (var i = 0; i < s.length; i++) {
                var n = Number(s[i]);
                if (n > mx) mx = n;
            }
            ctx.strokeStyle = spark.stroke;
            ctx.lineWidth = 1.4;
            ctx.beginPath();
            for (var j = 0; j < s.length; j++) {
                // Vertices on pixel centres: the same line, without the grey
                // fringe a fractional vertex gives every flat run.
                var x = Math.round(j * (width - 1) / (s.length - 1)) + 0.5;
                var y = Math.round(height - 1 - (Number(s[j]) / mx) * (height - 2)) + 0.5;
                if (j === 0) ctx.moveTo(x, y);
                else ctx.lineTo(x, y);
            }
            ctx.stroke();
        }
    }

    // 2026-11-27, the polish pass: label, detail and readout on ONE baseline,
    // all three on whole pixels (see ChipHead).
    component RateRow: Item {
        id: rate
        property string label: ""
        property string detail: ""
        property bool   detailOk: false
        property string readout: ""
        Layout.fillWidth: true
        implicitHeight: Math.ceil(rateLabel.implicitHeight)
        Text {
            renderType: Theme.textCrisp
            id: rateLabel
            x: 0
            y: 0
            width: Math.max(0, (rateDetail.visible ? rateDetail.x : rateReadout.x) - Theme.s3)
            text: rate.label
            color: Theme.textMuted            // 12.26:1
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
        }
        Text {
            renderType: Theme.textCrisp
            id: rateDetail
            visible: text.length > 0
            width: Math.min(96, Math.ceil(implicitWidth))
            x: Math.round(rateReadout.x - Theme.s3 - width)
            y: root.onBase(rateLabel, rateDetail)
            text: rate.detail
            color: rate.detailOk ? Theme.success.dim   // 8.10:1
                                 : Theme.textDim       // 8.60:1
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            elide: Text.ElideRight
        }
        Text {
            renderType: Theme.textCrisp
            id: rateReadout
            // A long device name gives way before it can run over the label.
            width: Math.min(Math.ceil(implicitWidth), Math.round(rate.width * 0.72))
            x: rate.width - width
            elide: Text.ElideRight
            y: root.onBase(rateLabel, rateReadout)
            text: rate.readout
            color: Theme.text                 // 16.70:1
            font.family: Theme.fNum
            font.pixelSize: Theme.tMicro
            font.features: ({ "tnum": 1 })
        }
    }

    // ── 2026-11-27 · the polish pass: controls that answer the pointer ────
    // Owner: "polish everything up a lot heavier ... tighter, cleaner,
    // sharper". Three small parts so that EVERY control on a card has the same
    // rest / hover / pressed states, on the same plate, on whole pixels:
    //
    //   ChipLink   a word you can tap ("Notes", "10 days", "Clear 2 done")
    //   ChipIcon   a glyph you can tap (pin, day, remove)
    //   ChipKey    a transport key (Now Playing), around the shell's MediaGlyph
    //
    // The widgets' radius ladder, in one place: the card is Theme.r2 (14), a
    // plate inside it Theme.r1 (8), a control `rCtl` (4), a pip `rPip` (2).
    // Spacing is Theme.s1..s8 only.
    readonly property int rCtl: Theme.s2
    readonly property int rPip: Theme.s1
    // One row height for every list on the cards (calendar NEXT, weather days),
    // and how much of the next row shows when a list has more (it dissolves).
    readonly property int rowH: 18
    readonly property int peek: 10

    // WHOLE PIXELS. `onBase` puts one label on another's baseline and on the
    // pixel grid at once (both must share a parent); `mid` centres on a whole
    // pixel. A row layout's baseline mode and `anchors.baseline` both leave
    // text on a fraction of a pixel, which is soft text, so the cards place
    // their labels with these two instead.
    function onBase(ref, me) { return Math.round(ref.y + ref.baselineOffset - me.baselineOffset); }
    function mid(outer, inner) { return Math.round((outer - inner) / 2); }

    component ChipLink: Item {
        id: link
        property string text: ""
        property color rest: Theme.textDim
        signal tapped()
        implicitWidth: Math.ceil(linkText.implicitWidth) + 2 * Theme.s2
        implicitHeight: Math.ceil(linkText.implicitHeight) + 2 * Theme.s1
        // So a link can sit on the same baseline as the text beside it.
        baselineOffset: linkText.y + linkText.baselineOffset
        Rectangle {
            anchors.fill: parent
            radius: root.rCtl
            color: Theme.soften(Theme.stateLayer[5],
                                linkTap.pressed ? 0.24 : (linkHov.hovered ? 0.14 : 0))
        }
        Text {
            id: linkText
            renderType: Theme.textCrisp
            x: Theme.s2
            y: Theme.s1
            text: link.text
            color: linkTap.pressed ? Theme.stateLayer[0]
                 : (linkHov.hovered ? Theme.text : link.rest)
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Theme.wStrong
        }
        HoverHandler { id: linkHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: linkTap; onTapped: link.tapped() }
    }

    component ChipIcon: Item {
        id: btn
        property string name: "plus"
        property color rest: Theme.textMuted
        // A latched control (a pinned row) keeps its own colour at rest.
        property bool on: false
        property color onColor: Theme.goldGlow
        signal tapped()
        implicitWidth: 20
        implicitHeight: 20
        Rectangle {
            anchors.fill: parent
            radius: root.rCtl
            color: Theme.soften(Theme.stateLayer[5],
                                btnTap.pressed ? 0.26 : (btnHov.hovered ? 0.16 : 0))
        }
        ChipGlyph {
            x: 2; y: 2
            name: btn.name
            color: btnTap.pressed ? Theme.stateLayer[0]
                 : (btn.on ? btn.onColor : (btnHov.hovered ? Theme.text : btn.rest))
        }
        HoverHandler { id: btnHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: btnTap; onTapped: btn.tapped() }
    }

    component ChipKey: Item {
        id: key
        property string name: "play"
        property int glyph: 16
        property bool live: true
        property color rest: Theme.textMuted
        signal tapped()
        implicitWidth: 28
        implicitHeight: 28
        Rectangle {
            anchors.fill: parent
            radius: root.rCtl
            visible: key.live
            color: Theme.soften(Theme.stateLayer[5],
                                keyTap.pressed ? 0.26 : (keyHov.hovered ? 0.16 : 0))
        }
        MediaGlyph {
            x: Math.round((key.width - key.glyph) / 2)
            y: Math.round((key.height - key.glyph) / 2)
            name: key.name
            size: key.glyph
            color: !key.live ? Theme.lookSeam
                 : (keyTap.pressed ? Theme.stateLayer[0]
                 : (keyHov.hovered ? Theme.text : key.rest))
        }
        HoverHandler { id: keyHov; enabled: key.live; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: keyTap; enabled: key.live; onTapped: key.tapped() }
    }

    // ── Clock ────────────────────────────────────────────────────────────
    // Was: one centred numeral and a date, in 120 px, of which the numeral
    // used 64. Now: the numeral keeps its billing, seconds ride beside it so
    // the chip is visibly LIVE at a glance rather than once a minute, and
    // the footer carries how far through the day you actually are.
    WidgetChip {
        id: wClock
        slug: "clock"
        // LEFT column: Clock → SYSTEM. Two cards, because SYSTEM alone is
        // taller than the other three put together (TRK-3231).
        columnTail: wVitals
        // SWELL. This is the card the owner held up against the Clock
        // POPUP, and the popup is a swell — same subject, same rung, so
        // the desktop copy and the flyout are one object seen twice.
        // ⚠ OWNER RULING 2026-08-31, TRK-3544 — was `2`. He asked why only
        // the Clock and SYSTEM wore a lit rim while the Calendar, Weather
        // and Note did not, and then: "i think i like it with out that look
        // though looks cleaner to me with out it." The tier was real design
        // — the comment above each of these three still records why each was
        // a swell — but the STEP was not a ramp. `e1Bloom` is 0 and `e2Bloom`
        // is 20, so rung 2 did not glow more than rung 1, it glowed where
        // rung 1 did not glow at all; and the rim (0.58 -> 0.88) and the
        // MirrorEdge fall (0.46 -> 0.58) both stepped at the same boundary.
        // Three cues moving together across a cliff is why it read as "these
        // two have edges and those do not" instead of as a hierarchy.
        // Restore by setting this back to 2; nothing else was touched.
        zRole: 1
        classicW: 300
        classicH: Math.ceil(clockBody.implicitHeight) + 2 * pad
        columnShift: root.leftThemed ? Prefs.widgetThemeShift : 0
        sessionLocked: root.locked

        property date now: new Date()
        // The next reminder, for the themed faces (the classic body reads the
        // same store inline below). { ts, text, kind } or null.
        readonly property var nextUp: {
            Reminders.items;
            var u = Reminders.upcoming(1);
            return u.length > 0 ? u[0] : null;
        }
        // 0..1 through the local day. Derived from the clock this chip is
        // already running; no new source, no new timer.
        readonly property real dayFrac: {
            var d = wClock.now;
            return (d.getHours() * 3600 + d.getMinutes() * 60 + d.getSeconds())
                   / 86400;
        }

        // ── THE SECOND ZONE · read from the tz database, not from Intl ────
        // This row used to be built with `new Intl.DateTimeFormat(...)` in a
        // try/catch. PROBED on his machine, 2026-09-08, in a throwaway
        // Quickshell instance:
        //     ReferenceError: Intl is not defined
        // QML's V4 engine ships no `Intl` object at all, so the try block
        // threw on the FIRST statement, every evaluation, on every machine
        // — and the catch arm printed `New York  ·  America/New_York`. That
        // is the raw IANA id with its underscore, which is what the owner
        // sees; and the row never once showed a New York TIME, which is the
        // whole reason the row exists. (`Clock.qml:166 worldLine()` is the
        // same dead branch for four cities and is NOT fixed here — it is
        // another lane's file. Same mechanism, same probe.)
        //
        // `date` reads /usr/share/zoneinfo, so DST is the zone database's
        // problem and not a hand-rolled US rule that goes wrong the year
        // Congress moves the date. One `sh` per minute, on the same cadence
        // the weather chip already uses, and only while the chip is visible.
        // Both formats come back in one line so the 12/24 h toggle does not
        // wait for the next tick.
        property string zoneT24: ""
        property string zoneT12: ""
        property string zoneAbbr: ""
        readonly property string zoneName: qsTr("New York")

        Process {
            id: zoneRead
            command: ["sh", "-c",
                "TZ=America/New_York date +'%H:%M|%-I:%M %p|%Z'"]
            stdout: StdioCollector {
                onStreamFinished: {
                    var p = text.trim().split("|");
                    wClock.zoneT24  = (p[0] || "").trim();
                    wClock.zoneT12  = (p[1] || "").trim();
                    wClock.zoneAbbr = (p[2] || "").trim();
                }
            }
        }
        // Aligned to the minute boundary (QA 2026-11-20): a free-running
        // 60 s timer read the zone up to a minute late, so New York showed
        // 2:15 beside a main clock at 2:16. Still one `sh` per minute.
        Timer {
            id: zoneTick
            running: wClock.visible
            interval: 60000; repeat: true
            triggeredOnStart: true
            onTriggered: {
                zoneRead.running = true;
                zoneTick.interval = 60000 - (Date.now() % 60000) + 250;
            }
        }

        ColumnLayout {
            id: clockBody
            visible: !wClock.themed
            // Width only. chipH is derived from implicitHeight, so filling
            // the parent height was a rearrange loop (RowLayout @958).
            width: parent.width
            spacing: Theme.s3

            RowLayout {
                id: timeRow
                Layout.fillWidth: true
                spacing: Theme.s4

                Text {
                    renderType: Theme.textCrisp
                    // ⚠ `Prefs.timeBare`, NOT `Prefs.timeFmt` — TRK-3907,
                    // and this is the defect the owner reported three times.
                    // `timeFmt`'s 12-hour arm is "h:mm AP", so this drew the
                    // meridiem INSIDE the 64 px numeral while the small "AP"
                    // below drew it a second time; "11:28 PM" in 64 px
                    // Orbitron measures ~360 px against a 276 px content box
                    // (chipW 300 less two `pad` of 12), and a RowLayout
                    // cannot shrink a Text with no bounded width — so the
                    // overrun put the seconds, the marker and the row
                    // beneath them out on the wallpaper. The marker belongs
                    // to the column beside this one, at `tMicro`, exactly
                    // once. See `Prefs.timeBare` for why the numerals-only
                    // form has to be a function and not a format string.
                    id: bigTime
                    text: Prefs.timeBare(wClock.now)
                    color: Theme.text                 // 16.70:1 on Theme.elevated
                    // The largest numeral in the build, read at room distance
                    // and nothing but digits — `fTech`'s whole reason for
                    // shipping. JetBrainsMono held this because it was the only
                    // numeral face the shell knew about; it is a CODE face,
                    // drawn for a 13px line of source, and at 64px its terminal
                    // serifs read as clutter rather than as a clock.
                    font.family: Theme.fTech
                    font.pixelSize: Theme.tJumbo
                    font.weight: Theme.wStrong
                    font.letterSpacing: Theme.trackTech
                    // A minute must not shift the colon sideways.
                    font.features: ({ "tnum": 1 })
                    // The fence, so this can never leave the card again for
                    // any other reason — a wider fallback face, a 1.40 font
                    // scale, a locale whose 12-hour hour is two digits. A
                    // bounded width plus HorizontalFit means the numeral
                    // SHRINKS to fit rather than overflowing, and it never
                    // elides: a clipped clock is worse than a slightly
                    // smaller one. At the shipping 276 px box "11:28" sits
                    // well inside the bound, so this costs nothing today and
                    // is only ever a floor.
                    // ⚠ BOUNDED, NOT FILLED. Owner 2026-09-07: "the seconds
                    // and then where it says AM they are way to far away from
                    // the time where they should be next to".
                    //
                    // `fillWidth` made this numeral eat every spare pixel in
                    // the row, and since the spacer at the end of the row also
                    // fills, the two split the slack and shoved the
                    // seconds/meridiem column into the middle of the card,
                    // stranded away from the digits they belong to.
                    //
                    // A MAXIMUM keeps the whole fence the comment above
                    // describes — the text is still bounded, so HorizontalFit
                    // still shrinks it rather than letting it overrun the card
                    // — while letting it take only the width it actually
                    // needs, so the seconds sit against it.
                    Layout.maximumWidth: Math.max(1, wClock.chipW - 2 * wClock.pad
                                                     - secCol.implicitWidth
                                                     - timeRow.spacing)
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: Theme.tDisplay
                }

                ColumnLayout {
                    id: secCol
                    Layout.alignment: Qt.AlignBottom
                    // ON THE NUMERAL'S BASELINE (2026-11-27). This was a flat
                    // `Theme.s5` under the column, which only looked right for
                    // one font size. The margin is now the numeral's own
                    // descent less the last line's, so "AM" (or the seconds, on
                    // a 24-hour clock) stands on the line the digits stand on.
                    readonly property Item lastLine: apText.visible ? apText : secText
                    Layout.bottomMargin: Math.max(0, Math.round(
                        (bigTime.height - bigTime.baselineOffset)
                        - (secCol.lastLine.height - secCol.lastLine.baselineOffset)))
                    spacing: 0
                    Text {
                        renderType: Theme.textCrisp
                        // Seconds are the whole reason this chip stops
                        // reading as a sticker: something on it moves.
                        // Deliberately small and dim — a clock you read is
                        // the minutes, a clock you believe is the seconds.
                        id: secText
                        text: Qt.formatTime(wClock.now, "ss")
                        color: Theme.textDim          // 8.60:1
                        font.family: Theme.fTech   // TIMEPIECE -> fTech (gate 13q21): the seconds sit beside the
                        // fTech hour and a clock that changes face mid-readout is
                        // the "clocks disagree again" defect that gate exists for.
                        font.pixelSize: Theme.tCaption
                        font.features: ({ "tnum": 1 })
                    }
                    Text {
                        renderType: Theme.textCrisp
                        id: apText
                        visible: !Prefs.clock24h
                        text: Qt.formatTime(wClock.now, "AP")
                        color: Theme.textDim          // 8.60:1
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.letterSpacing: Theme.trackMicro
                    }
                }

                Item { Layout.fillWidth: true }
            }

            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                // §3: weekday + day + month, compact.
                text: Qt.formatDate(wClock.now, "dddd · d MMMM")
                color: Theme.textMuted                // 12.26:1
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
            }

            ChipRule {}

            // The shared meter, not a seventh copy of one. Ice fill at
            // glacier[5] `#b7e6f2` — 14.00:1 on Theme.elevated — never hot:
            // the time of day is not a warning.
            MeterRow {
                Layout.fillWidth: true
                label: qsTr("Day")
                value: wClock.dayFrac
                readout: Math.round(wClock.dayFrac * 100) + "%"
            }

            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: {
                    var hm = Prefs.clock24h ? wClock.zoneT24 : wClock.zoneT12;
                    if (hm === "")
                        // First tick has not landed yet. The place name on
                        // its own is true and quiet; the raw id never was.
                        return wClock.zoneName;
                    return wClock.zoneName + "  " + hm
                           + (wClock.zoneAbbr === ""
                              ? "" : "  ·  " + wClock.zoneAbbr);
                }
                color: Theme.textDim
                font.family: Theme.fTech
                font.pixelSize: Theme.tMicro
                font.features: ({ "tnum": 1 })
                elide: Text.ElideRight
            }

            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: (Reminders.items, Reminders.upcoming(1).length > 0)
                text: {
                    Reminders.items;
                    var u = Reminders.upcoming(1);
                    if (u.length === 0)
                        return "";
                    var t = Qt.formatTime(new Date(u[0].ts), Prefs.timeFmt);
                    return (u[0].kind === "alarm" ? qsTr("Alarm") : qsTr("Next"))
                           + "  " + t + "  ·  " + (u[0].text || "");
                }
                color: Theme.lookHot
                font.family: Theme.fTech
                font.pixelSize: Theme.tMicro
                font.features: ({ "tnum": 1 })
                elide: Text.ElideRight
            }
        }

        // A real destination: the Clock surface, which owns the month and
        // the reminder editor. `Bus.toggleClock()` is its only opener.
        TapHandler {
            onTapped: Bus.toggleClock()
            onPressedChanged: wClock.pressed = pressed
        }

        Timer {
            running: wClock.visible
            interval: 1000; repeat: true
            onTriggered: wClock.now = new Date()
        }
    }

    // ── Vitals ───────────────────────────────────────────────────────────
    // THE card the brief is about. It showed `BAT 99% · CHARGING` and
    // `VOL 0%` — two facts, one of which is on the bar already — while
    // seven live measurements sat unread in `Sys`.
    //
    // Cost, stated honestly rather than waved at. `BorderPulse.qml` latches
    // `Sys.ambientVitals = true` at shell start (2026-08-09, "the border IS
    // looking at cpuPercent all the time now"), so a 5 s core tick —
    // processor, memory, uptime, storage, network, temperature — is ALREADY
    // running whether this chip exists or not. Six of the eight rows below
    // are therefore free.
    //
    // Graphics and fans ride only the 2 s pass (`_vitalsGpuFans`), so this
    // chip declares itself a vitals consumer the same way `SidePanel.qml`
    // and `Launcher.qml` do. The measured delta is one `sh -c` every 2 s
    // instead of every 5 s while the widget is switched ON, and nothing at
    // all while it is off — the file's rule is "nothing polls while
    // hidden", and the Binding's `when` is that rule.
    //
    // A hover-gated Binding was tried first and rejected: at rest the
    // Graphics and Fans rows would sit at 0% / "—" and pop to life under
    // the pointer, which is both a dead row and a layout jump — the exact
    // "empty junk" the Start rail's `has*` gating exists to prevent.
    //
    // Every row is gated on its `Sys.has*` capability flag, so a desktop
    // with no battery, no fans and no util GPU draws six rows rather than
    // three empty ones.
    WidgetChip {
        id: wVitals
        slug: "vitals"
        stackAfter: wClock
        columnTail: wVitals
        // SWELL, and the one card that also gets the LIVING border: its
        // whole subject is the CPU band ReactiveEdge encodes, and it
        // already carries the state light for the same reason. An
        // instrument reporting the machine may report it at its edge too.
        // ⚠ OWNER RULING 2026-08-31, TRK-3544 — was `2`. He asked why only
        // the Clock and SYSTEM wore a lit rim while the Calendar, Weather
        // and Note did not, and then: "i think i like it with out that look
        // though looks cleaner to me with out it." The tier was real design
        // — the comment above each of these three still records why each was
        // a swell — but the STEP was not a ramp. `e1Bloom` is 0 and `e2Bloom`
        // is 20, so rung 2 did not glow more than rung 1, it glowed where
        // rung 1 did not glow at all; and the rim (0.58 -> 0.88) and the
        // MirrorEdge fall (0.46 -> 0.58) both stepped at the same boundary.
        // Three cues moving together across a cliff is why it read as "these
        // two have edges and those do not" instead of as a hierarchy.
        // Restore by setting this back to 2; nothing else was touched.
        zRole: 1
        // ⚠ owner 2026-09-07: no beat pulse on the widgets. These two
        // chips are the ONLY ones that reached the ReactiveEdge Loader,
        // so this is the whole of it for the widget layer.
        living: false
        classicW: 300
        classicH: Math.ceil(vitalsBody.implicitHeight) + 2 * pad
        columnShift: root.leftThemed ? Prefs.widgetThemeShift : 0
        sessionLocked: root.locked
        // For the themed faces: the battery history this card keeps (no
        // second sampler) and the classic battery wording.
        readonly property var histBat: vitalsBody.histBat
        readonly property string batteryReadout: vitalsBody.batteryReadout

        Binding {
            target: Sys
            property: "vitalsActive"
            value: true
            when: wVitals.visible
        }

        ColumnLayout {
            id: vitalsBody
            visible: !wVitals.themed
            anchors.fill: parent
            spacing: Theme.s4

            // ── THE ONE GREEN, AND WHY IT IS HERE AND NOWHERE ELSE ─────
            // `Theme.success` (owner ruling 2026-08-24, hue-locked H151.9)
            // shipped DEFINED BUT UNAPPLIED — its own header says "nothing
            // in the shell renders differently because this property exists.
            // Wiring it into controls is a separate pass." This is the first
            // application, and it is scoped by the test the owner set when
            // he approved it: green must be "telling you something true, not
            // just breaking up the palette for its own sake".
            //
            // So: a state light that reports whether the machine is in band.
            // Green when nothing measured is hot, magma when something is —
            // the same discriminator MeterRow already uses per row, summed
            // into one glance so you do not have to read seven bars to know.
            // It is never decoration: on a machine with no temperature and
            // no battery there is still processor, memory and storage to
            // judge, and the light means what it says.
            //
            //   Theme.success.body  #2cf597  13.10:1 on Theme.elevated
            //   magma[5]            #ff7847   7.20:1 on Theme.elevated
            //
            // The other five chips get NO green, deliberately. A clock, a
            // month, a temperature reading and a track have no good-or-bad
            // state to report, and a green rim on them would be exactly the
            // paint job the ruling excludes.
            readonly property bool inBand:
                Sys.cpuPercent < 90 && Sys.memPercent < 90
                && Sys.diskPercent < 90
                && !(Sys.hasGpu && Sys.gpuPercent >= 90)
                && !(Sys.hasTemp && Sys.tempC >= 85)
                && !(Sys.hasBattery && !Sys.batteryCharging
                     && Sys.batteryPercent <= 15)
            // Remaining, same voice as Memory / Temperature. UPower already
            // owns the number (`Sys.hasBattery` / `Sys.batteryPercent`). No
            // timer: samples ride property notify, never a second poll.
            property var histBat: []
            readonly property string batteryReadout: {
                if (!Sys.hasBattery)
                    return qsTr("unavailable");
                var bits = [qsTr("%1% remaining").arg(Sys.batteryPercent)];
                if (Sys.batteryCharging && Sys.batteryStatusWord.length)
                    bits.push(Sys.batteryStatusWord);
                var t = Sys.battery ? Number(Sys.battery.timeToEmpty) : 0;
                if (!Sys.batteryCharging && t > 0) {
                    var m = Math.round(t / 60);
                    if (m >= 60)
                        bits.push(qsTr("%1 h %2 m").arg(Math.floor(m / 60)).arg(m % 60));
                    else
                        bits.push(qsTr("%1 m").arg(m));
                }
                return bits.join(" · ");
            }
            readonly property string btConnectedNames: {
                var ds = Sys.btDevices;
                var names = [];
                for (var i = 0; i < ds.length; i++) {
                    if (!ds[i] || !ds[i].connected)
                        continue;
                    var n = Sys.btLabel(ds[i]);
                    if (n)
                        names.push(n);
                }
                return names.join(", ");
            }
            Connections {
                target: Sys
                function onBatteryPercentChanged() {
                    if (!Sys.hasBattery)
                        return;
                    var next = vitalsBody.histBat.slice();
                    next.push(Sys.batteryPercent);
                    if (next.length > 36)
                        next.splice(0, next.length - 36);
                    vitalsBody.histBat = next;
                }
            }

            ChipHead {
                title: qsTr("SYSTEM")
                pip: true
                pipColor: vitalsBody.inBand ? Theme.success.body
                                            : Theme.paintLayers.magma[5]
                // §3 uptime: largest two units, no spaces between value and
                // unit. `Sys.uptimeText` already formats it that way.
                trail: Sys.uptimeText.length > 0
                       ? qsTr("Up %1").arg(Sys.uptimeText) : ""
            }
            ChipRule {}

            // MeterRow owns the hot rule: ice `glacier[5]` #b7e6f2 (14.00:1)
            // at rest, `magma[5]` #ff7847 (7.20:1) with a `magma[0]` #f7a83b
            // crown (9.52:1) when the value is a genuine warning. magma[1]
            // through [4] are ground stops and are never reachable from here.
            // Thresholds are the Start rail's, to the number — one machine,
            // one idea of "hot".
            MeterRow {
                Layout.fillWidth: true
                label: qsTr("Processor")
                value: Sys.cpuPercent / 100
                readout: Sys.cpuPercent + "%"
                warn: Sys.cpuPercent >= 75
                hot: Sys.cpuPercent >= 90
            }
            ChipSpark { samples: Sys.histCpu }
            MeterRow {
                Layout.fillWidth: true
                label: qsTr("Memory")
                value: Sys.memPercent / 100
                readout: Sys.memText || (Sys.memPercent + "%")
                warn: Sys.memPercent >= 75
                hot: Sys.memPercent >= 90
            }
            ChipSpark { samples: Sys.histMem }
            MeterRow {
                Layout.fillWidth: true
                visible: Sys.hasGpu
                label: qsTr("Graphics")
                value: Sys.gpuPercent / 100
                readout: Sys.gpuText
                warn: Sys.gpuPercent >= 75
                hot: Sys.gpuPercent >= 90
            }
            TempMeters { Layout.fillWidth: true }
            MeterRow {
                Layout.fillWidth: true
                visible: Sys.cpuFanRpm > 0
                label: qsTr("CPU fan")
                value: Sys.fanBar(Sys.cpuFanRpm)
                readout: Sys.cpuFanRpm + " rpm"
                warn: Sys.fanNear(Sys.cpuFanRpm)
                hot: Sys.fanLimit(Sys.cpuFanRpm)
            }
            MeterRow {
                Layout.fillWidth: true
                visible: Sys.gpuFanRpm > 0
                label: qsTr("GPU fan")
                value: Sys.fanBar(Sys.gpuFanRpm)
                readout: Sys.gpuFanRpm + " rpm"
                warn: Sys.fanNear(Sys.gpuFanRpm)
                hot: Sys.fanLimit(Sys.gpuFanRpm)
            }
            ChipSpark { visible: Sys.hasTemp; samples: Sys.histTemp }
            MeterRow {
                Layout.fillWidth: true
                label: qsTr("Storage")
                value: Sys.diskPercent / 100
                readout: Sys.diskText || (Sys.diskPercent + "%")
                warn: Sys.diskPercent >= 75
                hot: Sys.diskPercent >= 90
            }
            ChipSpark { samples: Sys.histDisk }
            MeterRow {
                Layout.fillWidth: true
                visible: Sys.hasBattery
                label: qsTr("Battery")
                value: Sys.batteryPercent / 100
                // Battery is the one meter here whose scale is INVERTED:
                // 95% is good, 8% is the emergency. Banding by magnitude
                // would paint a full battery magma, so the load bands are
                // off and the `hot` predicate below owns the colour.
                banded: false
                readout: vitalsBody.batteryReadout
                // Same two steps as the battery watcher: 20% is the warning,
                // 10% is the one that interrupts. Charging stays ice.
                warn: !Sys.batteryCharging && Sys.batteryPercent <= 20
                hot: !Sys.batteryCharging && Sys.batteryPercent <= 10
            }
            ChipSpark {
                // ⚠ NOT BANDED, AND IT IS NOT AN OVERSIGHT. Battery is the
                // one percentage in this deck whose scale is INVERTED: 95% is
                // good and 8% is the emergency. Banding it by magnitude would
                // paint a full battery magma — "this matters" — and a nearly
                // dead one glacier, which is rule 4 stated backwards.
                visible: Sys.hasBattery
                samples: vitalsBody.histBat
                banded: false
            }

            // ── the two rates, which are NOT gauges ─────────────────────
            // ADDENDUM_SCREENS §A1 is explicit: "a gauge requires a bounded
            // 0–100 value. A throughput rate has no ceiling and must not be
            // drawn as a ring. Network belongs in a sparkline or a plain
            // mono readout."
            //
            // `Sys.netPercent` AND `Sys.fanPercent` are both fractions of a
            // ROLLING PEAK (`_netPeak`, `_fanPeak`) rather than of a real
            // ceiling, so both are exactly the unbounded number that ruling
            // is about. Fans was drawn as a bar on the first pass of this
            // redesign and photographed FULL AND RED at 8571 rpm — which is
            // arithmetic, not heat: `_fanPeak = max(2000, peak*0.96, rpm)`
            // means the very first sample sets the peak to itself, so the
            // bar reads 100% and trips `hot` on every cold boot. A meter
            // that is pinned by construction is worse than no meter. The
            // Start rail (`Launcher.qml` SystemMeters) draws both as bars
            // and carries the same defect — that is a row for its lane, not
            // a thing to fix from here.
            //
            // So the bounded metrics above are gauges, and these two are
            // readouts. That difference is the hierarchy.
            ChipRule { Layout.topMargin: Theme.s1 }

            RateRow {
                visible: Sys.hasNet
                label: qsTr("Network")
                // "Connected" is the second sanctioned green: a named link
                // is affirmatively fine, and `Theme.success.dim` #09c36c is
                // 8.10:1 on Theme.elevated — the resting rung, "true, but
                // not news", which is exactly what a working Wi-Fi is. With
                // no named link it falls back to the neutral rung: an
                // unnamed interface is not a claim that anything works.
                // RECONCILE NOTE (2026-09-06): the other lane's live copy
                // extends this to show link capacity too (`Sys.netLinkText`,
                // fed by extra `ni[2..4]` fields the probe script — and its
                // Sys.qml parsing — emit). That plumbing was not brought into
                // this repo in this pass because it spans the shell's probe
                // command as well as Sys.qml, not just a Widgets.qml read;
                // bringing over the read without the source would silently
                // show nothing. See the reconciliation report for the full
                // Sys.qml diff. Left as the simple name-only readout below
                // until that lands as its own change.
                // QA 2026-11-20: a laptop with ethernet AND Wi-Fi up named the
                // Wi-Fi while the traffic went over the wire. Sys.netKind is
                // the link the readout measures (wired preferred), so name it.
                detail: Sys.netIfaces > 0 && Sys.netUp === 0
                        ? qsTr("down")
                        : (Sys.netKind === "wired" ? qsTr("Wired")
                           : (Sys.wifiOn && Sys.wifiName.length > 0
                              ? Sys.wifiName : qsTr("Wired")))
                detailOk: Sys.netUp > 0 && (Sys.netKind === "wired"
                          || (Sys.wifiOn && Sys.wifiName.length > 0))
                readout: Sys.netText
            }
            ChipSpark { visible: Sys.hasNet; samples: Sys.histNet }

            // TRK-3196 — what you are listening on. Sys.sinkLabel already
            // turns PipeWire nodes into Headphones / Bluetooth / Speakers.
            // Omit when there is no sink; do not invent a battery on buds.
            RateRow {
                visible: Sys.playbackSink !== null
                         && Sys.sinkLabel(Sys.playbackSink).length > 0
                label: qsTr("Sound")
                detail: Sys.muted ? qsTr("muted") : ""
                readout: Sys.sinkLabel(Sys.playbackSink)
            }
            RateRow {
                visible: vitalsBody.btConnectedNames.length > 0
                label: qsTr("Bluetooth")
                readout: vitalsBody.btConnectedNames
            }
            // Session uptime is the honest stand-in for screen time
            // (TRK-3189). `Sys.uptimeText` is already parsed from
            // /proc/uptime on the existing vitals `sh` — no FileView,
            // no Process, no Timer. Empty string means unread: omit,
            // never invent per-app minutes.
            //
            // The readout used to render this as "%1 remaining", copied
            // from the Battery row a few lines up where a percentage
            // genuinely is a countdown. Uptime is elapsed time, so the
            // widget read "1d 17h remaining" for a number meaning the
            // opposite. The `detail` below already says "since boot";
            // the value is left to speak for itself.
            RateRow {
                visible: Sys.uptimeText.length > 0
                label: qsTr("Screen time")
                detail: qsTr("since boot")
                readout: Sys.uptimeText
            }
        }

        // Deep-link into the panel that owns these numbers in full. "system"
        // is SidePanel's own section key, not a string invented here.
        TapHandler {
            onTapped: Bus.openHardware()
            onPressedChanged: wVitals.pressed = pressed
        }
    }

    // ── Sticky note ──────────────────────────────────────────────────────
    // Keeps its fixed height on purpose: it is a scroll area, and the one
    // widget here whose size is a promise about how much you can write
    // rather than a report of how much there is.
    WidgetChip {
        id: wSticky
        slug: "sticky"
        // ── TRK-3231 · THE NOTE MOVED COLUMNS ────────────────────────────
        // RIGHT is Calendar → Weather → NOTE: the two columns end within
        // about a card of each other instead of one overrunning the chrome
        // while the other stops mid-screen.
        stackAfter: wWeather
        columnTail: wPlaying
        // INLINE, and the quietest card in the set — no bloom, the
        // lowest MirrorEdge strength, the softest Lip and Sheen. A note is
        // a piece of paper lying ON the desktop: it emits no light, it has
        // no state, nothing about it floats. (Rung 1, not 0: at chrome the
        // card lost its edge and went back to a soft dark rectangle on the
        // wallpaper. Numbers in docs/proof/widgets-pane-0824/.)
        zRole: 1
        quiet: true
        // 300 to sit flush with Calendar and Weather above it — a column
        // of three widths does not read as a column (TRK-3231). 260 because
        // the note is the only card whose height is a PROMISE rather than a
        // report: it is a scroll area, and a box that grows as you type is
        // not one.
        classicW: 300; classicH: 260
        wantsKeys: true
        sessionLocked: root.locked

        // ── 2026-11-27 · THE NOTE IS A SHORT LIST ────────────────────────
        // His note file had been 0 bytes since August: one free text box was
        // not worth using. One line of the file is now one row on the card.
        // The file is the same plain text file and stays readable and
        // editable in any editor:
        //
        //     - [ ] Order thermal paste @2026-12-02 !pin
        //     - [x] Re-seat the GPU fan cable
        //     - A line with no box is a plain note
        //
        //   `- [ ]` / `- [x]`  a thing to do, open or done
        //   `@YYYY-MM-DD`      a due day: the calendar card marks that day and
        //                      lists it under NEXT
        //   `!pin`             pinned: stays at the top
        // Anything already in the file that is not in this shape is kept, as
        // plain rows, in its own order. Nothing is ever dropped on load.
        property var items: []
        property string rawText: ""
        // For the themed faces, which carry their own editor: the text, a
        // way to write it (through this card's one debounced save), and
        // whether the face's editor has focus (the focus grab honours it).
        readonly property string noteText: wSticky.rawText
        property bool faceEditing: false
        function noteEdited(t) {
            if (wSticky.rawText !== t) {
                wSticky.load(t);
                stickySave.restart();
            }
        }
        // Settings > Desktop widgets > "Finished notes".
        readonly property bool showDone: SettingsStore.boolValue("widget_note_show_done", true)

        function iso(d) {
            function p(n) { return (n < 10 ? "0" : "") + n; }
            return d.getFullYear() + "-" + p(d.getMonth() + 1) + "-" + p(d.getDate());
        }
        function fromIso(s) {
            var p = s.split("-");
            return new Date(parseInt(p[0], 10), parseInt(p[1], 10) - 1, parseInt(p[2], 10));
        }
        function parse(t) {
            var out = [], lines = (t || "").split("\n");
            for (var i = 0; i < lines.length; i++) {
                var ln = lines[i].replace(/\s+$/, "");
                if (ln.trim() === "") continue;
                var it = { text: "", done: false, due: "", pin: false, task: false };
                var m = ln.match(/^\s*[-*]\s*\[( |x|X)\]\s*(.*)$/);
                if (m) { it.task = true; it.done = m[1] !== " "; ln = m[2]; }
                else { var b = ln.match(/^\s*[-*]\s+(.*)$/); if (b) ln = b[1]; }
                var d = ln.match(/(?:^|\s)@(\d{4}-\d{2}-\d{2})(?=\s|$)/);
                if (d) { it.due = d[1]; ln = ln.replace(d[0], " "); }
                if (/(?:^|\s)!pin(?=\s|$)/.test(ln)) { it.pin = true; ln = ln.replace(/(?:^|\s)!pin(?=\s|$)/, " "); }
                it.text = ln.replace(/\s+/g, " ").trim();
                if (it.text !== "") out.push(it);
            }
            return out;
        }
        function serialize(list) {
            var s = "";
            for (var i = 0; i < list.length; i++) {
                var it = list[i];
                s += "- " + (it.task ? (it.done ? "[x] " : "[ ] ") : "") + it.text
                   + (it.due ? " @" + it.due : "") + (it.pin ? " !pin" : "") + "\n";
            }
            return s;
        }
        function load(t) { wSticky.items = wSticky.parse(t); wSticky.rawText = t; }
        function commit(list) {
            wSticky.items = list;
            wSticky.rawText = wSticky.serialize(list);
            stickySave.restart();
        }
        // Quick add. "Call the vet @fri !" -> due next Friday, pinned.
        //   @today  @tomorrow  @mon..@sun  @12/4  @2026-12-04      ! or !pin
        function addLine(s) {
            var t = (s || "").trim();
            if (t === "") return;
            var it = { text: "", done: false, due: "", pin: false, task: true };
            var words = t.split(/\s+/), keep = [];
            var names = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"];
            var now = new Date();
            for (var i = 0; i < words.length; i++) {
                var w = words[i], lw = w.toLowerCase();
                if (lw === "!" || lw === "!pin") { it.pin = true; continue; }
                if (lw.charAt(0) === "@" && lw.length > 1) {
                    var k = lw.slice(1), dt = null, md = k.match(/^(\d{1,2})\/(\d{1,2})(?:\/(\d{4}))?$/);
                    if (k === "today") dt = now;
                    else if (k === "tomorrow" || k === "tmrw") dt = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);
                    else if (names.indexOf(k.slice(0, 3)) >= 0) {
                        var add = (names.indexOf(k.slice(0, 3)) - now.getDay() + 7) % 7;
                        dt = new Date(now.getFullYear(), now.getMonth(), now.getDate() + (add === 0 ? 7 : add));
                    } else if (/^\d{4}-\d{2}-\d{2}$/.test(k)) dt = wSticky.fromIso(k);
                    else if (md) {
                        dt = new Date(md[3] ? parseInt(md[3], 10) : now.getFullYear(), parseInt(md[1], 10) - 1, parseInt(md[2], 10));
                        if (!md[3] && dt.getTime() < new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime())
                            dt.setFullYear(dt.getFullYear() + 1);
                    }
                    if (dt) { it.due = wSticky.iso(dt); continue; }
                }
                keep.push(w);
            }
            it.text = keep.join(" ");
            if (it.text === "") return;
            var list = wSticky.items.slice();
            list.push(it);
            wSticky.commit(list);
        }
        function patch(i, f) {
            var list = wSticky.items.slice();
            var it = { text: list[i].text, done: list[i].done, due: list[i].due, pin: list[i].pin, task: list[i].task };
            f(it);
            list[i] = it;
            wSticky.commit(list);
        }
        function toggleDone(i) { wSticky.patch(i, function (it) { it.task = true; it.done = !it.done; }); }
        function togglePin(i) { wSticky.patch(i, function (it) { it.pin = !it.pin; }); }
        // none -> today -> tomorrow -> a week out -> none
        function cycleDue(i) {
            var n = new Date(), t0 = wSticky.iso(n);
            var t1 = wSticky.iso(new Date(n.getFullYear(), n.getMonth(), n.getDate() + 1));
            var t7 = wSticky.iso(new Date(n.getFullYear(), n.getMonth(), n.getDate() + 7));
            wSticky.patch(i, function (it) {
                it.due = it.due === "" ? t0 : it.due === t0 ? t1 : it.due === t1 ? t7 : "";
            });
        }
        function removeAt(i) {
            var list = wSticky.items.slice();
            list.splice(i, 1);
            wSticky.commit(list);
        }
        function clearDone() {
            var list = [];
            for (var i = 0; i < wSticky.items.length; i++)
                if (!wSticky.items[i].done) list.push(wSticky.items[i]);
            wSticky.commit(list);
        }
        // Row order on the card: pinned, then open (dated first, soonest first),
        // then done. The FILE keeps the order things were written in.
        readonly property var view: {
            var idx = [];
            var its = wSticky.items;
            for (var i = 0; i < its.length; i++)
                if (wSticky.showDone || !its[i].done) idx.push(i);
            function rank(it) { return it.done ? 2 : (it.pin ? 0 : 1); }
            idx.sort(function (a, b) {
                var ra = rank(its[a]), rb = rank(its[b]);
                if (ra !== rb) return ra - rb;
                var da = its[a].due || "9999", db = its[b].due || "9999";
                if (da !== db) return da < db ? -1 : 1;
                return a - b;
            });
            return idx;
        }
        readonly property int openCount: {
            var n = 0;
            for (var i = 0; i < wSticky.items.length; i++)
                if (!wSticky.items[i].done) n++;
            return n;
        }
        readonly property int doneCount: wSticky.items.length - wSticky.openCount
        // For the calendar card.
        function dueCount(y, m, d) {
            var key = wSticky.iso(new Date(y, m, d)), n = 0;
            for (var i = 0; i < wSticky.items.length; i++)
                if (!wSticky.items[i].done && wSticky.items[i].due === key) n++;
            return n;
        }
        function dueSoon(limit) {
            var out = [];
            for (var i = 0; i < wSticky.items.length; i++) {
                var it = wSticky.items[i];
                if (!it.done && it.due !== "")
                    out.push({ ts: wSticky.fromIso(it.due).getTime(), text: it.text });
            }
            out.sort(function (a, b) { return a.ts - b.ts; });
            return out.slice(0, limit || 3);
        }
        function daysTo(due) {
            var n = new Date();
            var t0 = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime();
            return Math.round((wSticky.fromIso(due).getTime() - t0) / 86400000);
        }
        function dueLabel(due) {
            var days = wSticky.daysTo(due);
            if (days < 0) return qsTr("Late");
            if (days === 0) return qsTr("Today");
            if (days === 1) return qsTr("Tomorrow");
            if (days < 7) return Qt.formatDate(wSticky.fromIso(due), "ddd");
            return Qt.formatDate(wSticky.fromIso(due), "MMM d");
        }
        function dueTone(due) {
            var days = wSticky.daysTo(due);
            return days < 0 ? Theme.goldGlow : (days === 0 ? Theme.lookHot : Theme.textDim);
        }

        FileView {
            id: stickyFile
            path: Quickshell.env("HOME") + "/.local/state/nyxus/sticky.txt"
            blockLoading: false
            watchChanges: true
            printErrors: false   // first run: no sticky.txt yet
            onFileChanged: stickyFile.reload()
            onLoaded: wSticky.hydrateNote()
        }

        // Disk -> card. Never while the add field has the caret (a reload
        // must not eat a keystroke), and it never marks the note "saved":
        // only a real write does that.
        function hydrateNote() {
            if (addField.activeFocus)
                return;
            var t = stickyFile.text() || "";
            if (wSticky.rawText !== t)
                wSticky.load(t);
        }

        // Same door as Clock / Start: OnDemand lets the compositor give
        // this layer keys; the grab is what actually takes them from the
        // focused window once the add field has Qt focus.
        HyprlandFocusGrab {
            windows: [wSticky]
            active: addField.activeFocus || wSticky.faceEditing
        }

        IpcHandler {
            target: "sticky"
            function focusNote(): string {
                addField.forceActiveFocus();
                return addField.activeFocus ? "focused" : "miss";
            }
            function peek(): string { return wSticky.rawText; }
            // Harness door: adds one row exactly as typing it and pressing
            // Enter would, and ticks one. No keystrokes are needed to test.
            function enter(s: string): string {
                wSticky.addLine(s);
                return wSticky.rawText;
            }
            function toggle(i: int): string {
                if (i >= 0 && i < wSticky.items.length) wSticky.toggleDone(i);
                return wSticky.rawText;
            }
        }

        // TRK-2930: a desktop widget on the BOTTOM layer may never get focus
        // back to lose, so the note saves itself one quiet second after any
        // change, and the head says when it last wrote, because a note you
        // cannot tell was saved is a note you do not trust.
        property string savedAt: ""
        Timer {
            id: stickySave
            // 13q32: a DEBOUNCE, not a poll. It fires once, 1000 ms after the
            // last change.
            interval: 1000
            onTriggered: {
                stickyFile.setText(wSticky.rawText);
                wSticky.savedAt = Qt.formatTime(new Date(), Prefs.timeFmt);
            }
        }

        ColumnLayout {
            id: stickyBody
            visible: !wSticky.themed
            anchors.fill: parent
            spacing: Theme.s3

            // The head: one baseline for all four labels, on whole pixels.
            Item {
                id: noteHead
                Layout.fillWidth: true
                implicitHeight: notesLink.implicitHeight
                Rectangle {          // the gold pin, on the head line
                    x: 0
                    y: root.mid(noteHead.height, 7)
                    width: 7; height: 7; radius: 3.5
                    color: Theme.gold                 // 3.73:1 on Theme.elevated
                }
                Text {
                    id: noteTitle
                    renderType: Theme.textCrisp
                    x: 7 + Theme.s3
                    y: root.onBase(notesLink, noteTitle)
                    text: qsTr("NOTE")
                    color: Theme.textDim              // 8.60:1
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.weight: Theme.wStrong
                    font.letterSpacing: Theme.trackMicro
                }
                Text {
                    id: noteOpen
                    renderType: Theme.textCrisp
                    x: Math.round(noteTitle.x + noteTitle.implicitWidth + Theme.s3)
                    y: root.onBase(notesLink, noteOpen)
                    visible: wSticky.items.length > 0
                    text: qsTr("%1 open").arg(wSticky.openCount)
                    color: Theme.textMuted
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tMicro
                    font.features: ({ "tnum": 1 })
                }
                Text {
                    id: noteSaved
                    renderType: Theme.textCrisp
                    x: Math.round(notesLink.x - Theme.s1 - implicitWidth)
                    y: root.onBase(notesLink, noteSaved)
                    // The stamp only ever appears AFTER a write actually
                    // landed: a report of a good thing that happened.
                    visible: wSticky.savedAt.length > 0
                    text: qsTr("Saved %1").arg(wSticky.savedAt)
                    color: Theme.success.dim          // 8.10:1
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tMicro
                    font.features: ({ "tnum": 1 })
                }
                // Same store as the Notes app lives beside, not instead of,
                // this chip (TRK-3148).
                ChipLink {
                    id: notesLink
                    x: noteHead.width - width + Theme.s2
                    text: qsTr("Notes")
                    onTapped: Bus.openNotes()
                }
            }
            ChipRule {}

            // ── quick add ────────────────────────────────────────────────
            Item {
                Layout.fillWidth: true
                implicitHeight: 20
                ChipGlyph {
                    x: 0; y: 2
                    name: "plus"
                    color: addField.activeFocus ? Theme.lookHot
                         : (addHov.hovered ? Theme.text : Theme.textDim)
                }
                TextInput {
                    id: addField
                    renderType: Theme.textCrisp
                    x: 16 + Theme.s4
                    y: root.mid(parent.height, height)
                    width: parent.width - x
                    color: Theme.text                 // 16.70:1
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel
                    selectByMouse: true
                    activeFocusOnPress: true
                    clip: true
                    selectionColor: Theme.soften(Theme.lookHot, 0.28)
                    onAccepted: {
                        wSticky.addLine(addField.text);
                        addField.text = "";
                    }
                    Keys.onEscapePressed: { addField.text = ""; addField.focus = false; }
                    // Start's placeholder: it does not steal the click that
                    // should focus the field.
                    Text {
                        renderType: Theme.textCrisp
                        x: 0
                        y: root.mid(addField.height, height)
                        width: addField.width
                        enabled: false
                        visible: addField.text.length === 0
                        text: addField.activeFocus ? qsTr("Type, then Enter.  @fri sets a day,  ! pins")
                                                   : qsTr("Add a note")
                        color: addHov.hovered && !addField.activeFocus ? Theme.textMuted : Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: addField.activeFocus ? Theme.tCaption : Theme.tLabel
                        elide: Text.ElideRight
                    }
                }
                HoverHandler { id: addHov; cursorShape: Qt.IBeamCursor }
            }
            // The rule under the field lights while you are typing in it.
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Theme.soften(addField.activeFocus ? Theme.lookHot : Theme.lookSeam,
                                    addField.activeFocus ? 0.70 : 0.34)
                Behavior on color { ColorAnimation { duration: Theme.durQuick } }
            }

            // ── the list: edgeless (no rail, no frame; rows dissolve at the
            // edge where more is hidden) ───────────────────────────────────
            ChipScroll {
                id: stickyFlick
                chip: wSticky
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: width
                contentHeight: listCol.implicitHeight

                Column {
                    id: listCol
                    width: stickyFlick.width
                    spacing: Theme.s1

                    Repeater {
                        model: wSticky.view
                        delegate: Item {
                            id: row
                            required property int modelData
                            required property int index
                            readonly property var it: wSticky.items[row.modelData]
                                || ({ text: "", done: false, due: "", pin: false, task: false })
                            readonly property bool hot: rowHov.hovered
                            width: listCol.width
                            height: Math.max(22, label.implicitHeight + 6)

                            HoverHandler { id: rowHov }

                            // The box (a thing to do): an inset well that
                            // answers hover and press; ticked, it is lit.
                            Rectangle {
                                id: box
                                x: 0; y: 3
                                width: 16; height: 16
                                radius: root.rCtl
                                visible: row.it.task
                                color: boxTap.pressed ? Theme.soften(Theme.lookHot, 0.30)
                                     : (row.it.done ? Theme.soften(Theme.lookHot, 0.16) : Theme.shelfDeep)
                                border.width: 1
                                border.color: row.it.done ? Theme.soften(Theme.lookHot, 0.60)
                                            : Theme.soften(boxHov.hovered ? Theme.text : Theme.textDim,
                                                           boxHov.hovered ? 0.90 : 0.75)
                                ChipGlyph {
                                    visible: row.it.done
                                    name: "check"
                                    color: Theme.lookHot
                                }
                                HoverHandler { id: boxHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { id: boxTap; onTapped: wSticky.toggleDone(row.modelData) }
                            }
                            // A plain note: a quiet dot.
                            Rectangle {
                                x: 6; y: 9
                                width: 4; height: 4; radius: root.rPip
                                visible: !row.it.task
                                color: Theme.textDim
                            }

                            Text {
                                id: label
                                renderType: Theme.textCrisp
                                x: 16 + Theme.s4; y: 3
                                width: row.width - x - row.tailW - Theme.s3
                                text: row.it.text
                                color: row.it.done ? Theme.textDim : Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tLabel
                                font.strikeout: row.it.done
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }

                            // Right edge: the due day and the pin. The text is
                            // laid out against THIS only, so pointing at a row
                            // never re-wraps it.
                            readonly property bool dueOn: row.it.due !== "" && !row.it.done
                            readonly property int tailW: (row.it.pin ? 16 : 0)
                                + (row.dueOn ? Math.ceil(dueText.implicitWidth) + (row.it.pin ? Theme.s2 : 0) : 0)
                            Text {
                                id: dueText
                                renderType: Theme.textCrisp
                                visible: row.dueOn && !row.hot
                                x: Math.round(row.width - (row.it.pin ? 16 + Theme.s2 : 0) - implicitWidth)
                                y: root.onBase(label, dueText)
                                text: row.it.due !== "" ? wSticky.dueLabel(row.it.due) : ""
                                color: row.it.due !== "" ? wSticky.dueTone(row.it.due) : Theme.textDim
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tMicro
                                font.features: ({ "tnum": 1 })
                            }
                            ChipGlyph {
                                visible: row.it.pin && !row.hot
                                x: row.width - 16
                                y: 3
                                name: "pin"
                                color: Theme.goldGlow
                            }
                            // The three things you can do to a row, shown over
                            // its right end while the pointer is on it: set or
                            // move the day, pin, remove.
                            Rectangle {
                                visible: row.hot
                                anchors.right: parent.right
                                y: 1
                                width: acts.width + 2 * Theme.s1
                                height: 20
                                radius: root.rCtl + Theme.s1
                                color: Theme.soften(Theme.elevated, 0.96)
                                border.width: 1
                                border.color: Theme.soften(Theme.lookSeam, 0.60)
                                Row {
                                    id: acts
                                    x: Theme.s1
                                    spacing: 0
                                    ChipIcon {
                                        visible: !row.it.done
                                        name: "due"
                                        on: row.it.due !== ""
                                        onColor: Theme.lookHot
                                        onTapped: wSticky.cycleDue(row.modelData)
                                    }
                                    ChipIcon {
                                        name: "pin"
                                        on: row.it.pin
                                        onTapped: wSticky.togglePin(row.modelData)
                                    }
                                    ChipIcon {
                                        name: "close"
                                        onTapped: wSticky.removeAt(row.modelData)
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        renderType: Theme.textCrisp
                        width: listCol.width
                        visible: wSticky.view.length === 0
                        topPadding: Theme.s2
                        text: wSticky.items.length === 0 ? qsTr("Nothing noted. Click above to add one.")
                                                         : qsTr("Everything is done.")
                        color: Theme.textDim          // 8.60:1
                        font.family: Theme.fUi
                        font.italic: true
                        font.pixelSize: Theme.tLabel
                        wrapMode: Text.Wrap
                    }
                    ChipLink {
                        visible: wSticky.doneCount > 0
                        x: -Theme.s2
                        text: qsTr("Clear %1 done").arg(wSticky.doneCount)
                        onTapped: wSticky.clearDone()
                    }
                }
            }
        }
    }

    // ── Calendar ─────────────────────────────────────────────────────────
    // Was a date string and a caption, in a 130 px box that was two thirds
    // air. `MonthCalendar.qml` already existed, already Monday-first,
    // already sizing itself to the month's real row count (TRK-2902), and
    // already reading the SAME `Reminders` store this chip's agenda reads.
    // It is EMBEDDED, not re-drawn: a second month grid is a second thing
    // that can disagree about what day it is — the Clock popup's own words.
    WidgetChip {
        id: wCal
        slug: "calendar"
        // RIGHT column: Calendar → Weather → NOTE → Now playing.
        columnTail: wPlaying
        // INLINE. The largest card, and a REFERENCE SHEET: a month you
        // read. It is not reporting anything live and it is not a
        // transport. At 2 its bloom would be the biggest light source on
        // the desktop for the least reason on it.
        zRole: 1
        classicW: 300
        classicH: Math.ceil(calBody.implicitHeight) + 2 * pad
        sessionLocked: root.locked

        property date today: new Date()
        // For the themed faces: reminder marks per day (the same store
        // MonthCalendar counts) and today's holiday names.
        function countForDay(y, m, d) {
            Reminders.items;
            return Reminders.countForDay(y, m, d);
        }
        readonly property string holidayNames:
            Holidays.namesForDay(wCal.today.getFullYear(), wCal.today.getMonth(),
                                 wCal.today.getDate()).join(" · ")
        // Rolls the grid over midnight. One tick a minute, only while shown.
        Timer {
            running: wCal.visible
            interval: 60000; repeat: true
            onTriggered: wCal.today = new Date()
        }

        // ── 2026-11-27 · A DAY YOU TAPPED ────────────────────────────────
        // The first tap on a day selects it and the line under the grid says
        // what that day is (holiday, clock change, reminders, notes due).
        // Tapping the same day again opens Calendar, which is what one tap
        // did before. Tapping today clears the selection.
        property int selYear: -1
        property int selMonth: -1
        property int selDay: -1
        readonly property bool hasSel: wCal.selDay > 0
        function dayTapped(y, m, d) {
            if (wCal.hasSel && wCal.selYear === y && wCal.selMonth === m && wCal.selDay === d) {
                Bus.openCalendar();
                return;
            }
            var t = wCal.today;
            if (y === t.getFullYear() && m === t.getMonth() && d === t.getDate()) {
                if (!wCal.hasSel)
                    Bus.openCalendar();
                wCal.selDay = -1;
                return;
            }
            wCal.selYear = y; wCal.selMonth = m; wCal.selDay = d;
        }
        readonly property date focusDay: wCal.hasSel
            ? new Date(wCal.selYear, wCal.selMonth, wCal.selDay) : wCal.today
        readonly property string focusLine: {
            Reminders.items;
            var d = wCal.focusDay;
            var marks = Holidays.forDay(d.getFullYear(), d.getMonth(), d.getDate());
            var parts = [];
            for (var i = 0; i < marks.length; i++)
                parts.push(marks[i].note !== "" ? marks[i].name + " (" + marks[i].note + ")" : marks[i].name);
            if (!wCal.hasSel)
                return parts.length > 0 ? qsTr("Today") + " · " + parts.join(" · ") : "";
            var rc = Reminders.countForDay(d.getFullYear(), d.getMonth(), d.getDate());
            if (rc > 0)
                parts.push(rc === 1 ? qsTr("1 reminder") : qsTr("%1 reminders").arg(rc));
            var nc = wSticky.dueCount(d.getFullYear(), d.getMonth(), d.getDate());
            if (nc > 0)
                parts.push(nc === 1 ? qsTr("1 note due") : qsTr("%1 notes due").arg(nc));
            return Qt.formatDate(d, "ddd d MMM") + " · "
                   + (parts.length > 0 ? parts.join(" · ") : qsTr("Nothing marked"));
        }

        // ── NEXT: one list, soonest first ────────────────────────────────
        // His reminders and any note that carries a due day come first (up to
        // three, so the calendar's own days never crowd them out), then the
        // days of note after today: holidays, observances, clock changes,
        // season hinges. The list is longer than the card shows; it scrolls
        // (ChipScroll: no rail, the last row dissolves when there is more).
        //
        // With nothing entered this used to read "Nothing scheduled." every
        // day (his reminders file has been `[]` since August). It now always
        // has the next days of note in it.
        // `agenda` is his own items only, and is what the themed faces read
        // (unchanged meaning); `nextRows` is the classic card's list.
        readonly property var agenda: {
            Reminders.items;
            if (!wCal.visible)
                return [];
            var rows = [];
            var up = Reminders.upcoming(3);
            for (var i = 0; i < up.length; i++)
                rows.push({ ts: up[i].ts, text: up[i].text || up[i].title || "",
                            src: "reminder", kind: "", away: 0 });
            var due = wSticky.dueSoon(3);
            for (var j = 0; j < due.length; j++)
                rows.push({ ts: due[j].ts, text: due[j].text, src: "note", kind: "", away: 0 });
            rows.sort(function (a, b) { return a.ts - b.ts; });
            return rows.slice(0, 3);
        }
        readonly property var nextRows: {
            var rows = wCal.agenda.slice();
            if (!wCal.visible)
                return rows;
            var t = wCal.today;
            var days = Holidays.upcoming(new Date(t.getFullYear(), t.getMonth(), t.getDate() + 1), 12);
            for (var k = 0; k < days.length && rows.length < 12; k++)
                rows.push({ ts: new Date(days[k].y, days[k].m, days[k].d, 23, 59).getTime(),
                            text: days[k].name, src: "day", kind: days[k].kind,
                            away: days[k].daysAway + 1 });
            rows.sort(function (a, b) { return a.ts - b.ts; });
            return rows;
        }
        readonly property int ownCount: wCal.agenda.length
        // The card keeps its height all year: a six-week month shows one list
        // row fewer, a four-week month one more. The rest is a scroll away.
        readonly property int rowH: root.rowH
        readonly property int peek: root.peek
        readonly property int listRows: Math.max(3, 10 - calGrid.gridRows)

        function awayText(n) {
            if (n <= 0) return qsTr("Today");
            if (n === 1) return qsTr("Tomorrow");
            if (n < 14) return qsTr("%1 days").arg(n);
            return qsTr("%1 weeks").arg(Math.round(n / 7));
        }

        ColumnLayout {
            id: calBody
            visible: !wCal.themed
            anchors.fill: parent
            spacing: Theme.s4

            MonthCalendar {
                id: calGrid
                Layout.fillWidth: true
                // `now` is a plain property, so it does NOT follow the clock
                // on its own — bind it, or the "today" disc would be stuck
                // on whichever day the shell happened to start.
                now: wCal.today
                selYear: wCal.selYear
                selMonth: wCal.selMonth
                selDay: wCal.selDay
                // A note with a due day marks its day.
                extraCount: function (y, m, d) { return wSticky.dueCount(y, m, d); }
                // A month grid is the wrong place to host an editor (its own
                // header says so), so the second tap hands off to the surface
                // that has one.
                onDaySelected: function (y, m, d) { wCal.dayTapped(y, m, d); }
            }

            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: wCal.focusLine.length > 0
                text: wCal.focusLine
                color: wCal.hasSel ? Theme.textMuted : Theme.teal
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }

            ChipRule {}

            ChipHead {
                title: qsTr("NEXT")
                trail: wCal.ownCount > 0 ? String(wCal.ownCount) : ""
            }

            ChipScroll {
                id: nextScroll
                chip: wCal
                Layout.fillWidth: true
                // Whole rows, plus a sliver when there is more: the next row
                // peeks in and dissolves, which is the only "there is more" sign.
                Layout.preferredHeight: Math.min(wCal.nextRows.length, wCal.listRows) * wCal.rowH
                                        + (wCal.nextRows.length > wCal.listRows ? wCal.peek : 0)
                contentWidth: width
                contentHeight: wCal.nextRows.length * wCal.rowH

                Repeater {
                    model: wCal.nextRows
                    delegate: Item {
                        id: agendaRow
                        required property var modelData
                        required property int index
                        readonly property bool mine: agendaRow.modelData.src !== "day"
                        readonly property date at: new Date(agendaRow.modelData.ts)
                        readonly property bool today:
                            Reminders.dayKey(at) === Reminders.dayKey(new Date())
                        y: index * wCal.rowH
                        width: nextScroll.width
                        height: wCal.rowH

                        // What the row is about, and the one baseline the
                        // other two columns sit on.
                        Text {
                            id: what
                            renderType: Theme.textCrisp
                            x: 56
                            y: root.mid(agendaRow.height, height)
                            width: agendaRow.width - 56 - Theme.s3
                                   - (agendaRow.modelData.src === "note" ? 5 : Math.ceil(away.implicitWidth))
                            text: agendaRow.modelData.text
                            color: agendaRow.mine ? Theme.text : Theme.textMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            elide: Text.ElideRight
                        }
                        // A time or a date column, not a bullet. His own rows
                        // speak in the hot voice; a day of note in its pip
                        // colour. A clock time, so the clock's face (fTech).
                        Text {
                            id: whenText
                            renderType: Theme.textCrisp
                            x: 0
                            y: root.onBase(what, whenText)
                            text: agendaRow.modelData.src === "reminder"
                                  ? (agendaRow.today ? Qt.formatTime(agendaRow.at, Prefs.timeFmt)
                                                     : Qt.formatDate(agendaRow.at, "ddd d"))
                                  : agendaRow.modelData.src === "note"
                                    ? (agendaRow.today ? qsTr("Today") : Qt.formatDate(agendaRow.at, "ddd d"))
                                    : Qt.formatDate(agendaRow.at, "MMM d")
                            color: agendaRow.mine ? Theme.lookHot
                                 : (agendaRow.modelData.kind === "federal" || agendaRow.modelData.kind === "season"
                                    ? Theme.tealGlow
                                    : agendaRow.modelData.kind === "dst" ? Theme.goldGlow : Theme.textMuted)
                            font.family: Theme.fTech
                            font.pixelSize: Theme.tCaption
                            font.features: ({ "tnum": 1 })
                        }
                        // A note's row wears the note's own gold pin.
                        Rectangle {
                            visible: agendaRow.modelData.src === "note"
                            x: agendaRow.width - 5
                            y: root.mid(agendaRow.height, 5)
                            width: 5; height: 5; radius: 1
                            color: Theme.gold
                        }
                        Text {
                            id: away
                            renderType: Theme.textCrisp
                            visible: agendaRow.modelData.src === "day"
                            x: Math.round(agendaRow.width - implicitWidth)
                            y: root.onBase(what, away)
                            text: agendaRow.modelData.src === "day"
                                  ? wCal.awayText(agendaRow.modelData.away) : ""
                            color: Theme.textDim
                            font.family: Theme.fNum
                            font.pixelSize: Theme.tMicro
                            font.features: ({ "tnum": 1 })
                        }
                    }
                }
            }
        }
    }

    // ── Weather (a view of the forecast cache — never a fetcher) ─────────
    // Was `23°` over `Sunny · 23°C`, then a glyph, one word and one line. It
    // now reads ~/.cache/nyxus/forecast.json, which forecast-io.py owns:
    // Open-Meteo for now / 24 hours / 10 days, and the US National Weather
    // Service for official alerts. No account, no key; what leaves the
    // machine is the latitude and longitude rounded to 2 decimals.
    //
    // Still a VIEW of a store another program owns (two fetchers is how the
    // eww build rotted): the card watches the file instead of forking a
    // reader every minute, and only asks the owner for a new copy when the
    // one it has is older than 30 minutes (one try per 10 minutes at most).
    //
    // TWO FACES OF ONE CARD, exactly the same height, so the note under it
    // never moves when you switch:
    //   Today   now, the official alert if there is one, the next 24 hours
    //           (a strip that scrolls sideways), daylight
    //   Days    now, the alert, ten days (seven in view, the rest a scroll
    //           away): sky, chance of rain or snow, low, range, high
    // The choice is remembered (`widget_weather_week`).
    WidgetChip {
        id: wWeather
        slug: "weather"
        stackAfter: wCal
        columnTail: wPlaying
        // INLINE. An ambient readout of a cache another program owns —
        // glanceable, passive, nothing to drive.
        zRole: 1
        // Flush with Calendar above and the note below it (TRK-3231).
        classicW: 300
        classicH: Math.ceil(wxBody.implicitHeight) + 2 * pad
        sessionLocked: root.locked

        property var fx: null
        property date wxNow: new Date()
        property real lastKick: 0
        // Bound to the store, so the card and Settings always agree.
        readonly property bool week: SettingsStore.boolValue("widget_weather_week", false)
        readonly property bool alertsOn: SettingsStore.boolValue("widget_weather_alerts", true)
        // Test switch: never start the fetcher (off-screen harness, offline tests).
        readonly property bool noFetch: Quickshell.env("NYXUS_FORECAST_NOFETCH") === "1"

        readonly property bool hasData: !!wWeather.fx && wWeather.fx.ok === true
        readonly property bool needsPlace: !!wWeather.fx && wWeather.fx.empty === true
        readonly property var nowW: wWeather.hasData ? wWeather.fx.now : ({})
        readonly property var days: wWeather.hasData ? (wWeather.fx.days || []) : []
        readonly property string deg: "°"

        // What the themed faces read (kept so every selectable face still works).
        readonly property string big: wWeather.hasData ? wWeather.nowW.temp + wWeather.deg : ""
        readonly property string cond: {
            var k = wWeather.hasData ? wWeather.nowW.kind : "";
            if (k === "drizzle" || k === "heavyrain" || k === "sleet") return "rain";
            return k;
        }
        readonly property string sub: wWeather.hasData && wWeather.days.length > 0
            ? "feels " + wWeather.nowW.feels + wWeather.deg + " · ↑" + wWeather.days[0].hi + wWeather.deg
              + " ↓" + wWeather.days[0].lo + wWeather.deg
              + (wWeather.fx.place ? " · " + wWeather.fx.place : "")
            : ""
        readonly property int sunriseMin: wWeather.days.length > 0 ? wWeather.days[0].sunrise : -1
        readonly property int sunsetMin: wWeather.days.length > 0 ? wWeather.days[0].sunset : -1
        readonly property bool hasSun: wWeather.sunriseMin >= 0
                                       && wWeather.sunsetMin > wWeather.sunriseMin
        readonly property int nowMin: wWeather.wxNow.getHours() * 60
                                      + wWeather.wxNow.getMinutes()
        readonly property real dayFrac: wWeather.hasSun
            ? Math.max(0, Math.min(1,
                (wWeather.nowMin - wWeather.sunriseMin)
                / (wWeather.sunsetMin - wWeather.sunriseMin)))
            : 0

        function hhmm(mins) {
            if (mins < 0) return "—";
            var d = new Date();
            d.setHours(Math.floor(mins / 60), mins % 60, 0, 0);
            return Qt.formatTime(d, Prefs.timeFmt);
        }
        function hourLabel(h) {
            if (Prefs.clock24h) return (h < 10 ? "0" : "") + h;
            var ap = h < 12 ? "AM" : "PM";
            var hh = h % 12 === 0 ? 12 : h % 12;
            return hh + " " + ap;
        }

        // The next 24 hours, every second hour, starting at the current hour.
        readonly property var strip: {
            var out = [];
            if (!wWeather.hasData) return out;
            var hs = wWeather.fx.hours || [];
            var start = 0, cur = wWeather.wxNow.getHours();
            for (var i = 0; i < hs.length; i++)
                if (hs[i].h === cur) { start = i; break; }
            for (var j = start; j < hs.length && out.length < 12; j += 2)
                out.push(hs[j]);
            return out;
        }
        // Official alerts still in force, most serious first (the file's order).
        readonly property var alerts: {
            var out = [];
            if (!wWeather.hasData || !wWeather.alertsOn) return out;
            var a = wWeather.fx.alerts || [], t = wWeather.wxNow.getTime() / 1000;
            for (var i = 0; i < a.length; i++)
                if (!a[i].ends || a[i].ends > t) out.push(a[i]);
            return out;
        }
        // A warning is the one place a card may use the danger colour; a
        // watch or an advisory is gold; a statement stays quiet.
        function alertColor(level) {
            if (level === "warning") return Theme.danger;
            if (level === "watch" || level === "advisory") return Theme.goldGlow;
            return Theme.textMuted;
        }
        function until(epoch) {
            if (!epoch) return "";
            var d = new Date(epoch * 1000);
            var same = Reminders.dayKey(d) === Reminders.dayKey(wWeather.wxNow);
            return qsTr("until %1").arg((same ? "" : Qt.formatDate(d, "ddd") + " ")
                                        + Qt.formatTime(d, Prefs.timeFmt));
        }
        readonly property int weekLo: {
            var v = 999;
            for (var i = 0; i < wWeather.days.length; i++) v = Math.min(v, wWeather.days[i].lo);
            return v;
        }
        readonly property int weekHi: {
            var v = -999;
            for (var i = 0; i < wWeather.days.length; i++) v = Math.max(v, wWeather.days[i].hi);
            return v;
        }
        function dayName(iso, idx) {
            if (idx === 0) return qsTr("Today");
            var p = iso.split("-");
            return Qt.formatDate(new Date(parseInt(p[0], 10), parseInt(p[1], 10) - 1, parseInt(p[2], 10)), "ddd");
        }

        FileView {
            id: wxFile
            path: Quickshell.env("HOME") + "/.cache/nyxus/forecast.json"
            blockLoading: false
            watchChanges: true
            printErrors: false           // first run: no cache yet
            onFileChanged: wxFile.reload()
            onLoaded: {
                try { wWeather.fx = JSON.parse(wxFile.text()); }
                catch (e) { /* half-written or foreign file: keep what is on show */ }
            }
        }
        Process {
            id: wxKick
            command: ["python3", Quickshell.shellPath("forecast-io.py"), "update", "--if-stale", "30"]
                     .concat(wWeather.alertsOn ? [] : ["--no-alerts"])
            // A first start has no cache file for the watch to see appear.
            onExited: wxFile.reload()
        }
        // While there is nothing to show (first start, no network yet) look
        // again every 5 s. It stops with the first data: no cost at rest.
        Timer {
            running: wWeather.visible && !wWeather.hasData
            interval: 5000; repeat: true
            onTriggered: wxFile.reload()
        }
        // One tick a minute, only while shown: moves the daylight marker and
        // decides whether the cache's owner should be asked for a new copy.
        // No process is started unless the cache really is stale.
        Timer {
            running: wWeather.visible
            interval: 60000; repeat: true
            triggeredOnStart: true
            onTriggered: {
                wWeather.wxNow = new Date();
                // Belt and braces: the file watch tells the card at once, this
                // makes sure it is never more than a minute behind the cache.
                wxFile.reload();
                if (wWeather.noFetch || wxKick.running)
                    return;
                var now = Date.now();
                var age = wWeather.fx && wWeather.fx.at ? now / 1000 - wWeather.fx.at : 1e9;
                if (age > 1800 && now - wWeather.lastKick > 600000) {
                    wWeather.lastKick = now;
                    wxKick.running = true;
                }
            }
        }

        // Both faces fill this many pixels, so switching never moves the column.
        // Seven day rows and a sliver of the eighth (it peeks in and dissolves).
        readonly property int faceH: 7 * root.rowH + root.peek

        ColumnLayout {
            id: wxBody
            visible: !wWeather.themed
            anchors.fill: parent
            spacing: Theme.s3

            // ── the empty state has to look DELIBERATE, not broken ───────
            // No network at login, the first seconds of a boot, or no place
            // chosen yet: it says what is true, quietly, at caption weight.
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                Layout.topMargin: Theme.s5
                visible: !wWeather.hasData
                text: wWeather.needsPlace ? qsTr("Pick a place in Weather.") : qsTr("Waiting for weather.")
                color: Theme.textDim                          // 8.60:1
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                horizontalAlignment: Text.AlignHCenter
            }
            // Seam, not a fill — a 2 px hairline so the empty chip reads as a
            // designed wait, not a crashed box with one line.
            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                Layout.bottomMargin: Theme.s5
                visible: !wWeather.hasData
                width: 24
                height: 2
                radius: 1
                color: Theme.soften(Theme.lookSeam, 0.55)
            }

            // ── now ──────────────────────────────────────────────────────
            // The sign, the one number you came for, and what the sky is
            // doing in words. "Feels" sits on the big number's baseline.
            Item {
                id: hero
                Layout.fillWidth: true
                visible: wWeather.hasData
                implicitHeight: 40
                ChipGlyph {
                    x: 0
                    y: 4
                    step: 2
                    name: weather(wWeather.nowW.kind || "clouds", wWeather.nowW.day === true)
                    color: Theme.text
                }
                Text {
                    id: bigTemp
                    renderType: Theme.textCrisp
                    x: 32 + Theme.s4
                    y: root.mid(hero.height, height)
                    text: wWeather.big
                    color: Theme.text                         // 16.70:1
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tDisplay
                    font.features: ({ "tnum": 1 })
                }
                Text {
                    id: feelsText
                    renderType: Theme.textCrisp
                    x: Math.round(hero.width - implicitWidth)
                    y: root.onBase(bigTemp, feelsText)
                    text: qsTr("Feels %1").arg(wWeather.nowW.feels + wWeather.deg)
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                }
                Text {
                    renderType: Theme.textCrisp
                    x: Math.round(hero.width - implicitWidth)
                    y: feelsText.y - Math.ceil(height) - Theme.s1
                    text: wWeather.nowW.text || ""
                    color: Theme.text
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel
                    font.weight: Theme.wLabel
                }
            }

            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: wWeather.hasData && wWeather.days.length > 0
                text: wWeather.days.length > 0
                      ? "↑" + wWeather.days[0].hi + wWeather.deg + "  ↓" + wWeather.days[0].lo + wWeather.deg
                        + "  ·  " + qsTr("Wind %1 %2 %3").arg(wWeather.nowW.wind).arg(wWeather.fx.units.wind).arg(wWeather.nowW.dir)
                        + (wWeather.fx.place ? "  ·  " + wWeather.fx.place : "")
                      : ""
                color: Theme.textMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
            }

            // ── the official alert: plain when there is one, absent when not ─
            // Its name, until when, and the first sentence of the official
            // instruction. A tap opens Weather for the whole text.
            Item {
                id: alertBox
                readonly property var a: wWeather.alerts.length > 0 ? wWeather.alerts[0] : null
                readonly property color tone: alertBox.a ? wWeather.alertColor(alertBox.a.level) : Theme.textMuted
                Layout.fillWidth: true
                visible: alertBox.a !== null
                implicitHeight: 40
                CutRect {
                    anchors.fill: parent
                    radius: Theme.r1
                    gradTop: Theme.soften(alertBox.tone, alertTap.pressed ? 0.26 : (alertHov.hovered ? 0.20 : 0.15))
                    gradMid: Theme.soften(alertBox.tone, alertTap.pressed ? 0.16 : 0.09)
                    gradFoot: Theme.soften(alertBox.tone, 0.05)
                }
                CutRect {
                    anchors.fill: parent
                    radius: Theme.r1
                    color: "transparent"
                    borderWidth: 1
                    borderColor: Theme.soften(alertBox.tone, alertHov.hovered ? 0.80 : 0.55)
                }
                ChipGlyph {
                    x: Theme.s4
                    y: 4
                    name: "alert"
                    color: alertBox.tone
                }
                Text {
                    id: alertName
                    renderType: Theme.textCrisp
                    x: Theme.s4 + 16 + Theme.s3
                    y: Theme.s3
                    width: alertUntil.x - x - Theme.s3
                    text: alertBox.a ? alertBox.a.event : ""
                    color: Theme.text
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    font.weight: Theme.wStrong
                    elide: Text.ElideRight
                }
                Text {
                    id: alertUntil
                    renderType: Theme.textCrisp
                    x: Math.round(alertBox.width - Theme.s4 - implicitWidth)
                    y: root.onBase(alertName, alertUntil)
                    text: alertBox.a ? wWeather.until(alertBox.a.ends) : ""
                    color: Theme.textMuted
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tMicro
                    font.features: ({ "tnum": 1 })
                }
                Text {
                    renderType: Theme.textCrisp
                    x: Theme.s4
                    y: Theme.s3 + Theme.s6
                    width: parent.width - 2 * Theme.s4
                    text: alertBox.a
                          ? (wWeather.alerts.length > 1
                             ? qsTr("+%1 more  ·  ").arg(wWeather.alerts.length - 1) : "")
                            + (alertBox.a.instruction || alertBox.a.sender)
                          : ""
                    color: Theme.textMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    elide: Text.ElideRight
                }
                HoverHandler { id: alertHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: alertTap; onTapped: Bus.openWeather() }
            }

            ChipRule { visible: wWeather.hasData }

            // ── the face: one fixed box, two things that can fill it ─────
            Item {
                Layout.fillWidth: true
                visible: wWeather.hasData
                implicitHeight: wWeather.faceH

                // TODAY: the next 24 hours, six in view, the rest a scroll
                // to the right; then daylight.
                ChipScroll {
                    id: hourStrip
                    chip: wWeather
                    horizontal: true
                    visible: !wWeather.week
                    width: parent.width
                    height: 68
                    // Six hours and a sliver of the seventh in view.
                    readonly property int cellW: 42
                    wheelStep: hourStrip.cellW
                    contentHeight: height
                    contentWidth: wWeather.strip.length * hourStrip.cellW
                    Repeater {
                        model: wWeather.strip
                        delegate: Item {
                            id: hr
                            required property var modelData
                            required property int index
                            x: index * hourStrip.cellW
                            width: hourStrip.cellW
                            height: hourStrip.height
                            Text {
                                renderType: Theme.textCrisp
                                x: root.mid(hr.width, implicitWidth)
                                y: 0
                                text: hr.index === 0 ? qsTr("Now") : wWeather.hourLabel(hr.modelData.h)
                                color: hr.index === 0 ? Theme.text : Theme.textDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                            }
                            ChipGlyph {
                                x: Math.floor((parent.width - 16) / 2)
                                y: 16
                                name: weather(hr.modelData.kind, hr.modelData.day === true)
                                color: Theme.textMuted
                            }
                            Text {
                                renderType: Theme.textCrisp
                                x: root.mid(hr.width, implicitWidth)
                                y: 36
                                text: hr.modelData.temp + wWeather.deg
                                color: Theme.text
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tCaption
                                font.features: ({ "tnum": 1 })
                            }
                            // Chance of rain or snow, only when it is worth a look.
                            Text {
                                renderType: Theme.textCrisp
                                x: root.mid(hr.width, implicitWidth)
                                y: 52
                                visible: (hr.modelData.pop || 0) >= 15
                                text: hr.modelData.pop + "%"
                                color: Theme.tealGlow
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tMicro
                                font.features: ({ "tnum": 1 })
                            }
                        }
                    }
                }
                ChipRule {
                    visible: !wWeather.week && wWeather.hasSun
                    y: Math.round((hourStrip.height + sunMeter.y) / 2) - 1
                    width: parent.width
                }
                // Daylight, as the shared meter: the label is the sunrise, the
                // readout is the sunset, and the track between them is where
                // now sits.
                MeterRow {
                    id: sunMeter
                    visible: !wWeather.week && wWeather.hasSun
                    y: Math.round(wWeather.faceH - height)
                    width: parent.width
                    label: qsTr("Sunrise %1").arg(wWeather.hhmm(wWeather.sunriseMin))
                    value: wWeather.dayFrac
                    readout: qsTr("Sunset %1").arg(wWeather.hhmm(wWeather.sunsetMin))
                }

                // DAYS: ten days, seven in view.
                ChipScroll {
                    id: dayList
                    chip: wWeather
                    visible: wWeather.week
                    width: parent.width
                    height: wWeather.faceH
                    contentWidth: width
                    contentHeight: wWeather.days.length * root.rowH
                    Repeater {
                        model: wWeather.week ? wWeather.days : []
                        delegate: Item {
                            id: dayRow
                            required property var modelData
                            required property int index
                            y: index * root.rowH
                            width: dayList.width
                            height: root.rowH
                            readonly property real span: Math.max(1, wWeather.weekHi - wWeather.weekLo)
                            Text {
                                id: dayLabel
                                renderType: Theme.textCrisp
                                x: 0
                                y: root.mid(dayRow.height, height)
                                width: 40
                                text: wWeather.dayName(dayRow.modelData.date, dayRow.index)
                                color: dayRow.index === 0 ? Theme.text : Theme.textMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                            }
                            ChipGlyph {
                                x: 44
                                y: root.mid(dayRow.height, 16)
                                name: weather(dayRow.modelData.kind, true)
                                color: Theme.textMuted
                            }
                            // Chance of rain or snow that day.
                            Text {
                                id: dayPop
                                renderType: Theme.textCrisp
                                x: Math.round(96 - implicitWidth)
                                y: root.onBase(dayLabel, dayPop)
                                text: (dayRow.modelData.pop || 0) >= 5 ? dayRow.modelData.pop + "%" : "–"
                                color: (dayRow.modelData.pop || 0) >= 30 ? Theme.tealGlow : Theme.textDim
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tMicro
                                font.features: ({ "tnum": 1 })
                            }
                            Text {
                                id: dayLo
                                renderType: Theme.textCrisp
                                x: Math.round(132 - implicitWidth)
                                y: root.onBase(dayLabel, dayLo)
                                text: dayRow.modelData.lo + wWeather.deg
                                color: Theme.textDim
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tCaption
                                font.features: ({ "tnum": 1 })
                            }
                            // The day's range on the ten days' scale, in the
                            // meter's own material (shelf, then a lit fill).
                            Rectangle {
                                id: track
                                x: 140
                                y: root.mid(dayRow.height, 4)
                                width: dayRow.width - 140 - 36
                                height: 4
                                radius: root.rPip
                                color: Theme.shelfDeep
                                Rectangle {
                                    x: Math.round((dayRow.modelData.lo - wWeather.weekLo) / dayRow.span * (track.width - 4))
                                    width: Math.max(4, Math.round((dayRow.modelData.hi - dayRow.modelData.lo) / dayRow.span * track.width))
                                    height: 4
                                    radius: root.rPip
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0.0; color: Theme.soften(Theme.paintLayers.glacier[5], 0.55) }
                                        GradientStop { position: 1.0; color: Theme.paintLayers.glacier[5] }
                                    }
                                }
                            }
                            Text {
                                id: dayHi
                                renderType: Theme.textCrisp
                                x: Math.round(dayRow.width - implicitWidth)
                                y: root.onBase(dayLabel, dayHi)
                                text: dayRow.modelData.hi + wWeather.deg
                                color: Theme.text
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tCaption
                                font.features: ({ "tnum": 1 })
                            }
                        }
                    }
                }
            }

            // ── foot: what was read when, and the two doors ──────────────
            Item {
                id: foot
                Layout.fillWidth: true
                visible: wWeather.hasData
                implicitHeight: appLink.implicitHeight
                Text {
                    id: footText
                    renderType: Theme.textCrisp
                    x: 0
                    y: root.onBase(appLink, footText)
                    width: faceLink.x - Theme.s2
                    text: wWeather.week
                          ? qsTr("Gusts %1 · Humidity %2% · UV %3").arg(wWeather.nowW.gust).arg(wWeather.nowW.humidity)
                                .arg(wWeather.days.length > 0 ? wWeather.days[0].uv : 0)
                          : (wWeather.fx && wWeather.fx.at
                             ? qsTr("Updated %1").arg(Qt.formatTime(new Date(wWeather.fx.at * 1000), Prefs.timeFmt)) : "")
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    elide: Text.ElideRight
                }
                ChipLink {
                    id: faceLink
                    x: appLink.x - width
                    text: wWeather.week ? qsTr("Today") : qsTr("10 days")
                    rest: Theme.textMuted
                    onTapped: SettingsStore.setValue("widget_weather_week", !wWeather.week)
                }
                ChipLink {
                    id: appLink
                    x: foot.width - width + Theme.s2
                    text: qsTr("Weather")
                    onTapped: Bus.openWeather()
                }
            }
        }
    }

    // ── Now Playing ──────────────────────────────────────────────────────
    // Rebuilt on `MediaSource` (TRK-2600..2604), which is the canonical
    // MPRIS view in this shell — "one place, so the Crest and the lock strip
    // can never word the same state differently". Reading `Sys.player`
    // straight, as this chip did, is the older path and it is the one that
    // announced a track for a browser sitting idle with an empty Metadata
    // dict. `MediaSource.present` is the question a chip should ask.
    //
    // Transport is `MediaGlyph` (TRK-2605), the one icon family. This chip
    // drew Nerd Font private-use codepoints — U+F048 / U+F04B / U+F04C /
    // U+F051 / U+F001 — which is the exact violation MediaGlyph's own header
    // exists to end (a second family, on the font's grid, that cannot take
    // the 1.4 stroke).
    WidgetChip {
        id: wPlaying
        slug: "nowplaying"
        // Last card of the RIGHT column, and off by default — it arrives
        // only while something is playing, so it stacks under the note
        // rather than displacing it.
        stackAfter: wSticky
        columnTail: wPlaying
        // SWELL + LIVING. It exists only while something is playing, so
        // it arrives and leaves like a popup rather than sitting on the
        // desktop; and ReactiveEdge's lift IS the beat, which is the one
        // thing this card is about.
        // ⚠ OWNER RULING 2026-08-31, TRK-3544 — was `2`. He asked why only
        // the Clock and SYSTEM wore a lit rim while the Calendar, Weather
        // and Note did not, and then: "i think i like it with out that look
        // though looks cleaner to me with out it." The tier was real design
        // — the comment above each of these three still records why each was
        // a swell — but the STEP was not a ramp. `e1Bloom` is 0 and `e2Bloom`
        // is 20, so rung 2 did not glow more than rung 1, it glowed where
        // rung 1 did not glow at all; and the rim (0.58 -> 0.88) and the
        // MirrorEdge fall (0.46 -> 0.58) both stepped at the same boundary.
        // Three cues moving together across a cliff is why it read as "these
        // two have edges and those do not" instead of as a hierarchy.
        // Restore by setting this back to 2; nothing else was touched.
        zRole: 1
        // ⚠ owner 2026-09-07: no beat pulse on the widgets. These two
        // chips are the ONLY ones that reached the ReactiveEdge Loader,
        // so this is the whole of it for the widget layer.
        living: false
        classicW: 300
        classicH: Math.ceil(npBody.implicitHeight) + 2 * pad
        sessionLocked: root.locked
        // For the themed faces: the media view and the vetted album-art URL
        // (the classic art well's stale-file probe, so a face never asks for
        // a deleted /tmp file and logs "Cannot open").
        readonly property var media: MediaSource
        readonly property string artSource: art._artPath.length > 0
                                            ? (art._artOk ? art._artUrl : "")
                                            : art._artUrl
        shown: Prefs.widgetsEnabled && Prefs.widgetOn(slug) && !Prefs.arcadeMode
               && MediaSource.present && !Prefs.mediaBarPop

        // MPRIS `position` does not free-run — something has to ask. Same
        // half-second tick MediaCrest uses, and only while this chip is
        // visible AND something is actually playing.
        property int tick: 0
        Timer {
            interval: 1000   // 13q32 floor: nothing polls under
            // 1000 ms. Two labels spawning subprocesses every 50 ms once
            // starved the event loop and locked the owner out of hyprlock
            // (HANDOFF, Rules learned the hard way). A seek rail that
            // updates once a second is not a worse seek rail.
            repeat: true
            running: wPlaying.visible && MediaSource.playing
            onTriggered: wPlaying.tick++
        }
        readonly property real posSec: { wPlaying.tick; return MediaSource.positionSec(); }
        readonly property real lenSec: MediaSource.lengthSec
        // A timeline with no length is two 0:00 stamps either side of an
        // empty rail — it says "broken", not "unknown". MediaCrest's rule,
        // MediaCrest's reason. A stream simply gets no timeline.
        readonly property bool hasTimeline: wPlaying.lenSec > 0
        readonly property real frac: wPlaying.hasTimeline
            ? Math.min(1, wPlaying.posSec / wPlaying.lenSec) : 0

        function fmt(sec) {
            if (!sec || sec < 0) return "0:00";
            var s = Math.floor(sec % 60);
            return Math.floor(sec / 60) + ":" + (s < 10 ? "0" + s : s);
        }

        ColumnLayout {
            id: npBody
            visible: !wPlaying.themed
            anchors.fill: parent
            spacing: Theme.s4

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s5

                Rectangle {
                    id: art
                    implicitWidth: 60; implicitHeight: 60
                    radius: Theme.r1
                    color: Theme.void_
                    clip: true
                    // 2026-11-19: browsers hand out file:///tmp/.org.chromium.*
                    // art that is often already deleted. Probe local files
                    // first (quietly) so a stale path shows the glyph without
                    // an Image "Cannot open" warning.
                    readonly property string _artUrl: MediaSource.artUrl
                    readonly property string _artPath: _artUrl.indexOf("file://") === 0
                        ? decodeURIComponent(_artUrl.slice(7)) : ""
                    property bool _artOk: false
                    on_ArtPathChanged: _artOk = false
                    FileView {
                        path: art._artPath
                        printErrors: false
                        onLoaded: art._artOk = true
                        onLoadFailed: art._artOk = false
                    }
                    MediaGlyph {
                        anchors.centerIn: parent
                        visible: albumArt.status !== Image.Ready
                        name: "note"
                        size: Theme.tTitle
                        color: Theme.lookSeam   // 4.41:1 on ice
                    }
                    Image {
                        id: albumArt
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop
                        source: art._artPath.length > 0
                                ? (art._artOk ? art._artUrl : "")
                                : art._artUrl
                        visible: status === Image.Ready
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s2

                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        // The source, above the track, at micro weight: a
                        // now-playing card that does not say WHERE the sound
                        // is coming from is the one thing people actually
                        // look at these for when two things are making noise.
                        text: MediaSource.sourceLabel.length > 0
                              ? MediaSource.sourceLabel.toUpperCase() : qsTr("NOW PLAYING")
                        color: Theme.textDim                  // 8.60:1
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Theme.wStrong
                        font.letterSpacing: Theme.trackMicro
                        elide: Text.ElideRight
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: MediaSource.displayTitle.length > 0
                              ? MediaSource.displayTitle : qsTr("Nothing playing")
                        color: Theme.text                     // 16.70:1
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        font.weight: Theme.wLabel
                        elide: Text.ElideRight
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        visible: text.length > 0
                        text: MediaSource.displaySubtitle
                        color: Theme.textMuted                // 12.26:1
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                    }
                }
            }

            // The timeline. Tap to seek, but ONLY where the player says it
            // can seek — `MediaSource.canSeek` gates the handler, so this is
            // never a control that does nothing.
            ColumnLayout {
                Layout.fillWidth: true
                visible: wPlaying.hasTimeline
                spacing: Theme.s2

                Rectangle {
                    id: rail
                    Layout.fillWidth: true
                    Layout.preferredHeight: 4
                    radius: 2
                    // The same groove the shared meter uses: an alpha shelf,
                    // never a grey (§4.5 — a dark in this palette is a
                    // saturated colour).
                    color: Theme.shelfDeep
                    Rectangle {
                        width: Math.round(parent.width * wPlaying.frac)
                        height: parent.height
                        radius: 2
                        color: Theme.lookPale   // 14.00:1 on ice
                        Behavior on width {
                            NumberAnimation {
                                duration: Theme.durQuick
                                easing.type: Easing.Bezier
                                easing.bezierCurve: Theme.curveMove
                            }
                        }
                    }
                    TapHandler {
                        enabled: MediaSource.canSeek
                        onTapped: function (pt) {
                            MediaSource.seekFraction(pt.position.x / rail.width);
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        renderType: Theme.textCrisp
                        text: wPlaying.fmt(wPlaying.posSec)
                        color: Theme.textDim                  // 8.60:1
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tMicro
                        font.features: ({ "tnum": 1 })
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        renderType: Theme.textCrisp
                        text: wPlaying.fmt(wPlaying.lenSec)
                        color: Theme.textDim                  // 8.60:1
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tMicro
                        font.features: ({ "tnum": 1 })
                    }
                }
            }

            // Transport: the shell's one transport family (MediaGlyph), each
            // key on its own plate so it answers hover and press like every
            // other control on the cards (2026-11-27).
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4

                Item { Layout.fillWidth: true }

                ChipKey {
                    name: "prev"
                    live: MediaSource.canGoPrevious
                    onTapped: MediaSource.previous()
                }
                ChipKey {
                    name: MediaSource.playing ? "pause" : "play"
                    glyph: 20
                    rest: Theme.lookHot
                    live: MediaSource.canTogglePlaying
                    onTapped: MediaSource.togglePlaying()
                }
                ChipKey {
                    name: "next"
                    live: MediaSource.canGoNext
                    onTapped: MediaSource.next()
                }

                Item { Layout.fillWidth: true }

                ChipKey {
                    name: "more"
                    rest: Theme.textDim
                    onTapped: Bus.openMedia()
                }
            }
        }
    }
}
