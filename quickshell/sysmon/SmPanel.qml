pragma ComponentBehavior: Bound
import ".."
import "../appkit"
import "../storekit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import "SmFit.js" as Fit

// The family's quiet card (Weather's Panel): caption + optional note.
Item {
    id: pnl
    property string title: ""
    property string note: ""
    property color noteColor: Theme.swaTextDim
    property int pad: Theme.s5
    // T-0145: the device this card is about (a drive, a network port, a graphics card, the battery), as the icon set
    // draws it and in the light its own picture gives; "" = a card that is not about one thing
    property string markIcon: ""
    property string markGlyph: "box"        // the line mark that stands in where the icon set is not installed
    default property alias body: inner.data
    property alias trailing: trail.data
    Layout.fillWidth: true
    clip: true
    // T-0215: under the black glass the card is the Board's frame: its name, its note and whatever stands at its far
    // end (a legend, a switch of views) are set into the frame's own line, and the body starts right under it
    readonly property bool framed: Theme.mxBleed
    // T-0218: cards that stand side by side take one band for their line, so their lines and names are level. A card
    // whose neighbour carries a taller thing in its line (a button) is given that neighbour's `capNow` here.
    property int capMin: 0
    // T-0218, for a card that is a reading of its own (the Overview's large one, its heat card): the line takes the
    // state's colour when the reading needs attention (`level` 1 warm, 2 wrong), and lifts for the keyboard too (`lit`)
    property int level: 0
    property bool lit: false
    readonly property int capNow: Math.max(Theme.lhLabel, head.implicitHeight)
    // the body starts under the card's own head. A band made much taller only to match a neighbour (a switch in its line)
    // moves the line, and the body with it, but opens no second gap under the name; up to 4 px the two bodies start level
    readonly property int slack: Math.floor((frame.capH - pnl.capNow) / 2)
    readonly property alias bodyW: inner.width          // what the card gives its content, whatever that content asks for
    readonly property alias bodyH: inner.height
    // T-0218: the list this card holds, its last part, when it can be longer than the card. Its rows run on to the card's own
    // line instead of being cut through a little above it (`runOn`; at its end the last row has the card's margin again),
    // and the system's one scroll mark rides in the margin beside them, never on their figures.
    property Flickable scroll: null
    property bool runOn: pnl.scroll !== null
    Binding { target: pnl.scroll; property: "bottomMargin"; value: pnl.pad - 2; when: pnl.runOn }
    readonly property int bodyY: frame.inset - (pnl.slack > 4 ? pnl.slack : 0) + Theme.s3
    // T-0218: what stands at the far end of the line, whole or not at all. A key of a graph (SmLegend) is given with its
    // figures when the line has room for all of them beside the name, else with its names alone (`brief`, handed to each
    // by the page). A note made of parts (" · ") shows as many as fit, the first ones first ("931 GiB", not
    // "931 GiB · NV…"), and none when not even the first does.
    readonly property var kept: trail.children
    readonly property real keyW: {
        var w = 0, n = 0, i;
        for (i = 0; i < pnl.kept.length; i++) if (pnl.kept[i].visible) { w += pnl.kept[i].whole || pnl.kept[i].implicitWidth; n++; }
        return w + Math.max(0, n - 1) * trail.spacing;
    }
    readonly property bool brief: pnl.framed && !frame.fits(pnl.keyW)
    FontMetrics { id: noteM; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption }
    HoverHandler { id: pnlHov }
    implicitHeight: pnl.framed ? pnl.bodyY + inner.implicitHeight + pnl.pad : pnl.pad * 2 + head.height + Theme.s3 + inner.implicitHeight
    BoardFrame {
        id: frame
        anchors.fill: parent
        title: pnl.title
        note: Fit.whole(pnl.note, frame.noteRoom - 1, noteM)
        noteColor: pnl.noteColor
        lit: pnlHov.hovered || pnl.lit
        level: pnl.level
        capH: Math.max(Theme.lhLabel, head.implicitHeight, pnl.capMin)
        titleIndent: pnl.markIcon !== "" ? 24 + Theme.s3 : 0
        gapRight: trail.implicitWidth
    }
    RoseFace {
        visible: !pnl.framed
        asWell: true; roseRadius: Theme.rPlate
        anchors.fill: parent
        radius: Theme.r2
        color: Theme.soften(Theme.swaWashInk, Theme.aFaint)
        border.width: 1
        border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
    }
    RowLayout {
        id: head
        x: pnl.framed ? frame.lead : pnl.pad; y: pnl.framed ? 0 : pnl.pad
        width: parent.width - 2 * x
        height: pnl.framed ? frame.capH : Math.max(Theme.lhLabel, trail.implicitHeight)
        spacing: Theme.s3
        AppStage.Mark { visible: pnl.markIcon !== ""; size: 24; reach: 3; glow: 0.34; icon: pnl.markIcon; glyph: pnl.markGlyph; name: pnl.title }
        AppCap { Layout.fillWidth: true; label: pnl.title; opacity: pnl.framed ? 0 : 1 }      // the frame writes the name; this one only keeps the place, unseen
        Text {
            visible: pnl.note.length > 0 && !pnl.framed
            textFormat: Text.PlainText
            text: pnl.note
            color: pnl.noteColor
            font.family: Theme.swaNum
            font.pixelSize: Theme.tCaption
            font.features: ({ "tnum": 1 })
            renderType: Theme.textCrisp
            elide: Text.ElideRight
            Layout.maximumWidth: 260
        }
        RowLayout { id: trail; spacing: Theme.s2 }
    }
    ColumnLayout {
        id: inner
        x: pnl.pad
        y: pnl.framed ? pnl.bodyY : pnl.pad + head.height + Theme.s3
        width: parent.width - 2 * pnl.pad
        height: Math.max(0, pnl.height - y - (pnl.runOn ? 2 : pnl.pad))
        spacing: Theme.s3
    }
    Loader {
        active: pnl.scroll !== null
        x: pnl.width - pnl.pad
        y: inner.y + (pnl.scroll ? pnl.scroll.y : 0)
        sourceComponent: ScrollRail { flick: pnl.scroll; x: 0; y: 0; height: pnl.scroll ? pnl.scroll.height - (pnl.runOn ? pnl.pad - 2 : 0) : 0 }
    }
}
