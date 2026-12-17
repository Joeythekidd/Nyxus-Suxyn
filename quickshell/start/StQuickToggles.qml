import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell.Wayland
import Quickshell.Hyprland


GridLayout {
    id: stRoot
    required property var root
    columns: 2
    rowSpacing: Theme.s4
    columnSpacing: Theme.s3
    Layout.fillWidth: true

    StCrystalChip { root: stRoot.root;
        glyph: "\uf1eb"
        label: Sys.wifiOn && Sys.wifiConnected ? Sys.wifiName : qsTr("Wi-Fi")
        on: Sys.wifiOn
        onTapped: Bus.openFlyoutAt("wifi")
    }
    StCrystalChip { root: stRoot.root;
        glyph: "\uf294"
        label: qsTr("Bluetooth")
        on: Sys.btOn
        onTapped: Bus.openFlyoutAt("bluetooth")
    }
    StCrystalChip { root: stRoot.root;
        glyph: "\uf0f3"
        label: qsTr("Quiet")
        on: Sys.dnd
        onTapped: Sys.dnd = !Sys.dnd
    }
    StCrystalChip { root: stRoot.root;
        glyph: Sys.muted ? "\uf6a9" : "\uf028"
        label: Sys.muted ? qsTr("Muted") : qsTr("Sound")
        on: !Sys.muted
        onTapped: Sys.toggleMute()
    }
    StCrystalChip { root: stRoot.root;
        Layout.columnSpan: 2
        glyph: "\uf013"
        label: qsTr("Settings")
        on: false
        onTapped: root.openQmlSettings("")
    }
}
