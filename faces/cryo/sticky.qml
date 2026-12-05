// CRYO BANK · Note (widget themes, 2026-11-20). A frosted pane with
// condensation beads and slow drips down the edges, and a thin band of
// swirl fluid along the bottom. Mockup cyNote(); coordinates are the
// mockup's (layer space) in `m` at -6,-6.
//
// Host: the sticky chip — noteText, savedAt, noteEdited(text),
// faceEditing, motionOn. The editor here is a view of the chip's note:
// edits go back through host.noteEdited (the chip owns the file and the
// autosave); a change from disk refreshes the field only while it is not
// being typed in. Fixed height — it is a scroll area.
import QtQuick
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: 296

    readonly property bool motion: host ? host.motionOn === true : false
    readonly property string savedAt: host && host.savedAt ? host.savedAt : ""
    // The loader hands the host over after creation; seed the field then.
    onHostChanged: if (face.host && !edit.activeFocus) edit.text = face.host.noteText || ""

    FaceAmbient { id: amb; active: face.motion }

    FaceSlab { r: 12 }

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        // the frost, the beads, the drips, the band — all inside the pane
        Item {
            x: 7; y: 7; width: 334; height: 294
            clip: true
            Rectangle {
                anchors.fill: parent
                radius: 11
                gradient: Gradient {
                    GradientStop { position: 0; color: FaceKit.a(FaceKit.l5, 0.07) }
                    GradientStop { position: 1; color: FaceKit.a(FaceKit.l5, 0.02) }
                }
            }
            // condensation: painted once per look, never per frame
            Canvas {
                id: beads
                x: -7; y: -7; width: 348; height: 308
                readonly property bool magma: FaceKit.magma
                onMagmaChanged: requestPaint()
                onPaint: {
                    var ctx = getContext("2d");
                    ctx.reset();
                    var s = 11 >>> 0;
                    function r() { s = (Math.imul(s, 1664525) + 1013904223) >>> 0; return s / 4294967296; }
                    var pk = FaceKit.l6;
                    for (var i = 0; i < 70; i++) {
                        var edge = r(), x = edge < 0.5 ? 10 + r() * 30 : 308 + r() * 30, y = 50 + r() * 240, rad = 0.8 + r() * 2.2;
                        ctx.beginPath(); ctx.arc(x, y, rad, 0, Math.PI * 2);
                        ctx.fillStyle = Qt.rgba(pk.r, pk.g, pk.b, 0.08); ctx.fill();
                        ctx.fillStyle = Qt.rgba(1, 1, 1, 0.35);
                        ctx.fillRect(x - rad * 0.4, y - rad * 0.5, 1, 1);
                    }
                }
            }
            Repeater {
                model: 2
                Item {
                    required property int index
                    readonly property real dx: (index ? 326 : 18) - 7
                    readonly property real dy: 60 + ((amb.t * (6 + index * 3) + index * 90) % 220) - 7
                    Rectangle { x: Theme.px(parent.dx - 0.5); y: 53; width: 1; height: Math.max(0, parent.dy - 53); color: FaceKit.a(FaceKit.l6, 0.1) }
                    Rectangle {
                        x: Theme.px(parent.dx - 2.4); y: Theme.px(parent.dy - 2.4); width: Theme.px(4.8); height: Theme.px(4.8); radius: 2.4
                        color: FaceKit.a(FaceKit.l6, 0.3); antialiasing: true
                    }
                }
            }
            // the swirl band along the foot
            FaceFluid {
                x: 0; y: 277; width: 334; height: 17
                radius: 11; level: 12 / 17; amp: 3
                t: amb.t; seed: 5
                fluidTop: FaceKit.a(FaceKit.l5, 0.5)
                fluidMid: FaceKit.a(FaceKit.mix(FaceKit.l5, FaceKit.deep, 0.5), 0.65)
                fluidDeep: FaceKit.a(FaceKit.deep, 0.8)
                bg: "transparent"; glass: "transparent"; highlight: 0
            }
        }

        // ── head ────────────────────────────────────────────────────
        Rectangle { x: 22; y: 23; width: 7; height: 7; radius: 3.5; color: FaceKit.gold }
        FaceLabel {
            bx: 35; by: 30
            text: qsTr("NOTE"); fam: "tech"; px: 9; w: 700; color: FaceKit.dim; track: 2.4
        }
        FaceLabel {
            bx: 326; by: 30; align: "right"
            text: face.savedAt.length > 0 ? qsTr("Saved %1").arg(face.savedAt) : qsTr("Notes")
            fam: "num"; px: 9.5
            color: face.savedAt.length > 0 ? FaceKit.okDim : FaceKit.dim
            TapHandler { onTapped: Bus.openNotes() }
        }

        // ── the note ────────────────────────────────────────────────
        Flickable {
            id: flick
            x: 48
            y: 68 - edit.baselineOffset
            width: 252
            height: 278 - y
            clip: true
            interactive: contentHeight > height
            contentWidth: width
            contentHeight: edit.paintedHeight + 6

            TextEdit { renderType: Theme.textCrisp
                id: edit
                width: flick.width
                wrapMode: TextEdit.Wrap
                color: FaceKit.text
                font.family: FaceKit.fUi
                font.pixelSize: 13
                selectByMouse: true
                activeFocusOnPress: true
                selectionColor: FaceKit.a(FaceKit.l0, 0.28)
                onTextChanged: {
                    if (face.host && edit.activeFocus && face.host.noteText !== edit.text)
                        face.host.noteEdited(edit.text);
                }
                onCursorRectangleChanged: {
                    var r = edit.cursorRectangle;
                    if (r.y < flick.contentY) flick.contentY = r.y;
                    else if (r.y + r.height > flick.contentY + flick.height)
                        flick.contentY = r.y + r.height - flick.height;
                }
            }
            Text { renderType: Theme.textCrisp
                enabled: false
                visible: edit.text.length === 0 && !edit.activeFocus
                width: flick.width
                text: qsTr("Nothing noted. Click to write.")
                color: FaceKit.dim
                font.family: FaceKit.fUi
                font.italic: true
                font.pixelSize: 13
                wrapMode: Text.Wrap
            }
        }
    }

    Connections {
        target: face.host
        ignoreUnknownSignals: true
        function onNoteTextChanged() {
            if (!edit.activeFocus && edit.text !== face.host.noteText)
                edit.text = face.host.noteText;
        }
    }
    Binding {
        when: face.host !== null && face.host !== undefined
        target: face.host
        property: "faceEditing"
        value: edit.activeFocus
    }
}
