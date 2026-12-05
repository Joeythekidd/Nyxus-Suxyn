// SetAppIcon.qml: THE way to draw an APP's icon (the app tier, grammar 9c2 / 9c3). Lane 1, 2026-11-28.
//
//   SetAppIcon { icon: modelData.icon; name: modelData.name; size: Theme.s10 }   // 40: a pinned tile
//   SetAppIcon { icon: "firefox"; name: "Firefox"; size: Theme.s9 }             // 32: a list row, a toast
//
// An app is ALWAYS on a squircle plate (9c2, no exceptions):
//   - the house app icons (NYXUS-*) carry their own plate in the icon file;
//   - any other logo (a brand mark, a themed disc, a generic launcher icon) gets the plate drawn
//     here, its own colours untouched, one step smaller so a row keeps one optical weight;
//   - an app with no icon at all gets the plate with its initial.
// The icon FILE is chosen by look (LookIcons.path: the NYXUS-Magma overlay on Magma), and the
// plate's colours are Theme tokens (plateTop / plateMid / plateFoot / plateEdge), so the tier
// follows the look (9c3). A system item is never drawn with this: use SetGlyph.
//
// Extracted unchanged from the Start card's own AppIcon (StartCard.qml), which passed the
// both-looks gate (All apps and search, round 3), so the same icon gives the same pixels.
import QtQuick
import Quickshell

Item {
    id: ai
    property string icon: ""       // an icon name ("firefox", "nyxus-files") or a path / file URL
    property string name: ""       // the app's name: its initial is the fallback mark
    property string mark: ""       // a typographic mark instead of an icon (the Start's file rows: "M", "{")
    property int size: Theme.s10
    width: size; height: size
    implicitWidth: size; implicitHeight: size

    // NYXUS-named icons that are bare artwork, not plates
    readonly property var bareNyxus: ["nyxus-cards"]
    readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
    readonly property string found: ai.mark !== "" || ai.icon === "" ? "" : LookIcons.path(ai.icon)
    // An icon theme can name a file that is not there (a dead link): that is "no icon", not an
    // empty plate, so it falls through to the letter plate. `broken` is SET when the picture fails and
    // cleared when the name changes; it is not a binding on the picture's status, because the plate's
    // size depends on `src` and resized the picture, which reloaded it, which re-evaluated `src`: a
    // binding loop on every broken path (verifier round 1, 7c).
    property bool broken: false
    onFoundChanged: ai.broken = false
    readonly property string src: ai.broken ? "" : ai.found
    readonly property bool plated: ai.src !== "" && (ai.icon.indexOf("nyxus-") !== 0 || ai.bareNyxus.indexOf(ai.icon) >= 0)
    readonly property bool letterPlate: ai.src === "" && ai.mark === ""
    readonly property real plateSize: ai.size - Theme.s2
    // brand logos are filled shapes: one step smaller than the line glyphs
    readonly property real logo: ai.plated ? (ai.size >= Theme.s10 ? Theme.s7 : Theme.s6) : ai.size
    readonly property color ink5: Qt.color(Theme.lookLayer[5])

    Item {
        visible: ai.plated || ai.letterPlate
        anchors.centerIn: parent; width: ai.plateSize; height: ai.plateSize
        CutRectFine {
            anchors.fill: parent; radius: Theme.rPlate
            gradTop: Theme.plateTop; gradMid: Theme.plateMid; gradFoot: Theme.plateFoot
            borderWidth: 1; borderColor: Theme.plateEdge
        }
        Rectangle {   // the top rule: a horizontal fade, as on the NYXUS plates
            id: rule
            readonly property color acc: ai.icon === "chromium" ? Qt.color(Theme.plumGlow)
                                       : ai.icon === "steam" ? Qt.color(Theme.lookLayer[4]) : Qt.color(Theme.lookLayer[0])
            x: Theme.s4; y: 0; width: parent.width - 2 * Theme.s4; height: Theme.lookOutlineW
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.soften(rule.acc, Theme.aNone) }
                GradientStop { position: 0.5; color: Theme.soften(rule.acc, Theme.aFocus) }
                GradientStop { position: 1.0; color: Theme.soften(rule.acc, Theme.aNone) }
            }
        }
    }
    Image {
        id: appImg
        anchors.centerIn: parent; width: ai.logo; height: ai.logo
        visible: ai.src !== ""; source: ai.found
        onStatusChanged: if (status === Image.Error) ai.broken = true
        opacity: ai.plated ? Theme.aLogo : 1
        sourceSize: Qt.size(Math.round(ai.logo * ai.dpr), Math.round(ai.logo * ai.dpr))
        fillMode: Image.PreserveAspectFit; smooth: true
    }
    CutRectFine {   // a file's typographic mark sits on a tile, never on an app plate
        visible: ai.src === "" && !ai.letterPlate
        anchors.fill: parent; radius: ai.size >= Theme.s10 ? Theme.r2 : Theme.r1
        gradTop: Theme.violetBody
        gradMid: Qt.tint(Theme.violetBody, Theme.soften(Theme.violetDeep, Theme.aBorder))
        gradFoot: Theme.violetDeep
        borderWidth: 1; borderColor: Theme.soften(Theme.lookSeam, Theme.aBorder)
    }
    Text {
        visible: ai.src === ""; anchors.centerIn: parent
        text: ai.mark !== "" ? ai.mark : ai.name.charAt(0).toUpperCase()
        color: ai.ink5
        opacity: ai.letterPlate ? Theme.aLogo : 1
        readonly property int markPx: ai.letterPlate ? (ai.size >= Theme.s10 ? Theme.tHead : Theme.tBody)
                                                     : (ai.size >= Theme.s10 ? Theme.tTitle : Theme.tHead)
        font.family: Theme.uiFont(markPx); font.weight: Font.DemiBold
        font.pixelSize: markPx
        renderType: Theme.textCrisp
    }
}
