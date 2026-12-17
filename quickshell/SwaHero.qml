// SwaHero.qml - BLACK FROM THE GLASS, the apps' part of the kit (sw-apps-1211): what a page OPENS ON, to the Phone hub
// standard. A Jet body of black glass holding one deep Onyx well with the subject's mark, its name set large (Inter Light),
// one line about it, its state, its ONE big reading, and the light building along a bar when that reading is an amount.
//   mark / title / sub    the subject          chip + level   its state (0 ok, 1 look, 2 hot, -1 quiet)
//   value + unit + cap    the big reading      meter          0..1 under it (-1 = none)
//   actions               the buttons, at the right end (a Row)
// Only made under Theme.mxBleed (its callers use a Loader or their old row otherwise).
import QtQuick
import QtQuick.Layouts

Item {
    id: h
    property string mark: "apps"
    property string title: ""
    property string sub: ""
    property string chip: ""
    property int level: 0
    property string value: ""
    property string unit: ""
    property string cap: ""
    property real meter: -1
    // one-surface-1212 (the app's one drawing): 0..1 = the mark stands inside the Vitals ring at this reading, drawn by the
    // same painter with the same tokens (SetRing -> MbPaint.ring). The straight bar under the number then steps aside.
    property real ring: -1
    property bool compact: false
    property alias actions: act.data
    property alias host: act
    readonly property int well: h.compact ? 44 : 60
    implicitWidth: 420
    implicitHeight: Theme.up4(h.well + 2 * Theme.s5)

    Accessible.role: Accessible.Grouping
    Accessible.name: h.title + (h.sub !== "" ? ", " + h.sub : "") + (h.chip !== "" ? ", " + h.chip : "")

    MbPool { anchors.fill: parent; kind: "tile"; radius: 16; wear: false }
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.s5; anchors.rightMargin: Theme.s6
        spacing: Theme.s6
        MbPool {
            visible: h.ring < 0
            Layout.preferredWidth: h.well; Layout.preferredHeight: h.well
            kind: "deep"; plain: true; radius: 14; wear: false; reading: false
            NyxIcon { anchors.centerIn: parent; name: h.mark; size: h.compact ? 20 : 26; color: Theme.swaW }
        }
        Item {
            visible: h.ring >= 0
            Layout.preferredWidth: h.well; Layout.preferredHeight: h.well
            SetRing { anchors.centerIn: parent; size: h.well; frac: Math.max(0, h.ring); hot: h.ring > 0.9 }
            NyxIcon { anchors.centerIn: parent; name: h.mark; size: h.compact ? 16 : 20; color: Theme.swaW }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 80
            spacing: Theme.s2
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                Text {
                    Layout.fillWidth: true
                    Layout.maximumWidth: Math.ceil(implicitWidth) + 1
                    text: h.title; textFormat: Text.PlainText; elide: Text.ElideRight
                    color: Theme.swaW; font.family: Theme.fUi; font.weight: Font.Light; font.pixelSize: Theme.typePx(h.compact ? 18 : 23)
                    renderType: Theme.textCrisp
                }
                RowLayout {
                    visible: h.chip !== "" && h.level !== 2
                    spacing: Theme.s3
                    MbDot { hollow: h.level < 0; tone: h.level === 1 ? "hot" : "live"; Layout.alignment: Qt.AlignVCenter }
                    Text { text: h.chip; textFormat: Text.PlainText; color: h.level > 0 ? Theme.swaW : Theme.swaT1; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                        font.weight: Font.Medium; renderType: Theme.textCrisp }
                }
                MbHot { visible: h.chip !== "" && h.level === 2; text: h.chip.toUpperCase() }
                Item { Layout.fillWidth: true; Layout.preferredWidth: 0 }
            }
            Text {
                Layout.fillWidth: true
                visible: h.sub !== ""
                text: h.sub; textFormat: Text.PlainText; elide: Text.ElideRight; maximumLineCount: 1
                color: Theme.swaT2; font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1; font.features: Theme.swaTnum; renderType: Theme.textCrisp
            }
            MbBar { Layout.fillWidth: true; Layout.topMargin: Theme.s2; Layout.preferredHeight: 4; visible: h.meter >= 0 && h.value === ""; trackH: 4; track: Theme.swaOnyx; value: h.meter }
        }
        ColumnLayout {
            visible: h.value !== ""
            Layout.preferredWidth: Math.max(bigRow.implicitWidth, h.meter >= 0 ? 168 : 0)
            spacing: Theme.s2
            RowLayout {
                id: bigRow
                Layout.alignment: Qt.AlignRight
                spacing: Theme.s2
                Text { text: h.value; textFormat: Text.PlainText; color: Theme.swaW; font.family: Theme.fUi; font.weight: Font.ExtraLight; font.features: Theme.swaTnum
                    font.pixelSize: Theme.typePx(h.compact ? 24 : 34); renderType: Theme.textCrisp }
                Text { Layout.alignment: Qt.AlignBaseline; visible: h.unit !== ""; text: h.unit; textFormat: Text.PlainText; color: Theme.swaT2; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
            }
            MbBar { Layout.fillWidth: true; Layout.preferredHeight: 4; visible: h.meter >= 0 && h.ring < 0; trackH: 4; track: Theme.swaOnyx; value: h.meter; full: h.meter > 0.9 }
            Text { Layout.alignment: Qt.AlignRight; visible: h.cap !== "" && !h.compact; text: h.cap; textFormat: Text.PlainText; color: Theme.swaT2; font.family: Theme.fUi
                font.pixelSize: Theme.tLabel; font.features: Theme.swaTnum; renderType: Theme.textCrisp }
        }
        Item { id: act; visible: children.length > 0; implicitWidth: childrenRect.width; implicitHeight: childrenRect.height }
    }
}
