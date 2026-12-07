pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// SetInstrument — the ONE live instrument every Settings page opens with
// (redesign 2026-11-22). A layered slab (the system's translucent material, on
// SetSlab), the widget-theme corner brackets, a mono caps header with a status
// pill, and a content slot. Children land in the content column.
Item {
    id: inst
    property string label: ""
    property string status: ""
    property int level: 0              // 0 ok (green) · 1 warn · 2 hot · -1 quiet (dim)
    property string live: ""           // small right-hand caption (no pill)
    property string headline: ""       // 2026-11-25: optional big line under the header
    property string subtitle: ""       // optional one-line caption under the headline
    property int pad: Theme.s8         // side/bottom padding 24 (top is 16); AppInst uses a tighter one
    property int padTop: Theme.s6
    default property alias content: body.data
    // painted over the plate and its sheen, under the content and the brackets (e.g. Weather's live sky)
    property alias backdrop: bd.data

    Layout.fillWidth: true
    implicitWidth: 480
    implicitHeight: Theme.up4(col.implicitHeight + inst.padTop + inst.pad)

    readonly property color levelColor: inst.level === 2 ? FaceKit.instHot
                                       : inst.level === 1 ? FaceKit.instWarn
                                       : inst.level < 0 ? FaceKit.instDim : Theme.okMi

    SeptSlab { anchors.fill: parent; cornerRadius: Theme.r2; level: 2; lifted: true }

    // accent wash in the top-left, like the mockup's .inst (sheen over 64 px)
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: Theme.r2
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: FaceKit.instSheen }
            GradientStop { position: 0.7; color: "transparent" }
        }
    }

    Item {
        id: bd
        anchors.fill: parent
        anchors.margins: Theme.hair
        clip: true
    }

    // v2 corner brackets: a lit 2-DEVICE-pixel L on the two cut corners (TL +
    // BR), following the cut and fading out over 40 px. Quiet instruments
    // draw them at 40 %.
    Item {
        id: brk
        anchors.fill: parent
        opacity: inst.level < 0 ? 0.4 : 1
        readonly property real t: 2 * Theme.hair
        readonly property real c: Math.max(0, Prefs.panelChamfer)
        readonly property color hi: FaceKit.instAcc
        readonly property color lo: FaceKit.a(FaceKit.instAcc, 0)
        // top-left: leg along the top, cut, leg down the left
        Rectangle { x: brk.c; y: 0; width: 40; height: brk.t
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: brk.hi } GradientStop { position: 1; color: brk.lo } } }
        Rectangle { x: 0; y: brk.c; width: brk.t; height: 40
            gradient: Gradient { orientation: Gradient.Vertical
                GradientStop { position: 0; color: brk.hi } GradientStop { position: 1; color: brk.lo } } }
        // bottom-right
        Rectangle { x: parent.width - brk.c - 40; y: parent.height - brk.t; width: 40; height: brk.t
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: brk.lo } GradientStop { position: 1; color: brk.hi } } }
        Rectangle { x: parent.width - brk.t; y: parent.height - brk.c - 40; width: brk.t; height: 40
            gradient: Gradient { orientation: Gradient.Vertical
                GradientStop { position: 0; color: brk.lo } GradientStop { position: 1; color: brk.hi } } }
        // the two cuts (45 degrees)
        Canvas {
            visible: brk.c > 0
            x: 0; y: 0; width: brk.c + 2; height: brk.c + 2
            onPaint: { var c = getContext("2d"); c.reset(); c.strokeStyle = brk.hi; c.lineWidth = brk.t * Theme.dpr;
                       c.beginPath(); c.moveTo(width, 0); c.lineTo(0, height); c.stroke(); }
        }
        Canvas {
            visible: brk.c > 0
            x: parent.width - brk.c - 2; y: parent.height - brk.c - 2; width: brk.c + 2; height: brk.c + 2
            onPaint: { var c = getContext("2d"); c.reset(); c.strokeStyle = brk.hi; c.lineWidth = brk.t * Theme.dpr;
                       c.beginPath(); c.moveTo(width, 0); c.lineTo(0, height); c.stroke(); }
        }
    }

    ColumnLayout {
        id: col
        anchors.fill: parent
        anchors.leftMargin: inst.pad
        anchors.rightMargin: inst.pad
        anchors.topMargin: inst.padTop
        anchors.bottomMargin: inst.pad
        spacing: Theme.s8

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: Theme.instHeadH
            visible: inst.label !== ""
            spacing: Theme.s4
            Text {
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: inst.label.toUpperCase()
                font.family: FaceKit.fNum
                font.pixelSize: Theme.instTLabel
                font.weight: Font.DemiBold
                font.letterSpacing: 1.6
                color: FaceKit.instDim
            }
            Item { Layout.fillWidth: true }
            Text {
                renderType: Theme.textCrisp
                visible: inst.live !== ""
                text: inst.live
                font.family: FaceKit.fNum
                font.pixelSize: Theme.instTCap
                color: FaceKit.instFaint
                elide: Text.ElideRight
                Layout.maximumWidth: 260
            }
            SetPill { visible: inst.status !== ""; text: inst.status; level: inst.level }
        }

        ColumnLayout {
            visible: inst.headline !== "" || inst.subtitle !== ""
            Layout.fillWidth: true
            spacing: Theme.s2
            Text {
                renderType: Theme.textCrisp
                visible: inst.headline !== ""
                text: FaceKit.zero(inst.headline)
                font.family: FaceKit.fTech
                font.pixelSize: Theme.instTNum
                font.weight: Font.DemiBold
                color: FaceKit.text
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
            Text {
                renderType: Theme.textCrisp
                visible: inst.subtitle !== ""
                textFormat: Text.PlainText
                text: inst.subtitle
                font.family: FaceKit.fNum
                color: FaceKit.instMuted
                font.pixelSize: Theme.instTCap
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
        }

        ColumnLayout {
            id: body
            Layout.fillWidth: true
            spacing: Theme.s5
        }
    }
}
