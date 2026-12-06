// Nyxus Suxyn — SetChip: the status chip (redesign build phase, 2026-11-28).
// A pill with a 6 px dot and a word: "On", "Connected", "1 of 3 on", "12". Ported from the approved
// preview's StChip. tone: ok (green) | warn (amber) | hot (red) | dim (neutral).
import QtQuick

FlatInset {
    id: c
    property string text: ""
    property string tone: "dim"
    readonly property color tc: tone === "ok" ? Theme.ok : tone === "warn" ? Theme.warn
                              : tone === "hot" ? Theme.danger : Theme.textMuted
    height: 24
    width: 2 * Math.ceil((chipRow.implicitWidth + Theme.s4 * 2 + Theme.s2) / 2)
    radius: Theme.rFull
    shadow: false     // flat material (decision #96): a badge sits inside a card; the tone tints the plate and lights the edge
    rule: false
    tint: Theme.soften(tc, Theme.gVeil)
    edge: Theme.soften(tc, Theme.aRule)
    Row {
        id: chipRow
        anchors.centerIn: parent; spacing: Theme.s2 + 2
        Rectangle { width: 6; height: 6; radius: 3; color: c.tc; anchors.verticalCenter: parent.verticalCenter }
        Text { textFormat: Text.PlainText; text: c.text; color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
            renderType: Theme.textCrisp; anchors.verticalCenter: parent.verticalCenter }
    }
}
