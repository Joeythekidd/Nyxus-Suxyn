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
// 2026-12-23 (T-0133): an app whose name the nyxus-4k theme draws shows THAT FILE. Its art carries its own plate, light and
// contact shadow, so the tile is one Image then: no template, no pool, no shadow node, no effect. Which names those are and where
// the art sits is LookIcons' answer (own, fit), the same one the bar's mirror (TileFall) reads. Everything else is as it was: a name
// the theme does not draw keeps the drawing below, and a tile used as a control's plate (icon "", a glyph as its child) never asks.
// Who draws through this file: the bar's tiles (BarInlay), the Start menu's apps (StartCard.AppIcon) and the Files toolbar buttons
// (files/FiTile, plates only, so unchanged).
// Round 2: the question is LookIcons.ownTile, an app or a device only. A folder or a sheet as an app's icon (the shell's default,
// "application-x-executable") is a bare picture and keeps the plate drawn here. The template's SVG is built by LookIcons.plateSvg
// (the lines that stood here, moved unchanged), so the bar's mirror can draw the same plate when a theme file is missing.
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
    // T-0185 (the owner, 2026-12-24: in the dock "use bare white icons with no tile ... leaving brand color only on
    // third-party pinned apps"): an app of ours is its white sign alone, another maker's app its logo alone, in its own
    // colours. A letter (an app no theme draws) keeps its plate. Only the bar asks; Start and Files are as they were.
    property bool bare: false
    property bool lit: false                       // bare: the pointer is on it (the sign's half-strength parts come up)
    property string glyphSvg: ""                   // an SVG fragment (strokes in {c0}..{c5}) drawn on the plate, in place of an icon
    default property alias content: slot.data      // the glyph as a QML child, centred on the plate
    readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)

    // ---- what the icon is -----------------------------------------------------------------------------------------------------------
    readonly property string found: ai.icon === "" ? "" : LookIcons.path(ai.icon)
    property bool dead: false
    onFoundChanged: ai.dead = false
    readonly property string src: ai.dead ? "" : ai.found
    // T-0133: the nyxus-4k file, when the theme draws this name as a whole object ("" = it does not: today's drawing below)
    readonly property string own4k: ai.icon === "" || ai.glyphSvg !== "" || ai.dead ? "" : LookIcons.ownTile(ai.icon)
    readonly property bool is4k: ai.own4k !== ""
    readonly property rect fit4k: ai.is4k ? LookIcons.fit(ai.own4k, ai.size) : Qt.rect(0, 0, ai.size, ai.size)
    readonly property string bareName: ai.bare && ai.is4k ? LookIcons.appName(ai.icon) : ""
    readonly property bool isBare: ai.bareName !== ""
    readonly property bool bareLogo: ai.bare && ai.plated                      // another maker's logo, no plate under it
    readonly property rect fitBare: ai.isBare ? LookIcons.bareFit(ai.own4k, ai.size) : Qt.rect(0, 0, ai.size, ai.size)
    readonly property bool bareNyxus: ai.icon === "nyxus-cards"
    readonly property bool plated: ai.src !== "" && !ai.is4k && (ai.icon.indexOf("nyxus-") !== 0 || ai.bareNyxus)   // an outside logo: plate drawn here
    readonly property var art: !ai.is4k && ai.glyphSvg === "" && LookIcons.houseApp(ai.icon) ? MG.glyphs[ai.icon] : undefined
    readonly property bool template: ai.art !== undefined || ai.glyphSvg !== "" || (ai.icon === "" && slot.children.length > 0)
    readonly property bool letterPlate: !ai.template && ai.src === ""
    readonly property real plateSize: ai.size - Theme.s2
    readonly property real logo: ai.plated ? (ai.size >= Theme.s10 ? Theme.s7 : Theme.s6) : ai.size
    // the strip pair: explicit, else the app's group, else ice
    readonly property var pair: ai.hue !== "" ? [ai.hue, ai.deep !== "" ? ai.deep : ai.hue]
                              : ai.art !== undefined ? Theme.matteHues[ai.art[0]] : Theme.matteIceHue
    function _ink(s) { return LookIcons.inked(s, ai.bleed); }
    readonly property string svg: LookIcons.plateSvg(ai.pair[0], ai.pair[1], ai.art !== undefined ? ai._ink(ai.art[1]) : ai._ink(ai.glyphSvg), ai.bleed)

    width: size; height: size

    // B) the contact shadow: a soft dark pool under every plate (the icon's own plate = 460 of 512 units = plateSize)
    MbPool {
        visible: ai.bleed && !ai.is4k
        anchors.centerIn: parent
        width: ai.plateSize; height: ai.plateSize
        kind: "chip"; plain: Theme.glassRich; radius: Theme.rPlate; wear: false
    }
    Loader { active: ai.shadow && !ai.bleed && !ai.is4k && !ai.bareLogo; visible: active; anchors.centerIn: parent; anchors.verticalCenterOffset: Theme.s1; width: ai.plateSize; height: ai.plateSize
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
    // T-0133: the nyxus-4k art, as the file is. Drawn at the size it is shown (one texel per pixel at any scale), on whole
    // pixels; the same file at the same size is what the bar's mirror loads, so the two share one decoded picture.
    Image {
        visible: ai.is4k && !ai.isBare
        x: ai.fit4k.x; y: ai.fit4k.y; width: ai.fit4k.width; height: ai.fit4k.height
        source: ai.own4k
        sourceSize: Qt.size(Math.round(ai.fit4k.width * ai.dpr), Math.round(ai.fit4k.height * ai.dpr))
        smooth: true
        onStatusChanged: if (status === Image.Error) ai.dead = true
    }
    // T-0185: the same app as its bare white sign (the file's drawing without the plate, from LookIcons' table)
    Image {
        visible: ai.isBare
        x: ai.fitBare.x; y: ai.fitBare.y; width: ai.fitBare.width; height: ai.fitBare.height
        source: ai.isBare ? LookIcons.appThing(ai.bareName, ai.lit) : ""
        sourceSize: Qt.size(Math.round(ai.fitBare.width * ai.dpr), Math.round(ai.fitBare.height * ai.dpr))
        smooth: true
    }
    // an icon the theme draws that is not in the template set (brain, remote, ...): the file as it is
    Image {
        visible: !ai.template && ai.src !== "" && !ai.plated && !ai.is4k
        anchors.centerIn: parent; width: ai.size; height: ai.size
        source: (!ai.template && !ai.plated && !ai.is4k) ? ai.found : ""
        sourceSize: Qt.size(Math.round(ai.size * ai.dpr), Math.round(ai.size * ai.dpr))
        fillMode: Image.PreserveAspectFit; smooth: true
        onStatusChanged: if (status === Image.Error) ai.dead = true
    }
    // an outside app's bare logo (or a letter) on the QML plate: the same look, drawn with the 69d8ca9 plate tokens
    Loader { active: (ai.plated || ai.letterPlate) && !ai.bleed && !ai.bareLogo; visible: active; anchors.centerIn: parent; width: ai.plateSize; height: ai.plateSize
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
        color: ai.bleed || !Theme.lookMagma ? Theme.mbW : Qt.color(Theme.lookLayer[5])
        opacity: ai.bleed ? 1 : Theme.aLogo
        font.family: Theme.fUi; font.weight: Font.DemiBold
        font.pixelSize: ai.size >= Theme.s10 ? Theme.tHead : Theme.tBody
        renderType: Theme.textCrisp
    }
    Item { id: slot; anchors.centerIn: parent; width: ai.size; height: ai.size }   // the glyph of a control
}
