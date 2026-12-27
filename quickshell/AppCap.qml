pragma ComponentBehavior: Bound
import QtQuick

// ── APP KIT ─────────────────────────────────────────────────────────────────
// AppCap — THE section label, and the only caps label an app window may draw.
//
// It is the shell's own section cap, not a new one: Settings.qml:832 and
// SetCard.qml both write `Theme.fUi` at `Theme.tLabel`, uppercase, with
// `Theme.trackLabel` tracking, in `Theme.swaTextSoft`. The apps had four
// different caps labels (the mono face at instTLabel with a hand-written 1.6
// tracking, Theme.fUi at tCaption with trackMicro, and two more), so a
// Settings page and an app window did not even agree on what a label IS.
//
// Theme tokens only. Both looks follow, because every token below follows.
Text {
    id: cap
    textFormat: Text.PlainText
    property string label: ""

    text: cap.label.toUpperCase()
    color: Theme.swaTextSoft
    font.family: Theme.swaNum; font.features: Theme.swaTnum
    font.pixelSize: Theme.tLabel
    font.letterSpacing: Theme.trackLabel
    font.weight: Font.DemiBold
    renderType: Theme.textCrisp
    elide: Text.ElideRight
    maximumLineCount: 1
    height: Theme.lhLabel
    verticalAlignment: Text.AlignVCenter

    // T-0215: the heading of a section that stands open on the glass carries the Control Board's wine line after its
    // words, out to the label's own right edge (BoardRule.qml). Asked for by the section, never by a column head or a
    // label in a row; the label must be given more width than its words (Layout.fillWidth) for there to be a line.
    property bool ruled: false
    property bool ruleFade: true
    Loader {
        active: cap.ruled && Theme.mxBleed && cap.width - cap.contentWidth >= Theme.s7
        x: Math.ceil(cap.contentWidth)
        width: Math.max(0, cap.width - x)
        height: cap.height
        sourceComponent: BoardRule { fade: cap.ruleFade }
    }
}
