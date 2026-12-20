// INSTRUMENT · Sticky — a note on a RULED BASELINE: 24 px lines, one hairline
// under each, 14 px text that sits on them. The TextEdit is the same one the
// classic note uses through the host (noteText / noteEdited / faceEditing).
import QtQuick
import QtQuick.Layouts
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: wi.implicitHeight

    readonly property int lines: 5
    // TextEdit has no fixed line height, so the baseline rule follows the
    // font's own line pitch (whole device pixels) and the text sits on it.
    FontMetrics { id: fm; font: edit.font }
    readonly property real pitch: Math.max(16, Math.ceil(fm.lineSpacing * Theme.dpr) / Theme.dpr)

    WidgetInst {
        id: wi
        anchors.fill: parent
        head: qsTr("Sticky")
        pill: face.host && face.host.savedAt ? qsTr("Saved %1").arg(face.host.savedAt) : qsTr("Note")
        level: face.host && face.host.savedAt ? 0 : -1

        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: Theme.up4(face.lines * face.pitch)
            clip: true
            // ruled baseline: one hairline at the foot of each 24 px line
            Repeater {
                model: face.lines
                Rectangle {
                    required property int index
                    width: parent.width; height: Theme.hair
                    y: (index + 1) * face.pitch - Theme.hair
                    color: FaceKit.instLineSoft
                }
            }
            Flickable {
                id: flick
                anchors.fill: parent
                contentWidth: width
                contentHeight: Math.max(height, Math.ceil(edit.paintedHeight / face.pitch) * face.pitch)
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                TextEdit {
                    renderType: Theme.textCrisp
                    id: edit
                    width: flick.width
                    wrapMode: TextEdit.Wrap
                    color: FaceKit.text
                    font.family: FaceKit.fUi
                    font.pixelSize: 14
                    // lineHeight 24 px, top padding so glyphs sit above the rule
                    textFormat: TextEdit.PlainText
                    selectByMouse: true
                    activeFocusOnPress: true
                    selectionColor: FaceKit.a(FaceKit.instAcc, 0.32)
                    Component.onCompleted: edit.text = face.host ? face.host.noteText : ""
                    onTextChanged: if (edit.activeFocus && face.host) face.host.noteEdited(edit.text)
                    Text {
                        renderType: Theme.textCrisp
                        anchors.fill: parent
                        enabled: false
                        visible: edit.text.length === 0 && !edit.activeFocus
                        text: qsTr("Nothing noted. Click to write.")
                        color: FaceKit.instDim
                        font.family: FaceKit.fUi; font.italic: true; font.pixelSize: 14
                    }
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
