import ".."
import QtQuick
import QtQuick.Layouts

// ═══ ONE LARGE READING, AND WHAT STANDS BESIDE IT (T-0218) ════════════════════════════════════════════════════════
// The Overview opens on one figure that can be read from across the room; so does every page of this window that is
// about a thing that can be measured. This is that figure, once, for all of them:
//   text, unit   the reading as it is written, and its unit, small, on the same base line. "" = the machine gives
//                none: a dash stands in the figure's place, at a size at which it is a dash and not a slab
//   word         a state that is no figure (a graphics card that sleeps): it stands in the figure's place, at a
//                word's size
//   mark         a sign in front of the figure ("↓"), small, on the same base line
//   facts        one line under it
//   room         the widest text the figure may ever be, and roomUnit the widest unit, so that nothing beside it moves
//                as they change
//   px           its size: the page gives what its card has room for
// What stands beside it (SmStat, a bar and its key) is the page's own: the children of this part.
// The figure is placed by its ink, not by its line: its top is the block's top and its foot is its base line.
Item {
    id: rd
    // T-0246 look pass: air between the block's top and the figure's ink, for a page whose card would
    // otherwise stand the ink on the frame's own line (as Condition's heads keep their distance).
    // 0 by default: the Overview's stand does not move.
    property int crown: 0
    property string text: ""
    property string unit: ""
    property string word: ""
    property string mark: ""
    property string facts: ""
    property string room: "100"
    property string roomUnit: rd.unit
    property color tone: Theme.swaText
    property int px: Math.max(Theme.typePx(44), Math.min(Theme.typePx(84), Math.round(rd.width * 0.15)))
    property real besideAt: 0.42             // the least share of the width the figure keeps for itself
    default property alias beside: side.data
    readonly property alias sideWidth: side.width
    readonly property bool has: rd.text.length > 0 && rd.word.length === 0
    readonly property real wordsW: side.implicitHeight > 0 ? Math.max(0, side.x - Theme.s5) : rd.width          // with nothing beside it a sentence has the whole width
    // what the figure may take at its widest, with its sign and its unit
    readonly property real need: (rd.mark.length ? sign.implicitWidth + Theme.s3 : 0) + widest.advanceWidth + (rd.unit.length ? Math.max(figUnit.implicitWidth, widestUnit.advanceWidth) + Theme.s2 : 0)
    Layout.fillWidth: true
    implicitHeight: Math.max(rd.crown + digit.h + (rd.facts.length ? Theme.s4 + under.implicitHeight : 0), side.implicitHeight)

    TextMetrics { id: digit; font: fig.font; text: "0"; readonly property real h: Math.ceil(-digit.tightBoundingRect.y) }
    TextMetrics { id: widest; font: fig.font; text: rd.room }        // the room the figure may ever need, so nothing beside it moves
    TextMetrics { id: widestUnit; font: figUnit.font; text: rd.roomUnit }
    Text {
        id: sign
        visible: rd.has && rd.mark.length > 0
        x: 0
        y: fig.y + fig.baselineOffset - sign.baselineOffset
        renderType: Theme.textCrisp; textFormat: Text.PlainText
        text: rd.mark
        color: FaceKit.instMuted
        font.family: Theme.swaNum
        font.pixelSize: Math.round(rd.px * 0.42)
        font.weight: Theme.swaHeroW(Font.Normal)
    }
    Text {
        id: fig
        visible: rd.has
        // a figure keeps the place of its digits: it must not step sideways from 19 to 20
        x: (rd.mark.length ? Math.ceil(sign.implicitWidth) + Theme.s3 : 0) - Math.round(digit.tightBoundingRect.x)
        y: rd.crown - (fig.baselineOffset + digit.tightBoundingRect.y)
        renderType: Theme.textCrisp; textFormat: Text.PlainText
        text: rd.text
        color: rd.tone
        font.family: Theme.swaNum; font.features: ({ "tnum": 1 })
        font.pixelSize: rd.px
        font.weight: Theme.swaHeroW(Font.DemiBold)
    }
    Text {
        id: figUnit
        visible: rd.has
        x: fig.x + fig.contentWidth + Theme.s2
        y: fig.y + fig.baselineOffset - figUnit.baselineOffset
        renderType: Theme.textCrisp; textFormat: Text.PlainText
        text: rd.unit
        color: FaceKit.instMuted
        font.family: Theme.swaNum
        font.pixelSize: Math.round(rd.px * 0.3)
        font.weight: Theme.swaHeroW(Font.Normal)
    }
    // no reading, or a state in its place
    Text {
        visible: !rd.has
        x: 0
        y: rd.crown + Math.round((digit.h - height) / 2)
        width: rd.wordsW
        renderType: Theme.textCrisp; textFormat: Text.PlainText
        text: rd.word.length ? rd.word : "—"
        color: Theme.swaText
        font.family: Theme.swaNum
        font.pixelSize: Math.round(rd.px * 0.42)
        font.weight: Theme.swaHeroW(Font.DemiBold)
        elide: Text.ElideRight
    }
    SmParts {
        id: under
        visible: rd.facts.length > 0
        x: 0; y: rd.crown + digit.h + Theme.s4
        width: rd.wordsW
        all: rd.facts
        color: FaceKit.instMuted
        font.family: Theme.swaNum; font.features: ({ "tnum": 1 })
        font.pixelSize: Theme.tBody
    }
    ColumnLayout {
        id: side
        x: Math.round(Math.max(rd.width * rd.besideAt, rd.need + Theme.s7 + Theme.s5))
        width: Math.max(0, rd.width - x)
        spacing: Theme.s3
    }
}
