pragma ComponentBehavior: Bound
import ".."
import QtQuick

// FiHair (T-0218): the one hairline INSIDE a Files pane: under the list's head, between columns, beside the preview.
// Under the black glass it is the Board's wine line, as the frame round the list is. (The seam these places drew before is
// clear there, so the lines were in the code and not on the screen.) The other looks keep their seam.
Rectangle {
    id: hair
    property bool upright: false
    width: hair.upright ? Theme.hair : hair.parent ? hair.parent.width : 0
    height: hair.upright ? (hair.parent ? hair.parent.height : 0) : Theme.hair
    color: Theme.mxBleed ? Theme.soften(Theme.wineLine, Theme.boardLineA) : Theme.swaSeam(Theme.aRule)
    Accessible.ignored: true
}
