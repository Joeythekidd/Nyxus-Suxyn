import QtQuick
import QtQuick.Layouts

// SetEmpty — the empty / error state of the instrument family (v2,
// 2026-11-25): a 48 gem with an icon, a title, a line of text and an optional
// action. `error` swaps the dashed hairline for a danger-tinted box. The
// action slot takes any child (usually a SetButton).
//   icon  NyxIcon name   title   text   error  danger variant
Item {
    id: em
    property string icon: "info"
    property string title: ""
    property string text: ""
    property bool error: false
    default property alias action: act.data

    implicitWidth: 320
    implicitHeight: Theme.up4(col.implicitHeight + 2 * Theme.s8)

    PxSnap { id: snp }
    readonly property color tone: error ? Theme.danger : FaceKit.instLit

    // dashed hairline frame (device-pixel dashes) or danger box
    Canvas {
        id: frame
        anchors.fill: parent
        canvasSize: Qt.size(Math.max(1, width), Math.max(1, height))
        renderTarget: Canvas.Image
        antialiasing: false
        transform: Translate { x: snp.dx; y: snp.dy }
        readonly property string key: [width, height, em.error, Theme.dpr, FaceKit.instLine, em.tone].join("|")
        onKeyChanged: requestPaint()
        onPaint: {
            var c = getContext("2d"); c.reset(); c.scale(1 / Theme.dpr, 1 / Theme.dpr);
            var d = Theme.dpr, W = Math.round(width * d), H = Math.round(height * d), h = Math.max(1, Math.round(d));
            if (em.error) {
                c.fillStyle = FaceKit.a(em.tone, 0.46);
                c.fillRect(0, 0, W, h); c.fillRect(0, H - h, W, h); c.fillRect(0, 0, h, H); c.fillRect(W - h, 0, h, H);
                return;
            }
            c.fillStyle = FaceKit.instLine;
            var on = Math.round(4 * d), off = Math.round(4 * d);
            for (var x = 0; x < W; x += on + off) { var w = Math.min(on, W - x); c.fillRect(x, 0, w, h); c.fillRect(x, H - h, w, h); }
            for (var y = 0; y < H; y += on + off) { var l = Math.min(on, H - y); c.fillRect(0, y, h, l); c.fillRect(W - h, y, h, l); }
        }
    }
    Rectangle {
        visible: em.error
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: FaceKit.a(em.tone, 0.07) }
            GradientStop { position: 1; color: "transparent" }
        }
    }

    ColumnLayout {
        id: col
        anchors.centerIn: parent
        width: parent.width - 2 * Theme.s6
        spacing: Theme.s4
        Item {
            Layout.alignment: Qt.AlignHCenter
            implicitWidth: Theme.s12; implicitHeight: Theme.s12
            width: Theme.s12; height: Theme.s12
            SetEtch {
                anchors.fill: parent
                cut: 8
                gradient: true
                fillTop: FaceKit.a(em.tone, 0.18)
                fill: FaceKit.a(em.tone, 0.04)
                edge: FaceKit.a(em.tone, em.error ? 0.60 : 0.46)
            }
            NyxIcon { anchors.centerIn: parent; name: em.icon; size: 24; color: em.tone }
        }
        Text {
            renderType: Theme.textCrisp
            Layout.alignment: Qt.AlignHCenter
            visible: em.title !== ""
            text: em.title
            font.family: Theme.fUi
            font.pixelSize: Theme.instTBody
            font.weight: Font.DemiBold
            color: FaceKit.text
        }
        Text {
            renderType: Theme.textCrisp
            Layout.alignment: Qt.AlignHCenter
            Layout.maximumWidth: 320
            visible: em.text !== ""
            text: em.text
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            font.family: Theme.fUi
            font.pixelSize: Theme.instTCap
            color: FaceKit.instDim
        }
        Item {
            id: actBox
            Layout.alignment: Qt.AlignHCenter
            visible: act.children.length > 0
            implicitWidth: act.childrenRect.width
            implicitHeight: act.childrenRect.height
            Row { id: act }
        }
    }
}
