// Nyxus Suxyn — SetInstSound: the output, as one row (redesign build phase, 2026-11-28).
// It was the Sound page's hero (a jumbo volume figure over a pip bar and two read-outs). The
// approved pages have no hero; the same figures are now one row with the level as its meter.
import QtQuick
import QtQuick.Layouts

SetCard {
    id: inst
    heading: qsTr("Output")

    SetRow {
        icon: "sound"
        title: Sys.playbackSink ? Sys.sinkLabel(Sys.playbackSink) : qsTr("No output device")
        sub: qsTr("Volume %1%").arg(Math.round(Sys.volume * 100))
             + " · " + (Sys.muted ? qsTr("Output muted") : qsTr("Output on"))
             + " · " + (Sys.micMuted ? qsTr("Microphone muted") : qsTr("Microphone live"))
        chip: Sys.playbackSink ? (Sys.muted ? qsTr("Muted") : qsTr("Live")) : qsTr("No device")
        chipTone: !Sys.playbackSink ? "dim" : (Sys.muted ? "warn" : "ok")
        meter: Sys.playbackSink ? (Sys.muted ? 0 : Math.min(1, Sys.volume)) : -1
    }
}
