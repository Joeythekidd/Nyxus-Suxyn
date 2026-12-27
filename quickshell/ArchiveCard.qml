pragma ComponentBehavior: Bound
// ArchiveCard — the Archive app's sheet frame (New archive, Extract to, Properties, New folder).
//
// The same scrim + floating glass card as appkit/AskSheet (StartSlab floor at r3, seam, the
// openRise slide), but it carries any controls: a title + one-line subtitle, the caller's content,
// then a button row the caller fills (`buttons:`). Esc or a click on the scrim cancels; Enter
// accepts unless a control inside used it. While it is up it swallows every other key, so nothing
// leaks to the list behind it.
//
//   ArchiveCard { shown: win.sheet === "mkdir"; title: qsTr("New folder"); onCancelled: ...; onAccepted: ...
//       SetField { ... }
//       buttons: [ SetButton { text: qsTr("Create"); primary: true; small: true; onClicked: ... } ] }
//
// card-stage (T-0109): the card opens on a small stage of its own. A crest (`icon`, the archive's box unless the caller
// names another; "" for none) stands beside the title on a pool of plum, a plum hairline runs along the top of the card
// and is gone before the corners, a seam parts the head from the controls, and the card settles into place as it rises.
// All of it is printed on the card's one slab: no second surface.
import QtQuick
import QtQuick.Layouts

FocusScope {
    id: card
    property bool shown: false
    property string title: ""
    property string subtitle: ""
    property real cardW: Theme.wDialog
    default property alias content: body.data
    property alias buttons: btnRow.data
    property string cancelText: qsTr("Cancel")
    property string icon: "box"         // the crest beside the title ("" = no crest)
    signal cancelled()
    signal accepted()

    property real _p: shown ? 1 : 0
    Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.OutCubic } }
    visible: _p > 0.01
    enabled: shown
    z: 80
    focus: shown
    onShownChanged: if (shown) Qt.callLater(function () { card.forceActiveFocus(); })

    Keys.onEscapePressed: function (ev) { card.cancelled(); ev.accepted = true; }
    Keys.onReturnPressed: function (ev) { card.accepted(); ev.accepted = true; }
    Keys.onEnterPressed: function (ev) { card.accepted(); ev.accepted = true; }
    Keys.onPressed: function (ev) { ev.accepted = true; }      // a modal swallows every other key

    Rectangle {
        anchors.fill: parent
        opacity: card._p
        color: Theme.soften(Theme.swaVoid, 0.72)
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: card.cancelled() }
    }
    Item {
        id: frame
        anchors.centerIn: parent
        anchors.verticalCenterOffset: (1 - card._p) * Theme.openRisePx
        opacity: card._p
        width: Math.min(parent.width - 2 * Theme.s5, card.cardW)
        height: Math.min(parent.height - 2 * Theme.s5, col.implicitHeight + 2 * Theme.s6)
        scale: 0.985 + 0.015 * card._p                 // it settles as it rises (the same clock as the fade)
        readonly property bool lit: frameHov.hovered
        HoverHandler { id: frameHov }
        StartSlab {
            anchors.fill: parent
            cornerRadius: Theme.r3
            floorOn: true
            floorAlpha: Theme.floorAlpha
            seam: true
        }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
        // the plum hairline along the top of the card: velvet where it starts, the light in the middle, gone at the corners
        Rectangle {
            id: cardHairline
            x: Theme.r3
            width: parent.width - 2 * Theme.r3
            height: 1
            opacity: frame.lit ? 0.9 : 0.55
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.soften(Theme.swaPlumLit, 0) }
                GradientStop { position: 0.3; color: Theme.soften(Theme.swaPlumLit, 0.7) }
                GradientStop { position: 0.6; color: Theme.mbA(0.5) }
                GradientStop { position: 1.0; color: Theme.mbA(0) }
            }
            Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
        }
        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: Theme.s6
            spacing: Theme.s4
            RowLayout {
                id: cardHead
                Layout.fillWidth: true
                spacing: Theme.s4
                // the crest: the glyph of what this card is about, on a pool of plum
                Item {
                    id: cardCrest
                    visible: card.icon.length > 0
                    Layout.alignment: Qt.AlignTop
                    Layout.preferredWidth: 36; Layout.preferredHeight: 36
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: Theme.soften(Theme.swaPlumLit, frame.lit ? 0.18 : 0.10)
                        border.width: Theme.hair
                        border.color: Theme.soften(Theme.swaPlumLit, frame.lit ? 0.50 : 0.30)
                        Behavior on color { ColorAnimation { duration: Theme.durHover } }
                    }
                    // T-0171: the archive's box and a folder are things, and wear their picture; a verb (extract, details) keeps its mark
                    LookIcons.Art { id: crestArt; visible: crestArt.drawn; anchors.centerIn: parent; size: 20; name: card.icon === "box" || card.icon === "" ? "application-x-archive" : card.icon === "folder" ? "folder" : "" }
                    NyxIcon { visible: !crestArt.drawn; anchors.centerIn: parent; name: card.icon.length ? card.icon : "box"; size: 18; color: Theme.swaTextValue }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s1
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: card.title
                        color: Theme.swaTextValue
                        font.family: Theme.fUi; font.pixelSize: Theme.tHead; font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        visible: card.subtitle.length > 0
                        textFormat: Text.PlainText
                        text: card.subtitle
                        color: Theme.swaTextSoft
                        font.family: Theme.fUi; font.pixelSize: Theme.tBody
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                    }
                }
            }
            // the seam under the head: the controls start on their own line of the card
            Rectangle {
                id: cardSeam
                Layout.fillWidth: true
                implicitHeight: Theme.hair
                color: FaceKit.instLineSoft
            }
            ColumnLayout {
                id: body
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.s4
            }
            RowLayout {
                id: btnRow
                Layout.fillWidth: true
                Layout.topMargin: Theme.s2
                spacing: Theme.s4
                Item { Layout.fillWidth: true }
                SetButton { text: card.cancelText; small: true; ghost: true; onClicked: card.cancelled() }
            }
        }
    }
}
