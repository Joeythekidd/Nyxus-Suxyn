// Nyxus Suxyn — SetIndexRow: one entry of the Settings section index (redesign build phase, 2026-11-28).
// Ported from the approved preview's StWindow index (.preview-home/shell/StWindow.qml): a 40 px row,
// a 22 px disc, the section name, its page count on the right. The current section is a filled pill
// with a 4 px accent tick on its left edge. The index is a list on the window floor, not a card.
import QtQuick

Item {
    id: nav
    property string disc: ""
    property string glyph: "gear"
    property string label: ""
    property string count: ""
    property bool current: false
    property bool focusRing: false
    signal tapped()

    width: parent ? parent.width : 224
    height: 40
    // HOVER AND PRESS: the one shared treatment, HoverWash (polish 2026-11-28). It replaces the faint
    // accent fill and the brighter label a hovered entry used to get. The CURRENT entry keeps its lit pill
    // and tick and takes no wash: it is where you already are.
    readonly property bool hot: hov.hovered && !nav.current

    SmoothRect {
        anchors.fill: parent; radius: Theme.r2
        color: nav.current ? Theme.soften(Theme.accent, 0.20) : "transparent"
        border.width: nav.current ? 1 : 0
        border.color: Theme.soften(Theme.lookSeam, 0.8)
    }
    Rectangle { visible: nav.current; x: 0; anchors.verticalCenter: parent.verticalCenter
        width: 4; height: 20; radius: 2; color: Theme.accent }
    HoverWash {
        anchors.fill: parent
        radius: Theme.r2
        hovered: nav.hot
        pressed: tap.pressed && !nav.current
    }
    SetDisc { x: Theme.s6; anchors.verticalCenter: parent.verticalCenter; disc: nav.disc; glyph: nav.glyph; size: 22 }
    Text { x: Theme.s6 + 22 + Theme.s4 + 2; anchors.verticalCenter: parent.verticalCenter
        width: parent.width - x - cnt.width - Theme.s6 - Theme.s4; elide: Text.ElideRight
        text: nav.label; color: nav.current ? Theme.text : Theme.textMuted
        font.family: Theme.fUi; font.pixelSize: Theme.tBody
        font.weight: nav.current ? Font.DemiBold : Font.Normal; renderType: Theme.textCrisp }
    Text { id: cnt
        anchors { right: parent.right; rightMargin: Theme.s6; verticalCenter: parent.verticalCenter }
        text: nav.count; color: Theme.textDim; font.family: Theme.fNum; font.pixelSize: Theme.tLabel
        renderType: Theme.textCrisp }
    SmoothRect {
        anchors.fill: parent; radius: Theme.r2; visible: nav.focusRing
        color: "transparent"; border.width: 2
        border.color: Theme.soften(Theme.tokenAccentInteractive, Theme.aFocus)
    }
    HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; onTapped: nav.tapped() }
}
