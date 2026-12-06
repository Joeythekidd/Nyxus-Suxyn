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
//   label     Theme.fUi / Theme.tBody · DemiBold + Theme.text when current,
//             Normal + Theme.textMuted otherwise
//   count     Theme.fNum / Theme.tLabel / Theme.textDim
//   cap       AppCap — the one section label in the kit
//   focus     2 px Theme.tokenAccentInteractive @ Theme.aFocus
//
// So an app's rail, the Settings index and Sysmon's rail are now one control.
Item {
    id: n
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

        // ROSE: as the Settings index: the current entry is a plate that is ON
        Loader { active: Theme.rose && n.current; anchors.fill: parent; sourceComponent: RimLight { radius: Theme.rPlate; small: true; on: n.current
            ignite: false; spill: 0.7; hot: hh.hovered } }
        SmoothRect {
            visible: !Theme.rose
            anchors.fill: parent
            radius: Theme.r2
            color: n.current ? Theme.soften(Theme.accent, 0.20) : "transparent"
            border.width: n.current ? 1 : 0
            border.color: Theme.soften(Theme.copper, 0.7)     // copper weave: the current entry's edge + tick, as in the Settings index
        }
        Rectangle {
            visible: n.current && !Theme.rose
            x: 0
            anchors.verticalCenter: parent.verticalCenter
            width: 4; height: 20; radius: 2
            color: Theme.copper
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
                color: n.current ? (Theme.rose ? Theme.roseWhite : Theme.text) : Theme.textMuted
            }
            Text { textFormat: Text.PlainText;
                Layout.fillWidth: true
                text: n.label
                color: n.current ? (Theme.rose ? Theme.roseWhite : Theme.text) : Theme.rose && n.hot ? Theme.text : Theme.textMuted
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
                    color: Theme.rose ? Theme.roseBadgeInk : n.current ? Theme.copper : Theme.soften(Theme.copper, 0.85)
                    border.width: Theme.rose ? 1 : 0
                    border.color: Theme.soften(Theme.roseBlush, 0.70)
                }
                Text { textFormat: Text.PlainText;
                    id: bdg
                    anchors.centerIn: parent
                    text: n.count
                    color: Theme.rose ? Theme.roseBlush : Theme.void_
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tLabel
                    font.weight: Font.DemiBold
                    renderType: Theme.textCrisp
                }
            }
            Text { textFormat: Text.PlainText;
                visible: n.count.length > 0 && !n.badge
                text: n.count
                color: Theme.rose && n.current ? Theme.roseWhite : Theme.textDim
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
            border.color: Theme.rose ? Theme.roseBlush : Theme.soften(Theme.tokenAccentInteractive, Theme.focusA)
        }
        HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: tap; onTapped: n.tapped() }
    }
}
