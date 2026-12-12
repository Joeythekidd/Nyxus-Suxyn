import QtQuick

// SetReadout — a small labelled number (v2, 2026-11-25): label 10/16 caps over
// a value 24 high. Numbers are tabular (SetNum, fTech 700 20); words ("Off",
// "Glacier", "midnight") use fUi 600 16 instead. Min height 48 (16 + 8 + 24).
Item {
    id: ro
    property string label: ""
    property string value: "—"
    property string unit: ""
    property int level: 0
    readonly property bool numeric: /^[−+\-]?[0-9][0-9.,:×\/ ]*$/.test(ro.value)
    readonly property color _c: ro.level === 2 ? FaceKit.instHot : ro.level === 1 ? FaceKit.instWarn : FaceKit.text
    implicitWidth: Math.max(lb.implicitWidth, valRow.implicitWidth)
    implicitHeight: 48

    Text {
        renderType: Theme.textCrisp
        id: lb
        textFormat: Text.PlainText
        text: ro.label.toUpperCase()
        height: 16
        verticalAlignment: Text.AlignVCenter
        font.family: FaceKit.fNum
        font.pixelSize: Theme.instTLabel
        font.weight: Font.DemiBold
        font.letterSpacing: 1.6
        color: FaceKit.instDim
    }
    Row {
        id: valRow
        y: 24
        height: 24
        spacing: Theme.s2
        SetNum {
            visible: ro.numeric
            text: ro.value
            size: Theme.instTRead
            lineHeight: 24
            weight: Font.Bold
            color: ro._c
        }
        Text {
            renderType: Theme.textCrisp
            visible: !ro.numeric
            height: 24
            verticalAlignment: Text.AlignVCenter
            text: ro.value
            font.family: Theme.fUi
            font.pixelSize: Theme.instTTitle
            font.weight: Font.DemiBold
            color: ro._c
            elide: Text.ElideRight
            width: Math.min(implicitWidth, 220)
        }
        Text {
            renderType: Theme.textCrisp
            visible: ro.unit !== ""
            height: 24
            verticalAlignment: Text.AlignBottom
            bottomPadding: 3
            text: ro.unit
            font.family: FaceKit.fNum
            font.pixelSize: Theme.instTCap
            color: FaceKit.instDim
        }
    }
}
