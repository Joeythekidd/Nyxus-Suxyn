pragma ComponentBehavior: Bound
// SetTypeSpecimen.qml - settings-centrepieces-1212: the type specimen. The chosen face shown the way the desktop will
// use it: a ladder of real sizes (title, heading, body, small) at the chosen size and scale, its weights, the letters
// that are easy to mistake for one another, and the code face. A field at the foot takes your own words.
// It only shows; the choices themselves are the page's rows.
//   family / mono   the interface face and the code face
//   basePx          the body size in pixels (the chosen point size and scale, worked out by the page)
import QtQuick
import QtQuick.Layouts

Item {
    id: sp
    property string family: "Inter"
    property string mono: "monospace"
    property int basePx: 15
    property string words: ""
    readonly property string line: sp.words.trim() !== "" ? sp.words : qsTr("The quick brown fox jumps over the lazy dog")
    readonly property int labelW: 96

    Layout.fillWidth: true
    implicitHeight: col.implicitHeight + 2 * Theme.s5

    ColumnLayout {
        id: col
        x: Theme.s6; y: Theme.s5
        width: sp.width - 2 * Theme.s6
        spacing: Theme.s5

        // the ladder: the same words at the sizes the desktop uses
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            Repeater {
                model: [ { name: qsTr("Title"), k: 1.8, w: Font.Light }, { name: qsTr("Heading"), k: 1.3, w: Font.DemiBold },
                         { name: qsTr("Body"), k: 1.0, w: Font.Normal }, { name: qsTr("Small"), k: 0.85, w: Font.Normal } ]
                RowLayout {
                    id: rung
                    required property var modelData
                    readonly property int px: Math.max(6, Math.round(sp.basePx * rung.modelData.k))
                    Layout.fillWidth: true
                    spacing: Theme.s5
                    ColumnLayout {
                        Layout.preferredWidth: sp.labelW; Layout.alignment: Qt.AlignVCenter; spacing: 0
                        MbT { px: 10.5; tone: 2; track: 0.14; caps: true; text: String(rung.modelData.name) }
                        MbT { px: 10.5; tone: 3; text: qsTr("%1 px").arg(rung.px) }
                    }
                    Text {
                        Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter
                        textFormat: Text.PlainText; renderType: Theme.textCrisp
                        text: sp.line; elide: Text.ElideRight; color: Theme.mbW
                        font.family: sp.family; font.pixelSize: rung.px; font.weight: rung.modelData.w
                    }
                }
            }
        }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.mbA(0.07) }

        // its weights
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s5
            MbT { Layout.preferredWidth: sp.labelW; Layout.alignment: Qt.AlignVCenter; px: 10.5; tone: 2; track: 0.14; caps: true; text: qsTr("Weights") }
            Row {
                spacing: Theme.s6 + Theme.s4
                Repeater {
                    model: [ { name: qsTr("Light"), w: Font.Light }, { name: qsTr("Regular"), w: Font.Normal }, { name: qsTr("Medium"), w: Font.Medium },
                             { name: qsTr("Semibold"), w: Font.DemiBold }, { name: qsTr("Bold"), w: Font.Bold } ]
                    Column {
                        id: wt
                        required property var modelData
                        spacing: 2
                        Text { textFormat: Text.PlainText; renderType: Theme.textCrisp; text: "Aa"; color: Theme.mbW
                               font.family: sp.family; font.pixelSize: Math.round(sp.basePx * 1.7); font.weight: wt.modelData.w }
                        MbT { px: 10.5; tone: 3; text: String(wt.modelData.name) }
                    }
                }
            }
            Item { Layout.fillWidth: true }
        }

        // the letters that get mistaken for one another, and the figures
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s5
            MbT { Layout.preferredWidth: sp.labelW; Layout.alignment: Qt.AlignVCenter; px: 10.5; tone: 2; track: 0.14; caps: true; text: qsTr("Look-alikes") }
            Text { Layout.fillWidth: true; textFormat: Text.PlainText; renderType: Theme.textCrisp; elide: Text.ElideRight; color: Theme.mbW
                   text: "Il1   O0o   rn m   5S   2Z   8B     0123456789     . , : ; ! ?   “ ” ‘ ’   & @ # %"
                   font.family: sp.family; font.pixelSize: Math.round(sp.basePx * 1.2) }
        }

        // the code face
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s5
            ColumnLayout {
                Layout.preferredWidth: sp.labelW; Layout.alignment: Qt.AlignTop; spacing: 0
                MbT { px: 10.5; tone: 2; track: 0.14; caps: true; text: qsTr("Code") }
                MbT { Layout.preferredWidth: sp.labelW; px: 10.5; tone: 3; text: sp.mono; elide: Text.ElideRight }
            }
            Column {
                Layout.fillWidth: true
                spacing: 2
                Repeater {
                    model: [ "$ nyxus-update --check", "for (i = 0; i < 10; ++i) { sum += a[i]; }", "0O  1lI  {} [] ()  => != <= >=  -> ::  // /* */" ]
                    Text { required property string modelData
                           width: parent.width; textFormat: Text.PlainText; renderType: Theme.textCrisp; elide: Text.ElideRight
                           text: modelData; color: Theme.mbT1; font.family: sp.mono; font.pixelSize: sp.basePx }
                }
            }
        }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.mbA(0.07) }

        // your own words
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s5
            MbT { Layout.preferredWidth: sp.labelW; Layout.alignment: Qt.AlignVCenter; px: 10.5; tone: 2; track: 0.14; caps: true; text: qsTr("Your words") }
            SetField {
                Layout.fillWidth: false; Layout.preferredWidth: Math.min(420, col.width - sp.labelW - Theme.s5)
                maximumLength: 120
                placeholder: qsTr("Type anything to see it in this face")
                onEdited: function (t) { sp.words = t; }
            }
            Item { Layout.fillWidth: true }
        }
    }
}
