pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// "Save picture": the sheet behind the edit panel's ⋯ button. Same card, veil and keys as AppSheet, with the
// choices a save needs: a name, a format, a quality, a size. Saving is ALWAYS a new picture next to the
// original, never over it. The one way to overwrite is "Replace original", a danger button that asks twice
// and sends the original to the Trash first (so Put Back restores it).
FocusScope {
    id: sh

    required property var ed
    property bool shown: false
    property string defaultName: ""
    property string originalExt: ""
    readonly property string typed: nameField.text

    signal saveCopy(string name)
    signal replaceOriginal()
    signal cancelled()
    signal closed()

    anchors.fill: parent
    visible: _p > 0.001
    enabled: sh.shown
    z: 1000
    property real _p: shown ? 1 : 0
    Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.BezierSpline; easing.bezierCurve: sh.shown ? Theme.curveRise : Theme.curveSink } }

    onShownChanged: {
        if (sh.shown) {
            nameField.text = sh.defaultName;
            Qt.callLater(function () { nameField.focusField(); nameField.inputItem.selectAll(); });
        } else {
            sh.closed();
        }
    }

    Keys.onEscapePressed: function (ev) { sh.cancelled(); ev.accepted = true; }
    Keys.onPressed: function (ev) { ev.accepted = true; }

    Rectangle {
        anchors.fill: parent
        radius: Theme.r1
        opacity: sh._p
        color: Theme.soften(Theme.swaVoid, 0.55)
    }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onClicked: sh.cancelled()
        onWheel: function (w) { w.accepted = true; }
    }
    Item {
        id: card
        anchors.centerIn: parent
        anchors.verticalCenterOffset: (1 - sh._p) * Theme.openRisePx
        opacity: sh._p
        width: Math.min(parent.width - 2 * Theme.s8, Theme.wDialog + 40)
        height: col.implicitHeight + 2 * Theme.s6
        StartSlab {
            anchors.fill: parent
            cornerRadius: Theme.r3
            floorOn: true
            floorAlpha: Theme.floorAlpha
            seam: true
        }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: Theme.s6
            spacing: Theme.s4

            Text {
                Layout.fillWidth: true
                text: qsTr("Save picture")
                color: Theme.swaTextValue
                font.family: Theme.fUi
                font.pixelSize: Theme.tHead
                font.weight: Font.DemiBold
                renderType: Theme.textCrisp
            }
            Text {
                Layout.fillWidth: true
                text: qsTr("It is saved as a new picture beside the original. The original is not changed.")
                color: Theme.swaTextSoft
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                wrapMode: Text.WordWrap
                renderType: Theme.textCrisp
            }

            AppCap { Layout.fillWidth: true; Layout.topMargin: Theme.s3; label: qsTr("Name") }
            SetField {
                id: nameField
                Layout.fillWidth: true
                placeholder: sh.defaultName
                onAccepted: sh.saveCopy(nameField.text)
            }

            AppCap { Layout.fillWidth: true; Layout.topMargin: Theme.s3; label: qsTr("Format") }
            AppSeg {
                options: [{ value: "same", label: qsTr("Same") }, { value: "jpg", label: "JPEG" },
                          { value: "png", label: "PNG" }, { value: "webp", label: "WebP" }]
                value: sh.ed.format
                onSelected: function (v) { sh.ed.format = v; }
            }
            RowLayout {
                visible: sh.ed.format === "jpg" || sh.ed.format === "webp"
                         || (sh.ed.format === "same" && (sh.originalExt === ".jpg" || sh.originalExt === ".jpeg"
                                                           || sh.originalExt === ".webp"))
                Layout.fillWidth: true
                spacing: Theme.s4
                Text {
                    Layout.preferredWidth: 84
                    text: qsTr("Quality")
                    color: Theme.swaTextSoft
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    renderType: Theme.textCrisp
                }
                SetSlider {
                    Layout.fillWidth: true
                    from: 40; to: 100; snap: 1
                    value: sh.ed.quality
                    onMoved: function (v) { sh.ed.quality = Math.round(v); }
                }
            }

            AppCap { Layout.fillWidth: true; Layout.topMargin: Theme.s3; label: qsTr("Size (long edge)") }
            AppSeg {
                options: [{ value: 0, label: qsTr("Original") }, { value: 2560, label: "2560" },
                          { value: 1600, label: "1600" }, { value: 1024, label: "1024" }, { value: 640, label: "640" }]
                value: sh.ed.resize
                onSelected: function (v) { sh.ed.resize = v; }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Theme.s4
                spacing: Theme.s4
                SetButton {
                    text: qsTr("Replace original")
                    danger: true
                    confirmText: qsTr("Click again to replace")
                    onClicked: sh.replaceOriginal()
                }
                Item { Layout.fillWidth: true }
                SetButton { text: qsTr("Cancel"); ghost: true; onClicked: sh.cancelled() }
                SetButton { text: qsTr("Save copy"); onClicked: sh.saveCopy(nameField.text) }
            }
        }
    }
}
