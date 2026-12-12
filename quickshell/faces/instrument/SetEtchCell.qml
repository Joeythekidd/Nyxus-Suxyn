import QtQuick
import "../.."

// SetEtchCell — the lit "today" cell of the calendar: an accent-filled plate
// with two 45-degree cuts (TL / BR, cut 4), a lit top edge and a short glow.
SetEtch { mx: Theme.mx
    cut: 4
    fill: FaceKit.instAcc
    edge: FaceKit.instLit
    hi: Qt.rgba(1, 1, 1, 0.45)
    lip: "transparent"
}
