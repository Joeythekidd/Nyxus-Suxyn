pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Rectangle {
    id: badge
    property var advice: ({})
    property bool compact: false

    readonly property string action: (advice && advice.action) ? String(advice.action) : "hold"
    readonly property string label: (advice && advice.label) ? String(advice.label) : "HOLD (Strong Fundamentals)"
    readonly property string reason: {
        if (advice && advice.reasons && advice.reasons.length)
            return String(advice.reasons[0]);
        return "";
    }
    readonly property color tone: action === "reprint" ? CardsTheme.dangerRed
                               : (action === "sell" ? CardsTheme.neonAmber : CardsTheme.successGreen)
    readonly property string mark: action === "reprint" ? "🔴" : (action === "sell" ? "🟡" : "🟢")
    readonly property string shortLabel: action === "reprint" ? "REPRINT RISK"
                                      : (action === "sell" ? "PEAK HYPE" : "HOLD")

    implicitHeight: compact ? 22 : (reason.length ? 52 : 34)
    radius: compact ? 8 : 10
    color: Qt.rgba(tone.r, tone.g, tone.b, compact ? 0.22 : 0.14)
    border.width: 2
    border.color: tone

    SequentialAnimation on opacity {
        running: !Prefs.reducedMotion && Bus.cardsOpen && action !== "hold"
        loops: Animation.Infinite
        NumberAnimation { from: 1; to: 0.62; duration: 800 }
        NumberAnimation { from: 0.62; to: 1; duration: 800 }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: compact ? 4 : 8
        spacing: 2
        Text {
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: badge.mark + "  " + (badge.compact ? badge.shortLabel : badge.label)
            color: badge.tone
            font.pixelSize: badge.compact ? 9 : 11
            font.bold: true
            font.letterSpacing: 0.6
            font.family: CardsTheme.fontUi
            elide: Text.ElideRight
            Layout.fillWidth: true
            horizontalAlignment: badge.compact ? Text.AlignHCenter : Text.AlignLeft
        }
        Text {
            renderType: Theme.textCrisp
            visible: !badge.compact && badge.reason.length > 0
            text: badge.reason
            color: CardsTheme.textPrimary
            font.pixelSize: Theme.typePx(10)
            font.family: CardsTheme.fontUi
            elide: Text.ElideRight
            Layout.fillWidth: true
        }
    }
}
