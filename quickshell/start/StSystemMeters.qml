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

// Start SYSTEM rail: CPU / GPU / RAM / NET / FANS, each gated on
// Sys.has* so a desktop without fans (or a VM without a util GPU)
// does not draw empty junk. Ice fill; magma only at warn.
ColumnLayout {
    id: meters
    required property var root
    required property var card
    required property var gemCap
    property bool compact: false
    spacing: compact ? Theme.s3 : Theme.s5
    Layout.fillWidth: true

    MeterRow {
        Layout.fillWidth: true
        label: meters.compact ? qsTr("CPU load") : qsTr("Processor")
        value: Sys.cpuPercent / 100
        readout: Sys.cpuPercent + "%"
        warn: Sys.cpuPercent >= 75
        hot: Sys.cpuPercent >= 90
    }
    MeterRow {
        Layout.fillWidth: true
        visible: Sys.hasGpu
        label: meters.compact ? qsTr("GPU load") : qsTr("Graphics")
        value: Sys.gpuPercent / 100
        readout: Sys.gpuText
        warn: Sys.gpuPercent >= 75
        hot: Sys.gpuPercent >= 90
    }
    TempMeters { Layout.fillWidth: true; compact: meters.compact }
    MeterRow {
        Layout.fillWidth: true
        label: meters.compact ? qsTr("RAM used") : qsTr("Memory")
        value: Sys.memPercent / 100
        readout: Sys.memText || (Sys.memPercent + "%")
        warn: Sys.memPercent >= 75
        hot: Sys.memPercent >= 90
    }
    MeterRow {
        Layout.fillWidth: true
        visible: Sys.hasNet
        label: meters.compact ? qsTr("NET") : qsTr("Network")
        value: Sys.netPercent / 100
        readout: Sys.netText
    }
    MeterRow {
        Layout.fillWidth: true
        visible: Sys.cpuFanRpm > 0
        label: qsTr("CPU fan")
        value: Sys.fanBar(Sys.cpuFanRpm)
        readout: Sys.cpuFanRpm + " rpm"
        warn: Sys.fanNear(Sys.cpuFanRpm)
        hot: Sys.fanLimit(Sys.cpuFanRpm)
    }
    MeterRow {
        Layout.fillWidth: true
        visible: Sys.gpuFanRpm > 0
        label: qsTr("GPU fan")
        value: Sys.fanBar(Sys.gpuFanRpm)
        readout: Sys.gpuFanRpm + " rpm"
        warn: Sys.fanNear(Sys.gpuFanRpm)
        hot: Sys.fanLimit(Sys.gpuFanRpm)
    }
    MeterRow {
        Layout.fillWidth: true
        visible: Sys.hasBattery
        label: meters.compact ? (Sys.batteryChargingNow ? qsTr("CHG") : qsTr("BAT")) : qsTr("Battery")
        value: Sys.batteryPercent / 100
        // Battery is the one meter here whose scale is INVERTED:
        // 95% is good, 8% is the emergency. Banding by magnitude
        // would paint a full battery magma, so the load bands are
        // off and the `hot` predicate below owns the colour.
        banded: false
        readout: Sys.batteryPercent + "%" + (Sys.batteryChargingNow ? qsTr(" chg")
                 : Sys.batteryFull ? qsTr(" full")
                 : Sys.batteryCharging ? qsTr(" AC") : "")
        warn: !Sys.batteryCharging && Sys.batteryPercent <= BatteryWatch.lowPercent
        hot: !Sys.batteryCharging && Sys.batteryPercent <= BatteryWatch.criticalPercent
    }
}
