import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// A plain row for the tables on Services / Connections / Startup.
RoseFace {
    plain: true; asRow: true; hot: rb.lit
    id: rb
    required property var win
    
    property bool lit: false
    radius: Theme.r1 - 2
    color: rb.on ? Theme.soften(win.accentFocus, 0.20) : rb.lit ? Theme.soften(Theme.swaWashInk, Theme.aWash) : "transparent"
    border.width: rb.on ? 1 : 0
    border.color: Theme.soften(win.accentFocus, 0.55)
}
