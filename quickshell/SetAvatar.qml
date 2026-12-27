// Nyxus Suxyn — the account picture (TRK-4300). The real ~/.face when there
// is one; otherwise the login name's initials on the look's own ice ramp.
// Never a stock silhouette pretending to be a photo.
import QtQuick
import QtQuick.Shapes

Item {
    id: av
    property int size: 44
    property string source: ""        // a file path, "" for initials
    property string initials: "?"
    implicitWidth: av.size
    implicitHeight: av.size

    Rectangle {
        id: disc
        anchors.fill: parent
        radius: width / 2
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.mxBleed ? Theme.mbK1 : Theme.rose ? Theme.litLook[0] : Theme.paintLayers.glacier[0] }
            GradientStop { position: 1; color: Theme.mxBleed ? Theme.mbK0 : Theme.rose ? Theme.litLook[3] : Theme.paintLayers.glacier[3] }
        }
        border.width: Theme.mxBleed ? 1.5 : 1
        border.color: Theme.mxBleed ? Theme.mbA(0.62) : Theme.soften(Theme.uiSeam, 0.8)
        visible: pic.status !== Image.Ready
        // ROSE (PORT.md 3.6): a dark disc, cobalt leaning in from the lower left, rose from the upper right, the rim full
        Loader { anchors.fill: parent; active: Theme.rose && !Theme.mxBleed; sourceComponent: Item {
            Rectangle { anchors.fill: parent; radius: width / 2; color: Theme.roseInk }
            Shape { anchors.fill: parent; preferredRendererType: Shape.CurveRenderer
                ShapePath { strokeColor: "transparent"
                    fillGradient: RadialGradient { centerX: av.size * 0.12; centerY: av.size * 0.88; focalX: centerX; focalY: centerY; centerRadius: av.size * 0.62
                        GradientStop { position: 0; color: Theme.soften(Theme.roseCobalt, 0.75) } GradientStop { position: 1; color: Theme.soften(Theme.roseCobalt, 0) } }
                    PathRectangle { width: av.size; height: av.size; radius: av.size / 2 } }
                ShapePath { strokeColor: "transparent"
                    fillGradient: RadialGradient { centerX: av.size * 0.88; centerY: av.size * 0.12; focalX: centerX; focalY: centerY; centerRadius: av.size * 0.66
                        GradientStop { position: 0; color: Theme.soften(Theme.rosePink, 0.80) } GradientStop { position: 1; color: Theme.soften(Theme.rosePink, 0) } }
                    PathRectangle { width: av.size; height: av.size; radius: av.size / 2 } } }
            RimLight { mx: Theme.mx; anchors.fill: parent; radius: width / 2; body: false; spill: 0; still: true; rimRest: 1 } } }
        Text {
            renderType: Theme.textCrisp
            anchors.centerIn: parent
            text: av.initials
            font.family: Theme.fUi
            font.pixelSize: Math.round(av.size * 0.42)
            font.weight: Font.Bold
            // the approved account row draws the initial in the text ink on the look's disc (it was
            // the near-black void colour, which the verifier read as a dark letter on the disc)
            color: Theme.mxBleed ? Theme.mbW : Theme.textBase
        }
    }

    // Square-cropped inside a ring rather than masked to a circle: no
    // shader, no MultiEffect dependency for one small picture.
    Image {
        id: pic
        anchors.fill: parent
        anchors.margins: 2
        visible: status === Image.Ready
        // T-0242: the scheme is added exactly once, wherever the path came from. A caller
        // that already passes file:// (or any scheme) goes through untouched; the double
        // prefix made the picture vanish (Cannot open: file://file///…/.face).
        source: av.source === "" ? "" : av.source.indexOf("://") !== -1 ? av.source : "file://" + av.source
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(av.size * 2, av.size * 2)
        asynchronous: true
        cache: false
    }
    Rectangle {
        anchors.fill: parent
        visible: pic.visible
        radius: width / 2
        color: "transparent"
        border.width: Theme.rose ? 0 : 2
        border.color: Theme.soften(Theme.uiSeam, 0.8)
        RimLight { mx: Theme.mx; visible: Theme.rose; anchors.fill: parent; radius: width / 2; body: false; spill: 0; still: true; rimRest: 1 }
    }
}
