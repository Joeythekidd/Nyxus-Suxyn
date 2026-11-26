import QtQuick
import QtQuick.Layouts

// AppPlate — the slab of the app family (v2, 2026-11-25): an etched plate
// (cut TL/BR 8, lit hairline edge, dark well) that holds a column of AppRow /
// any children. Height follows the content. Rows draw their own separators.
//   AppPlate { AppRow { icon: "folder"; title: "Projects"; sub: "2,113 files" } }
Item {
    id: pl
    property int pad: 0
    property alias spacing: col.spacing
    default property alias rows: col.data
    Layout.fillWidth: true
    implicitWidth: 320
    implicitHeight: col.implicitHeight + 2 * pad

    SetEtch {
        anchors.fill: parent
        cut: Theme.instChamfer
        fill: FaceKit.a(Theme.void_, 0.34)
    }
    ColumnLayout {
        id: col
        x: pl.pad; y: pl.pad
        width: parent.width - 2 * pl.pad
        spacing: 0
    }
}
