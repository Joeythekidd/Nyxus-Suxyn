import QtQuick
import QtQuick.Layouts

// ── APP KIT ─────────────────────────────────────────────────────────────────
// AppNav — one entry of an app's LEFT RAIL, in the shell's rail grammar.
//
// WHAT CHANGED. The API is exactly what it was (`icon`, `label`, `count`,
// `current`, `cap`, `focusRing`, `tapped()`), so Sysmon, Files, Media, Store,
// Reader and the rest keep working untouched. What moved is the paint: it was
// a SetEtch chamfered plate in FaceKit's instrument colours (instWashHot /
// instLine / instLit — a parallel palette that carries its own hex literals
// and does NOT follow the look), and it is now the shell's own index entry,
// SetIndexRow.qml, token for token:
//
//   current   ground Theme.accent @ 0.20 · edge Theme.lookSeam @ 0.80 · r2
//             a 4 px Theme.accent tick on the left edge, 20 tall
//   hover     HoverWash, the one shared hover treatment (never on the current
//             entry: it is where you already are)
//   glyph     SetGlyph 16, ring-less — grammar §9c2 for anything under 20 px
//   label     Theme.fUi / Theme.tBody · DemiBold + Theme.textValue when current,
//             Normal + Theme.textSoft otherwise
//   count     Theme.fNum / Theme.tLabel / Theme.textLabel
//   cap       AppCap — the one section label in the kit
//   focus     2 px Theme.tokenAccentInteractive @ Theme.aFocus
//
// So an app's rail, the Settings index and Sysmon's rail are now one control.
Item {
    id: n
    // polish-1207 D: the owning window's accent, found once when the item is built (the walk is bounded and
    // happens on completion, never per frame). Outside an app window it falls back to the system ice, so the
    // Settings index and any non-app rail are unchanged.
    property color winAccent: Theme.accentIceDim   // the LIT stop (appHueDim is a ground, far too dark for a 2 px marker)
    function _findWinAccent() {
        var p = n.parent, k = "isAppWindow", i = 0;
        while (p && i++ < 24) {
            if (p[k] === true) { n.winAccent = Qt.binding(function () { return p.accent; }); return; }
            p = p.parent;
        }
        n.winAccent = Qt.binding(function () { return Theme.accentIceDim; });
    }
    Component.onCompleted: n._findWinAccent()
    onParentChanged: n._findWinAccent()
    property string icon: ""
    property string label: ""
    property string count: ""
    property bool badge: false          // the count is a call to act (updates waiting): drawn as a copper pill
    property bool current: false
    property string cap: ""
    property bool focusRing: false
    signal tapped()

    Accessible.role: n.cap.length > 0 ? Accessible.StaticText : Accessible.Button
    Accessible.name: n.cap.length > 0 ? n.cap : (n.count.length > 0 ? n.label + ", " + n.count : n.label)
    Accessible.focusable: n.cap.length === 0
    Accessible.checkable: n.cap.length === 0
    Accessible.checked: n.current
    Accessible.onPressAction: n.tapped()

    readonly property bool hot: hh.hovered && !n.current && n.cap.length === 0

    // ── Phase 10: the rail from the keyboard ─────────────────────────────
    // Tab reaches every entry (not the section caps), Enter / Space opens it, Up / Down walk to the
    // previous / next entry of the same rail, and the focus ring shows where you are. Apps that drive their
    // rail themselves (focusRing) are unchanged.
    readonly property bool isAppNav: true
    activeFocusOnTab: n.cap.length === 0 && n.enabled && n.visible
    function _step(fwd) {
        var it = n.nextItemInFocusChain(fwd), guard = 0;
        while (it && it !== n && guard++ < 64) {
            if (it.isAppNav === true && it.parent === n.parent) { it.forceActiveFocus(Qt.TabFocusReason); return true; }
            it = it.nextItemInFocusChain(fwd);
        }
        return false;
    }
    Keys.onReturnPressed: function (e) { if (n.cap.length === 0) { n.tapped(); e.accepted = true; } else e.accepted = false; }
    Keys.onEnterPressed: function (e) { if (n.cap.length === 0) { n.tapped(); e.accepted = true; } else e.accepted = false; }
    Keys.onSpacePressed: function (e) { if (n.cap.length === 0) { n.tapped(); e.accepted = true; } else e.accepted = false; }
    Keys.onUpPressed: function (e) { e.accepted = n._step(false); }
    Keys.onDownPressed: function (e) { e.accepted = n._step(true); }

    Layout.fillWidth: true
    implicitWidth: 200
    implicitHeight: n.cap.length > 0 ? 32 : Theme.gramRowCompact + 4

    AppCap {
        visible: n.cap.length > 0
        label: n.cap
        anchors.left: parent.left
        anchors.leftMargin: Theme.s5
        anchors.right: parent.right
        anchors.rightMargin: Theme.s5
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.s2
    }

    Item {
        visible: n.cap.length === 0
        anchors.fill: parent

        // Midnight Ink (polish-1207 P4): the SAME chosen-entry treatment as the Settings index — a brighter
        // matte tile with a thin ice marker on its left edge. It used to be a RimLight plate that is ON, which
        // under Ink means the ice tile (#123A40) inside a .42 ice ring: a loud tinted box with a border all the
        // way round, next to a Settings sidebar that uses a neutral tile and a 2 px marker. Two sidebars in one
        // system cannot answer "which one am I on?" two different ways. The marker below is the one answer.
        SmoothRect { visible: Theme.rose && n.current; anchors.fill: parent; radius: Theme.rPlate     // C1: analytic edge
            color: Theme.matteControlHover; border.width: 1; border.color: Theme.matteHairline }
        SmoothRect {
            visible: !Theme.rose
            anchors.fill: parent
            radius: Theme.r2
            color: n.current ? Theme.soften(Theme.accent, 0.20) : "transparent"
            border.width: n.current ? 1 : 0
            border.color: Theme.soften(Theme.weave, 0.7)     // copper weave: the current entry's edge + tick, as in the Settings index
        }
        Rectangle {
            visible: n.current
            x: 0
            anchors.verticalCenter: parent.verticalCenter
            // Midnight Ink: the marker is the 2 px ice line the Settings nav uses; the old 4 px copper bar was
            // the pre-Ink mark and it sat on top of the (now removed) lit plate
            width: Theme.rose ? 2 : 4; height: 20; radius: Theme.rose ? 1 : 2
            // polish-1207 D: the rail marker is the app's OWN accent, so Files reads azure, Notes violet,
            // Media magenta — while the tile under it, the glass around it and the type on it are identical in
            // every app. Identity in the accent, unity in the material.
            color: Theme.rose ? n.winAccent : Theme.weave
        }
        HoverWash {
            anchors.fill: parent
            radius: Theme.rose ? Theme.rPlate : Theme.r2; rose: Theme.rose
            hovered: n.hot
            pressed: tap.pressed && !n.current
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.s5
            anchors.rightMargin: Theme.s5
            spacing: Theme.s4
            SetGlyph {
                visible: n.icon !== ""
                name: n.icon !== "" ? n.icon : "gear"
                size: 16
                color: n.current ? (Theme.rose ? Theme.roseWhite : Theme.textValue) : Theme.textSoft
            }
            Text { textFormat: Text.PlainText;
                Layout.fillWidth: true
                text: n.label
                color: n.current ? (Theme.rose ? Theme.roseWhite : Theme.textValue) : Theme.rose && n.hot ? Theme.textValue : Theme.textSoft
                style: Theme.rose && n.current ? Text.Raised : Text.Normal
                styleColor: Theme.roseShadowInk
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                font.weight: Theme.rose ? Font.Medium : n.current ? Font.DemiBold : Font.Normal
                renderType: Theme.textCrisp
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            Item {
                visible: n.count.length > 0 && n.badge
                Layout.preferredWidth: Math.max(20, bdg.implicitWidth + Theme.s4 * 2)
                Layout.preferredHeight: 20
                SmoothRect {
                    anchors.fill: parent
                    radius: height / 2
                    color: n.current ? Theme.weave : Theme.soften(Theme.weave, 0.85)
                }
                Text { textFormat: Text.PlainText;
                    id: bdg
                    anchors.centerIn: parent
                    text: n.count
                    color: Theme.void_
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tLabel
                    font.weight: Font.DemiBold
                    renderType: Theme.textCrisp
                }
            }
            Text { textFormat: Text.PlainText;
                visible: n.count.length > 0 && !n.badge
                text: n.count
                color: Theme.rose && n.current ? Theme.roseWhite : Theme.textLabel
                font.family: Theme.fNum
                font.pixelSize: Theme.tLabel
                font.features: ({ "tnum": 1 })
                renderType: Theme.textCrisp
            }
        }
        SmoothRect {
            anchors.fill: parent
            radius: Theme.r2
            visible: n.focusRing || n.activeFocus
            color: "transparent"
            border.width: Theme.focusW
            border.color: Theme.rose ? Theme.ringInk : Theme.soften(Theme.tokenAccentInteractive, Theme.focusA)
        }
        HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: tap; onTapped: n.tapped() }
    }
}
