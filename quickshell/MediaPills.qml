pragma ComponentBehavior: Bound
// MediaPills: pick one of a few (T-0258): Cover / Vinyl, how a wall is sorted. The chosen one is white, the rest lie dark on
// the light of the cover, so they are read on any picture. Tab reaches the row, the arrow keys go through it.
import QtQuick

FocusScope {
    id: pills
    property var options: []                  // [{ value, label }]
    property var value: undefined
    property string mark: ""                  // a short sign behind the chosen word ("↓": sorted the other way round)
    signal selected(var v)
    activeFocusOnTab: true
    implicitWidth: row.implicitWidth
    implicitHeight: 32
    readonly property int _at: { for (var i = 0; i < pills.options.length; i++) if (pills.options[i].value === pills.value) return i; return -1; }
    function _step(d) { var n = pills.options.length; if (n) pills.selected(pills.options[(Math.max(0, pills._at) + d + n) % n].value); }
    Keys.onLeftPressed: pills._step(-1)
    Keys.onRightPressed: pills._step(1)
    Accessible.role: Accessible.RadioButton
    Accessible.name: pills._at >= 0 ? String(pills.options[pills._at].label) : ""
    Accessible.checkable: true
    Accessible.checked: pills._at >= 0
    Accessible.focusable: true
    Row {
        id: row
        spacing: Theme.s3
        Repeater {
            model: pills.options
            delegate: Rectangle {
                id: pill
                required property var modelData
                readonly property bool on: pill.modelData.value === pills.value
                width: 2 * Math.ceil(word.implicitWidth / 2) + 28; height: 32; radius: 16
                antialiasing: true
                color: pill.on ? Theme.swaW : Theme.soften(Theme.swaOnyx, tap.pressed ? 0.8 : hov.hovered ? 0.7 : 0.5)
                scale: tap.pressed ? 0.97 : 1
                Behavior on color { ColorAnimation { duration: Theme.durHover } }
                Text {
                    id: word
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: pill.modelData.label + (pill.on && pills.mark.length ? " " + pills.mark : "")
                    color: pill.on ? Theme.swaOnyx : hov.hovered ? Theme.swaW : Theme.swaT1
                    font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.Medium
                    renderType: Theme.textCrisp
                }
                Accessible.role: Accessible.RadioButton
                Accessible.name: pill.modelData.label
                Accessible.checkable: true
                Accessible.checked: pill.on
                Accessible.onPressAction: pills.selected(pill.modelData.value)
                HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: tap; onTapped: pills.selected(pill.modelData.value) }
            }
        }
    }
    FocusRing { anchors.fill: row; anchors.margins: -3; radius: 19; active: pills.activeFocus }
}
