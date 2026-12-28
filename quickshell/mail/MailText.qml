// Mail's plain text line: the system font, never cut in half, one of the Theme's own sizes (T-0264).
import ".."
import QtQuick

Text {
    textFormat: Text.PlainText
    color: Theme.swaTextSoft
    font.family: Theme.fUi
    font.pixelSize: Theme.tLabel
    font.features: Theme.swaTnum
    elide: Text.ElideRight
    renderType: Theme.textCrisp
}
