import ".."
import QtQuick

// matte-tile-1206 STEP 2: a Files toolbar button drawn as the MatteTile (the extracted Start app-icon tile; ice/white strip = the default).
// Same API as AppGhost (icon, mark, tip, keys, on, checked, enabled, tapped) so the toolbar changes only its type. No styling of its own:
// the plate is MatteTile; the glyph is the house SetGlyph in the plate's own ink (Theme.matteInks[0]).
Item {
    id: t
    property string icon: ""
    property string mark: ""
    property string tip: ""
    property string keys: ""
    property bool on: false
    property bool checked: false
    property var win: null                              // the Files window: with a sheet or Quick look over the folder, Tab leaves the toolbar alone
    property int size: Theme.s10 - Theme.s2             // the plate: 36 px, 32 of it plate
    signal tapped()

    // the keyboard: a stop of the toolbar (FiBody walks them; Enter or Space presses it), as it was when these were AppGhost
    readonly property string tabPart: "tools"
    property bool tabHome: false                        // Tab lands on this one (the view that is on)
    activeFocusOnTab: t.activeFocus || (t.enabled && (!t.win || (!t.win.sheet.length && !t.win.previewPath.length)))
    Keys.forwardTo: t.win && t.win.ap ? [t.win.ap.desk] : []
    function press() { if (t.enabled) t.tapped(); }

    readonly property bool _lit: hov.hovered || t.activeFocus
    implicitHeight: t.size
    implicitWidth: t.size + (t.mark !== "" ? Theme.s2 + label.implicitWidth + Theme.s4 : 0)
    opacity: !t.enabled ? 0.35 : (t.on || t.checked || t._lit) ? 1 : 0.86
    Behavior on opacity { NumberAnimation { duration: Theme.durHover; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveMove } }

    MatteTile { bleed: Theme.mxBleed; mx: Theme.mx
        id: tile
        size: t.size
        scale: tap.pressed ? 0.96 : hov.hovered ? 1.04 : 1
        Behavior on scale { NumberAnimation { duration: Theme.durHover; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveMove } }
        SetGlyph { mx: Theme.mx
            anchors.centerIn: parent
            name: t.icon !== "" ? t.icon : "gear"
            size: Theme.iconMenu
            color: Theme.matteInks[0]
        }
    }
    // Midnight Ink: the chosen view shows - a quiet ice edge on the tile and a thin ice marker under it
    Rectangle { visible: t.on || t.checked; x: 2; y: 2; width: 32; height: 32; radius: Theme.rPlate; color: "transparent"
        border.width: 1; border.color: Theme.mxBleed ? Theme.swaRing(Qt.rgba(Theme.swaAccentIceDim.r, Theme.swaAccentIceDim.g, Theme.swaAccentIceDim.b, 0.7)) : Qt.rgba(Theme.swaAccentIceDim.r, Theme.swaAccentIceDim.g, Theme.swaAccentIceDim.b, 0.7) }
    FocusRing { width: t.size; height: t.size; radius: Theme.rPlate + 2; active: t.activeFocus }
    Rectangle { visible: t.on || t.checked; x: 18 - 7; y: t.size - 3; width: 14; height: 2; radius: 1; color: Theme.swaAccentIce }
    Text {
        id: label
        visible: t.mark !== ""
        x: t.size + Theme.s2; anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: t.mark
        color: Theme.swaTextValue
        font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.Medium
        renderType: Theme.textCrisp
    }
    KitTip { mx: Theme.mx; hovered: hov.hovered; text: t.tip; kbd: t.keys }
    HoverHandler { id: hov; enabled: t.enabled; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; enabled: t.enabled; onTapped: t.tapped() }
    Accessible.role: Accessible.Button
    Accessible.name: t.tip !== "" ? t.tip : t.mark
    Accessible.focusable: true
    Accessible.checkable: t.checked
    Accessible.checked: t.checked || t.on
    Accessible.onPressAction: t.press()
}
