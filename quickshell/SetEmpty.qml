// Nyxus Suxyn — SetEmpty: there is nothing here yet (redesign build phase, 2026-11-28).
//
// It was a dashed, square-cornered frame with an etched cut-corner plate. It is now a quiet card of
// the approved family: the same glass card as a row, a disc, a title, one line of what to do, and
// the action if the page gives one. An error wears the danger tint. Name, `icon`, `title`, `text`,
// `error` and the default action slot are unchanged.
import QtQuick
import QtQuick.Layouts

Item {
    id: em
    property string icon: "info"
    property string title: ""
    property string text: ""
    property bool error: false
    default property alias action: act.data

    implicitWidth: 320
    implicitHeight: Theme.up4(col.implicitHeight + 2 * Theme.s8)
    Layout.fillWidth: true

    // 12-11 BLACK FROM THE GLASS: an empty state = a tile pool, a centred chip glyph, one white line, one quiet line
    MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: "tile"; radius: Theme.r2 }
    StartSlab {
        visible: !Theme.mxBleed
        anchors.fill: parent
        cornerRadius: Theme.r2
        level: 1
        floorOn: true
        ground: Theme.elevated
    }
    SmoothRect {
        visible: em.error && !Theme.mxBleed
        anchors.fill: parent; radius: Theme.r2
        color: Theme.rose ? Theme.soften(Theme.roseInk, 0.72) : Theme.soften(Theme.dangerMi, Theme.gVeil)      // ROSE: the line says it, not a red sheet
        border.width: 1; border.color: Theme.soften(Theme.dangerMi, Theme.aRule)
    }

    ColumnLayout {
        id: col
        anchors.centerIn: parent
        width: parent.width - 2 * Theme.s6
        spacing: Theme.s4
        MbPool {
            visible: Theme.mxBleed
            Layout.alignment: Qt.AlignHCenter; Layout.bottomMargin: Theme.s3
            Layout.preferredWidth: 64; Layout.preferredHeight: 64
            kind: "deep"; plain: true; radius: 18; wear: false; reading: false
            SetGlyph { mx: Theme.mx; plain: true; anchors.centerIn: parent; name: em.icon; size: 28; color: Theme.mbW }
        }
        SetDisc {
            visible: !Theme.mxBleed
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: 40; Layout.preferredHeight: 40
            glyph: em.icon; size: 40
        }
        Text {
            renderType: Theme.textCrisp
            Layout.alignment: Qt.AlignHCenter
            Layout.maximumWidth: col.width
            visible: em.title !== ""
            textFormat: Text.PlainText
            text: em.title
            elide: Text.ElideRight
            font.family: Theme.fUi
            font.pixelSize: Theme.mxBleed ? Theme.typePx(20) : Theme.tBody
            font.weight: Theme.mxBleed ? Font.Light : Font.Medium
            color: Theme.mxBleed ? Theme.mbW : Theme.textValue
        }
        Text {
            renderType: Theme.textCrisp
            Layout.alignment: Qt.AlignHCenter
            Layout.maximumWidth: Math.min(360, col.width)
            visible: em.text !== ""
            textFormat: Text.PlainText
            text: em.text
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption + 1
            color: Theme.mxBleed ? Theme.mbT2 : Theme.textSoft
        }
        Item {
            Layout.alignment: Qt.AlignHCenter
            visible: act.children.length > 0
            implicitWidth: act.childrenRect.width
            implicitHeight: act.childrenRect.height
            Row { id: act; spacing: Theme.s4 }
        }
    }
}
