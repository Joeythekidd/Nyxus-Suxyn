pragma ComponentBehavior: Bound
// MediaEmpty: the Media app before there is music in it, or when the library could not be read (T-0258). A record out of its
// drawn sleeve, one sentence, and the one key that helps. Never empty shelves.
import QtQuick
import "MediaLib.js" as ML

Item {
    id: em
    property var app
    readonly property var a: em.app
    readonly property bool failed: em.a.loadTried && !em.a.loaded
    readonly property bool away: !em.failed && em.a.lib.away === true       // there was a music folder and it is gone: a drive that is not plugged in
    readonly property real s: Math.max(180, Math.min(em.width * 0.34, em.height * 0.62, 560))
    readonly property string where: { var f = em.a.lib.folderCfg || []; return f.length === 1 && (em.away || (em.a.lib.folders || []).length) ? ML.lastPart(f[0]) : ""; }       // a folder that never was is not named
    Row {
        anchors.centerIn: parent
        spacing: Math.round(em.s * 0.14)
        Item {
            width: Math.round(em.s * 1.5); height: em.s
            MediaDisc { x: Math.round(em.s * 0.5); y: Math.round(em.s * 0.01); width: Math.round(em.s * 0.98); height: width; title: "\u266a" }
            MediaCover { width: em.s; height: em.s; title: qsTr("Your music"); artist: "Nyxus" }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(240, Math.min(Math.max(430, em.s * 1.05), em.width - em.s * 1.64 - 60))
            spacing: Theme.s6
            Text {
                width: parent.width
                textFormat: Text.PlainText
                text: em.failed ? qsTr("Your library could not be read") : em.away ? qsTr("Your music folder is not there") : qsTr("Your music goes here")
                color: Theme.swaW
                font.family: Theme.fUiTitle; font.weight: Font.Light; font.letterSpacing: -1
                font.pixelSize: Math.round(Math.max(30, Math.min(52, em.s * 0.13)))
                wrapMode: Text.WordWrap; lineHeight: 0.98
                renderType: Theme.textCrisp
            }
            Text {
                width: parent.width
                textFormat: Text.PlainText
                text: em.failed ? qsTr("Nothing is lost: your files are where they were. Media asks again when you press the key.")
                    : em.away ? (em.where.length ? qsTr("%1 was not found. Is its drive plugged in? Nothing is lost: Media lists your songs again when the folder is back.").arg(em.where)
                                                 : qsTr("None of your music folders was found. Is their drive plugged in? Nothing is lost: Media lists your songs again when they are back."))
                    : em.where.length ? qsTr("No songs in %1 yet. Choose the folder that holds your music, or drop songs on this window.").arg(em.where)
                    : qsTr("Choose the folder that holds your music, or drop songs on this window. Media only reads it: your files stay as they are.")
                color: Theme.swaT1
                font.family: Theme.fUi; font.pixelSize: Theme.tHead
                wrapMode: Text.WordWrap; lineHeight: 1.12
                renderType: Theme.textCrisp
            }
            Row {
                spacing: Theme.s5
                Rectangle {
                    id: go
                    width: goT.implicitWidth + 44; height: 44; radius: 22
                    antialiasing: true
                    color: Theme.swaW
                    scale: goTap.pressed ? 0.97 : goHov.hovered ? 1.03 : 1
                    Behavior on scale { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                    function act() { if (em.failed || em.away) em.a.look(); else em.a.addLibraryFolder(); }
                    activeFocusOnTab: true
                    Keys.onReturnPressed: go.act()
                    Keys.onSpacePressed: go.act()
                    Accessible.role: Accessible.Button
                    Accessible.name: goT.text
                    Accessible.onPressAction: go.act()
                    Text { id: goT; anchors.centerIn: parent; textFormat: Text.PlainText; text: em.failed || em.away ? (em.a.loading || em.a.looking ? qsTr("Reading…") : qsTr("Try again")) : qsTr("Add music folder"); color: Theme.swaOnyx; font.family: Theme.fUi; font.pixelSize: Theme.tHead; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                    FocusRing { anchors.fill: parent; anchors.margins: -4; radius: 26; active: go.activeFocus }
                    HoverHandler { id: goHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: goTap; onTapped: go.act() }
                }
                MediaKey { visible: em.away; anchors.verticalCenter: parent.verticalCenter; box: 40; word: qsTr("Add music folder"); onTapped: em.a.addLibraryFolder() }
                MediaKey { visible: !em.away; anchors.verticalCenter: parent.verticalCenter; box: 40; word: qsTr("Play files…"); onTapped: em.a.pick("files") }
            }
        }
    }
}
