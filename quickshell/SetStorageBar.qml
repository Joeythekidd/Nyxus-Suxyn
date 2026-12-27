// SetStorageBar.qml - settings-hub-1211: the disk as one bar. At rest it is used against free; once the page has
// measured (its own button), the used part is cut into what fills it, biggest first, each a step dimmer, with a legend
// underneath. What was not measured is said as "everything else", never guessed into a name.
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: b
    property real frac: 0
    property real total: 0
    property var parts: []
    property var fmt: function (n) { return String(n); }
    readonly property real used: b.total * b.frac
    readonly property var segs: {
        if (b.parts.length === 0 || !(b.used > 0)) return [];
        var out = [], sum = 0, i;
        for (i = 0; i < b.parts.length; i++) { var v = Math.min(b.parts[i].bytes, b.used - sum); if (v <= 0) break; sum += v; out.push({ name: b.parts[i].name, bytes: b.parts[i].bytes, w: v / b.total }); }
        if (b.used - sum > b.total * 0.004) out.push({ name: qsTr("Everything else"), bytes: b.used - sum, w: (b.used - sum) / b.total });
        return out;
    }
    // T-0185: the disk is the system's one meter fill (Theme.meterWine into Theme.meterCopper). At rest the bar runs
    // wine into copper; with its parts known, the largest part is the copper and each next one a step nearer the wine.
    function ink(i) {
        var t = [0, 0.22, 0.42, 0.58, 0.72, 0.84, 0.94][Math.min(6, i)], a = Theme.meterCopper, z = Theme.meterWine;
        return Qt.rgba(a.r + (z.r - a.r) * t, a.g + (z.g - a.g) * t, a.b + (z.b - a.b) * t, 1);
    }
    Layout.fillWidth: true
    spacing: 10
    Accessible.role: Accessible.ProgressBar
    Accessible.name: qsTr("%1% of the disk is used").arg(Math.round(b.frac * 100))
    Item {
        Layout.fillWidth: true; implicitHeight: 14
        Rectangle { anchors.fill: parent; radius: 4; color: Theme.mbTrk }
        Rectangle { visible: b.segs.length === 0; height: parent.height; radius: 4; width: Math.round(parent.width * b.frac)
            gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Theme.meterWine } GradientStop { position: 0.65; color: Theme.soften(Theme.meterCopper, 0.5) } GradientStop { position: 1; color: Theme.meterCopper } } }
        Row { id: row; anchors.fill: parent; spacing: 2
            Repeater { model: b.segs; delegate: Rectangle { id: cut; required property var modelData; required property int index; readonly property color ink: b.ink(cut.index)     // each part fades from the wine into its own step (T-0189)
                gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Theme.meterWine } GradientStop { position: 0.65; color: Theme.soften(cut.ink, 0.5) } GradientStop { position: 1; color: cut.ink } }
                height: 14; width: Math.max(2, Math.round(modelData.w * row.width) - 2); radius: 3 } } }
    }
    RowLayout {
        visible: b.segs.length === 0; Layout.fillWidth: true
        MbT { px: 11; tone: 1; text: qsTr("%1% used").arg(Math.round(b.frac * 100)) }
        Item { Layout.fillWidth: true }
        MbT { px: 11; tone: 2; text: qsTr("%1% free").arg(100 - Math.round(b.frac * 100)) }
    }
    Flow {
        visible: b.segs.length > 0; Layout.fillWidth: true; spacing: 14
        Repeater { model: b.segs; delegate: Row { required property var modelData; required property int index; spacing: 6
            Rectangle { width: 8; height: 8; radius: 2; color: b.ink(index); anchors.verticalCenter: parent.verticalCenter }
            MbT { px: 11; tone: 1; text: modelData.name }
            MbT { px: 11; tone: 2; text: b.fmt(modelData.bytes) } } }
    }
}
