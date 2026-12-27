import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// copy / move / undo / redo progress (one card: an Undo that copies back from another drive shows here too)
// T-0218: under the black glass a card in the Board's frame: what is being done in its line, which of how many at the far
// end, how far it is as the large reading, and the file, the meter and the speed beside it.
Item {
    id: fiRoot
    required property var win
    visible: win.xferShow
    Layout.fillWidth: true
    Layout.preferredHeight: Theme.mxBleed ? frame.inset + 64 : 64
    readonly property string what: win.xferPhase === "verify" ? qsTr("Checking the copy of") : win.xferVerb()
    // the card's name stands alone, without the file after it: "Checking", and in French "Copie", not "Copie de"
    readonly property string head: (win.xferPhase === "verify" ? qsTr("Checking") : win.xferVerb()).replace(/ de$/, "")
    readonly property string which: win.xferCount > 1 ? qsTr("%1 of %2").arg(Math.max(1, win.xferIndex)).arg(win.xferCount) : ""
    BoardFrame { id: frame; anchors.fill: parent; title: fiRoot.head; note: fiRoot.which; noteColor: FaceKit.instMuted; pool: false }
    SmoothRect { property color swaInk: Theme.swaFill(Theme.swaElevated, 0.92); SwaPool {}
        visible: !Theme.mxBleed
        anchors.fill: parent
        radius: Theme.r2
        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaElevated, 0.92)
        border.width: Theme.hair
        border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaSeamInk, 0.7)
    }
    RowLayout {
        anchors.fill: parent
        anchors.topMargin: Theme.mxBleed ? frame.inset : 0
        anchors.bottomMargin: Theme.mxBleed ? Theme.s2 : 0
        anchors.leftMargin: Theme.s5
        anchors.rightMargin: Theme.s4
        spacing: Theme.s5
        Text {
            id: far
            visible: Theme.mxBleed
            // held at its widest, so the bar beside it does not move as the figures change
            Layout.preferredWidth: Math.ceil(farM.advanceWidth)
            TextMetrics { id: farM; font: far.font; text: "100%" }
            textFormat: Text.PlainText
            text: Math.round(win.xferProgress * 100) + "%"
            color: Theme.swaText
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.typePx(28)
            font.weight: Theme.swaHeroW(Font.DemiBold)
            renderType: Theme.textCrisp
        }
        SetGlyph { visible: !Theme.mxBleed; mx: Theme.mx; name: win.xferOp === "move" ? "swap" : win.xferOp === "undo" ? "undo" : win.xferOp === "redo" ? "redo" : "copy"; size: 20; color: Theme.swaAccInk }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.s2
            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: Theme.mxBleed ? win.xferName || "…"
                          : fiRoot.what + " " + (win.xferName || "…") + (fiRoot.which.length ? "  ·  " + fiRoot.which : "")
                    color: Theme.swaTextValue
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    elide: Text.ElideMiddle
                    renderType: Theme.textCrisp
                }
                Text {
                    visible: !Theme.mxBleed
                    textFormat: Text.PlainText
                    text: Math.round(win.xferProgress * 100) + "%"
                    color: Theme.swaTextValue
                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                    font.pixelSize: Theme.tBody
                    renderType: Theme.textCrisp
                }
            }
            // 12-12 the kit's bar (the caller eases the value)
            MbBar { id: xferBar; visible: Theme.mxBleed; Layout.fillWidth: true; Layout.preferredHeight: 4
                    property real eased: Math.min(1, win.xferProgress)
                    Behavior on eased { enabled: Theme.durQuick > 0; NumberAnimation { duration: Theme.durQuick } }
                    trackH: 4; value: xferBar.eased; meter: true }
            Item {
                visible: !Theme.mxBleed
                Layout.fillWidth: true
                Layout.preferredHeight: 4
                Rectangle { anchors.fill: parent; radius: 2; color: Theme.soften(Theme.swaWashDim, 0.18) }
                Rectangle {
                    width: Math.max(4, Math.round(parent.width * Math.min(1, win.xferProgress)))
                    height: parent.height
                    radius: 2
                    color: win.xferPhase === "verify" ? Theme.swaOkMi : Theme.swaAccInk
                    Behavior on width { NumberAnimation { duration: Theme.durQuick } }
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
                color: Theme.swaTextLabel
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
