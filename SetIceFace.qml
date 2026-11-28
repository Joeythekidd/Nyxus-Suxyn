// Nyxus Suxyn — SetIceFace, as a row (redesign build phase, 2026-11-28).
//
// This was the etched "face" tile: a chamfered plate with a small-caps kicker, a big reading in
// the display face, a caption, a detail line and a fill bar - 111 of them across 15 Settings
// pages (every Wi-Fi network, every Bluetooth device, every drive, every status fact). The
// approved pages have ONE card pattern, the row (StRow), and their network list is rows:
// "xfinitywifi / Open · good signal ›" (StSettingsNetwork).
//
// So a face is now that row. Nothing a page wrote had to change:
//   caption  -> the row's title          kicker + detail -> its caption line
//   reading  -> the value on the right   fillPct         -> the hairline meter
//   selected -> the row is marked (accent edge)          interactive -> it can be activated
import QtQuick
import QtQuick.Layouts

SetRow {
    id: face

    property string kicker: ""
    property string reading: ""
    property color readingTint: "transparent"
    property string caption: ""
    property string detail: ""
    property real fillPct: -1
    property bool selected: false
    property bool attention: false
    property bool interactive: false
    property bool compact: false
    property bool hovered: false
    signal paintIgnite()
    signal paintWake()

    // "ETHERNET" -> "Ethernet": the kicker was set in capitals for the tile's small caps
    function _plain(s) {
        var t = String(s || "");
        if (t === "" || t !== t.toUpperCase()) return t;
        return t.charAt(0) + t.substring(1).toLowerCase();
    }

    title: face.caption !== "" ? face.caption : face._plain(face.kicker)
    sub: {
        var bits = [];
        if (face.caption !== "" && face.kicker !== "") bits.push(face._plain(face.kicker));
        if (face.detail !== "") bits.push(face.detail);
        return bits.join(" · ");
    }
    valueText: face.reading
    meter: face.fillPct >= 0 ? Math.max(0, Math.min(1, face.fillPct / 100)) : -1
    // the icon is chosen from what the face is about: its kicker, then its caption
    icon: ""
    readonly property string _about: face.kicker + " " + face.caption
    navigates: face.interactive
    chevron: face.interactive && !face.selected

    Accessible.role: face.interactive ? Accessible.Button : Accessible.StaticText
    Accessible.checkable: face.interactive
    Accessible.checked: face.selected
    Accessible.name: [face.kicker, face.reading, face.caption, face.detail]
                     .filter(function (s) { return s && s !== ""; }).join(" · ")

    // the chosen one of a set (the network you are on, the device that is the output)
    SmoothRect {
        parent: face
        anchors.fill: parent
        z: 5
        visible: face.selected
        radius: Theme.r2
        color: Theme.soften(Theme.accent, Theme.aFaint)
        border.width: 1
        border.color: Theme.soften(Theme.accent, Theme.aStrong)
    }
    // something is in flight or failed for this one
    StatusPip {
        parent: face
        anchors { right: parent.right; top: parent.top; rightMargin: Theme.s4; topMargin: Theme.s4 }
        z: 6
        kind: face.attention ? "ice" : "off"
        pulse: face.attention
    }
}
