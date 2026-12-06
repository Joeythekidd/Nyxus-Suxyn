// IconChip.qml: THE icon look (owner decision #95, 12-06): the Start menu's flat app-icon chip.
// A CutRectFine gradient plate, a fine top highlight, a contact shadow, then a house glyph, a
// third-party logo or the initial. One component for every app/action icon that sits on a plate;
// GLASS (StartSlab) stays for surfaces only. Extracted unchanged from StartCard.AppIcon (9303e1f).
//
//   IconChip { size: Theme.s10; source: "file:///.../logo.svg"; name: "Firefox" }   // a logo (own plate drawn)
//   IconChip { size: Theme.s10; glyph: "folder" }                                    // a house glyph (SetIcons name)
//   IconChip { size: Theme.s10; source: nyxusIcon; ownPlate: true }                  // art that carries its plate
//   IconChip { size: 40; width: 100; inset: 0; label: "NYXUS" }                      // a wide chip (bar Start button)
//   (nothing set but `name`: the initial on the plate)
//
// No per-frame work: static nodes only (one shadow shader, one Shape plate, one rule).
// `hot` lights the plate's edge in `tone`; `pressed` dims the plate a step. Both are bindings, no animation clock.
import QtQuick
import QtQuick.Effects
import Quickshell
import "SetIcons.js" as SetIcons

Item {
    id: chip
    property int size: Theme.s10          // the height (and the width unless set)
    property int inset: Theme.s2          // box minus plate on each axis (Start: 40 box, 36 plate); the bar uses 0
    property string glyph: ""             // a SetIcons house glyph name (drawn as the bar's etched line glyph)
    property string source: ""            // a logo / icon file URL
    property bool ownPlate: false         // `source` is art that already carries its plate (the NYXUS app icons)
    property string name: ""              // the initial, when there is no glyph / source
    property string label: ""             // a wordmark centred on the plate (the bar's NYXUS button)
    property font labelFont
    property color labelColor: Theme.text
    property color tone: Qt.color(Theme.lookLayer[0])   // the top rule's accent
    property bool hot: false
    property bool pressed: false
    property real logoPx: -1              // override the logo size (a notification keeps its own 20 px); -1 = the Start rule
    readonly property int logoStatus: logoImg.status
    signal loadFailed()                   // the logo file would not load: the caller falls back to the initial

    readonly property real plateW: chip.width - chip.inset
    readonly property real plateH: chip.height - chip.inset
    readonly property real plateMin: Math.min(chip.plateW, chip.plateH)
    readonly property bool hasMark: chip.glyph !== "" || chip.source !== "" || chip.label !== ""
    readonly property bool letterPlate: !chip.hasMark
    readonly property bool plateOn: !(chip.source !== "" && chip.ownPlate)
    readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
    // brand logos are filled shapes: one step smaller than the line glyphs, so a row keeps one optical weight
    readonly property real logo: chip.logoPx > 0 ? chip.logoPx : chip.ownPlate ? chip.height : (chip.height >= Theme.s10 ? Theme.s7 : Theme.s6)
    readonly property real glyphPx: Math.round(chip.plateMin * 0.62)
    width: size; height: size
    implicitWidth: width; implicitHeight: height

    // contact shadow: a soft pool under the plate, in the deepest ground
    RectangularShadow {
        anchors.centerIn: parent; anchors.verticalCenterOffset: Theme.s1
        width: chip.plateW; height: chip.plateH
        radius: Theme.rPlate
        blur: Theme.s2
        color: Theme.void_
    }
    Item {
        visible: chip.plateOn
        anchors.centerIn: parent; width: chip.plateW; height: chip.plateH
        opacity: chip.pressed ? Theme.aLogo : 1
        CutRectFine {
            anchors.fill: parent; radius: Theme.rPlate
            gradTop: Theme.plateTop; gradMid: Theme.plateMid; gradFoot: Theme.plateFoot
            borderWidth: 1; borderColor: chip.hot ? Theme.soften(chip.tone, Theme.aBorder) : Theme.plateEdge
        }
        // the fine top highlight: a 1 px rule a hair inside the top edge, fading out at both ends
        Rectangle {
            id: rule
            x: Theme.s4; y: Theme.s1; width: parent.width - 2 * Theme.s4; height: 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.soften(chip.tone, 0) }
                GradientStop { position: 0.5; color: Theme.soften(chip.tone, Theme.aFocus) }
                GradientStop { position: 1.0; color: Theme.soften(chip.tone, 0) }
            }
        }
    }
    Image {
        visible: chip.glyph !== "" && chip.source === ""
        anchors.centerIn: parent; width: chip.glyphPx; height: chip.glyphPx
        sourceSize: Qt.size(Math.round(chip.glyphPx * 4), Math.round(chip.glyphPx * 4))
        smooth: true; mipmap: true
        source: chip.glyph !== "" ? SetIcons.glyphEtchUrl(chip.glyph, String(Theme.textBase), Theme.aGlyphFaint) : ""
    }
    Image {
        id: logoImg
        visible: chip.source !== ""
        anchors.centerIn: parent; width: chip.logo; height: chip.logo
        source: chip.source
        opacity: chip.ownPlate ? 1 : Theme.aLogo
        sourceSize: Qt.size(Math.round(chip.logo * chip.dpr), Math.round(chip.logo * chip.dpr))
        fillMode: Image.PreserveAspectFit; smooth: true
        onStatusChanged: if (status === Image.Error) chip.loadFailed()
    }
    Text {
        visible: chip.label !== ""
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: chip.label
        font: chip.labelFont
        color: chip.labelColor
        renderType: Theme.textCrisp
    }
    Text {
        visible: chip.letterPlate; anchors.centerIn: parent
        textFormat: Text.PlainText
        text: chip.name.charAt(0).toUpperCase()
        color: Qt.color(Theme.lookLayer[5])
        opacity: Theme.aLogo
        font.family: Theme.fUi; font.weight: Font.DemiBold
        font.pixelSize: chip.height >= Theme.s10 ? Theme.tHead : Theme.tBody
        renderType: Theme.textCrisp
    }
}
