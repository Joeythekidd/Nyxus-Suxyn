pragma ComponentBehavior: Bound
// BoardFrame.qml (T-0215) - the Control Board's frame, drawn on the layered glass.
//
// The owner, 2026-12-24, holding the Control Board beside the apps: "i though this with my layed glass look would have
// went really well togther". The Board's cards are a thin wine line with the card's name set INTO the line and a short
// state at the line's far end. This part is that frame, for a card of an app or a page:
//   - one device pixel of Theme.wineLine round the card, broken where the name and the state stand in it
//   - NOTHING inside it at rest: the window's one black glass, with its corner light and the pool at its foot, stands
//     untouched in every card (the owner, the same day, of the glass ball: "i want this exact look of the layed
//     glass", and the Board's colour only where it fits). It is a line ON the one glass, never a second slab
//   - under the pointer or the keyboard (`lit`) the line lifts to Theme.wineGraph and a breath of the pool wine comes
//     up under the name, gone within Theme.boardPoolReach; a reading that needs attention (`level` 1 warm, 2 wrong)
//     gives the line the state's own colour, as the Board does
// Black from the glass only (Theme.mxBleed): in the other looks nothing is made and the caller's own face stands.
// Still: it is built from rectangles, repaints nothing by itself and has no clock.
//
// The caller places its content from `inset` down. `gapRight` keeps the line clear for a thing of the caller's own
// that stands at the line's far end (a state pill, a switch of views), `titleIndent` for a mark before the name;
// `lineY` is where the line runs, to centre such a thing on it, and `capH` grows when that thing is taller than a name.
// CARDS THAT STAND SIDE BY SIDE TAKE ONE `capH`: the line runs through the middle of that band, so a card whose band
// is taller than its neighbour's has its line and its name lower than theirs.
//
// THE NAME FIRST. A card is told by its name, so the name takes the room it needs and what stands at the far end makes
// do with the rest: the state's words take all the name leaves, are cut short when that is not enough, and are left
// out when there is no room to say anything. A thing of the caller's own cannot be cut, so the caller asks `fits(w)`
// and, in a card too narrow for both, stands it somewhere else (Condition's boards do).
//
// HIGH CONTRAST: this line is the card's ONE outline (Theme.wineLine is a light grey there). A caller that keeps a
// tile under its content must not let that tile draw its own High contrast edge inside this one. Under the pointer
// or the keyboard the line turns white and two pixels wide, as every outline of that look does.
import QtQuick

Item {
    id: bf
    property string title: ""
    property string note: ""
    property color noteColor: Theme.swaTextLabel
    property bool lit: false
    property int level: 0
    property real radius: Theme.rPlate            // an app plate's own corner (SetEtch draws the same line on it)
    property bool pool: true
    property real gapRight: 0                     // px of the top line kept clear at its far end for the caller's own item
    property real titleIndent: 0                  // px kept clear before the name for the caller's own mark
    property int capH: Theme.lhLabel              // the height of the band the line runs through the middle of
    property bool sentence: false                 // T-0218: the title is a question or a sentence (AskFrame.qml): as it was written, at a heading's size
    readonly property bool on: Theme.mxBleed
    readonly property bool headed: bf.title.length > 0 || bf.note.length > 0 || bf.gapRight > 0
    readonly property int lineY: bf.headed ? Math.round(bf.capH / 2) : 0
    readonly property int inset: bf.headed ? bf.capH : 0     // content starts here (plus the caller's own padding)
    readonly property int lead: Math.round(bf.radius) + Theme.s4                  // where the name begins
    readonly property bool _hcLit: Theme.highContrast && bf.lit
    readonly property color ink: bf.level === 2 ? Theme.lmBad : bf.level === 1 ? Theme.lmHot : bf._hcLit ? Theme.mbW : (bf.lit ? Theme.wineGraph : Theme.wineLine)
    readonly property real inkA: bf.level > 0 || bf.lit ? Theme.boardLineLitA : Theme.boardLineA

    // The name is measured apart from the Text that prints it: a Text that is given a width of nothing while it has
    // no words lays nothing out when its words arrive, so its own implicitWidth would hold the name shut.
    TextMetrics { id: capM; font: cap.font; text: bf.title }      // the font draws it in capitals, and measures it so
    property real _noteWide: 0                    // the state's own width, told by the state when it is made
    // the room the line has for words, and who gets it: the name, then the caller's own thing, then the state
    readonly property real _room: Math.max(0, bf.width - 2 * bf.lead)
    readonly property real _nameWant: bf.title.length > 0 ? Math.ceil(capM.advanceWidth) + 1 : 0
    readonly property real _ownW: bf.gapRight > 0 ? bf.gapRight + Theme.s4 : 0
    function fits(w: real): bool { return bf._nameWant + bf.titleIndent + (w > 0 ? w + Theme.s4 : 0) <= bf._room; }
    readonly property real _nameW: Math.min(bf._nameWant, Math.max(0, bf._room - bf.titleIndent - bf._ownW))
    readonly property real _nearW: bf._nameW + bf.titleIndent
    readonly property real _noteRoom: Math.max(0, bf._room - bf._nearW - (bf._nearW > 0 ? Theme.s4 : 0) - bf._ownW)
    readonly property real noteRoom: bf._noteRoom          // T-0218: how wide the state may be, for a caller that picks its words by it
    readonly property real _noteW: bf.note.length > 0 && bf._noteRoom >= Theme.s7 ? Math.min(bf._noteWide, bf._noteRoom) : 0
    readonly property real _farW: bf.gapRight + bf._noteW + (bf.gapRight > 0 && bf._noteW > 0 ? Theme.s4 : 0)
    // where the line is broken: [from, to] at the near end (the name) and at the far end (the state)
    readonly property int _a0: bf._nearW > 0 ? bf.lead - Theme.s3 : 0
    readonly property int _a1: bf._nearW > 0 ? Math.round(bf.lead + bf._nearW + Theme.s3) : 0
    readonly property int _b1: bf._farW > 0 ? Math.round(bf.width - bf.lead + Theme.s3) : Math.round(bf.width)
    readonly property int _b0: bf._farW > 0 ? Math.round(bf.width - bf.lead - bf._farW - Theme.s3) : Math.round(bf.width)

    Accessible.ignored: true

    // IT BUILDS ONLY WHAT IT DRAWS (scripts/check-freeze.py: a Settings page is many sections). The breath is made the
    // first time the card is lit and kept; the state is made when there is one; the line's colour is eased once, here,
    // for all four windows.
    property color inkNow: Theme.soften(bf.ink, bf.inkA)
    Behavior on inkNow { enabled: !Theme.stillMotion; ColorAnimation { duration: Theme.durHover } }
    property bool _everLit: false
    onLitChanged: if (bf.lit) bf._everLit = true

    // the breath of wine under the name, for the card under the pointer only (at rest the glass is left as it is)
    Loader {
        active: bf.on && bf.pool && Theme.boardPoolLitA > 0 && (bf.lit || bf._everLit)
        x: 0; y: bf.lineY
        width: bf.width; height: Math.max(0, bf.height - bf.lineY)
        sourceComponent: Rectangle {
            id: breath
            opacity: 0
            visible: opacity > 0
            Component.onCompleted: breath.opacity = Qt.binding(function () { return bf.lit ? 1 : 0; })
            Behavior on opacity { NumberAnimation { duration: Theme.motionMs(Theme.durBase); easing.type: Easing.OutCubic } }
            radius: bf.radius
            antialiasing: true
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.soften(Theme.poolGlass, Theme.boardPoolLitA) }
                GradientStop { position: Math.min(0.999, Theme.boardPoolReach / Math.max(1, breath.height)); color: Theme.soften(Theme.poolGlass, 0) }
                GradientStop { position: 1; color: Theme.soften(Theme.poolGlass, 0) }
            }
        }
    }

    // the line: the same rounded outline seen through up to four windows, so it is broken cleanly where words stand in it
    component Cut: Item {
        id: cut
        property real fromX: 0
        property real toX: 0
        property real fromY: 0
        property real toY: 0
        visible: bf.on && cut.toX > cut.fromX && cut.toY > cut.fromY
        x: cut.fromX; y: cut.fromY
        width: Math.max(0, cut.toX - cut.fromX); height: Math.max(0, cut.toY - cut.fromY)
        clip: true
        Rectangle {
            x: -cut.fromX; y: bf.lineY - cut.fromY
            width: bf.width; height: Math.max(0, bf.height - bf.lineY)
            radius: bf.radius
            antialiasing: true
            color: "transparent"
            border.width: bf._hcLit ? 2 : Theme.hair
            border.color: bf.inkNow
        }
    }
    readonly property int _strip: bf.headed ? bf.capH : 0
    Cut { fromX: 0; toX: bf.width; fromY: bf._strip; toY: bf.height }                      // the sides and the foot
    Cut { fromX: 0; toX: bf._nearW > 0 ? bf._a0 : bf._b0; fromY: 0; toY: bf._strip }          // the top, before the name
    Cut { fromX: bf._a1; toX: bf._b0; fromY: 0; toY: bf._nearW > 0 ? bf._strip : 0 }          // between the name and the state
    Cut { fromX: bf._b1; toX: bf.width; fromY: 0; toY: bf._farW > 0 ? bf._strip : 0 }         // after the state

    // the card's name, in the line
    Text {
        id: cap
        visible: bf.on && bf.title.length > 0
        x: bf.lead + bf.titleIndent; y: 0
        width: bf._nameW; height: bf.capH
        textFormat: Text.PlainText
        // the words stay as they were written and the FONT draws them in capitals: a reader of this text (a screen reader,
        // a test that looks for a word on the page) finds the same word the page gave
        text: bf.title
        font.capitalization: bf.sentence ? Font.MixedCase : Font.AllUppercase
        Accessible.ignored: true
        color: bf.lit || bf.sentence ? Theme.swaTextValue : Theme.swaTextSoft
        font.family: Theme.swaNum; font.features: Theme.swaTnum
        font.pixelSize: bf.sentence ? Theme.tHead : Theme.tLabel
        font.letterSpacing: bf.sentence ? 0 : Theme.trackLabel
        font.weight: Font.DemiBold
        renderType: Theme.textCrisp
        elide: Text.ElideRight
        maximumLineCount: 1
        verticalAlignment: Text.AlignVCenter
        Behavior on color { enabled: !Theme.stillMotion; ColorAnimation { duration: Theme.durHover } }
    }
    // its state, at the far end of the line
    Loader {
        active: bf.on && bf.note.length > 0
        onActiveChanged: if (!active) bf._noteWide = 0
        visible: bf._noteW > 0
        x: bf.width - bf.lead - bf._farW; y: 0
        width: bf._noteW; height: bf.capH
        sourceComponent: Text {
            id: noteT
            readonly property real wide: Math.ceil(noteM.advanceWidth) + 1
            onWideChanged: bf._noteWide = noteT.wide
            Component.onCompleted: bf._noteWide = noteT.wide
            TextMetrics { id: noteM; font: noteT.font; text: noteT.text }
            textFormat: Text.PlainText
            text: bf.note
            Accessible.ignored: true
            color: bf.noteColor
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.tCaption
            renderType: Theme.textCrisp
            elide: Text.ElideRight
            maximumLineCount: 1
            horizontalAlignment: Text.AlignRight
            verticalAlignment: Text.AlignVCenter
        }
    }
}
