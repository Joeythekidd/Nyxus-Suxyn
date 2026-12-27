pragma ComponentBehavior: Bound
// Nyxus Suxyn - which style the desktop widgets wear (Settings > Desktop widgets, T-0259), CHOSEN BY PICTURE as SetPick does it:
// a small drawing of each column, white on black, with the style's name and what it is like under it.
// A click, or Left / Right on the keyboard, writes `widget_style` (Prefs.widgetStyles has the names) and the desktop follows at once.
// The drawings are still, read no data and start nothing. A style this build does not know shows Classic, here as on the desktop.
import QtQuick

Item {
    id: pick
    property bool live: true                 // the widgets are on; off, the choice still counts for when they come back
    readonly property var options: [
        { value: "classic", label: qsTr("Classic"), sub: qsTr("Cards of black glass") },
        { value: "open", label: qsTr("Open"), sub: qsTr("Words on the wallpaper beside a thin line") },
        { value: "board", label: qsTr("Board"), sub: qsTr("Quiet cards on one grid") }]
    readonly property int at: {
        var v = SettingsStore.stringValue("widget_style", "classic");
        for (var i = 0; i < pick.options.length; i++) if (pick.options[i].value === v) return i;
        return 0;
    }
    function select(i) { if (i >= 0 && i < pick.options.length && (i !== pick.at || i === 0)) SettingsStore.setValue("widget_style", pick.options[i].value); }
    readonly property int tileW: Math.floor((pick.width - 2 * Theme.s5) / 3)
    readonly property int tileH: 148

    implicitHeight: tiles.height
    activeFocusOnTab: true
    Keys.onLeftPressed: pick.select(Math.max(0, pick.at - 1))
    Keys.onRightPressed: pick.select(Math.min(pick.options.length - 1, pick.at + 1))
    Accessible.role: Accessible.RadioButton
    Accessible.name: qsTr("Widget style")
    Accessible.description: pick.options[pick.at].label
    Accessible.focusable: true

    // the parts of the drawings; a figure fills the height it is given, so the pictures stay the same at every text size
    component Fig: Text { textFormat: Text.PlainText; color: Theme.mbW; font.family: Theme.fUiTitle; font.weight: Font.Light; font.pixelSize: Theme.tDisplay; fontSizeMode: Text.Fit; minimumPixelSize: 8; renderType: Theme.textCrisp }
    component Bar: Rectangle { height: 2; radius: 1; antialiasing: true; color: Theme.mbA(0.42) }
    component Plate: Rectangle { radius: 4; antialiasing: true; color: Theme.mbA(0.045); border.width: 1; border.color: Theme.mbA(0.16) }
    component Ring: Rectangle { radius: width / 2; antialiasing: true; color: "transparent"; border.width: 1.6; border.color: Theme.mbA(0.7) }

    Component {
        id: dClassic
        Item {                               // one column of cards, a dial in the first, its rows in the others
            Repeater {
                model: [[0, 48], [54, 26], [86, 38]]
                Plate {
                    id: cd
                    required property var modelData
                    required property int index
                    y: cd.modelData[0]; width: 62; height: cd.modelData[1]
                    border.color: Theme.mbA(0.26)
                    Ring { visible: cd.index === 0; anchors.centerIn: parent; width: 32; height: 32
                        Rectangle { x: 15.2; y: 6; width: 1.6; height: 10; color: Theme.mbW; antialiasing: true }
                        Rectangle { x: 16; y: 15.2; width: 7; height: 1.6; color: Theme.mbW; antialiasing: true } }
                    Column { visible: cd.index > 0; x: 8; anchors.verticalCenter: parent.verticalCenter; spacing: Theme.s2
                        Repeater { model: cd.index === 1 ? [30, 46] : [22, 46, 40]; Bar { required property var modelData; width: modelData } } }
                }
            }
        }
    }
    Component {
        id: dOpen
        Item {                               // no card: one line from top to bottom, a point on it for each widget, big thin figures
            Rectangle { x: 0; y: 0; width: 1; height: 124; color: Theme.mbA(0.45) }
            Repeater { model: [15, 60, 94]; Rectangle { required property var modelData; x: -2; y: modelData - 2.5; width: 5; height: 5; radius: 2.5; antialiasing: true; color: Theme.mbW } }
            Fig { x: 12; y: -3; width: 64; height: 32; text: "10:42" }
            Bar { x: 13; y: 34; width: 38 }
            Fig { x: 12; y: 46; width: 40; height: 25; text: "21\u00b0" }
            Bar { x: 13; y: 76; width: 30 }
            Bar { x: 13; y: 93; width: 48; color: Theme.mbA(0.7) }
            Bar { x: 13; y: 103; width: 34 }
            Bar { x: 13; y: 113; width: 42 }
        }
    }
    Component {
        id: dBoard
        Item {                               // one card to a row, as wide as the column, some of them divided
            Plate { width: 76; height: 36
                Ring { x: 8; anchors.verticalCenter: parent.verticalCenter; width: 20; height: 20 }
                Fig { x: 40; anchors.verticalCenter: parent.verticalCenter; width: 28; height: 19; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; text: "21\u00b0" } }
            Plate { y: 40; width: 76; height: 40; Column { x: 8; anchors.verticalCenter: parent.verticalCenter; spacing: Theme.s2; Bar { width: 34; color: Theme.mbA(0.7) } Bar { width: 58 } Bar { width: 46 } } }
            Plate { y: 84; width: 76; height: 40; color: Theme.mbA(0.13) }
        }
    }

    Row {
        id: tiles
        spacing: Theme.s5
        Repeater {
            model: pick.options
            Item {
                id: tile
                required property var modelData
                required property int index
                readonly property bool on: tile.index === pick.at
                width: pick.tileW
                height: pick.tileH + Theme.s4 + words.height
                Item {
                    id: face
                    width: parent.width; height: pick.tileH
                    opacity: pick.live ? 1 : 0.5
                    MbPool { anchors.fill: parent; kind: "tile"; plain: true; radius: Theme.r1; wear: false; hover: hov.hovered && !tile.on }
                    Rectangle { anchors.fill: parent; radius: Theme.r1; color: "transparent"; antialiasing: true; border.width: 1; border.color: Theme.mbA(tile.on ? 0.30 : 0.10) }
                    Loader {
                        anchors.centerIn: parent
                        width: tile.index === 0 ? 62 : tile.index === 1 ? 74 : 76; height: 124
                        opacity: tile.on ? 1 : 0.7
                        sourceComponent: tile.index === 0 ? dClassic : tile.index === 1 ? dOpen : dBoard
                    }
                    MbMark { on: tile.on; under: true }
                    FocusRing { anchors.fill: parent; radius: Theme.r1; active: pick.activeFocus && tile.on }
                }
                Column {
                    id: words
                    anchors { top: face.bottom; topMargin: Theme.s4 }
                    width: parent.width
                    spacing: Theme.s1
                    Text { width: parent.width; textFormat: Text.PlainText; text: tile.modelData.label; color: tile.on ? Theme.swText : Theme.textSoft; font.family: Theme.fUiTitle; font.weight: Font.Medium
                           font.pixelSize: Theme.tHead; elide: Text.ElideRight; renderType: Theme.textCrisp }
                    Text { width: parent.width; textFormat: Text.PlainText; text: tile.modelData.sub; color: Theme.textSoft; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                           wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; renderType: Theme.textCrisp }
                }
                HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: pick.select(tile.index) }
                Accessible.role: Accessible.RadioButton
                Accessible.name: tile.modelData.label
                Accessible.description: tile.modelData.sub
                Accessible.checkable: true
                Accessible.checked: tile.on
                Accessible.onPressAction: pick.select(tile.index)
            }
        }
    }
}
