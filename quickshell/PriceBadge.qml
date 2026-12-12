pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Rectangle {
    id: badge

    property string kind: "raw"   // raw | graded
    property string label: "RAW"
    property string value: "—"
    property var delta: null
    property bool pulse: false
    property string confidence: ""
    property var sampleCount: null
    property string note: ""

    readonly property bool rising: Number(badge.delta || 0) > 0.05
    readonly property bool falling: Number(badge.delta || 0) < -0.05
    readonly property bool moving: badge.rising || badge.falling

    implicitHeight: badge.note.length ? 54 : 44
    implicitWidth: 150
    radius: 8
    color: kind === "graded"
           ? Qt.rgba(CardsTheme.neonMagenta.r, CardsTheme.neonMagenta.g, CardsTheme.neonMagenta.b, 0.12)
           : Qt.rgba(CardsTheme.textMuted.r, CardsTheme.textMuted.g, CardsTheme.textMuted.b, 0.16)
    border.width: kind === "graded" ? CardsTheme.borderW : 1
    border.color: kind === "graded" ? CardsTheme.neonMagenta : Qt.rgba(1, 1, 1, 0.08)

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 6
        spacing: 0

        Text {
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: badge.label
                    + (badge.confidence === "low" ? "  ·  LOW LIQ"
                       : (badge.sampleCount != null && Number(badge.sampleCount) > 0
                          ? ("  ·  n=" + badge.sampleCount) : ""))
            color: badge.confidence === "low" ? CardsTheme.neonAmber
                 : (kind === "graded" ? CardsTheme.neonMagenta : CardsTheme.textMuted)
            font.pixelSize: Theme.typePx(9)
            font.letterSpacing: 1.2
            font.bold: true
            font.family: CardsTheme.fontUi
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    renderType: Theme.textCrisp
                    id: amount
                    text: badge.value
                    color: CardsTheme.textPrimary
                    font.pixelSize: Theme.typePx(16)
                    font.bold: true
                    font.family: CardsTheme.fontMono
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                }
                Text {
                    renderType: Theme.textCrisp
                    visible: badge.note.length > 0
                    textFormat: Text.PlainText
                    text: badge.note
                    color: CardsTheme.neonAmber
                    font.pixelSize: Theme.typePx(8)
                    font.letterSpacing: 0.4
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }
            Text {
                renderType: Theme.textCrisp
                id: arrow
                visible: badge.delta !== null && badge.delta !== undefined
                text: badge.rising ? "↑" : (badge.falling ? "↓" : "●")
                color: badge.rising ? CardsTheme.successGreen
                     : (badge.falling ? CardsTheme.dangerRed : CardsTheme.textMuted)
                font.pixelSize: Theme.typePx(13)
                font.bold: true
                opacity: 1
            }
        }
    }

    SequentialAnimation {
        running: !Prefs.reducedMotion && Bus.cardsOpen && badge.pulse && badge.moving
        loops: Animation.Infinite
        NumberAnimation { target: arrow; property: "opacity"; from: 1; to: 0.22; duration: 700 }
        NumberAnimation { target: arrow; property: "opacity"; from: 0.22; to: 1; duration: 700 }
    }

    SequentialAnimation {
        id: flash
        running: false
        loops: 1
        ColorAnimation { target: amount; property: "color"; to: badge.rising ? CardsTheme.successGreen : (badge.falling ? CardsTheme.dangerRed : CardsTheme.neonCyan); duration: 90 }
        ColorAnimation { target: amount; property: "color"; to: CardsTheme.textPrimary; duration: 420 }
    }

    onValueChanged: flash.restart()
}
