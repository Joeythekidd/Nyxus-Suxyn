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
// [iconchip-1206] now drawn by IconChip (the flat chip, decision #95); originally extracted from the Start card's own AppIcon (StartCard.qml), which passed the
// both-looks gate (All apps and search, round 3), so the same icon gives the same pixels.
import QtQuick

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
    // black from the glass (settings-hub-1211): an app with no picture wears its white initial on a black tile, as a file's mark does
    readonly property string shownMark: ai.mark !== "" ? ai.mark : Theme.mxBleed && ai.src === "" ? ai.name.trim().charAt(0).toUpperCase() : ""
    readonly property color ink5: Qt.color(Theme.lookLayer[5])

    // [iconchip-1206] the app tier is the shared IconChip (the Start menu's flat chip, decision #95)
    IconChip { mx: Theme.mx; matte: true;
        visible: ai.shownMark === ""
        anchors.fill: parent
        size: ai.size
        source: ai.src
        ownPlate: ai.src !== "" && !ai.plated
        name: ai.name
        // polish-1207 C2: the same pinned Chromium plate as AppIconRule, so the icon is one colour wherever it
        // is drawn (bar, Start, Settings) rather than blue-grey on the bar and orchid everywhere else
        tone: ai.icon === "chromium" ? Qt.color(Theme.iconPlateChromium)
            : ai.icon === "steam" ? Qt.color(Theme.lookLayer[4]) : Qt.color(Theme.lookLayer[0])
        onLoadFailed: ai.broken = true
    }
    CutRectFine {   // a file's typographic mark sits on a tile, never on an app plate
        visible: ai.shownMark !== ""
        anchors.fill: parent; radius: ai.size >= Theme.s10 ? Theme.r2 : Theme.r1
        gradTop: Theme.mxBleed ? Theme.mbGlassFace : Theme.violetDark
        gradMid: Theme.mxBleed ? Theme.mbGlassFloor : Qt.tint(Theme.violetDark, Theme.soften(Theme.violetDark, Theme.aBorder))
        gradFoot: Theme.mxBleed ? Theme.mbGlassFloor : Theme.violetDark
        borderWidth: Theme.mxBleed ? 0 : 1; borderColor: Theme.soften(Theme.uiSeam, Theme.aBorder)
    }
    Text {
        visible: ai.shownMark !== ""; anchors.centerIn: parent
        textFormat: Text.PlainText
        text: ai.shownMark
        color: Theme.mxBleed ? Theme.mbW : ai.ink5
        font.family: Theme.fUi; font.weight: Font.DemiBold
        font.pixelSize: ai.size >= Theme.s10 ? Theme.tTitle : Theme.tHead
        renderType: Theme.textCrisp
    }
}
