pragma ComponentBehavior: Bound
// MediaKey: one round key of the Media app (T-0258): a sign, and what it does under the pointer. At rest only the sign; the
// pointer lays a dark round under it; `lit` = it is switched on: white, with a point under it. Tab and Enter work it.
import QtQuick

Item {
    id: key
    property string glyph: ""                 // MediaGlyph
    property string icon: ""                  // or SetGlyph
    property string word: ""                  // or a word ("1.25×"), or a word beside the sign
    property real gsize: 18
    property int box: 36
    property bool lit: false
    property bool solid: false                // the one white key: play / pause
    property string tip: ""
    property string kbd: ""
    property bool below: false                // the tip stands under it
    property bool tipEnd: false               // it stands at the window's right edge: the tip goes to the left
    signal tapped()
    signal menu()
    readonly property bool _wide: key.word.length > 0
    implicitWidth: key._wide ? Math.ceil(label.implicitWidth) + (key.glyph.length || key.icon.length ? key.gsize + Theme.s4 : 0) + 20 : key.box
    implicitHeight: key.box
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: key.tip.length ? key.tip : key.word
    Accessible.checkable: key.lit
    Accessible.checked: key.lit
    Accessible.focusable: true
    Accessible.onPressAction: key.tapped()
    Keys.onReturnPressed: key.tapped()
    Keys.onEnterPressed: key.tapped()
    Keys.onSpacePressed: key.tapped()
    readonly property color ink: key.solid ? Theme.swaOnyx : key.lit || hov.hovered ? Theme.swaW : Theme.swaT1
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        antialiasing: true
        color: key.solid ? Theme.swaW : Theme.soften(Theme.swaOnyx, tap.pressed ? 0.75 : 0.5)
        opacity: key.solid || hov.hovered || tap.pressed ? 1 : 0
        scale: tap.pressed ? 0.95 : key.solid && hov.hovered ? 1.05 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
        Behavior on scale { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
    }
    Row {
        anchors.centerIn: parent
        spacing: Theme.s4
        MediaGlyph { visible: key.glyph.length > 0; anchors.verticalCenter: parent.verticalCenter; name: key.glyph.length ? key.glyph : "note"; size: key.gsize; color: key.ink }
        SetGlyph { mx: Theme.mx; visible: key.icon.length > 0; anchors.verticalCenter: parent.verticalCenter; name: key.icon.length ? key.icon : "gear"; size: key.gsize; plain: true; color: key.ink }
        Text {
            id: label
            visible: key._wide
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: key.word
            color: key.ink
            font.family: Theme.fUi; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody; font.weight: Font.Medium
            renderType: Theme.textCrisp
        }
    }
    Rectangle { visible: key.lit && !key.solid; anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - 5; width: 4; height: 4; radius: 2; color: Theme.swaW }
    FocusRing { anchors.fill: parent; radius: height / 2; active: key.activeFocus }
    HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; onTapped: key.tapped() }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: key.menu() }
    Timer { id: wait; interval: 500; running: hov.hovered; onRunningChanged: if (running) key._told = false; onTriggered: key._told = true }
    property bool _told: false
    SetTooltip {
        mx: Theme.mx
        visible: key.tip.length > 0 && ((hov.hovered && key._told) || (key.activeFocus && !hov.hovered))
        side: key.below ? "below" : "above"
        text: key.tip; kbd: key.kbd
        alignEnd: key.tipEnd
        x: key.tipEnd ? key.width - width : 0
        y: key.below ? key.height + 6 : -height - 6
        z: 100
    }
}
