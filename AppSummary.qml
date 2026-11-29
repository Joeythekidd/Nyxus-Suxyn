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
//                   state chip and any trailing controls
//   AppStats        EVERY figure it knows, as crystal tiles that wrap
//
// It keeps AppInst's whole contract (label, status, level, live, headline,
// subtitle, readouts, pip*, ring*, spark*, disc, icon, pad, padTop), so
// pointing AppInst.qml at this file is the only change ~20 app files need to
// stop drawing the empty hero card. `stats` is the richer model for an app
// that has had its depth pass; an app that has not keeps `readouts` and is
// simply tidier than it was.
Item {
    id: sum

    // ── AppInst's contract, unchanged ───────────────────────────────────
    property string label: ""
    property string status: ""
    property int level: 0              // 0 ok · 1 warn · 2 hot · -1 quiet
    property string live: ""
    property string headline: ""
    property string subtitle: ""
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
    property string disc: ""
    property string icon: ""
    // kept so AppInst's `pad` / `padTop` callers do not break; the kit uses the
    // grammar's rhythm instead of per-app padding
    property int pad: Theme.s6
    property int padTop: Theme.s5

    // ── the kit's additions ─────────────────────────────────────────────
    property var stats: []             // the deep model; falls back to `readouts`
    property bool showEmpty: false
    default property alias actions: actionSlot.data
    signal statTapped(int index)

    readonly property var statModel: (sum.stats && sum.stats.length > 0) ? sum.stats : sum.readouts

    // the row's caption: the app's own words first, then the live phrase.
    readonly property string rowSub: sum.subtitle !== "" ? sum.subtitle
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

        SetRow {
            id: lead
            Layout.fillWidth: true
            icon: sum.icon
            disc: sum.disc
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
            Item {
                id: actionSlot
                implicitWidth: childrenRect.width
                implicitHeight: childrenRect.height
            }
        }

        AppStats {
            Layout.fillWidth: true
            model: sum.statModel
            showEmpty: sum.showEmpty
            onTapped: function (i) { sum.statTapped(i); }
        }
    }
}
