import QtQuick
import QtQuick.Layouts

// ── APP KIT ─────────────────────────────────────────────────────────────────
// AppStats — THE STAT STRIP. A dense, wrapping run of AppStat tiles, on the
// grid the grammar gives a tile grid (LAYOUT_GRAMMAR §2: `s4` between tiles).
//
// It is built to CARRY DEPTH, which is the point: the hero card it replaces
// had room for three or four values before it ran out of width, so every app
// that wanted to say more had nowhere to say it. This takes any number, wraps,
// and keeps every tile the same width so a strip of ten still reads as one
// object rather than ten different-sized boxes. Owner, 2026-11-29: "nothing
// shall be minimal ever" — the strip is the place an app says everything it
// knows.
//
// EMPTY STATS ARE NOT DRAWN. A value of "", "—" or "-" means the app has
// nothing to report yet, and an em dash in a frame is the defect this kit
// exists to remove (Viewer's SIZE / ZOOM / FILE / TAKEN, all four dashes, on
// every launch before a picture is open). `showEmpty: true` opts back in for a
// strip whose columns must not move.
//
//   model: [{ label, value, unit?, level?, meter?, lit?, tappable? }, ...]
Item {
    id: strip

    property var model: []
    property bool showEmpty: false
    property int minTileW: 96
    signal tapped(int index)

    readonly property var shown: {
        var out = [], m = strip.model || [];
        for (var i = 0; i < m.length; i++) {
            var e = m[i];
            if (!e) continue;
            var v = e.value === undefined || e.value === null ? "" : String(e.value);
            if (!strip.showEmpty && (v === "" || v === "—" || v === "-" || v === "–")) continue;
            out.push({ label: String(e.label === undefined ? "" : e.label),
                       value: v,
                       unit: String(e.unit === undefined ? "" : e.unit),
                       level: e.level === undefined ? 0 : e.level,
                       meter: e.meter === undefined ? -1 : e.meter,
                       lit: e.lit === true,
                       tappable: e.tappable === true,
                       at: i });
        }
        return out;
    }

    // ONE WIDTH for every tile in the strip: the widest tile's own content
    // width, clamped so a long value cannot push the strip into one tile a row.
    property real tileW: strip.minTileW
    function _measure() {
        var w = strip.minTileW;
        for (var i = 0; i < flow.children.length; i++) {
            var k = flow.children[i];
            if (k && k.implicitWidth !== undefined && k.visible)
                w = Math.max(w, k.implicitWidth);
        }
        strip.tileW = Math.min(w, 260);
    }

    onShownChanged: Qt.callLater(strip._measure)
    onVisibleChanged: if (Theme.mxBleed && strip.visible) Qt.callLater(strip._measure)      // made on a hidden page, nothing could be measured then

    visible: strip.shown.length > 0
    Layout.fillWidth: true
    implicitHeight: flow.implicitHeight
    implicitWidth: flow.implicitWidth

    Flow {
        id: flow
        width: strip.width
        spacing: Theme.s4

        Repeater {
            id: rep
            model: strip.shown
            delegate: AppStat {
                required property var modelData
                required property int index
                label: modelData.label
                value: modelData.value
                unit: modelData.unit
                level: modelData.level
                meter: modelData.meter
                lit: modelData.lit
                tappable: modelData.tappable
                width: strip.tileW
                onTapped: strip.tapped(modelData.at)
                Component.onCompleted: strip._measure()
                onImplicitWidthChanged: if (Theme.mxBleed) Qt.callLater(strip._measure)      // the label font can arrive after the first measure: a clipped label
            }
        }
    }
}
