// Nyxus Suxyn — SetBanner: something went wrong on this page (redesign build phase, 2026-11-28).
//
// It was a cut-corner etched strip with a washed gradient. It is now a row card of the approved
// family: the same glass card as every row, a warning disc, the message, and its action (if any)
// on the right. Name, `kind`, `icon`, `text` and the default action slot are unchanged.
import QtQuick
import QtQuick.Layouts

Item {
    id: bn
    property string kind: "warn"          // "warn" | "error"
    property string icon: "warn"
    property string text: ""
    default property alias action: act.data
    readonly property color tone: kind === "error" ? Theme.dangerMi : Theme.swWarn

    implicitWidth: 360
    implicitHeight: Theme.up4(Math.max(Theme.gramRowRoomy, msg.implicitHeight + 2 * Theme.s5, act.height + 2 * Theme.s4))
    Layout.fillWidth: true

    MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: "tile"; radius: Theme.r2 }
    Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent
        sourceComponent: StartSlab {
            cornerRadius: Theme.r2
            level: 1
            floorOn: true
            ground: Theme.elevated
        } }
    Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent
        sourceComponent: SmoothRect {
            radius: Theme.r2
            color: Theme.soften(bn.tone, Theme.gVeil)
            border.width: 1; border.color: Theme.soften(bn.tone, Theme.aRule)
        } }
    SetDisc {
        id: disc
        x: Theme.s6; anchors.verticalCenter: parent.verticalCenter
        glyph: bn.icon; size: 32
    }
    Text {
        id: msg
        x: disc.x + disc.width + Theme.s5
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - x - Theme.s6 - (act.width > 0 ? act.width + Theme.s5 : 0)
        textFormat: Text.PlainText
        text: bn.text
        wrapMode: Text.WordWrap
        color: Theme.mxBleed ? Theme.mbT1 : Theme.textValue
        font.family: Theme.fUi; font.pixelSize: Theme.tBody
        renderType: Theme.textCrisp
    }
    Row {
        id: act
        spacing: Theme.s4
        anchors { right: parent.right; rightMargin: Theme.s6; verticalCenter: parent.verticalCenter }
    }
}
