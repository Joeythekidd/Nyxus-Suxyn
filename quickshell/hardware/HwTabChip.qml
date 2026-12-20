import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

AppNav {
    required property var win
    id: chip
    property string tid: ""
    property string label2: ""
    label: chip.label2
    current: win.tab === chip.tid && !win.searchOn
    icon: ({ Overview: "apps", Devices: "box", Drivers: "code", CPU: "chip", Graphics: "display", Memory: "layers", Storage: "disk",
             Thermal: "temp", Fans: "wind", Power: "bolt", Network: "net", System: "gear", Profiles: "list", RGB: "brush",
             Processes: "task" })[chip.tid] || "chip"
    onTapped: { win.query = ""; win.tab = chip.tid; }
}
