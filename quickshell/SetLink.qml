// Nyxus Suxyn — an inline text link (TRK-4300): "Manage your account ›",
// "Rename". Accent-coloured, underlined on hover, keyboard reachable.
import QtQuick

Text {
    renderType: Theme.textCrisp
    textFormat: Text.PlainText
    id: link
    signal activated()
    // ROSE (PORT.md 3.6): muted at rest, white on hover with a 1 px blush underline 3 px down
    color: Theme.mxBleed ? (hov.hovered || link.activeFocus ? Theme.mbW : Theme.mbT1) : !Theme.rose ? Theme.tokenAccentInteractive : hov.hovered || link.activeFocus ? Theme.roseWhite : Theme.textSoft
    Rectangle { visible: Theme.rose && (hov.hovered || link.activeFocus); x: 0; width: Math.ceil(link.contentWidth); height: 1
        y: Math.round(link.baselineOffset) + 3; color: Theme.mxBleed ? Theme.mbW : Theme.roseBlush }
    font.family: Theme.fUi
    font.pixelSize: Theme.tLabel
    font.underline: !Theme.rose && (hov.hovered || link.activeFocus)
    activeFocusOnTab: true
    Accessible.role: Accessible.Link
    Accessible.name: link.text
    Accessible.onPressAction: link.activated()
    Keys.onEnterPressed: link.activated()
    Keys.onReturnPressed: link.activated()
    Keys.onSpacePressed: link.activated()
    HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: link.activated() }
}
