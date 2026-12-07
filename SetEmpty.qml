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

    StartSlab {
        anchors.fill: parent
        cornerRadius: Theme.r2
        level: 1
        floorOn: true
        ground: Theme.elevated
    }
    SmoothRect {
        visible: em.error
        anchors.fill: parent; radius: Theme.r2
        color: Theme.rose ? Theme.soften(Theme.roseInk, 0.72) : Theme.soften(Theme.dangerMi, Theme.gVeil)      // ROSE: the line says it, not a red sheet
        border.width: 1; border.color: Theme.soften(Theme.dangerMi, Theme.aRule)
    }

    ColumnLayout {
        id: col
        anchors.centerIn: parent
        width: parent.width - 2 * Theme.s6
        spacing: Theme.s4
        SetDisc {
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
            font.pixelSize: Theme.tBody
            font.weight: Font.Medium
            color: Theme.textValue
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
            color: Theme.textSoft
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
