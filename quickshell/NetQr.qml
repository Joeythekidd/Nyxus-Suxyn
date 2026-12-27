// NetQr — a QR code drawn from the rows net-io.py hands back ("0101…", one string per row).
// Dark modules on a light ground with a quiet border, whatever the look (Theme.qrInk / qrPaper), and an
// integer module size so every module is crisp and a phone camera reads it.
import QtQuick
import "NetLogic.js" as L

Item {
    id: qr
    property var rows: []
    property int quiet: 2
    readonly property int n: qr.rows.length
    readonly property int cell: qr.n > 0 ? Math.max(1, Math.floor(Math.min(qr.width, qr.height) / (qr.n + 2 * qr.quiet))) : 0
    readonly property int side: qr.cell * (qr.n + 2 * qr.quiet)
    readonly property var runs: L.qrRuns(qr.rows)
    implicitWidth: 128
    implicitHeight: 128
    Rectangle {
        x: Math.round((qr.width - qr.side) / 2); y: Math.round((qr.height - qr.side) / 2)
        width: qr.side; height: qr.side
        radius: 4
        color: Theme.qrPaper
        visible: qr.n > 0
        Repeater {
            model: qr.runs
            Rectangle {
                required property var modelData
                x: (modelData.x + qr.quiet) * qr.cell
                y: (modelData.y + qr.quiet) * qr.cell
                width: modelData.w * qr.cell
                height: qr.cell
                color: Theme.qrInk
            }
        }
    }
}
