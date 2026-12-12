// MONOLITH · Note (widget themes, 2026-11-20). Your note on engraved stone:
// a huge faint NOTE cut beneath the text and a ruler rail down the left
// edge. Mockup moNote(); mockup coordinates via `m`.
//
// The editor is this face's own TextEdit; the chip stays the single owner
// of the file and the save: the face seeds from host.noteText, hands every
// user edit to host.noteEdited(), and tells the chip it holds the keys via
// host.faceEditing (the chip's focus grab reads it).
import QtQuick
import "../.."
import "."

Item {
    id: face
    property var host: null
    implicitHeight: 296

    readonly property bool motion: host ? host.motionOn === true : false
    readonly property string saved: host ? host.savedAt || "" : ""
    // The host arrives after the face completes (Loader.onLoaded), so seed
    // on both.
    function seed() {
        if (!face.host || edit.activeFocus) return;
        edit.seeding = true;
        edit.text = face.host.noteText || "";
        edit.seeding = false;
    }
    onHostChanged: face.seed()

    FaceAmbient { id: amb; active: face.motion }

    FaceSlab { r: 4 }

    // the engraving
    Item {
        anchors.fill: parent
        anchors.margins: 1
        clip: true
        Text {
            renderType: Theme.textCrisp
            x: 10 - 7   // mockup 10, card = -6, margin 1
            y: 292 - 7 - baselineOffset   // mockup baseline 292
            text: "NOTE"
            font.family: FaceKit.fTech
            font.weight: 900
            font.pixelSize: 118
            fontSizeMode: Text.HorizontalFit
            width: 318
            minimumPixelSize: 40
            color: FaceKit.a(FaceKit.l4, 0.05)
            style: Text.Outline
            styleColor: FaceKit.a(FaceKit.l4, 0.22)
        }
    }

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        RailRuler { y0: 20; y1: 296 }

        FaceLabel {
            bx: 30; by: 30; text: qsTr("NOTE")
            fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 3
        }
        Rectangle { x: 73; y: 24; width: 6; height: 6; radius: 3; color: FaceKit.gold; antialiasing: true }
        FaceLabel {
            id: trail
            bx: 326; by: 30; align: "right"
            text: face.saved !== "" ? qsTr("SAVED %1").arg(face.saved).toUpperCase() : qsTr("NOTES")
            fam: "tech"; px: 7.5; w: 700; track: 1.2
            color: face.saved !== "" ? FaceKit.okDim : FaceKit.dim
            TapHandler { onTapped: Bus.openNotes() }
        }
        Rectangle { x: 30; y: 40; width: 296; height: 1; color: FaceKit.a(FaceKit.seam, 0.4) }

        Flickable {
            id: flick
            x: 30; y: 55
            width: 290; height: 230
            clip: true
            interactive: contentHeight > height
            contentWidth: width
            contentHeight: edit.paintedHeight + 6
            TextEdit {
                renderType: Theme.textCrisp
                id: edit
                width: flick.width
                wrapMode: TextEdit.Wrap
                color: FaceKit.text
                font.family: FaceKit.fUi
                font.pixelSize: 13
                selectByMouse: true
                activeFocusOnPress: true
                selectionColor: FaceKit.a(FaceKit.l0, 0.28)
                property bool seeding: false
                Component.onCompleted: face.seed()
                onTextChanged: {
                    if (!edit.seeding && face.host && face.host.noteText !== edit.text)
                        face.host.noteEdited(edit.text);
                }
                Text {
                    renderType: Theme.textCrisp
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

        FaceLabel {
            bx: 30; by: 296
            text: qsTr("%1 CH · %2 LN").arg(edit.text.length)
                  .arg(edit.text.length ? edit.text.split("\n").length : 0)
            fam: "tech"; px: 6.8; w: 500; color: FaceKit.dim; track: 1.2
        }
    }

    Connections {
        target: face.host
        ignoreUnknownSignals: true
        function onNoteTextChanged() {
            if (!edit.activeFocus && face.host && edit.text !== face.host.noteText) {
                edit.seeding = true;
                edit.text = face.host.noteText;
                edit.seeding = false;
            }
        }
    }
    Binding {
        target: face.host
        property: "faceEditing"
        value: edit.activeFocus
        when: face.host !== null
    }
}
