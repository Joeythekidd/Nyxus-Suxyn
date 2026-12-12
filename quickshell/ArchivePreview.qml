pragma ComponentBehavior: Bound
// ArchivePreview — the Archive app's in-place look inside a member, without unpacking it
// anywhere you can see (File Roller / Ark's preview pane, macOS Quick Look in Keka).
//
// Text shows as selectable mono text (Ctrl+C copies a selection), a picture shows fitted, an
// archive inside the archive offers to open it here, a folder shows what is under it, anything
// else says it has no preview and offers to open it with its app. Under that, the member's facts:
// size, packed size, how much it saved, date, method, CRC and whether it is locked.
// `host` is the Archive window; this pane only reads it and calls its actions.
import Quickshell
import QtQuick
import QtQuick.Layouts

Item {
    id: pv
    property var host: null
    property var entry: null            // the row (wire format + name)
    property var peek: ({})             // the peek answer for `entry`
    property bool loading: false
    readonly property bool isDir: !!pv.entry && pv.entry.d === 1
    readonly property string kind: pv.isDir ? "folder" : (pv.peek && pv.peek.member === (pv.entry ? pv.entry.p : "") ? (pv.peek.kind || "") : "")
    readonly property bool locked: !!pv.entry && pv.entry.e === 1 && pv.host && pv.host.pw.length === 0

    // the window floor this pane sits on: one hairline frame, like the list beside it
    RoseFace {
        asWell: true; roseRadius: Theme.rPlate
        anchors.fill: parent
        radius: Theme.r2
        color: Theme.soften(Theme.swaVoid, 0.34)
        border.width: Theme.hair
        border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.s5
        spacing: Theme.s4
        visible: !!pv.entry

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s4
            Item {
                Layout.preferredWidth: 36; Layout.preferredHeight: 36
                SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamferSm; edge: FaceKit.instLine; fill: FaceKit.instWashHot }
                NyxIcon { anchors.centerIn: parent; name: pv.entry && pv.host ? pv.host.iconFor(pv.entry) : "note"; size: 18; color: FaceKit.instLit }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: pv.entry ? pv.host.leaf(pv.entry.p) : ""
                    color: FaceKit.text
                    font.family: Theme.fUi; font.pixelSize: Theme.instTBody; font.weight: Font.DemiBold
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 2
                    elide: Text.ElideMiddle
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: pv.entry && pv.host ? pv.host.typeOf(pv.entry) : ""
                    color: FaceKit.instDim
                    font.family: Theme.fUi; font.pixelSize: Theme.instTCap
                    elide: Text.ElideRight
                }
            }
            AppGhost { compact: true; icon: "x"; onTapped: pv.host.previewOn = false }
        }

        // ── the look inside ──
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 80
            clip: true
            RoseFace {
                asWell: true
                anchors.fill: parent
                radius: Theme.r1
                color: Theme.soften(Theme.swaVoid, 0.42)
                border.width: Theme.hair
                border.color: FaceKit.instLineSoft
            }
            // text
            Flickable {
                id: tf
                anchors.fill: parent
                anchors.margins: Theme.s3
                visible: pv.kind === "text" && !pv.loading
                clip: true
                contentWidth: width
                contentHeight: txt.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                TextEdit {
                    renderType: Theme.textCrisp
                    id: txt
                    width: tf.width - Theme.s4
                    readOnly: true
                    selectByMouse: true
                    textFormat: TextEdit.PlainText
                    wrapMode: TextEdit.WrapAnywhere
                    text: pv.kind === "text" ? String(pv.peek.text || "") + (pv.peek.truncated ? "\n…" : "") : ""
                    color: FaceKit.text
                    selectionColor: Theme.soften(Theme.swaAccFill, 0.45)
                    selectedTextColor: Theme.swaTextValue
                    font.family: FaceKit.fNum
                    font.pixelSize: Theme.instTCap
                }
            }
            ScrollRail { flick: tf; visible: tf.visible; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
            // picture
            Image {
                anchors.fill: parent
                anchors.margins: Theme.s3
                visible: pv.kind === "image" && !pv.loading
                source: pv.kind === "image" ? String(pv.peek.uri || "") : ""
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                smooth: true
                mipmap: true
                sourceSize.width: 640
                sourceSize.height: 640
            }
            // everything else says what it is and what can be done
            ColumnLayout {
                anchors.centerIn: parent
                width: parent.width - 2 * Theme.s5
                spacing: Theme.s3
                visible: pv.loading || pv.locked || (pv.kind !== "text" && pv.kind !== "image")
                NyxIcon {
                    Layout.alignment: Qt.AlignHCenter
                    name: pv.loading ? "refresh" : pv.locked ? "lock" : pv.kind === "archive" ? "box"
                          : pv.isDir ? "folder" : (pv.entry ? pv.host.iconFor(pv.entry) : "note")
                    size: 28
                    color: pv.locked ? pv.host.warm : FaceKit.instMuted
                    RotationAnimator on rotation { running: pv.loading; from: 0; to: 360; duration: 1200; loops: Animation.Infinite }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    color: FaceKit.instDim
                    font.family: Theme.fUi; font.pixelSize: Theme.instTCap
                    textFormat: Text.PlainText
                    text: pv.loading ? qsTr("Looking inside…")
                          : pv.locked ? qsTr("This file is locked. Type the archive's password to look inside it.")
                          : pv.isDir ? (pv.host ? pv.host.folderLine(pv.entry) : "")
                          : pv.kind === "archive" ? qsTr("An archive inside this archive (%1).").arg(pv.peek.label || "")
                          : pv.peek && pv.peek.error ? String(pv.peek.error)
                          : pv.entry && pv.host && pv.host.sizeOf(pv.entry) > pv.host.peekMax ? qsTr("Too big to show here. Open it with its app instead.")
                          : qsTr("No preview for this kind of file.")
                }
                SetButton {
                    Layout.alignment: Qt.AlignHCenter
                    visible: pv.locked
                    small: true; icon: "key"; text: qsTr("Unlock…")
                    onClicked: pv.host.askPassword(false, function () { pv.host.refreshPreview(); })
                }
                SetButton {
                    Layout.alignment: Qt.AlignHCenter
                    visible: pv.kind === "archive" && !pv.locked
                    small: true; primary: true; icon: "box"; text: qsTr("Open it here")
                    onClicked: pv.host.openInner(pv.entry)
                }
                SetButton {
                    Layout.alignment: Qt.AlignHCenter
                    visible: pv.isDir
                    small: true; icon: "folder"; text: qsTr("Go into folder")
                    onClicked: pv.host.activate(pv.entry)
                }
            }
        }

        // ── the facts ──
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: Theme.s4
            rowSpacing: Theme.s1
            Repeater {
                model: pv.entry && pv.host ? pv.host.factsOf(pv.entry) : []
                delegate: Item {
                    id: fact
                    required property var modelData
                    required property int index
                    Layout.columnSpan: 2
                    Layout.fillWidth: true
                    implicitHeight: 18
                    Text {
                        renderType: Theme.textCrisp
                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: fact.modelData.label
                        color: FaceKit.instDim
                        font.family: Theme.fUi; font.pixelSize: Theme.instTCap
                    }
                    Text {
                        renderType: Theme.textCrisp
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        width: parent.width * 0.62
                        horizontalAlignment: Text.AlignRight
                        text: fact.modelData.value
                        color: fact.modelData.warm ? pv.host.warm : FaceKit.text
                        font.family: FaceKit.fNum; font.pixelSize: Theme.instTCap
                        elide: Text.ElideMiddle
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            visible: !!pv.entry
            SetButton {
                Layout.fillWidth: true
                small: true; primary: true
                icon: pv.isDir ? "folder" : "eye"
                text: pv.isDir ? qsTr("Open") : qsTr("Open with app")
                enabled: pv.host && pv.host.idle
                onClicked: pv.host.activate(pv.entry, true)
            }
            SetButton {
                Layout.fillWidth: true
                small: true; icon: "dl"; text: qsTr("Extract")
                enabled: pv.host && pv.host.idle
                onClicked: { pv.host.pickOnly(pv.entry.p); pv.host.extractQuick(); }
            }
        }
    }

    // nothing chosen yet
    ColumnLayout {
        anchors.centerIn: parent
        width: parent.width - 2 * Theme.s6
        visible: !pv.entry
        spacing: Theme.s3
        NyxIcon { Layout.alignment: Qt.AlignHCenter; name: "eye"; size: 24; color: FaceKit.instMuted }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: qsTr("Choose a file to look inside it. Space turns this pane on and off.")
            color: FaceKit.instDim
            font.family: Theme.fUi; font.pixelSize: Theme.instTCap
        }
    }
}
