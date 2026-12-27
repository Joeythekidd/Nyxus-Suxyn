// ArchivePeekStage — the Archive app's "look inside" stage, said once (T-0246).
// It is the stage ArchivePreview drew in place: text as selectable mono text, a picture fitted
// with a hairline edge, and for everything else an honest face — loading, locked (with Unlock),
// an archive inside the archive (with Open it here), a folder's line, a peek error's own words,
// too big, or plainly "no preview". The preview pane and the detail dock both stand this same
// stage, so a side read tells the truth in both places and a failed peek leaves no trap.
// A member's name, type, method and the peek's error are the archive author's / helper's strings:
// every one prints as plain text. `host` is the Archive window; this stage only reads it and
// calls its actions.
import QtQuick
import QtQuick.Layouts

Item {
    id: stage
    property var host: null
    property var entry: null            // the row (wire format + name)
    property var peek: ({})             // the peek answer for `entry`
    property bool loading: false
    property bool lit: false            // the pane this stage stands on is under the pointer
    readonly property bool isDir: !!stage.entry && stage.entry.d === 1
    readonly property string kind: stage.isDir ? "folder" : (stage.peek && stage.peek.member === (stage.entry ? stage.entry.p : "") ? (stage.peek.kind || "") : "")
    readonly property bool locked: !!stage.entry && stage.entry.e === 1 && stage.host && stage.host.pw.length === 0
    readonly property string ext: stage.entry && stage.host && !stage.isDir ? String(stage.host.extOf(stage.entry.p)).toUpperCase() : ""
    readonly property real fullSize: stage.entry && stage.host ? Number(stage.host.sizeOf(stage.entry)) : -1
    readonly property string badge: {
        if (!stage.entry || !stage.host) return "";
        var size = stage.host.sizeText(stage.fullSize >= 0 ? stage.fullSize : -1);
        return stage.ext.length ? stage.ext.substring(0, 8) + "  ·  " + size : size;
    }

    clip: true
    RoseFace {
        asWell: true
        anchors.fill: parent
        radius: Theme.r1
        color: Theme.soften(Theme.swaVoid, stage.lit ? 0.50 : 0.42)
        border.width: Theme.hair
        border.color: stage.lit ? Theme.soften(Theme.swaPlumLit, 0.34) : FaceKit.instLineSoft
    }
    // text
    Flickable {
        id: tf
        anchors.fill: parent
        anchors.margins: Theme.s3
        visible: stage.kind === "text" && !stage.loading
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
            text: stage.kind === "text" ? String(stage.peek.text || "") + (stage.peek.truncated ? "\n…" : "") : ""
            color: FaceKit.text
            selectionColor: Theme.soften(Theme.swaAccFill, 0.45)
            selectedTextColor: Theme.swaTextValue
            font.family: FaceKit.fNum
            font.pixelSize: Theme.instTCap
        }
    }
    ScrollRail { flick: tf; visible: tf.visible; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
    // picture (it comes up as it loads, on the theme's clock)
    Image {
        id: peekImage
        anchors.fill: parent
        anchors.margins: Theme.s3
        visible: stage.kind === "image" && !stage.loading
        source: stage.kind === "image" ? String(stage.peek.uri || "") : ""
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        smooth: true
        mipmap: true
        sourceSize.width: 640
        sourceSize.height: 640
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.OutCubic } }
    }
    // a picture that cannot be loaded says so instead of leaving the stage blank
    Text {
        renderType: Theme.textCrisp
        visible: stage.kind === "image" && !stage.loading && peekImage.status === Image.Error
        anchors.centerIn: parent
        width: parent.width - 2 * Theme.s5
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        text: qsTr("This picture could not be shown.")
        color: FaceKit.instDim
        font.family: Theme.fUi; font.pixelSize: Theme.instTCap
    }
    // a hairline marks where the picture ends (a dark picture on the dark stage still has an edge)
    Rectangle {
        id: pictureEdge
        visible: peekImage.visible && peekImage.status === Image.Ready && peekImage.paintedWidth > 0
        anchors.centerIn: peekImage
        width: Math.round(peekImage.paintedWidth) + 2
        height: Math.round(peekImage.paintedHeight) + 2
        color: Theme.mbA(0)
        border.width: Theme.hair
        border.color: Theme.mbA(stage.lit ? 0.22 : 0.12)
    }
    // the stage's micro-badge: the kind and the size of what is on it
    Item {
        id: stageBadge
        visible: stage.badge.length > 0 && !stage.loading
        anchors.right: parent.right; anchors.rightMargin: Theme.s3
        anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s3
        width: Math.min(badgeText.implicitWidth + 2 * Theme.s3, parent.width - 2 * Theme.s3)
        height: 20
        opacity: stage.lit ? 1 : 0.8
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Theme.soften(Theme.swaVoid, 0.72)
            border.width: Theme.hair
            border.color: Theme.soften(Theme.swaPlumLit, stage.lit ? 0.55 : 0.30)
        }
        Text {
            id: badgeText
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - 2 * Theme.s2)
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: stage.badge
            color: stage.lit ? Theme.swaTextValue : FaceKit.instMuted
            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tMicro; font.weight: Theme.wStrong
            font.letterSpacing: Theme.trackMicro
            elide: Text.ElideRight
        }
        Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
    }
    // everything else says what it is and what can be done
    ColumnLayout {
        anchors.centerIn: parent
        width: parent.width - 2 * Theme.s5
        spacing: Theme.s3
        visible: stage.loading || stage.locked || (stage.kind !== "text" && stage.kind !== "image")
        LookIcons.Art {                             // T-0171: what cannot be shown is at least drawn as what it is
            id: bodyArt
            visible: bodyArt.drawn
            Layout.alignment: Qt.AlignHCenter
            size: 32
            source: stage.loading || stage.locked || !stage.entry || stage.entry.l ? "" : LookIcons.fileArt(String(stage.entry.p || ""), !!stage.isDir)
        }
        NyxIcon {                                   // it turns while something is being read, and is gone with it
            visible: stage.loading
            Layout.alignment: Qt.AlignHCenter
            name: "refresh"
            size: 28
            color: FaceKit.instMuted
            RotationAnimator on rotation { running: stage.loading; from: 0; to: 360; duration: 1200; loops: Animation.Infinite }
        }
        NyxIcon {
            visible: !stage.loading && !bodyArt.drawn
            Layout.alignment: Qt.AlignHCenter
            name: stage.locked ? "lock" : stage.kind === "archive" ? "box"
                  : stage.isDir ? "folder" : (stage.entry ? stage.host.iconFor(stage.entry) : "note")
            size: 28
            color: stage.locked ? stage.host.warm : FaceKit.instMuted
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            color: FaceKit.instDim
            font.family: Theme.fUi; font.pixelSize: Theme.instTCap
            textFormat: Text.PlainText
            text: stage.loading ? qsTr("Looking inside…")
                  : stage.locked ? qsTr("This file is locked. Type the archive's password to look inside it.")
                  : stage.isDir ? (stage.host ? stage.host.folderLine(stage.entry) : "")
                  : stage.kind === "archive" ? qsTr("An archive inside this archive (%1).").arg(stage.peek.label || "")
                  : stage.peek && stage.peek.error ? String(stage.peek.error)
                  : stage.entry && stage.host && stage.host.sizeOf(stage.entry) > stage.host.peekMax ? qsTr("Too big to show here. Open it with its app instead.")
                  : qsTr("No preview for this kind of file.")
        }
        SetButton {
            Layout.alignment: Qt.AlignHCenter
            visible: stage.locked
            small: true; icon: "key"; text: qsTr("Unlock…")
            onClicked: stage.host.askPassword(false, function () { stage.host.refreshPreview(); })
        }
        SetButton {
            Layout.alignment: Qt.AlignHCenter
            visible: stage.kind === "archive" && !stage.locked
            small: true; primary: true; icon: "box"; text: qsTr("Open it here")
            onClicked: stage.host.openInner(stage.entry)
        }
        SetButton {
            Layout.alignment: Qt.AlignHCenter
            visible: stage.isDir
            small: true; icon: "folder"; text: qsTr("Go into folder")
            onClicked: stage.host.activate(stage.entry)
        }
    }
}
