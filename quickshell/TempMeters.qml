import QtQuick
import QtQuick.Layouts

// Named temperatures. The old single "Temperature" number was whichever
// sensor was hottest, and on this laptop that is the RAM stick.
ColumnLayout {
    id: temps
    property bool compact: false
    Layout.fillWidth: true
    spacing: Theme.s3

    function bar(c) { return Math.max(0, Math.min(1, c / 100)) }

    MeterRow {
        Layout.fillWidth: true
        visible: Sys.cpuTempC > 0
        label: temps.compact ? qsTr("CPU") : qsTr("CPU temp")
        value: temps.bar(Sys.cpuTempC)
        readout: Sys.cpuTempC + "°C"
        warn: Sys.tempNear(Sys.cpuTempC)
        hot: Sys.tempLimit(Sys.cpuTempC)
    }
    MeterRow {
        Layout.fillWidth: true
        visible: Sys.gpuTempC > 0
        label: temps.compact ? qsTr("GPU") : qsTr("GPU temp")
        value: temps.bar(Sys.gpuTempC)
        readout: Sys.gpuTempC + "°C"
        warn: Sys.tempNear(Sys.gpuTempC)
        hot: Sys.tempLimit(Sys.gpuTempC)
    }
    MeterRow {
        Layout.fillWidth: true
        visible: Sys.memTempC > 0
        label: temps.compact ? qsTr("RAM") : qsTr("RAM temp")
        value: temps.bar(Sys.memTempC)
        readout: Sys.memTempC + "°C"
        warn: Sys.tempNear(Sys.memTempC)
        hot: Sys.tempLimit(Sys.memTempC)
    }
    MeterRow {
        Layout.fillWidth: true
        visible: Sys.caseTempC > 0
        label: temps.compact ? qsTr("CASE") : qsTr("Case")
        value: temps.bar(Sys.caseTempC)
        readout: Sys.caseTempC + "°C"
        warn: Sys.caseTempC >= 65
        hot: Sys.caseTempC >= 75
    }
}
