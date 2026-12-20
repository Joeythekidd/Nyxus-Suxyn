// INSTRUMENT · Now playing — art, title / artist + position, a progress pip
// bar, the pip spectrum and transport. The spectrum binds to Beat only while
// playing; nothing else animates. Same host properties as the classic chip.
import QtQuick
import QtQuick.Layouts
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: wi.implicitHeight

    readonly property var md: host ? host.media : null
    readonly property bool playing: md !== null && md.playing === true
    readonly property bool timeline: host ? host.hasTimeline === true : false
    readonly property real frac: host && host.hasTimeline ? host.frac : 0

    WidgetInst {
        id: wi
        anchors.fill: parent
        head: face.md && face.md.sourceLabel.length > 0 ? face.md.sourceLabel : qsTr("Now playing")
        pill: face.playing ? qsTr("Playing") : qsTr("Paused")
        level: face.playing ? 0 : -1

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s5
            Item {
                Layout.preferredWidth: 64; Layout.preferredHeight: 64
                SetEtch { mx: Theme.mx; anchors.fill: parent; cut: 8; cutBR: 8; fill: Theme.void_ }
                Image {
                    anchors.fill: parent; anchors.margins: 1
                    visible: status === Image.Ready
                    source: face.host ? face.host.artSource : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: 128; sourceSize.height: 128
                }
                NyxIcon { anchors.centerIn: parent; name: "music"; size: 24; color: FaceKit.instDim }
                TapHandler { onTapped: Bus.openMedia() }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: face.md && face.md.displayTitle.length > 0 ? face.md.displayTitle : qsTr("Nothing playing")
                    elide: Text.ElideRight
                    font.family: FaceKit.fUi
                    font.pixelSize: Theme.typePx(16); font.weight: Font.DemiBold
                    color: FaceKit.text
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: (face.md ? face.md.displaySubtitle : "")
                          + (face.timeline && face.host ? "  ·  " + face.host.fmt(face.host.posSec) + " / " + face.host.fmt(face.host.lenSec) : "")
                    elide: Text.ElideRight
                    font.family: FaceKit.fNum; font.pixelSize: Theme.typePx(12); color: FaceKit.instMuted
                }
            }
        }
        SetPips {
            Layout.fillWidth: true
            visible: face.timeline
            frac: face.frac
            MouseArea {
                anchors.fill: parent
                enabled: face.md !== null && face.md.canSeek
                onClicked: function (ev) { face.md.seekFraction(ev.x / width); }
            }
        }
        InstSpectrum { Layout.fillWidth: true; active: face.playing && face.host !== null && face.host.visible }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s4
            NyxIcon { name: "prev"; size: 16
                color: face.md && face.md.canGoPrevious ? FaceKit.instMuted : FaceKit.instFaint
                TapHandler { enabled: face.md !== null && face.md.canGoPrevious; onTapped: face.md.previous() } }
            NyxIcon { name: face.playing ? "pause" : "play"; size: 24
                color: face.md && face.md.canTogglePlaying ? FaceKit.instAcc : FaceKit.instFaint
                TapHandler { enabled: face.md !== null && face.md.canTogglePlaying; onTapped: face.md.togglePlaying() } }
            NyxIcon { name: "next"; size: 16
                color: face.md && face.md.canGoNext ? FaceKit.instMuted : FaceKit.instFaint
                TapHandler { enabled: face.md !== null && face.md.canGoNext; onTapped: face.md.next() } }
            Item { Layout.fillWidth: true; implicitHeight: 1 }
            Text {
                renderType: Theme.textCrisp
                visible: face.timeline && face.host !== null
                text: face.host ? "−" + face.host.fmt(Math.max(0, face.host.lenSec - face.host.posSec)) : ""
                font.family: FaceKit.fNum; font.pixelSize: Theme.typePx(12); color: FaceKit.instMuted
            }
        }
    }
}
