pragma ComponentBehavior: Bound
// Nyxus Suxyn - a setting CHOSEN BY PICTURE (touchpad-page-1212; the owner 12-12: pages that "show your mouse pad
// and then ask you which you want").
//
// The same control as a segmented SetChoice - one value out of a short known set, written to the store under
// `key` - but each option is a small DRAWING of what it does with its name under it, so the choice is made by
// looking and not by reading. The drawings are SetPickArt.js (white, no colour of their own); a choice that is a
// thing (a sound output) is that thing's tile, the same picture its page and its device card show (T-0184).
// No tile draws a pool at rest (one surface): each is a thin rim; the chosen one is drawn brighter and carries
// the chosen mark (MbMark) along its foot.
//
//   options   [{ value, label, art }]   `art` is a SetPickArt kind
// Keyboard: Tab reaches the control, Left / Right move the choice, as on a segmented SetChoice.
import QtQuick
import "SetPickArt.js" as SetPickArt

Item {
    id: pick

    property string key: ""
    property var defaultValue: false
    property var options: []
    property real tone: 0.35                 // kept for callers (`tone: page.tone`); nothing here is tinted
    property int tileW: 124
    property int tileH: 70
    property var value: pick.key !== "" ? SettingsStore.value(pick.key, pick.defaultValue) : pick.defaultValue
    signal chosen(var value)

    readonly property int _at: {
        for (var i = 0; i < pick.options.length; ++i)
            if (String(pick.options[i].value) === String(pick.value)) return i;
        return -1;
    }
    readonly property string currentLabel: pick._at >= 0 ? String(pick.options[pick._at].label) : ""

    function select(v) {
        if (String(v) === String(pick.value)) return;
        if (pick.key !== "") SettingsStore.setValue(pick.key, v);
        else pick.value = v;
        pick.chosen(v);
    }
    function _step(d) {
        var n = pick.options.length;
        if (n === 0) return;
        var i = pick._at < 0 ? 0 : Math.max(0, Math.min(n - 1, pick._at + d));
        pick.select(pick.options[i].value);
    }

    implicitWidth: tiles.implicitWidth
    implicitHeight: tiles.implicitHeight
    activeFocusOnTab: pick.options.length > 0
    Keys.onLeftPressed: pick._step(-1)
    Keys.onRightPressed: pick._step(1)
    Accessible.role: Accessible.RadioButton
    Accessible.name: Theme.a11yLabel(pick)
    Accessible.description: pick.currentLabel
    Accessible.focusable: pick.options.length > 0

    Row {
        id: tiles
        spacing: Theme.s4
        Repeater {
            model: pick.options
            Item {
                id: tile
                required property var modelData
                required property int index
                readonly property bool on: tile.index === pick._at
                width: pick.tileW
                height: pick.tileH + Theme.s3 + name.height
                opacity: pick.enabled ? 1 : 0.4

                Item {
                    id: face
                    width: parent.width
                    height: pick.tileH
                    // one-surface: no pool at rest; the tile is told apart by a thin rim, the chosen one by the mark and brighter ink
                    MbPool { anchors.fill: parent; kind: "tile"; plain: true; radius: Theme.r1; wear: false; hover: hov.hovered && !tile.on }
                    Rectangle { anchors.fill: parent; radius: Theme.r1; color: "transparent"; antialiasing: true
                                border.width: 1; border.color: Theme.mbA(tile.on ? 0.30 : 0.10) }
                    Canvas {
                        id: art
                        anchors.fill: parent
                        antialiasing: true
                        Accessible.ignored: true
                        // white in every look (T-0184: the plum these stood in went; one that is not chosen is drawn at 0.62)
                        readonly property color ink: Theme.mbW
                        readonly property string sig: String(tile.modelData.art) + tile.on + width + "x" + height + art.ink
                        onSigChanged: art.requestPaint()
                        onAvailableChanged: if (art.available) art.requestPaint()
                        onPaint: { if (art.real) { art.getContext("2d").reset(); return; } SetPickArt.paint(art.getContext("2d"), art.width, art.height, String(tile.modelData.art || ""), art.ink, tile.on); }
                        // a choice that stands for a thing (the sound outputs) is the thing's tile, as its page draws it (T-0184;
                        // Magma keeps the line drawing)
                        readonly property string thing: Theme.lookMagma ? "" : SetPickArt.thing(String(tile.modelData.art || ""))
                        readonly property bool real: art.thing !== ""
                        onRealChanged: art.requestPaint()
                        Loader {
                            active: art.real; visible: active
                            anchors.centerIn: parent
                            readonly property int side: Math.round(Math.min(art.width, art.height) * 0.9)
                            width: side; height: side
                            sourceComponent: SetHeroArt { kind: art.thing }
                        }
                    }
                    MbMark { on: tile.on; under: true }
                    // the keyboard's place: a thin white rim on the chosen tile while the control has focus
                    FocusRing { anchors.fill: parent; radius: Theme.r1; active: pick.activeFocus && tile.on }      // T-0187: the one outline
                }
                MbT {
                    id: name
                    anchors { top: face.bottom; topMargin: Theme.s3; horizontalCenter: parent.horizontalCenter }
                    width: Math.min(Math.ceil(implicitWidth), tile.width)
                    elide: Text.ElideRight
                    text: String(tile.modelData.label)
                    px: 11
                    tone: tile.on ? 0 : 2
                }
                HoverHandler { id: hov; enabled: pick.enabled; cursorShape: Qt.PointingHandCursor }
                TapHandler { enabled: pick.enabled; onTapped: pick.select(tile.modelData.value) }      // a click chooses; only the keyboard shows the focus rim
                Accessible.role: Accessible.RadioButton
                Accessible.name: String(tile.modelData.label)
                Accessible.checkable: true
                Accessible.checked: tile.on
                Accessible.onPressAction: pick.select(tile.modelData.value)
            }
        }
    }
}
