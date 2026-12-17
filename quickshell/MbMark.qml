// Nyxus Suxyn — THE MARK ON THE CHOSEN ITEM (one-surface-1212; the owner 12-12: "apply it straight to my system").
//
// On black glass the chosen row's black pool is hard to see, and the 5 px white point beside it has to be hunted
// for. The mark is a BAR OF WHITE LIGHT on the item's leading edge: solid at its foot and fading up, the way every
// light in this look rises. A tab or a segment lays it along its foot instead (`under`).
//
// ONE place: every list, rail, tab and segment that has a chosen state stands this item in its row and says
// `on: <chosen>`. Width, inset and fade are Theme tokens (mbMarkW, mbMarkInset, mbMarkFade).
// Undo: settings `chosen_mark` = "point" puts the old 5 px point back, at `pointX` where each row had it.
import QtQuick

Item {
    id: m
    property bool on: false
    property bool under: false                       // along the foot (a tab, a segment), not up the leading edge
    property real pointX: width - 12 - 5             // where this row's old point stood (used only when chosen_mark = "point")
    property real edgeGap: 0                         // the bar's distance from the leading edge (a row whose pool is inset)
    anchors.fill: parent
    readonly property bool bar: Theme.chosenBar

    Rectangle {
        id: lit
        visible: m.bar && opacity > 0
        opacity: m.on ? 1 : 0
        Behavior on opacity { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.durHover } }
        antialiasing: true
        radius: Theme.mbMarkW / 2
        x: m.under ? Theme.mbMarkInset + 1 : m.edgeGap
        y: m.under ? m.height - Theme.mbMarkW : Theme.mbMarkInset
        width: m.under ? Math.max(0, m.width - 2 * (Theme.mbMarkInset + 1)) : Theme.mbMarkW
        height: m.under ? Theme.mbMarkW : Math.max(0, m.height - 2 * Theme.mbMarkInset)
        gradient: Gradient {
            orientation: m.under ? Gradient.Horizontal : Gradient.Vertical
            // up the edge: faint at the top, solid from the middle down. Along the foot: solid, thinning at both ends.
            // light-meaning-1212: the chosen mark is the accent (Theme.lmLive; white when no accent is chosen)
            GradientStop { position: 0.0;  color: Theme.soften(Theme.lmLive, Theme.mbMarkFade) }
            GradientStop { position: 0.55; color: Theme.lmLive }
            GradientStop { position: 1.0;  color: m.under ? Theme.soften(Theme.lmLive, Theme.mbMarkFade) : Theme.lmLive }
        }
    }
    MbDot { visible: !m.bar && m.on; x: m.pointX; anchors.verticalCenter: parent.verticalCenter }
}
