// Nyxus Suxyn — an inline text link (TRK-4300): "Manage your account ›",
// "Rename". Accent-coloured, underlined on hover, keyboard reachable.
import QtQuick

Text {
    renderType: Theme.textCrisp
    textFormat: Text.PlainText
    id: link
    signal activated()
    color: Theme.tokenAccentInteractive
    font.family: Theme.fUi
    font.pixelSize: Theme.tLabel
    font.underline: hov.hovered || link.activeFocus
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
