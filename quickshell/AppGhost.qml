import QtQuick

// AppGhost — the button an app toolbar uses. It is a SetButton with the apps'
// older "Ghost" API (`mark`, `on`, `tapped()`), and SetButton round 2 already
// made every variant one face, so the only thing left that made an app's
// buttons look unlike the shell's was the SIZE.
//
// `small: true` was hard-set here, which makes SetButton take its compact
// 24 px form outside Settings (SetButton.qml:179). 24 px pills in a row of
// seventeen is most of what reads as "a raft of outlined pills": they are
// shorter than every other control in the system, so they look like a
// different kit. The one button height in the shell is Theme.instBtnH (32),
// the height of a segment, a chip row and a field.
//
// So the default is now the 32 px button, and `compact: true` asks for the
// 24 px one where a layout really was built for it (the Calculator's keypad
// and memory rows, at a 400 px window). Nothing else about the button moved.
SetButton {
    id: g
    property string mark: ""
    property bool on: false
    property bool compact: false
    signal tapped()
    text: g.mark
    small: g.compact
    onClicked: g.tapped()
}
