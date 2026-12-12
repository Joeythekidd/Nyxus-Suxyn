// SetMeter.qml - settings-hub-1211: how loud something is RIGHT NOW (a speaker, a microphone), as Windows and macOS show
// beside their volume: a row of thin columns, lit up to the level, the light building to solid at the loudest one.
// PipeWire's own peak monitor does the listening (PwNodePeakMonitor); it runs only while `live` is true and the meter is
// on screen, and the drawing reads it 15 times a second, not once per sound buffer. Nothing is recorded or kept.
import Quickshell.Services.Pipewire
import QtQuick

Item {
    id: m
    property var node: null
    property bool live: false
    property int bars: 40
    implicitHeight: 12
    readonly property bool running: m.live && m.visible && m.node !== null && m.node !== undefined
    property real level: 0               // 0..1, falls back slowly like a real meter
    readonly property int lit: Math.round(m.level * m.bars)
    PwNodePeakMonitor { id: pk; node: m.node; enabled: m.running }
    onRunningChanged: if (!m.running) m.level = 0
    Timer {
        interval: 66; repeat: true; running: m.running
        onTriggered: {
            var p = Math.max(0, Math.min(1, Number(pk.peak) || 0));
            p = p <= 0.0005 ? 0 : Math.max(0, Math.min(1, 1 + 20 * Math.log(p) / Math.LN10 / 54));      // -54 dB .. 0 dB
            m.level = p > m.level ? p : Math.max(p, m.level - 0.045);
        }
    }
    Accessible.role: Accessible.ProgressBar
    Accessible.name: qsTr("Sound level")
    Row {
        anchors.fill: parent
        spacing: Theme.s1
        Repeater {
            model: m.bars
            delegate: Rectangle {
                required property int index
                readonly property real slot: (m.width - (m.bars - 1) * 3) / m.bars
                // unlit: a fine point on the line, never a grey block; lit: a full column
                width: Math.max(1, slot); height: index < m.lit ? m.height : 2; radius: 1; y: (m.height - height) / 2
                color: index < m.lit ? Theme.mbA(0.16 + 0.84 * Math.pow((index + 1) / Math.max(1, m.lit), 2)) : Theme.mbA(0.14)
            }
        }
    }
}
