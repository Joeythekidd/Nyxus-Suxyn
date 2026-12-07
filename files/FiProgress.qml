import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// copy / move / undo / redo progress (one card: an Undo that copies back from another drive shows here too)
Item {
    id: fiRoot
    required property var win
    visible: win.xferShow
    Layout.fillWidth: true
    Layout.preferredHeight: 64
    SmoothRect {
        anchors.fill: parent
        radius: Theme.r2
        color: Theme.soften(Theme.elevated, 0.92)
        border.width: Theme.hair
        border.color: Theme.soften(Theme.seamInk, 0.7)
    }
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.s5
        anchors.rightMargin: Theme.s4
        spacing: Theme.s5
        SetGlyph { name: win.xferOp === "move" ? "swap" : win.xferOp === "undo" ? "undo" : win.xferOp === "redo" ? "redo" : "copy"; size: 20; color: Theme.accInk }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.s2
            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: (win.xferPhase === "verify" ? qsTr("Checking the copy of") : win.xferVerb())
                          + " " + (win.xferName || "…") + (win.xferCount > 1 ? "  ·  " + qsTr("%1 of %2").arg(Math.max(1, win.xferIndex)).arg(win.xferCount) : "")
                    color: Theme.textValue
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    elide: Text.ElideMiddle
                    renderType: Theme.textCrisp
                }
                Text {
                    textFormat: Text.PlainText
                    text: Math.round(win.xferProgress * 100) + "%"
                    color: Theme.textValue
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tBody
                    renderType: Theme.textCrisp
                }
            }
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 4
                Rectangle { anchors.fill: parent; radius: 2; color: Theme.soften(Theme.washDim, 0.18) }
                Rectangle {
                    width: Math.max(4, Math.round(parent.width * Math.min(1, win.xferProgress)))
                    height: parent.height
                    radius: 2
                    color: win.xferPhase === "verify" ? Theme.okMi : Theme.accInk
                    Behavior on width { NumberAnimation { duration: 140 } }
                }
            }
            Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: {
                    var s = win.fmtBytes(win.xferBytes) + " " + qsTr("of") + " " + win.fmtBytes(win.xferTotal);
                    if (win.xferPhase === "verify") s += "  ·  " + qsTr("verifying before the original is removed");
                    else if (win.xferSpeed > 0) {
                        s += "  ·  " + win.fmtBytes(win.xferSpeed) + "/s";
                        var left = (win.xferTotal - win.xferBytes) / win.xferSpeed;
                        if (left > 1) s += "  ·  " + qsTr("about %1 left").arg(win.fmtSecs(left));
                    }
                    if (win.xferQueue.length) s += "  ·  " + qsTr("%1 more queued").arg(win.xferQueue.length);
                    return s;
                }
                color: Theme.textLabel
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
        }
        SetButton {
            text: win.xferCancelling ? qsTr("Stopping…") : qsTr("Cancel")
            enabled: !win.xferCancelling
            onClicked: win.cancelTransfer()
        }
    }
}
