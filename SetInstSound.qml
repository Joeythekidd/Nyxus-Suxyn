import QtQuick
import QtQuick.Layouts

// SetInstSound — Sound's opening instrument: the live output, its volume as a
// pip bar, mute state, and the input.
SetInstrument {
    id: inst
    label: qsTr("Output")
    status: Sys.playbackSink ? (Sys.muted ? qsTr("Muted") : qsTr("Live")) : qsTr("No device")
    level: !Sys.playbackSink ? -1 : (Sys.muted ? 1 : 0)
    live: Sys.playbackSink ? Sys.sinkLabel(Sys.playbackSink) : ""

    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s6
        SetNum {
            text: String(Math.round(Sys.volume * 100))
            size: Theme.instTNum
            color: Sys.muted ? FaceKit.dim : FaceKit.text
            Layout.preferredWidth: 96
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            SetPips { Layout.fillWidth: true; pipH: 12; frac: Sys.muted ? 0 : Math.min(1, Sys.volume); hot: Sys.volume > 1.0 }
            RowLayout {
                Layout.fillWidth: true
                Text { renderType: Theme.textCrisp; text: "0"; font.family: FaceKit.fNum; font.pixelSize: Theme.tMicro; color: FaceKit.dim }
                Item { Layout.fillWidth: true }
                Text { renderType: Theme.textCrisp; text: "100"; font.family: FaceKit.fNum; font.pixelSize: Theme.tMicro; color: FaceKit.dim }
            }
        }
    }
    RowLayout {
        spacing: Theme.s8
        SetReadout { label: qsTr("Input"); value: Sys.micMuted ? qsTr("Muted") : qsTr("Live"); level: Sys.micMuted ? 1 : 0 }
        SetReadout { label: qsTr("Output"); value: Sys.muted ? qsTr("Muted") : qsTr("On"); level: Sys.muted ? 1 : 0 }
    }
}
