// Nyxus Suxyn — SetFailStrip: a read failed, but the page still has things to show (T-0229 r4).
//
// The big centred failure card is for an empty stage. When albums, folders, people or map points
// are already on screen, the failure stands in this slim row instead: it takes its own room in the
// layout, pushes the content down, and covers nothing. It stands on the panel's own glass with the
// danger tint: one line, one Try again. The caller owns the words and the retry.
import QtQuick
import QtQuick.Layouts

Item {
    id: strip
    signal retry()
    property string line: ""
    property int lines: 1                // T-0276: how many lines the words may take where they do not fit on one
    property bool busy: false            // the next try is under way: the row stays until it has a good answer

    implicitHeight: Theme.up4(row.implicitHeight + 2 * Theme.s4)

    MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: "tile"; radius: Theme.r2 }
    Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent
        sourceComponent: SmoothRect {
            radius: Theme.r2
            color: Theme.rose ? Theme.soften(Theme.roseInk, 0.72) : Theme.soften(Theme.dangerMi, Theme.gVeil)
            border.width: 1; border.color: Theme.soften(Theme.dangerMi, Theme.aRule)
        } }

    RowLayout {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left; anchors.right: parent.right
        anchors.leftMargin: Theme.s5; anchors.rightMargin: Theme.s4
        spacing: Theme.s4
        MbPool {
            visible: Theme.mxBleed
            Layout.preferredWidth: 30; Layout.preferredHeight: 30
            kind: "deep"; plain: true; radius: 10; wear: false; reading: false
            SetGlyph { mx: Theme.mx; plain: true; anchors.centerIn: parent; name: "warn"; size: 16; color: Theme.mbW }
        }
        Loader { active: !Theme.mxBleed; visible: active; Layout.preferredWidth: 26; Layout.preferredHeight: 26
            sourceComponent: SetDisc { glyph: "warn"; size: 26 } }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            visible: strip.line !== ""
            textFormat: Text.PlainText
            text: strip.line
            wrapMode: strip.lines > 1 ? Text.WordWrap : Text.NoWrap
            maximumLineCount: strip.lines
            elide: Text.ElideRight
            font.family: Theme.fUi
            font.pixelSize: Theme.mxBleed ? Theme.typePx(14) : Theme.tBody
            font.weight: Font.Medium
            color: Theme.mxBleed ? Theme.mbW : Theme.textValue
        }
        SetButton { text: strip.busy ? qsTr("Trying…") : qsTr("Try again"); icon: "redo"; onClicked: if (!strip.busy) strip.retry() }
    }
}
