pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// ── APP KIT ─────────────────────────────────────────────────────────────────
// AppSummary — what an app window OPENS ON, in the shell's grammar.
//
// The shell says a thing on a ROW (SetRow: disc, title, one caption line, a
// value, a chip, an optional hairline meter) and a number on a TILE. Settings
// already made that move for its 54 pages when SetInstGeneric stopped being a
// hero card and became a one-row section (SetInstGeneric.qml, 2026-11-28); the
// apps were left on SetInstClassic because they were a later surface. This is
// the apps' version of that move, and it is deliberately NOT the Settings one:
// Settings collapses its figures into the caption, which is right for a page
// that has three of them and wrong for an app that should have ten.
//
//   AppCap          the section's name
//   SetRow          WHAT it is: the shell's own row, with the app's disc, the
//                   state chip and any trailing controls (`actions`)
//   AppStats        EVERY figure it knows, as crystal tiles that wrap
//   the BODY CARD   the app's own content (`content`, the DEFAULT property),
//                   on a StartSlab, with `backdrop` clipped behind it
//
// ══ DROP-IN CONTRACT — read this before changing anything here ═════════════
// AppInst.qml points at this file, and ~20 app windows instantiate AppInst.
// Its old base chain was AppInst → SetInstClassic → **SetInstrument**, so the
// contract this file must honour is the WHOLE chain, not just SetInstClassic.
//
// That is exactly what was got wrong on 2026-11-29 and what failed the live
// reload gate: the first cut of this file compared itself against
// SetInstClassic's own declarations only, and SetInstClassic declares neither
// of the two members that mattered. Both live in SetInstrument:
//
//     SetInstrument.qml:19   default property alias content:  body.data
//     SetInstrument.qml:21           property alias backdrop: bd.data
//
// Losing `backdrop` was a HARD error ("Cannot assign to non-existent property
// \"backdrop\"", Weather.qml:517) and the gate caught it. Losing `content` as
// the DEFAULT property was the dangerous one: it threw nothing at all. Any
// child placed directly inside an `AppInst { ... }` would have been silently
// re-routed into this file's trailing-actions slot — Weather's temperature Row
// and readings Flow, Calculator's keypad Item, and a SetNum in each of three
// ClockApp instruments — and it would have shipped to the owner's screen
// looking merely wrong rather than broken.
//
// So: `content` is the DEFAULT property again and means what it meant,
// `backdrop` is back in SetInstrument's stacking position and clipping, and
// the trailing-controls slot this kit added is NAMED (`actions`), never
// default. `levelColor` is restored too — nothing reads it today, but it was
// part of the surface and a drop-in does not get to pick which parts.
Item {
    id: sum

    // ── SetInstrument's contract ────────────────────────────────────────
    property string label: ""
    property string status: ""
    property int level: 0              // 0 ok · 1 warn · 2 hot · -1 quiet
    property string live: ""
    property string headline: ""
    property string subtitle: ""
    // Side/bottom and top padding of the CONTENT card, exactly the role they
    // play in SetInstrument (there they pad the whole instrument column; here
    // the row and the stat strip carry the grammar's own rhythm, so the two
    // numbers land where an app can still feel them — around its own content).
    property int pad: Theme.s8
    property int padTop: Theme.s6
    // THE DEFAULT PROPERTY. SetInstrument:19. A ColumnLayout, Layout.fillWidth,
    // spacing Theme.s5 — matched exactly, because Weather's Flow sets
    // `Layout.fillWidth: true` and three ClockApp instruments drop a bare
    // SetNum in, and both behaviours come from the slot being this layout.
    default property alias content: body.data
    // SetInstrument:21. Painted over the plate, UNDER the content, clipped to
    // the card — Weather's drifting-cloud sky Loader lives here.
    property alias backdrop: bd.data
    readonly property color levelColor: sum.level === 2 ? Theme.swaDangerMi
                                      : sum.level === 1 ? Theme.swaWarnMi
                                      : sum.level < 0 ? Theme.swaTextLabel : Theme.swaOkMi

    // ── SetInstClassic's contract ───────────────────────────────────────
    property var readouts: []
    property real pipFrac: -1
    property bool pipHot: false
    property string pipLeft: ""
    property string pipRight: ""
    property real ringFrac: -1
    property bool ringHot: false
    property string ringValue: ""
    property string ringUnit: ""
    property var spark: []
    property bool sparkHot: false

    // ── the kit's own additions (nothing above was removed for these) ───
    property string disc: ""
    property string icon: ""
    property var stats: []             // the deep model; falls back to `readouts`
    property bool showEmpty: false
    property alias actions: actionSlot.data    // NAMED, never default
    signal statTapped(int index)

    readonly property var statModel: (sum.stats && sum.stats.length > 0) ? sum.stats : sum.readouts

    // ── NO GEAR ON EVERY APP ────────────────────────────────────────────
    // SetRow picks its glyph with SetIcons.pick(), whose last line is
    // `return "gear"` (SetIcons.js:185). A Settings page always reaches one of
    // the earlier branches because it lends the row its `setPageGlyph`; an APP
    // has no page glyph, so EVERY app summary that did not name an icon drew a
    // gear — a confident wrong mark, which grammar §9b calls the dangerous
    // half. Found on the Weather proof render: "Boston, Massachusetts" with a
    // cog beside it.
    // So when the app named neither `icon` nor `disc`, the lead slot is filled
    // instead — which suppresses SetRow's disc (SetRow.qml: the disc is
    // `visible: leadSlot.children.length === 0`) — and it is filled with the
    // window's OWN CrystalGem, the same etched-crystal app mark AppWindow puts
    // in the title bar. The app's identity, not a cog, and no app file changes.
    property string winIcon: ""
    property string winMark: ""        // the window's white line mark (black from the glass)
    readonly property bool ownMark: sum.icon === "" && sum.disc === ""
    // `iconName` is declared on the FloatingWindow, which is a QObject and is
    // NOT in any item's `parent` chain — a walk looking for it finds nothing
    // and leaves a blank gutter (measured on the first Weather proof render).
    // AppWindow publishes it onto `contentSlot`, which IS an item ancestor, as
    // `appIconName`; that is what this walk reads.
    Component.onCompleted: {
        var p = sum.parent;
        while (p) {
            if (p.appIconName !== undefined && String(p.appIconName) !== "") {
                sum.winIcon = String(p.appIconName);
                if (p.markOf !== undefined) sum.winMark = p.markOf[sum.winIcon] || "apps";
                break;
            }
            p = p.parent;
        }
    }

    // The row's caption and value, in an order that loses no figure an app set:
    // its own words, then the pip bar's left label (what the meter measures),
    // then the live phrase when a headline has already taken the title.
    readonly property string rowSub: sum.subtitle !== "" ? sum.subtitle
                                   : sum.pipLeft !== "" ? sum.pipLeft
                                   : (sum.headline !== "" && sum.live !== "" ? sum.live : "")
    readonly property string rowTitle: sum.headline !== "" ? sum.headline
                                     : (sum.live !== "" ? sum.live : sum.label)
    readonly property real rowMeter: sum.pipFrac >= 0 ? sum.pipFrac
                                   : (sum.ringFrac >= 0 ? sum.ringFrac : -1)

    Layout.fillWidth: true
    implicitWidth: 480
    implicitHeight: col.implicitHeight

    ColumnLayout {
        id: col
        width: sum.width
        spacing: Theme.s4

        AppCap {
            Layout.fillWidth: true
            visible: sum.label !== ""
            label: sum.label
        }

        // 12-11 the Phone hub standard (black from the glass): the app opens on a hero, not on a row
        Loader {
            id: heroL
            active: Theme.mxBleed
            visible: active
            Layout.fillWidth: true
            sourceComponent: SwaHero {
                readonly property bool amount: sum.ringValue !== "" || sum.pipRight !== ""
                readonly property var bits: sum.ringUnit.match(/^(\/\S+)\s+(.*)$/)        // "/6 ok": the big reading carries its "of"
                compact: sum.width < 600 || (sum.Window.window !== null && sum.Window.height < 800)      // a short window keeps its room for the content
                mark: sum.icon !== "" ? sum.icon : sum.winMark !== "" ? sum.winMark : "apps"
                title: sum.rowTitle; sub: sum.rowSub
                chip: sum.status; level: sum.level
                value: sum.ringValue !== "" ? sum.ringValue + (bits ? " " + bits[1].replace("/", "/ ") : "") : sum.pipRight
                unit: sum.ringValue !== "" ? (bits ? bits[2] : sum.ringUnit) : ""
                meter: sum.rowMeter
            }
        }
        SetRow {
            visible: !Theme.mxBleed
            Layout.fillWidth: true
            // `icon` / `disc` are deliberately NOT forwarded: the leading mark
            // is drawn in the `lead` slot below, which is what suppresses
            // SetRow's own gear-defaulting disc (SetRow draws it only while
            // `leadSlot.children.length === 0`).
            title: sum.rowTitle
            sub: sum.rowSub
            valueText: sum.ringValue !== ""
                       ? sum.ringValue + (sum.ringUnit !== "" ? " " + sum.ringUnit : "")
                       : (sum.pipRight !== "" ? sum.pipRight : "")
            chip: sum.status
            chipTone: sum.level === 0 ? "ok" : sum.level === 1 ? "warn"
                    : sum.level === 2 ? "hot" : "dim"
            meter: sum.rowMeter
            minH: Theme.gramRowHero
            lead: [
                Item {
                    anchors.fill: parent
                    // the app NAMED a mark: draw it, as SetRow would have
                    SetDisc {
                        anchors.fill: parent
                        visible: !sum.ownMark
                        disc: sum.disc
                        glyph: sum.icon !== "" ? sum.icon : "gear"
                        size: 32
                    }
                    // it named none: its own window mark, never a cog
                    // [iconchip-1206] the flat IconChip (decision #95)
                    NyxIcon { anchors.centerIn: parent; visible: Theme.mxBleed && sum.ownMark && sum.winMark !== ""; name: sum.winMark !== "" ? sum.winMark : "apps"; size: 20; color: Theme.swaW }
                    SetAppIcon {
                        anchors.centerIn: parent
                        visible: sum.ownMark && sum.winIcon !== "" && !(Theme.mxBleed && sum.winMark !== "")
                        icon: sum.winIcon
                        name: sum.winIcon
                        size: 28
                    }
                }
            ]
            Item {
                id: rowActs
                implicitWidth: childrenRect.width
                implicitHeight: childrenRect.height
            Item {
                id: actionSlot
                parent: Theme.mxBleed && heroL.item ? heroL.item.host : rowActs
                implicitWidth: childrenRect.width
                implicitHeight: childrenRect.height
                width: implicitWidth; height: implicitHeight
            }
            }
        }

        AppStats {
            Layout.fillWidth: true
            model: sum.statModel
            showEmpty: sum.showEmpty
            onTapped: function (i) { sum.statTapped(i); }
        }

        // SetInstClassic drew a sparkline under its read-outs. Nothing routed
        // through AppInst sets `spark` today (only Settings pages do, and they
        // go through SetInstGeneric, which drops it) — but the property is part
        // of the surface, so it is DRAWN rather than silently swallowed.
        SetSpark {
            Layout.fillWidth: true
            Layout.preferredHeight: 48
            visible: sum.spark.length >= 2
            values: sum.spark
            hot: sum.sparkHot
        }

        // ── THE BODY CARD · `content` + `backdrop` ──────────────────────
        // A section's extra content is not a row, so it gets a card drawn
        // behind it — the rule SetCard already follows ("a card under every
        // child that does not draw its own", SetCard.qml). The stacking is
        // SetInstrument's, in order: plate, then the backdrop clipped inside
        // it, then the content on top.
        // Hidden entirely when an app puts nothing in either slot, so Calendar
        // and Viewer look exactly like the renders the owner approved.
        Item {
            id: bodyCard
            Layout.fillWidth: true
            visible: body.children.length > 0 || bd.children.length > 0
            implicitHeight: Theme.up4(body.implicitHeight + sum.padTop + sum.pad)

            SwaSlab {
                anchors.fill: parent
                cornerRadius: Theme.r2
                level: 1
                floorOn: true
                ground: Theme.swaElevated
            }
            // SetInstrument:49-54 — fill, inset by one hairline, clipped.
            // Matched, including the fact that the clip is rectangular inside a
            // rounded card: that is what the instrument did, and Weather's sky
            // was drawn and approved against it.
            Item {
                id: bd
                anchors.fill: parent
                anchors.margins: Theme.hair
                clip: true
            }
            ColumnLayout {
                id: body
                x: sum.pad
                y: sum.padTop
                width: Math.max(0, bodyCard.width - 2 * sum.pad)
                spacing: Theme.s5
            }
        }
    }
}
