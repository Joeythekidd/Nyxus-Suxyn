pragma ComponentBehavior: Bound
import QtQuick

// NotesLead (T-0218): what stands over a page of Notes on the black glass: up to three cards of the Board's, side by side,
// each with ONE large reading, a line about it and, where something is done in part, the system's one meter. It says what the
// app kit's strip of tiles (AppInst) said, and the other looks keep that strip.
//   cards   [{ title, note, big, unit, sub, meter: 0..1 (left out: no bar), level: 0 | 1 warm | 2 wrong }]
//   how many stand is the room's: a card is never narrower than `least`, so a small window keeps the first ones
// Every reading is one the window already has. Nothing moves in it and nothing is asked for.
Item {
    id: nl
    property var cards: []
    property int least: 176
    readonly property int shown: Math.max(1, Math.min(nl.cards.length, Math.floor((nl.width + Theme.s4) / (nl.least + Theme.s4))))
    readonly property real step: (nl.width + Theme.s4) / nl.shown
    readonly property int figH: Math.ceil(figM.height)
    readonly property int subH: Math.ceil(subM.height)
    implicitHeight: Theme.lhLabel + nl.figH + nl.subH + Theme.s3 + 3 + Theme.s5
    FontMetrics { id: figM; font.family: Theme.swaNum; font.pixelSize: Theme.tDisplay }
    FontMetrics { id: subM; font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1 }

    Repeater {
        model: nl.shown
        Item {
            id: card
            required property int index
            readonly property var c: nl.cards[card.index] || ({})
            readonly property bool metered: card.c.meter !== undefined && card.c.meter >= 0
            x: Math.round(card.index * nl.step)
            width: Math.max(0, Math.round((card.index + 1) * nl.step) - Theme.s4 - card.x)
            height: nl.height
            Accessible.role: Accessible.StaticText
            Accessible.name: [card.c.title, (card.c.big || "") + (card.c.unit ? " " + card.c.unit : ""), card.c.sub, card.c.note].filter(function (s) { return !!s; }).join(", ")
            HoverHandler { id: hov }
            FontMetrics { id: noteM; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption }
            BoardFrame {
                id: frame
                anchors.fill: parent
                title: card.c.title || ""
                // told whole or left out: the name comes first
                note: card.c.note && (card.c.keep || frame.fits(Math.ceil(noteM.advanceWidth(card.c.note)) + 1)) ? card.c.note : ""
                gapRight: 0
                level: card.c.level || 0
                noteColor: card.c.level === 2 ? Theme.lmBad : card.c.level === 1 ? Theme.lmHot : Theme.swaTextSoft
                lit: hov.hovered
            }
            Text {
                id: fig
                x: Theme.s6; y: frame.inset
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: card.c.big || "–"
                color: Theme.swaTextValue
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tDisplay; font.weight: Theme.swaHeroW(Font.DemiBold)
            }
            Text {
                visible: text !== ""
                anchors.baseline: fig.baseline
                x: fig.x + fig.implicitWidth + Theme.s3
                width: Math.max(0, card.width - x - Theme.s5)
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: card.c.unit || ""
                color: Theme.swaTextSoft
                font.family: Theme.fUi; font.pixelSize: Theme.tBody
                elide: Text.ElideRight
            }
            Text {
                x: Theme.s6; y: fig.y + nl.figH
                width: Math.max(0, card.width - 2 * Theme.s6)
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: card.c.sub || ""
                color: Theme.swaTextSoft
                font.family: Theme.fUi; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption + 1
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            MbBar {
                visible: card.metered
                x: Theme.s6; y: card.height - Theme.s5 + Theme.s1
                width: Math.max(0, card.width - 2 * Theme.s6); height: 3
                meter: true; trackH: 3
                value: card.metered ? card.c.meter : 0
            }
        }
    }
}
