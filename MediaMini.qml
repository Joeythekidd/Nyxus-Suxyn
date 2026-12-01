pragma ComponentBehavior: Bound
// MediaMini — the mini player (app/media 2026-11-30): a small window of its
// own (own size key, so it never overwrites the big window's remembered size)
// with the cover, the song, the transport and seek bar, the line being sung
// (or what plays next), the heart, mute and a way back to the full window.
//   Ctrl+M in Media opens it · the expand button / Esc / Ctrl+M go back
import Quickshell
import QtQuick
import QtQuick.Layouts
import "MediaLib.js" as ML

AppWindow {
    id: mini
    property var app
    readonly property var a: mini.app
    titleText: qsTr("Media")
    subtitleText: mini.a && mini.a.shownTitle.length ? mini.a.shownTitle : qsTr("Mini player")
    iconName: "nyxus-media"
    sizeKey: "nyxus-media-mini"
    escCloses: false
    open: !!mini.a && mini.a.mini && Bus.mediaOpen
    onDismissed: { mini.a.mini = false; Bus.mediaOpen = false; }
    implicitWidth: 540
    implicitHeight: 214
    minimumSize: Qt.size(440, 190)

    Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: function (ev) {
            var ctrl = (ev.modifiers & Qt.ControlModifier) !== 0;
            if (ev.key === Qt.Key_Escape || (ctrl && ev.key === Qt.Key_M)) { mini.a.setMini(false); ev.accepted = true; }
            else ev.accepted = mini.a.onKey(ev);
        }
        ColumnLayout {
            anchors.fill: parent
            spacing: Theme.s3
            MediaDeck {
                Layout.fillWidth: true
                app: mini.a
                compact: true
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.s3
                MediaGlyph {
                    name: mini.a.lyricIdx >= 0 ? "lyrics" : "queue"
                    size: 15
                    color: Theme.textDim
                }
                Text {
                    Layout.fillWidth: true
                    text: mini.a.lyricIdx >= 0 ? String(mini.a.lyricRows[mini.a.lyricIdx][1] || "")
                        : (mini.a.upNext.length ? qsTr("Next: %1 — %2").arg(mini.a.upNext[0].title).arg(mini.a.upNext[0].artist || qsTr("Unknown artist"))
                        : qsTr("Nothing after this one"))
                    color: mini.a.lyricIdx >= 0 ? Theme.text : Theme.textMuted
                    font.family: mini.a.lyricIdx >= 0 ? Theme.fUiTitle : Theme.fUi
                    font.pixelSize: Theme.tBody
                    font.weight: mini.a.lyricIdx >= 0 ? Font.DemiBold : Font.Normal
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                }
                Item {
                    visible: !!mini.a.curTrack && !mini.a.curTrack.stream
                    implicitWidth: 30; implicitHeight: 30
                    readonly property bool on: mini.a.curTrack ? mini.a.lovedOf(mini.a.curTrack) : false
                    MediaGlyph { anchors.centerIn: parent; name: parent.on ? "heart-fill" : "heart"; size: 16; color: parent.on ? Theme.copper : Theme.textMuted }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: mini.a.love([mini.a.curPath], !parent.on) }
                }
                Item {
                    implicitWidth: 30; implicitHeight: 30
                    MediaGlyph { anchors.centerIn: parent; name: mini.a.muted ? "mute" : "vol"; size: 16; color: mini.a.muted ? Theme.copperGlow : Theme.textMuted }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: mini.a.toggleMute() }
                    WheelHandler { onWheel: function (w) { mini.a.setVolume(mini.a.volume + (w.angleDelta.y > 0 ? 5 : -5)); } }
                }
                Item {
                    implicitWidth: 30; implicitHeight: 30
                    MediaGlyph { anchors.centerIn: parent; name: "expand"; size: 16; color: exHov.hovered ? Theme.tealGlow : Theme.textMuted }
                    HoverHandler { id: exHov; cursorShape: Qt.PointingHandCursor }
                    SetTooltip { visible: exHov.hovered; side: "above"; text: qsTr("Back to the full window (Esc)"); y: -height - 6; z: 100 }
                    TapHandler { onTapped: mini.a.setMini(false) }
                }
            }
        }
    }
}
