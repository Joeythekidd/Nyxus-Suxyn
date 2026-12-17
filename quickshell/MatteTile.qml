pragma ComponentBehavior: Bound
// MatteTile.qml - THE Start app-icon tile, extracted (matte-tile-1206; the owner 11:45 PM: "reuse the Start menu app-icon tile look on other
// controls; do NOT recreate or approximate it; extract and reuse the existing code").
// SOURCE: StartCard.qml `component AppIcon` at shell 69d8ca9 (lines 348-433; the 4:53 AM Dec 6 Start). Two parts, both here:
//  A) the PLATE ART = the NYXUS-Dark app SVG template (512 box): ground (diagonal, Theme.matteGroundA > matteGroundB, rect 26/26 460x460 rx116), bloom (radial at
//     .5/.16 r .7, hue @ .30 > 0), the top strip (M80 60 H432, width 14, round caps, userSpace gradient hue > deep), the 2 px edge (rect 27/27
//     458x458 rx115, hue @ .22), then the glyph. Generated from the template with the hue substituted, rendered at physical size.
//  B) the WRAPPER = contact shadow (RectangularShadow, offset Theme.s1, plate size - Theme.s2, rPlate, blur Theme.s2, Theme.keepVoid_) and, for an
//     outside app's bare logo (isPlated), the QML plate (CutRectFine rPlate, plateTop/Mid/Foot, 1 px edge, top rule at s4/s1 fading, logo at s7).
// Colours: Theme.matte* tokens. The strip colour is `hue`/`deep`: per app (Theme.matteHues via MatteGlyphs.js) for the NYXUS apps, ice/white otherwise.
// Use: MatteTile { icon: "nyxus-files"; size: Theme.s10 }   (an app)     MatteTile { size: 32; SetGlyph { ... } }   (any control: glyph as a child)
import QtQuick
import QtQuick.Effects
import Quickshell
import "MatteGlyphs.js" as MG

Item {
    id: ai
    // THEME ROLLOUT 2a: opt-in master look (surfaces pass Theme.mx; bar / lock / greeter leave it false = today)
    property bool mx: false
    property bool bleed: false                    // sw-shell-1211: BLACK FROM THE GLASS (caller passes Theme.mxBleed): a black pool, white glyph, no ground/arc/edge
    property string icon: ""                       // an icon-theme / NYXUS icon name; "" = a plain plate with the children as its glyph
    property string name: ""                       // the initial on a letter plate (an app with no icon at all)
    property int size: Theme.s10
    property string hue: ""                        // the strip colour pair: "" = the app's own (or the ice default)
    property string deep: ""
    property bool shadow: true                     // the contact shadow
    property string glyphSvg: ""                   // an SVG fragment (strokes in {c0}..{c5}) drawn on the plate, in place of an icon
    default property alias content: slot.data      // the glyph as a QML child, centred on the plate
    readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)

    // ---- what the icon is -----------------------------------------------------------------------------------------------------------
    readonly property string found: ai.icon === "" ? "" : LookIcons.path(ai.icon)
    property bool dead: false
    onFoundChanged: ai.dead = false
    readonly property string src: ai.dead ? "" : ai.found
    readonly property bool bareNyxus: ai.icon === "nyxus-cards"
    readonly property bool plated: ai.src !== "" && (ai.icon.indexOf("nyxus-") !== 0 || ai.bareNyxus)   // an outside logo: plate drawn here
    readonly property var art: ai.glyphSvg === "" && ai.icon.indexOf("nyxus-") === 0 && !ai.bareNyxus ? MG.glyphs[ai.icon] : undefined
    readonly property bool template: ai.art !== undefined || ai.glyphSvg !== "" || (ai.icon === "" && slot.children.length > 0)
    readonly property bool letterPlate: !ai.template && ai.src === ""
    readonly property real plateSize: ai.size - Theme.s2
    readonly property real logo: ai.plated ? (ai.size >= Theme.s10 ? Theme.s7 : Theme.s6) : ai.size
    // the strip pair: explicit, else the app's group, else ice
    readonly property var pair: ai.hue !== "" ? [ai.hue, ai.deep !== "" ? ai.deep : ai.hue]
                              : ai.art !== undefined ? Theme.matteHues[ai.art[0]] : Theme.matteIceHue
    function _ink(s) {
        var r = String(s);
        for (var i = 0; i < Theme.matteInks.length; i++) r = r.split("{c" + i + "}").join(ai.bleed ? (i === 4 ? "#050407" : "#F3EEF2") : Theme.matteInks[i]);
        return r;
    }
    readonly property string svg: {
        var h = String(ai.pair[0]), d = String(ai.pair[1]);
        var g = ai.art !== undefined ? ai._ink(ai.art[1]) : ai._ink(ai.glyphSvg);
        return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" width="512" height="512">'
             + '<defs><linearGradient id="ground" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="' + Theme.matteGroundA + '"/><stop offset="1" stop-color="' + Theme.matteGroundB + '"/></linearGradient>'
             + '<radialGradient id="bloom" cx="0.5" cy="0.16" r="0.7"><stop offset="0" stop-color="' + h + '" stop-opacity="' + Theme.matteBloomA + '"/><stop offset="1" stop-color="' + h + '" stop-opacity="0"/></radialGradient>'
             + '<linearGradient id="arc" gradientUnits="userSpaceOnUse" x1="80" y1="0" x2="432" y2="0"><stop offset="0" stop-color="' + h + '"/><stop offset="1" stop-color="' + d + '"/></linearGradient></defs>'
             + (ai.bleed ? '' : '<rect x="26" y="26" width="460" height="460" rx="116" fill="url(#ground)"/>'
             + '<rect x="26" y="26" width="460" height="460" rx="116" fill="url(#bloom)"/>'
             + '<path d="M80 60 H432" stroke="url(#arc)" stroke-width="14" stroke-linecap="round" fill="none"/>'
             + '<rect x="27" y="27" width="458" height="458" rx="115" fill="none" stroke="' + h + '" stroke-opacity="' + Theme.matteEdgeA + '" stroke-width="2"/>')
             + g + '</svg>';
    }

    width: size; height: size

    // B) the contact shadow: a soft dark pool under every plate (the icon's own plate = 460 of 512 units = plateSize)
    MbPool {
        visible: ai.bleed
        anchors.centerIn: parent
        width: ai.plateSize; height: ai.plateSize
        kind: "chip"; plain: Theme.glassRich; radius: Theme.rPlate; wear: false
    }
    Loader { active: ai.shadow && !ai.bleed; visible: active; anchors.centerIn: parent; anchors.verticalCenterOffset: Theme.s1; width: ai.plateSize; height: ai.plateSize
        sourceComponent: RectangularShadow {
            radius: Theme.rPlate
            blur: Theme.s2
            color: (ai.mx ? Theme.void_ : Theme.keepVoid_)
        } }
    // A) the template plate (a NYXUS app, a glyph fragment, or a plain plate for a control)
    Image {
        visible: ai.template
        anchors.centerIn: parent; width: ai.size; height: ai.size
        source: ai.template ? "data:image/svg+xml;utf8," + encodeURIComponent(ai.svg) : ""
        sourceSize: Qt.size(Math.round(ai.size * ai.dpr), Math.round(ai.size * ai.dpr))
        fillMode: Image.PreserveAspectFit; smooth: true
    }
    // an icon the theme draws that is not in the template set (brain, remote, ...): the file as it is
    Image {
        visible: !ai.template && ai.src !== "" && !ai.plated
        anchors.centerIn: parent; width: ai.size; height: ai.size
        source: (!ai.template && !ai.plated) ? ai.found : ""
        sourceSize: Qt.size(Math.round(ai.size * ai.dpr), Math.round(ai.size * ai.dpr))
        fillMode: Image.PreserveAspectFit; smooth: true
        onStatusChanged: if (status === Image.Error) ai.dead = true
    }
    // an outside app's bare logo (or a letter) on the QML plate: the same look, drawn with the 69d8ca9 plate tokens
    Loader { active: (ai.plated || ai.letterPlate) && !ai.bleed; visible: active; anchors.centerIn: parent; width: ai.plateSize; height: ai.plateSize
        sourceComponent: Item {
            CutRectFine {
                anchors.fill: parent; radius: Theme.rPlate
                gradTop: Theme.matteOutTop; gradMid: Theme.matteOutMid; gradFoot: Theme.matteOutFoot
                borderWidth: 1; borderColor: Theme.matteOutEdge
            }
            Rectangle {
                id: rule
                readonly property color acc: ai.icon === "chromium" ? Qt.color(Theme.matteOutRuleChromium) : Qt.color(Theme.matteOutRule)
                x: Theme.s4; y: Theme.s1; width: parent.width - 2 * Theme.s4; height: 1
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: Theme.soften(rule.acc, 0) }
                    GradientStop { position: 0.5; color: Theme.soften(rule.acc, Theme.aFocus) }
                    GradientStop { position: 1.0; color: Theme.soften(rule.acc, 0) }
                }
            }
        } }
    Image {
        visible: ai.plated
        anchors.centerIn: parent; width: ai.logo; height: ai.logo
        source: ai.plated ? ai.found : ""
        opacity: ai.bleed ? 1 : Theme.aLogo
        layer.enabled: Theme.whiteIcons; layer.effect: IconWhiten {}
        sourceSize: Qt.size(Math.round(ai.logo * ai.dpr), Math.round(ai.logo * ai.dpr))
        fillMode: Image.PreserveAspectFit; smooth: true
        onStatusChanged: if (status === Image.Error) ai.dead = true
    }
    Text {
        visible: ai.letterPlate; anchors.centerIn: parent
        textFormat: Text.PlainText
        text: ai.name.charAt(0).toUpperCase()
        color: ai.bleed ? Theme.mbW : Qt.color(Theme.lookLayer[5])
        opacity: ai.bleed ? 1 : Theme.aLogo
        font.family: Theme.fUi; font.weight: Font.DemiBold
        font.pixelSize: ai.size >= Theme.s10 ? Theme.tHead : Theme.tBody
        renderType: Theme.textCrisp
    }
    Item { id: slot; anchors.centerIn: parent; width: ai.size; height: ai.size }   // the glyph of a control
}
