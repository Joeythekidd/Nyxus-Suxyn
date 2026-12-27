import QtQuick

// AskFrame.qml (T-0218): the wine line round a question.
//
// A dialog is a sheet of the layered glass, as it always was. On it, what is asked stands in the Board's frame: the
// question is set into the line like every card's name, but as it was written and at a heading's size, because it is a
// sentence and the first thing to read. What it is about stands inside; the answers stand under the frame.
//   `question`  the sentence                  `more`  something stands inside, under the question
//   `inLine`    the question is in the line. It is not when it is too long for one line, or when nothing else would
//               stand in the frame: then the line runs whole and the caller prints the question inside, wrapped.
// Black from the glass only, like the frame itself: in the other looks `inLine` is false and nothing is drawn.
BoardFrame {
    id: af
    property string question: ""
    property bool more: false
    readonly property bool inLine: af.on && af.more && af.question.indexOf("\n") < 0
                                   && Math.ceil(qm.advanceWidth) + 1 <= af.width - 2 * af.lead
    sentence: true
    pool: false
    title: af.inLine ? af.question : ""
    capH: Theme.lhHead
    TextMetrics { id: qm; text: af.question
        font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tHead; font.weight: Font.DemiBold }
}
