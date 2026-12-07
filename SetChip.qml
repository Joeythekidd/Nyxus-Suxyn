// Nyxus Suxyn — SetChip: the status chip (redesign build phase, 2026-11-28).
// A pill with a 6 px dot and a word: "On", "Connected", "1 of 3 on", "12". Ported from the approved
// preview's StChip. tone: ok (green) | warn (amber) | hot (red) | dim (neutral).
import QtQuick

SmoothRect {
    id: c
    property string text: ""
    property string tone: "dim"
    readonly property color tc: tone === "ok" ? Theme.okMi : tone === "warn" ? Theme.warnMi
                              : tone === "hot" ? Theme.dangerMi : Theme.textSoft
    height: 24
    width: 2 * Math.ceil((chipRow.implicitWidth + Theme.s4 * 2 + Theme.s2) / 2)
    radius: Theme.rFull
    // ROSE: a badge is a dark pill with a lavender ring (PORT.md 3.1); the dot keeps the state's colour
    color: Theme.rose ? Theme.roseBadgeInk : Theme.soften(tc, Theme.gVeil)
    border.width: 1
    border.color: !Theme.rose ? Theme.soften(tc, Theme.aRule)
                : c.tone === "dim" ? Theme.soften(Theme.roseLavender, 0.20) : Theme.soften(tc, 0.42)
    Row {
        id: chipRow
        anchors.centerIn: parent; spacing: Theme.s2 + 2
        Rectangle { width: 6; height: 6; radius: 3; color: c.tc; anchors.verticalCenter: parent.verticalCenter }
        Text { textFormat: Text.PlainText; text: c.text; color: Theme.textValue; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
            renderType: Theme.textCrisp; anchors.verticalCenter: parent.verticalCenter }
    }
}
