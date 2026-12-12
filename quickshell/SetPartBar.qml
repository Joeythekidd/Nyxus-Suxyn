// SetPartBar.qml - settings-hub-1211: one disk drawn to scale, partition by partition (what Windows' Disk Management and
// macOS' Disk Utility show): each block is as wide as its share of the disk, and the light in it is how full it is when
// it is open and says so. A closed partition is dark: how full it is, is not known. Very small ones keep a visible sliver.
import QtQuick
import QtQuick.Layouts

Item {
    id: b
    property var parts: []
    property real size: 0
    readonly property var segs: {
        var out = [], sum = 0, i, w;
        for (i = 0; i < b.parts.length; i++) { w = b.size > 0 ? Number(b.parts[i].size || 0) / b.size : 0; sum += w; out.push({ p: b.parts[i], w: w }); }
        if (b.size > 0 && 1 - sum > 0.01) out.push({ p: null, w: 1 - sum });
        return out;
    }
    Layout.fillWidth: true
    implicitHeight: 58
    Accessible.role: Accessible.StaticText
    Accessible.name: b.segs.map(function (s) { return s.p ? (s.p.label || s.p.name) + " " + s.p.sizeText : qsTr("not used"); }).join(", ")
    Row {
        id: row
        x: 14; width: parent.width - 28; height: parent.height; spacing: 3
        readonly property real least: 10
        readonly property real room: width - Math.max(0, b.segs.length - 1) * 3
        readonly property real big: b.segs.reduce(function (n, s) { return n + (s.w * row.room >= row.least ? s.w : 0); }, 0)
        readonly property int tiny: b.segs.filter(function (s) { return s.w * row.room < row.least; }).length
        Repeater {
            model: b.segs
            delegate: Item {
                id: seg
                required property var modelData
                readonly property var p: modelData.p
                readonly property real fill: p && p.mounted && Number(p.used) > 0 && Number(p.size) > 0 ? Math.min(1, p.used / p.size) : 0
                width: modelData.w * row.room < row.least ? row.least : (row.room - row.tiny * row.least) * modelData.w / Math.max(0.0001, row.big); height: row.height
                MbPool { width: parent.width; height: 26; y: 4; kind: seg.p ? "deep" : "tile"; plain: false; radius: 5; feather: Theme.mbHover; wear: false }
                Rectangle { visible: seg.p !== null; x: 3; y: 13; width: parent.width - 6; height: 8; radius: 3; color: Theme.mbTrk }
                Rectangle { visible: seg.fill > 0; x: 3; y: 13; height: 8; radius: 3; width: Math.max(4, (parent.width - 6) * seg.fill)
                    gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Theme.mbA(0.1) } GradientStop { position: 0.6; color: Theme.mbA(0.42) } GradientStop { position: 1; color: Theme.mbW } } }
                MbT { visible: parent.width > 70; y: 36; width: parent.width; px: 11; tone: seg.p ? 1 : 3; elide: Text.ElideRight
                    text: seg.p ? (seg.p.label || seg.p.name) + " · " + seg.p.sizeText + (seg.fill > 0 ? " · " + qsTr("%1% full").arg(Math.round(seg.fill * 100)) : "") : qsTr("Not used") }
            }
        }
    }
}
