// ENGINEERING DECK · Note (widget themes, 2026-11-20). Mockup dkNote():
// ENGINEER'S NOTES — monospaced, numbered lines, a block caret, and a
// status footer (line, characters, encoding). The text is the sticky file:
// seeded from host.noteText, every edit handed back through
// host.noteEdited(), and the chip's own debounce writes the file. The
// header opens the Notes app.
import QtQuick
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: 296

    readonly property bool motion: host ? host.motionOn === true : false
    readonly property string saved: host && host.savedAt ? host.savedAt : ""

    FaceAmbient { id: amb; active: face.motion }
    readonly property real rowH: Math.max(14, fm.lineSpacing)
    readonly property int rows: Math.floor((236 - 4) / rowH)

    function hydrate() {
        if (!face.host || edit.activeFocus) return;
        var t = face.host.noteText || "";
        if (edit.text !== t) edit.text = t;
    }
    onHostChanged: hydrate()
    Connections {
        target: face.host
        ignoreUnknownSignals: true
        function onNoteTextChanged() { face.hydrate(); }
    }
    Binding {
        target: face.host
        property: "faceEditing"
        value: edit.activeFocus
        when: face.host !== null
    }

    DeckCard { cut: 14 }

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        // header: gold pip + ENGINEER'S NOTES (opens Notes)
        Item {
            x: 18; y: 18; width: 170; height: 18
            Rectangle { x: 4; y: 5; width: 7; height: 7; radius: 3.5; color: FaceKit.gold }
            FaceLabel { bx: 17; by: 12; text: qsTr("ENGINEER'S NOTES"); fam: "tech"; px: 8; w: 700; color: FaceKit.dim; track: 2 }
            TapHandler { onTapped: Bus.openNotes() }
        }
        FaceLabel {
            bx: 326; by: 30; align: "right"
            text: face.saved.length > 0 ? qsTr("SAVED %1").arg(face.saved) : qsTr("BUFFER EMPTY")
            fam: "num"; px: 8.5; color: face.saved.length > 0 ? FaceKit.okDim : FaceKit.dim
        }
        Rectangle { x: 22; y: 40; width: 304; height: 1; color: FaceKit.a(FaceKit.seam, 0.45) }

        Flickable {
            id: flick
            x: 18; y: 44
            width: 312; height: 236
            clip: true
            contentWidth: width
            contentHeight: Math.max(height, 16 + Math.max(face.rows, edit.lineCount) * face.rowH)
            interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds

            // line numbers + gutter rule, one per 20 px row
            Repeater {
                model: Math.max(face.rows, edit.lineCount)
                Item {
                    required property int index
                    readonly property real ry: 16 + index * face.rowH     // baseline, flick space
                    FaceLabel { bx: 4; by: parent.ry; text: FaceKit.pad2(parent.index + 1); fam: "num"; px: 9; color: FaceKit.a(FaceKit.dim, 0.7) }
                    Rectangle { x: 22; y: parent.ry - 12; width: 1; height: 18; color: FaceKit.a(FaceKit.seam, 0.25) }
                }
            }
            TextEdit {
                renderType: Theme.textCrisp
                id: edit
                x: 30
                // first baseline on row 1 (flick y 16). TextEdit has no
                // fixed line height, so the gutter follows the font's own
                // line spacing rather than the mockup's 20 px rows.
                y: 16 - fm.ascent
                width: 270
                wrapMode: TextEdit.Wrap
                color: FaceKit.text
                font.family: FaceKit.fNum
                font.pixelSize: 11
                selectByMouse: true
                activeFocusOnPress: true
                selectionColor: FaceKit.a(FaceKit.l0, 0.28)
                cursorDelegate: Rectangle {
                    width: 6; height: 12
                    color: FaceKit.l5
                }
                onTextChanged: {
                    if (face.host && edit.activeFocus && face.host.noteText !== edit.text)
                        face.host.noteEdited(edit.text);
                }
                FontMetrics { id: fm; font: edit.font }
            }
            FaceLabel {
                id: ph
                visible: edit.text.length === 0 && !edit.activeFocus
                bx: 30; by: 16
                text: qsTr("> click to write"); fam: "num"; px: 11; color: FaceKit.dim
            }
            Rectangle {
                visible: ph.visible && (!face.motion || Math.sin(amb.t * 6) > 0)
                x: 30 + ph.width + 3; y: 6
                width: 6; height: 12
                color: FaceKit.l5
            }
        }

        FaceLabel {
            bx: 326; by: 290; align: "right"
            text: qsTr("LN %1 · %2 CH · UTF-8").arg(edit.text.length > 0 ? edit.lineCount : 1).arg(edit.text.length)
            fam: "tech"; px: 7; w: 500; color: FaceKit.a(FaceKit.dim, 0.75); track: 1.4
        }
    }
}
