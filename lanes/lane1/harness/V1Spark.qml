// copied unchanged from the round-1 verifier (verify1-work/scenes)
// V1Spark - VERIFIER L1 HARNESS ONLY. SetSpark at a few sizes and data, both trees.
import QtQuick
Item {
    width: 1600; height: 1040
    Rectangle { anchors.fill: parent; color: Theme.surfaceBase }
    Column { x: 60; y: 60; spacing: 30
        Repeater { model: 4
            delegate: Item { width: 600; height: 120
                SetSpark { anchors.fill: parent; values: [0.1, 0.4, 0.35, 0.8, 0.6, 0.9, 0.5, 0.7, 0.3, 0.95].map(function (v) { return v * (index + 1) / 4; }) } } } }
}
