// ORRERY · Note (widget themes, 2026-11-20). Mockup orNote(). Field notes
// on a star chart: faint stars and one constellation behind the text, a
// star bullet for every line.
//
// Host: the sticky chip — noteText, savedAt, noteEdited(), faceEditing.
// The editor here writes through the chip's one debounced save; the file
// stays the single store and the chip's FileView stays its single reader.
import QtQuick
import QtQuick.Shapes
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: 296

    readonly property bool motion: host ? host.motionOn === true : false
    FaceAmbient { id: amb; active: face.motion }

    FaceSlab {}

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        FaceStars {
            x: 8; y: 8; width: 332; height: 292
            seed: 55; count: 60; hardN: 3
            t: amb.t; twinkle: face.motion
        }
        Shape {
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: FaceKit.a(FaceKit.l5, 0.18); strokeWidth: 0.8; fillColor: "transparent"   // pixel-lint: vector — curved or diagonal stroke: the width is a weight, not a grid edge
                PathPolyline { path: [Qt.point(236, 70), Qt.point(262, 96), Qt.point(300, 88), Qt.point(312, 130), Qt.point(276, 150), Qt.point(262, 96)] }
            }
        }
        Repeater {
            model: [[236, 70], [262, 96], [300, 88], [312, 130], [276, 150]]
            Rectangle {
                required property var modelData
                x: modelData[0] - 1; y: modelData[1] - 1; width: 2; height: 2
                color: FaceKit.a(FaceKit.l6, 0.6)
            }
        }

        // head
        Rectangle { x: 22; y: 23; width: 7; height: 7; radius: 3.5; color: FaceKit.gold; antialiasing: true }
        FaceLabel {
            bx: 35; by: 30
            text: qsTr("FIELD NOTES")
            fam: "tech"; px: 9; w: 700; color: FaceKit.dim; track: 2.4
        }
        FaceLabel {
            bx: 326; by: 30; align: "right"
            text: face.host && face.host.savedAt ? qsTr("Saved %1").arg(face.host.savedAt) : qsTr("Notes")
            fam: "num"; px: 9.5
            color: face.host && face.host.savedAt ? FaceKit.okDim : FaceKit.dim
            TapHandler { onTapped: Bus.openNotes() }
        }
        Rectangle { x: 22; y: 40; width: 304; height: 1; color: FaceKit.a(FaceKit.seam, 0.35) }

        // the page
        Flickable {
            id: flick
            x: 22; y: 48
            width: 304; height: face.height - 48
            clip: true
            interactive: contentHeight > height
            contentWidth: width
            contentHeight: edit.paintedHeight + 8
            ScrollRail { flick: flick }

            // a star bullet per line
            Repeater {
                model: edit.text.length > 0 ? edit.lineCount : 0
                Item {
                    required property int index
                    readonly property real pitch: edit.lineCount > 0 ? edit.paintedHeight / edit.lineCount : 17
                    readonly property real by: edit.y + index * pitch + pitch * 0.72
                    Rectangle { x: 2; y: parent.by - 5; width: 1; height: 5; color: FaceKit.l5 }
                    Rectangle { x: 0; y: parent.by - 3; width: 5; height: 1; color: FaceKit.l5 }
                }
            }
            TextEdit { renderType: Theme.textCrisp
                id: edit
                x: 14; y: 4
                width: flick.width - 14
                wrapMode: TextEdit.Wrap
                color: FaceKit.text
                font.family: FaceKit.fUi
                font.pixelSize: 13
                selectByMouse: true
                activeFocusOnPress: true
                selectionColor: FaceKit.a(FaceKit.l0, 0.28)
                Component.onCompleted: edit.text = face.host ? face.host.noteText : ""
                onTextChanged: if (edit.activeFocus && face.host) face.host.noteEdited(edit.text)
                Text { renderType: Theme.textCrisp
                    anchors.fill: parent
                    enabled: false
                    visible: edit.text.length === 0 && !edit.activeFocus
                    text: qsTr("Nothing noted. Click to write.")
                    color: FaceKit.dim
                    font.family: FaceKit.fUi
                    font.italic: true
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                }
            }
        }
    }
    Connections {
        target: face.host
        ignoreUnknownSignals: true
        function onNoteTextChanged() {
            if (!edit.activeFocus && face.host && edit.text !== face.host.noteText)
                edit.text = face.host.noteText;
        }
    }
    onHostChanged: if (host && !edit.activeFocus) edit.text = host.noteText
    Binding {
        target: face.host
        property: "faceEditing"
        value: edit.activeFocus
        when: face.host !== null
    }
}
