// Nyxus Suxyn — SetIndexRow: one entry of the Settings section index (redesign build phase, 2026-11-28).
// Ported from the approved preview's StWindow index (.preview-home/shell/StWindow.qml): a 40 px row,
// a 22 px disc, the section name, its page count on the right. The current section is a filled pill
// with a 4 px accent tick on its left edge. The index is a list on the window floor, not a card.
import QtQuick

Item {
    id: nav
    property string disc: ""
    property string glyph: "gear"
    property string label: ""
    property string count: ""
    property bool current: false
    property bool focusRing: false
    signal tapped()

    width: parent ? parent.width : 224
    height: 40
    // HOVER AND PRESS: the one shared treatment, HoverWash (polish 2026-11-28). It replaces the faint
    // accent fill and the brighter label a hovered entry used to get. The CURRENT entry keeps its lit pill
    // and tick and takes no wash: it is where you already are.
    readonly property bool hot: hov.hovered && !nav.current

    // B7: the Settings index from the keyboard: Tab reaches an entry, Enter / Space opens it, Up / Down walk
    // to the neighbouring entry, and a screen reader hears "<section>, <n> pages, button, checked".
    readonly property bool isIndexRow: true
    activeFocusOnTab: nav.enabled && nav.visible
    Accessible.role: Accessible.Button
    Accessible.name: nav.count.length > 0 ? qsTr("%1, %2 pages").arg(nav.label).arg(nav.count) : nav.label
    Accessible.focusable: true
    Accessible.checkable: true
    Accessible.checked: nav.current
    Accessible.onPressAction: nav.tapped()
    function _step(fwd) {
        var it = nav.nextItemInFocusChain(fwd), guard = 0;
        while (it && it !== nav && guard++ < 64) {
            if (it.isIndexRow === true && it.parent === nav.parent) { it.forceActiveFocus(Qt.TabFocusReason); return true; }
            it = it.nextItemInFocusChain(fwd);
        }
        return false;
    }
    Keys.onReturnPressed: nav.tapped()
    Keys.onEnterPressed: nav.tapped()
    Keys.onSpacePressed: nav.tapped()
    Keys.onUpPressed: function (e) { e.accepted = nav._step(false); }
    Keys.onDownPressed: function (e) { e.accepted = nav._step(true); }

    // ROSE: the current section is a plate that is ON (the light comes up from its foot); the others are quiet rows
    // Midnight Ink: the current section is a brighter matte tile, NO outline; its ice marker is drawn by the sidebar
    // (Settings.qml) as ONE marker that slides between sections
    // 12-11 BLACK FROM THE GLASS (Theme.mxBleed): current = the deepest pool + a white point; hover = a pool that spreads
    MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: nav.current ? "deep" : "none"; radius: 12; wear: false
        feather: nav.current ? [14, 6, 1] : Theme.mbHover; hover: nav.hot && !nav.current; focused: nav.activeFocus }
    MbMark { visible: Theme.mxBleed; on: nav.current }
    Rectangle { visible: !Theme.mxBleed && Theme.rose && nav.current; anchors.fill: parent; radius: Theme.rPlate; antialiasing: true; color: Theme.matteControlHover
        border.width: Theme.threeBlacks ? 1 : 0; border.color: Theme.tbOnFlat   // 12-11 Gate 2: Raised + the cream on-rim, like every chosen item (was tbEdgeRaised)
        LitRim { mx: Theme.mx; visible: Theme.threeBlacks && Theme.litRims; anchors.fill: parent; radius: parent.radius; on: true } }   // the kit: chosen = lit, not outlined
    Loader { active: !Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
        sourceComponent: SmoothRect {
            radius: Theme.r2
            color: nav.current ? Theme.soften(Theme.accent, 0.20) : "transparent"
            border.width: nav.current ? 1 : 0
            border.color: Theme.soften(Theme.weave, 0.7)
        } }
    Rectangle { visible: nav.current && !Theme.rose && !Theme.mxBleed; x: 0; anchors.verticalCenter: parent.verticalCenter
        width: 4; height: 20; radius: 2; color: Theme.weave }
    Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent
        sourceComponent: HoverWash {
            radius: Theme.rose ? Theme.rPlate : Theme.r2; rose: Theme.rose
            hovered: nav.hot
            pressed: tap.pressed && !nav.current
        } }
    SetDisc { x: Theme.s6; anchors.verticalCenter: parent.verticalCenter; disc: nav.disc; glyph: nav.glyph; size: 22 }
    Text { x: Theme.s6 + 22 + Theme.s4 + 2; anchors.verticalCenter: parent.verticalCenter
        width: parent.width - x - cnt.width - Theme.s6 - Theme.s4; elide: Text.ElideRight
        textFormat: Text.PlainText
        text: nav.label; color: Theme.mxBleed ? (nav.current || nav.hot ? Theme.mbW : Theme.mbT1) : nav.current ? (Theme.rose ? Theme.roseWhite : Theme.textValue) : Theme.rose && nav.hot ? Theme.textValue : Theme.textSoft
        style: Theme.rose && nav.current ? Text.Raised : Text.Normal; styleColor: Theme.roseShadowInk
        font.family: Theme.fUi; font.pixelSize: Theme.tBody
        font.weight: Theme.rose ? Font.Medium : nav.current ? Font.DemiBold : Font.Normal; renderType: Theme.textCrisp }
    Text { id: cnt
        anchors { right: parent.right; rightMargin: Theme.s6 + (Theme.mxBleed && nav.current ? 14 : 0); verticalCenter: parent.verticalCenter }
        text: nav.count; color: Theme.mxBleed ? Theme.mbT2 : Theme.rose && nav.current ? Theme.roseWhite : Theme.textLabel; font.family: Theme.fNum; font.pixelSize: Theme.tLabel
        renderType: Theme.textCrisp }
    RoseRing { shown: (nav.focusRing || nav.activeFocus) && !(Theme.rose && nav.current) && !Theme.mxBleed; ringRadius: Theme.r2
        anchors.margins: 0; radius: Theme.rose ? Theme.rPlate : Theme.r2 }
    HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; onTapped: nav.tapped() }
}
