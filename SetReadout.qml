import QtQuick

// SetReadout — a small labelled number: tiny mono caps label over a display
// value (instrument language). Used in rows of readouts inside SetInstrument.
Item {
    id: ro
    property string label: ""
    property string value: "—"
    property string unit: ""
    property int level: 0
    implicitWidth: Math.max(lb.implicitWidth, val.implicitWidth)
    implicitHeight: lb.implicitHeight + val.implicitHeight + 5

    Text {
        id: lb
        text: ro.label.toUpperCase()
        font.family: FaceKit.fNum
        font.pixelSize: Theme.tMicro
        font.weight: Font.DemiBold
        font.letterSpacing: 1.6
        color: FaceKit.dim
    }
    Text {
        id: val
        y: lb.height + 5
        text: ro.value + (ro.unit !== "" ? " " + ro.unit : "")
        font.family: FaceKit.fTech
        font.pixelSize: Theme.tHead + 4
        font.weight: Font.Bold
        color: ro.level === 2 ? FaceKit.hot : ro.level === 1 ? FaceKit.warn : FaceKit.text
        elide: Text.ElideRight
        width: Math.min(implicitWidth, 220)
    }
}
