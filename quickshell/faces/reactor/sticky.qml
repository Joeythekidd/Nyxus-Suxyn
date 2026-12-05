// REACTOR CORE · Note (widget themes, 2026-11-20). The note on a reactor
// plate: faint containment arcs turn slowly in the corner while the text
// stays on dark ruled glass. Mockup rxNote().
//
// The editor is this face's own TextEdit; the chip still owns the file and
// the save debounce. Edits go out through host.noteEdited(); a change on
// disk comes back through host.noteText and only lands while the field is
// not being typed in (the classic chip's hydrate rule).
import QtQuick
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: 296

    readonly property bool motion: host ? host.motionOn === true : false
    readonly property string savedAt: host && host.savedAt ? host.savedAt : ""

    FaceAmbient { id: amb; active: face.motion }

    FaceSlab {}

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        // the corner: bloom + four containment arcs (full dashed circles about
        // the corner, rotated, clipped to the plate — only their quarter shows)
        Item {
            x: 7; y: 7; width: 334; height: 294
            clip: true
            FaceDisc {
                cx: 336 - 7; cy: 300 - 7; radius: 150; mid: 0.6
                c0: FaceKit.a(FaceKit.l0, 0.12); c1: FaceKit.a(FaceKit.l0, 0.036); c2: FaceKit.a(FaceKit.l0, 0)
            }
            Repeater {
                model: 4
                RxSpin {
                    id: ring
                    required property int index
                    readonly property real r: 50 + index * 26
                    readonly property real dashLen: 4 + index
                    cx: 336 - 7; cy: 300 - 7
                    rotation: (index % 2 ? 1 : -1) * amb.t * (5 + index * 2) / r * 180 / Math.PI
                    FaceArc {
                        layer.enabled: true; layer.textureSize: Theme.texSize(width, height); layer.smooth: true
                        x: -ring.r - 4; y: -ring.r - 4; width: 2 * ring.r + 8; height: width
                        cx: ring.r + 4; cy: ring.r + 4; r: ring.r; lw: 2; a0: 0; sweep: 360
                        n: Math.round(2 * Math.PI * ring.r / (ring.dashLen + 6))
                        gapDeg: 6 / ring.r * 180 / Math.PI
                        frac: 1; on: FaceKit.a(FaceKit.l5, 0.22 - ring.index * 0.04); off: "transparent"
                    }
                }
            }
        }

        Rectangle { x: 22; y: 23; width: 7; height: 7; radius: 3.5; color: FaceKit.gold }
        FaceLabel { bx: 35; by: 30; text: qsTr("NOTE"); fam: "tech"; px: 9; w: 700; color: FaceKit.dim; track: 2.4 }
        FaceLabel {
            bx: 326; by: 30; align: "right"
            text: face.savedAt !== "" ? qsTr("Saved %1").arg(face.savedAt) : qsTr("Notes")
            fam: "num"; px: 9.5; color: face.savedAt !== "" ? FaceKit.okDim : FaceKit.dim
            TapHandler { enabled: face.savedAt === ""; onTapped: Bus.openNotes() }
        }
        Rectangle { x: 22; y: 40; width: 304; height: 1; color: FaceKit.a(FaceKit.seam, 0.45) }

        Flickable {
            id: flick
            x: 22; y: 50; width: 304; height: 244
            clip: true
            interactive: contentHeight > height
            contentWidth: width
            contentHeight: Math.max(height, edit.y + edit.paintedHeight + 8)

            readonly property real ls: fm.lineSpacing
            FontMetrics { id: fm; font: edit.font }

            // the ruled lines, at the editor's own line pitch
            Repeater {
                model: Math.max(Math.ceil(flick.height / flick.ls) + 1, edit.lineCount + 2)
                Rectangle {
                    required property int index
                    x: 0; width: 304; height: 1
                    y: edit.y + (index + 1) * flick.ls + 2
                    color: FaceKit.a(FaceKit.seam, 0.18)
                }
            }

            TextEdit { renderType: Theme.textCrisp
                id: edit
                x: 0; y: 4
                width: 300
                wrapMode: TextEdit.Wrap
                color: FaceKit.text
                font.family: FaceKit.fUi
                font.pixelSize: 13
                selectByMouse: true
                activeFocusOnPress: true
                selectionColor: FaceKit.a(FaceKit.l0, 0.28)
                property bool _seeding: false
                Component.onCompleted: { edit._seeding = true; edit.text = face.host ? face.host.noteText : ""; edit._seeding = false; }
                onTextChanged: {
                    if (!edit._seeding && face.host && face.host.noteText !== edit.text)
                        face.host.noteEdited(edit.text);
                }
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

    onHostChanged: {
        if (host && !edit.activeFocus) {
            edit._seeding = true;
            edit.text = host.noteText;
            edit._seeding = false;
        }
    }
    Connections {
        target: face.host
        ignoreUnknownSignals: true
        function onNoteTextChanged() {
            if (!edit.activeFocus && edit.text !== face.host.noteText) {
                edit._seeding = true;
                edit.text = face.host.noteText;
                edit._seeding = false;
            }
        }
    }
    Binding {
        when: face.host !== null
        target: face.host
        property: "faceEditing"
        value: edit.activeFocus
    }
}
