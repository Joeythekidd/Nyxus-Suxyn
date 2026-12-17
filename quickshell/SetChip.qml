// Nyxus Suxyn — SetChip: the status chip (redesign build phase, 2026-11-28).
// A pill with a 6 px dot and a word: "On", "Connected", "1 of 3 on", "12". Ported from the approved
// preview's StChip. tone: ok (green) | warn (amber) | hot (red) | dim (neutral).
import QtQuick

SmoothRect {
    id: c
    property string text: ""
    property string tone: "dim"
    readonly property color tc: tone === "ok" ? Theme.okMi : tone === "warn" ? Theme.swWarn
                              : tone === "hot" ? Theme.dangerMi : Theme.textSoft
    height: 24
    Accessible.role: Accessible.StaticText
    Accessible.name: (tone === "ok" ? qsTr("OK: ") : tone === "warn" ? qsTr("Warning: ") : tone === "hot" ? qsTr("Problem: ") : "") + text
    width: 2 * Math.ceil((chipRow.implicitWidth + Theme.s4 * 2 + Theme.s2) / 2)
    radius: Theme.rFull
    // ROSE: a badge is a dark pill with a lavender ring (PORT.md 3.1); the dot keeps the state's colour
    // 12-11 BLACK FROM THE GLASS (Theme.mxBleed): a soft black pool, no colour. ok / warn = a solid white point, dim = a
    // hollow point, hot = the solid-white HOT language (white pill, black words). Tone is told by the point and words.
    readonly property bool bleed: Theme.mxBleed
    readonly property bool _hotB: c.bleed && c.tone === "hot"
    color: c.bleed ? "transparent" : Theme.rose ? Theme.roseBadgeInk : Theme.soften(tc, Theme.gVeil)
    border.width: c.bleed ? 0 : 1
    border.color: !Theme.rose ? Theme.soften(tc, Theme.aRule)
                : c.tone === "dim" ? Theme.soften(Theme.roseLavender, 0.20) : Theme.soften(tc, 0.42)
    MbPool { visible: c.bleed && !c._hotB; anchors.fill: parent; z: -1; kind: "soft"; radius: height / 2; wear: false; feather: [6, 2, 0.9] }
    // two-tone-1212: a failing state is white words on glass that blends from white into the red, rimmed in the red
    Rectangle { visible: c._hotB; anchors.fill: parent; z: -1; radius: height / 2; antialiasing: true
        color: Theme.lmTwoTone ? "transparent" : Theme.lmBad
        border.width: Theme.lmTwoTone ? 1 : 0; border.color: Theme.soften(Theme.lmBad, 0.95)
        Rectangle { visible: Theme.lmTwoTone; anchors.fill: parent; anchors.margins: 1; radius: height / 2; antialiasing: true
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.mbA(Theme.lmTagFrom) }
                GradientStop { position: 1; color: Theme.soften(Theme.lmBad, Theme.lmTagTo) } } } }      // light-meaning-1212: a failing state is red
    Row {
        id: chipRow
        anchors.centerIn: parent; spacing: Theme.s2 + 2
        Rectangle { visible: !c.bleed; width: 6; height: 6; radius: 3; color: c.tc; anchors.verticalCenter: parent.verticalCenter }
        MbDot { visible: c.bleed && !c._hotB; hollow: c.tone === "dim"; tone: c.tone === "warn" ? "hot" : "live"; anchors.verticalCenter: parent.verticalCenter }
        Text { textFormat: Text.PlainText; text: c.text; color: c._hotB ? (Theme.lmTwoTone ? Theme.mbW : Theme.mbK0) : c.bleed ? Theme.mbT1 : Theme.textValue; font.features: c.bleed ? ({ "tnum": 1 }) : ({}); font.weight: c._hotB ? Font.DemiBold : Font.Normal; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
            renderType: Theme.textCrisp; anchors.verticalCenter: parent.verticalCenter }
    }
}
