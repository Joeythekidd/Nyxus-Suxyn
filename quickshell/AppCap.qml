import QtQuick

// ── APP KIT ─────────────────────────────────────────────────────────────────
// AppCap — THE section label, and the only caps label an app window may draw.
//
// It is the shell's own section cap, not a new one: Settings.qml:832 and
// SetCard.qml both write `Theme.fNum` at `Theme.tLabel`, uppercase, with
// `Theme.trackLabel` tracking, in `Theme.swaTextSoft`. The apps had four
// different caps labels (FaceKit.fNum at instTLabel with a hand-written 1.6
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
}
