import QtQuick

// AppGhost — the small quiet button every app toolbar uses (v2, 2026-11-25).
// A SetButton (24 tall, cut 4) with the old per-app "Ghost" API:
//   AppGhost { mark: qsTr("Open"); icon: "folder"; on: view === "x"; onTapped: ... }
// `on` lights it (filled); `danger` is SetButton's two-click arming.
SetButton {
    id: g
    property string mark: ""
    property bool on: false
    signal tapped()
    text: g.mark
    small: true
    ghost: !g.on
    onClicked: g.tapped()
}
