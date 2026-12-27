// Nyxus Suxyn — the Sigil. The mark, and the Start button.
//
// The mark is `sigil-mark.png`: a crescent moon and stars in a ring with a meander border. The file is 112×112, 4× the
// 28 px slot for HiDPI; a 28 px file here upscales visibly soft. It is finished, coloured art: this file paints it in
// its own colours and never recolours it into the glyph family. (T-0207: this header used to describe another mark.)
//
// The component's contract is unchanged: a 28×28 Item exposing `lit` and
// `engaged`, clicked as Start (`Bus.toggleLauncher` in Bar.qml), with the
// wordmark hanging off the fixed 28 px box (`autoPaddingEnabled` stays false
// so the layout never grows). Callers are untouched.
//
// `lit` / `engaged` stay: Bar drives hover and "Start is open". The neon
// halo the owner signed off (16:10) is preserved — a teal bloom + a hotter
// corona read the mark's silhouette and glow BEHIND it, brightening on `lit`
// and going full on `engaged`. Idle chrome does not spin; engaged is the
// same 1.06 confirmation hold the blades used to keep.
import QtQuick
import QtQuick.Effects

Item {
    id: sigil
    clip: false

    property bool lit: false
    property bool engaged: false

    implicitWidth: 28
    implicitHeight: 28

    // Neon, not ice. The halo colour, kept from the approved disc glow.
    readonly property color neon: Theme.tealGlow
    readonly property color neonHot: Theme.mix(Theme.tokenAccentPeak,
                                               Theme.tealGlow, 0.70)

    // Outer bloom. Host is 34 px tall with clip off, so a 22 px pad can
    // spill past the box — that spill IS the neon, not a clip accident. It
    // reads the mark's silhouette, so the halo hugs the ring, not a box.
    MultiEffect {
        id: bloom
        z: -2
        anchors.centerIn: parent
        width: parent.width + 22
        height: parent.height + 22
        source: mark
        autoPaddingEnabled: false
        paddingRect: Qt.rect(11, 11, 11, 11)
        blurEnabled: true
        blurMax: 24
        blur: 0.85
        brightness: sigil.lit ? 0.72 : 0.48
        saturation: 0.55
        colorization: 1.0
        colorizationColor: sigil.neon
        opacity: sigil.engaged ? 1.0 : (sigil.lit ? 1.0 : 0.88)
        Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }
        Behavior on brightness { NumberAnimation { duration: Theme.durQuick } }
    }

    // Inner corona — a tighter, hotter ring so the edge of the mark itself
    // looks lit, not only a fog around it.
    MultiEffect {
        id: corona
        z: -1
        anchors.centerIn: parent
        width: parent.width + 8
        height: parent.height + 8
        source: mark
        autoPaddingEnabled: false
        paddingRect: Qt.rect(4, 4, 4, 4)
        blurEnabled: true
        blurMax: 12
        blur: 0.40
        brightness: sigil.lit ? 0.90 : 0.62
        saturation: 0.35
        colorization: 0.85
        colorizationColor: sigil.neonHot
        opacity: 1.0
        Behavior on brightness { NumberAnimation { duration: Theme.durQuick } }
    }

    // The glow source: the owner's mark, held hidden and untinted so the
    // bloom/corona above keep the silhouette they colourise. NOT drawn.
    Image {
        id: mark
        visible: false
        anchors.fill: parent
        source: Qt.resolvedUrl("sigil-mark.png")
        sourceSize.width: 112
        sourceSize.height: 112
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
        asynchronous: false
    }

    // The mark itself, painted in its own colours on top of the halo. This
    // is the finished brand art, so it is
    // shown as drawn, never recoloured. `engaged` is the 1.06 confirmation
    // scale; crisp at 28 px via smooth + mipmap.
    Loader { active: Theme.lookMagma; visible: active; z: 1; anchors.fill: parent
        sourceComponent: CrystalGem {
            clip: false
            markUrl: Qt.resolvedUrl("sigil-mark.png")
            hot: sigil.lit
            on: sigil.engaged
        } }

    Image {
        id: face
        visible: !Theme.lookMagma
        z: 1
        anchors.fill: parent
        source: Qt.resolvedUrl("sigil-mark.png")
        sourceSize.width: 112
        sourceSize.height: 112
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
        asynchronous: false
        scale: sigil.engaged ? 1.06 : 1.0
        Behavior on scale {
            NumberAnimation {
                // 640 ms (durSettle) on a 6% confirmation scale read as
                // lag, not ceremony. durBase is the rest of the chrome.
                duration: Theme.durBase
                easing.type: Easing.Bezier
                easing.bezierCurve: Theme.curveRise
            }
        }
    }
}
