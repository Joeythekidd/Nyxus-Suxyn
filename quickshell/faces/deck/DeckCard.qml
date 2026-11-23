// ENGINEERING DECK · the card: a chamfered slab plus corner brackets
// (mockup deckCard() / drawDeck()). `full` brackets all four corners (vitals).
import QtQuick
import "../.."

Item {
    id: card
    property real cut: 14
    property real len: 10
    property bool full: false
    anchors.fill: parent
    FaceGround { cut: card.cut }
    // brackets in layer coordinates (card is at layer +6)
    Item {
        x: -6; y: -6
        width: card.width + 12; height: card.height + 12
        readonly property real h: card.height + 12
        Bracket { bx: 14; by: 30; dx: 1; dy: 1; len: card.len; visible: card.full }
        Bracket { bx: 334; by: 14; dx: -1; dy: 1; len: card.len }
        Bracket { bx: 14; by: parent.h - (card.full ? 14 : 14); dx: 1; dy: -1; len: card.len }
        Bracket { bx: 334; by: parent.h - 30; dx: -1; dy: -1; len: card.len; visible: card.full }
    }
}
