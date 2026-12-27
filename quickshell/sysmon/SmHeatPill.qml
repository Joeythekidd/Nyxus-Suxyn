pragma ComponentBehavior: Bound
import ".."
import QtQuick

// The machine's warmth in one word, told as every status word is (SetChip): COOL has a lit dot, WARM an amber one, and
// only HOT is the red tag, white where the word begins. A change lifts the light once.
// T-0218: its own part (it was written inside Sysmon.qml), so the Overview's heat card and the small window's Thermal
// tile wear the very same word. Under the black glass WARM was a gold fill with a white word on it (3.9:1, under the
// 4.5:1 the brief asks, and a shine nothing else there has); the card's own line turns amber as well, so it is not missed.
Item {
    id: hp
    required property var win
    readonly property color tint: hp.win.heat === 2 ? hp.win.cHot : Theme.lmHot
    readonly property bool filled: hp.win.heat > (Theme.mxBleed ? 1 : 0)
    visible: hp.win.heat >= 0
    implicitWidth: hpRow.implicitWidth + 2 * Theme.s4
    implicitHeight: 20
    Accessible.role: Accessible.StaticText
    Accessible.name: hp.win.heatWord + ", " + (hp.win.hottestNow ? hp.win.hottestNow.name + " " + hp.win.tempText(hp.win.hottestNow.c) : "")
    Connections { target: hp.win; function onHeatChanged() { if (hp.visible && !Theme.stillMotion) hpLift.restart(); } }
    SmoothRect { property color swaInk: Theme.swaFill(Theme.swaAccInk, 0.12); SwaPool {}
        anchors.fill: parent; radius: Theme.rFull
        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccInk, 0.12)
    }
    Rectangle {
        anchors.fill: parent; radius: height / 2; antialiasing: true
        opacity: hp.filled ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durBase; easing.type: Easing.InOutQuad } }
        color: "transparent"
        border.width: Theme.hair; border.color: Theme.soften(hp.tint, 0.9)
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Theme.mbA(Theme.lmTagFrom) }
            GradientStop { position: 1; color: Theme.soften(hp.tint, Theme.lmTagTo) } }
    }
    Rectangle { id: hpWash; anchors.fill: parent; radius: height / 2; antialiasing: true; color: Theme.swaAccInk; opacity: 0 }
    NumberAnimation { id: hpLift; target: hpWash; property: "opacity"; from: 0.42; to: 0; duration: Theme.durSettle; easing.type: Easing.OutCubic }
    Row {
        id: hpRow
        anchors.centerIn: parent
        spacing: Theme.s2
        MbDot { visible: !hp.filled; tone: hp.win.heat === 1 ? "hot" : "live"; anchors.verticalCenter: parent.verticalCenter }
        Text {
            renderType: Theme.textCrisp; textFormat: Text.PlainText
            anchors.verticalCenter: parent.verticalCenter
            text: hp.win.heatWord
            color: Theme.swaText
            font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Font.DemiBold; font.letterSpacing: Theme.trackMicro
        }
    }
}
