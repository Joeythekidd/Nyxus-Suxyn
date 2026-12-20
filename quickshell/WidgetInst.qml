import QtQuick
import QtQuick.Layouts

// WidgetInst — the instrument at CHIP size (2026-11-25). Goes INSIDE the
// existing layered widget chip (Widgets.qml / WidgetGlass supply the glass,
// the chamfer and the brackets); this draws no ground of its own. A mono caps
// head with a status pill, then the content slot. Optional slots mirror
// SetInstGeneric: readouts, a pip bar, a ring, a spark.
//   WidgetInst { head: qsTr("Vitals"); pill: qsTr("Live"); level: 0
//                ringFrac: 0.4; ringValue: "40"; ringUnit: "CPU"
//                readouts: [{label: "Temp", value: "44", unit: "°C"}] }
Item {
    id: wi
    property string head: ""
    property string pill: ""
    property int level: 0              // 0 ok · 1 warn · 2 hot · -1 quiet
    property var readouts: []
    property real pipFrac: -1
    property bool pipHot: false
    property real ringFrac: -1
    property bool ringHot: false
    property string ringValue: ""
    property string ringUnit: ""
    property real ringSize: 72
    property var spark: []
    property int pad: Theme.s6
    default property alias content: body.data

    implicitWidth: 250
    implicitHeight: Theme.up4(col.implicitHeight + 2 * pad)

    readonly property color levelColor: level === 2 ? FaceKit.instHot
                                       : level === 1 ? FaceKit.instWarn
                                       : level < 0 ? FaceKit.instDim : Theme.okMi

    // chip bracket: the same lit 2-device-pixel L as the instruments (cut 16),
    // fading over 40 px, on TL and BR
    Item {
        id: wbrk
        anchors.fill: parent
        readonly property real t: 2 * Theme.hair
        readonly property color hi: FaceKit.instAcc
        readonly property color lo: FaceKit.a(FaceKit.instAcc, 0)
        Rectangle { x: 0; y: 0; width: 40; height: wbrk.t
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: wbrk.hi } GradientStop { position: 1; color: wbrk.lo } } }
        Rectangle { x: 0; y: 0; width: wbrk.t; height: 40
            gradient: Gradient { orientation: Gradient.Vertical
                GradientStop { position: 0; color: wbrk.hi } GradientStop { position: 1; color: wbrk.lo } } }
        Rectangle { x: wbrk.width - 40; y: wbrk.height - wbrk.t; width: 40; height: wbrk.t
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: wbrk.lo } GradientStop { position: 1; color: wbrk.hi } } }
        Rectangle { x: wbrk.width - wbrk.t; y: wbrk.height - 40; width: wbrk.t; height: 40
            gradient: Gradient { orientation: Gradient.Vertical
                GradientStop { position: 0; color: wbrk.lo } GradientStop { position: 1; color: wbrk.hi } } }
    }

    ColumnLayout {
        id: col
        anchors.fill: parent
        anchors.margins: wi.pad
        spacing: Theme.s5

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: Theme.instHeadHW
            visible: wi.head !== "" || wi.pill !== ""
            Text {
                renderType: Theme.textCrisp
                text: wi.head.toUpperCase()
                font.family: FaceKit.fNum
                font.pixelSize: Theme.instTLabel
                font.weight: Font.DemiBold
                font.letterSpacing: 1.6
                color: FaceKit.instDim
                Layout.fillWidth: true
                elide: Text.ElideRight
            }
            SetPill { visible: wi.pill !== ""; text: wi.pill; level: wi.level }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: wi.ringFrac >= 0 || wi.readouts.length > 0
            spacing: Theme.s6
            SetRing {
                visible: wi.ringFrac >= 0
                Layout.preferredWidth: size
                Layout.preferredHeight: size
                size: wi.ringSize
                frac: wi.ringFrac; hot: wi.ringHot
                value: wi.ringValue; unit: wi.ringUnit
            }
            Flow {
                Layout.fillWidth: true
                spacing: 0
                Repeater {
                    model: wi.readouts
                    delegate: SetReadout {
                        required property var modelData
                        label: modelData.label
                        value: modelData.value
                        unit: modelData.unit === undefined ? "" : modelData.unit
                        level: modelData.level === undefined ? 0 : modelData.level
                    }
                }
            }
        }
        SetPips { Layout.fillWidth: true; visible: wi.pipFrac >= 0;  frac: wi.pipFrac; hot: wi.pipHot }
        SetSpark { Layout.fillWidth: true; Layout.preferredHeight: 32; visible: wi.spark.length >= 2; values: wi.spark }

        ColumnLayout {
            id: body
            Layout.fillWidth: true
            spacing: Theme.s3
        }
    }
}
