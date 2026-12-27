pragma ComponentBehavior: Bound
import ".."
import QtQuick
import QtQuick.Layouts

// A LIST AS A PICTURE (T-0246): names with a figure and a bar that says how much each is of the greatest. A line can be
// pressed. `lines` is [{ l: name, n: number, v: the number as it is written }], the greatest first.
HwPanel {
    id: tally
    required property var win
    property var lines: []
    property real valueW: Theme.typePx(64)
    property bool leads: true                      // a line can be pressed
    readonly property real greatest: tally.lines.length ? Math.max(1, Number(tally.lines[0].n)) : 1
    signal picked(var line)
    pipKind: tally.lines.length ? "ice" : "off"
    HwRows {
        id: rows
        most: 32
        Repeater {
            model: tally.lines
            HwMeterRow {
                id: line
                required property var modelData
                win: tally.win
                shares: true
                quiet: true
                labelW: Math.min(Theme.typePx(210), tally.width * 0.42)
                valueW: tally.valueW
                label: String(line.modelData.l)
                value: String(line.modelData.v)
                fill: Number(line.modelData.n) / tally.greatest
                HoverHandler { cursorShape: tally.leads ? Qt.PointingHandCursor : Qt.ArrowCursor }
                TapHandler { enabled: tally.leads; onTapped: tally.picked(line.modelData) }
            }
        }
    }
}
