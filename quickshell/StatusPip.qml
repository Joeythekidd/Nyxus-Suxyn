pragma ComponentBehavior: Bound
// Tracking / alert pip. Cyan = live. Amber = waiting or failed. Magma = armed.
import QtQuick

Rectangle {
    id: pip
    // THEME ROLLOUT 2a: opt-in master look (surfaces pass Theme.mx; bar / lock / greeter leave it false = today)
    property bool mx: false

    property string kind: "ice"   // ice | amber | magma | off
    property bool pulse: false
    // m-44: the dot stays a plain dot; a light with no text beside it names itself on hover (opt-in, so the lock is untouched)
    property bool tip: false
    readonly property string stateText: pip.kind === "amber" ? qsTr("Waiting or failed") : pip.kind === "magma" ? qsTr("Armed") : pip.kind === "ice" ? qsTr("Live") : ""
    // PERF 2026-11-19 · hidden-window gate. An Item's `visible` stays true
    // inside a window that is closed (unmapped), so an animation keyed on
    // `visible` alone kept ticking for a surface nobody could see. True only
    // while this item AND its window are actually on screen.
    readonly property bool _shown: pip.visible && pip.Window.window !== null
                                   && pip.Window.window.visible

    width: 7
    height: 7
    radius: 3.5
    Accessible.role: Accessible.StaticText
    Accessible.name: pip.stateText
    visible: pip.kind !== "off"
    // two-tone rule (0fd6398e): under the master look only a state that needs attention is coloured. ice (live / ok) stays
    // white; amber (waiting or failed) is the hot tone; magma (armed) is the bad tone. No green, no yellow.
    color: pip.mx && Theme.mxBleed ? (pip.kind === "magma" ? Theme.lmBad : pip.kind === "amber" ? Theme.lmHot : Theme.mbW)
         : pip.kind === "magma" ? Theme.paintLayers.magma[5]
         : pip.kind === "amber" ? Theme.goldGlow
         : (pip.mx ? Theme.tokenAccentInteractive : Theme.keepTokenAccentInteractive)
    opacity: pip.pulse ? 0.45 : 1.0

    HoverHandler { id: pipHov; enabled: pip.tip && pip.visible }
    Loader { active: pip.tip; anchors.fill: parent; sourceComponent: KitTip { mx: pip.mx; hovered: pipHov.hovered; text: pip.stateText; side: "above" } }

    SequentialAnimation on opacity {
        running: !Prefs.reducedMotion && pip.pulse && pip._shown
        loops: Animation.Infinite
        NumberAnimation { to: 1.0; duration: Theme.durRise; easing.type: Easing.OutQuint }
        NumberAnimation { to: 0.35; duration: Theme.durSettle; easing.type: Easing.OutQuint }
    }
}
