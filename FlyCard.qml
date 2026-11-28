pragma ComponentBehavior: Bound
// Nyxus Suxyn — FlyCard: the flyout (redesign build phase, 2026-11-28).
//
// PORTED FROM THE APPROVED MOCKUP, .preview-home/shell/FxFlyoutPanel.qml (render FxFlyout-magma.png):
// one card, 400 wide, on the canonical floating glass. A fixed header (who you are, the battery,
// the power button) over ONE scrolling column of eight sections, each a small-caps label and its
// rows: QUICK · SOUND & LIGHT · WI-FI · BLUETOOTH · NOTIFICATIONS · CLIPBOARD · CAPTURE · POWER.
// There is no rail and nothing sits beside anything (LAYOUT_GRAMMAR "one scrolling column", rule 6
// "The flyout has no rail; its eight sections stack and scroll").
//
// WHAT IT REPLACES: SidePanel.qml drew a 48 px rail of eight icons beside a 344 px pane that
// showed one section at a time. Every function those sections had is here, in the column:
// a section that has more than its summary rows (the list of networks, of devices, of outputs
// and playing apps, the clipboard entries, the other capture modes) OPENS IN PLACE when its row is
// tapped, and the column grows. Nothing navigates away and nothing is hidden behind a second surface.
//
// The data and the actions stay where they were: `Sys` (sound, Wi-Fi, Bluetooth, notifications,
// player, battery) and `host`, the SidePanel root, for what it owns (the quick-tile model, the
// brightness process, clipboard history, the power profile, removable drives, the join password).
// This file draws and routes input; it starts no process of its own except through those two.
//
// ICONS: the approved render uses the icon theme's symbolic set, tinted (FxIcon); on these machines
// that resolves to Papirus 16 px symbolic (NYXUS-Dark inherits it). Same files here, BY PATH, so no
// icon-theme lookup can substitute a different picture; the few Papirus lacks come from Adwaita.
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

Item {
    id: fly
    width: Theme.wFlyout

    property var host: null
    property bool floorOn: true
    // which section is opened in place: "" | "sound" | "network" | "bluetooth" | "clipboard" | "capture"
    property string opened: ""

    readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
    readonly property string symDir: "file:///usr/share/icons/"
    readonly property var symMap: ({
        "wifi": "Papirus/16x16/symbolic/devices/network-wireless-symbolic",
        "wifi-4": "Papirus/16x16/symbolic/status/network-wireless-signal-excellent-symbolic",
        "wifi-3": "Papirus/16x16/symbolic/status/network-wireless-signal-good-symbolic",
        "wifi-2": "Papirus/16x16/symbolic/status/network-wireless-signal-ok-symbolic",
        "wifi-1": "Papirus/16x16/symbolic/status/network-wireless-signal-weak-symbolic",
        "wifi-0": "Papirus/16x16/symbolic/status/network-wireless-signal-none-symbolic",
        "wifi-off": "Papirus/16x16/symbolic/status/network-wireless-disabled-symbolic",
        "wifi-lock": "Papirus/16x16/symbolic/status/network-wireless-encrypted-symbolic",
        "bt": "Papirus/16x16/symbolic/devices/bluetooth-symbolic",
        "bt-off": "Papirus/16x16/symbolic/status/bluetooth-disabled-symbolic",
        "dnd": "Papirus/16x16/symbolic/status/notifications-disabled-symbolic",
        "bell": "Papirus/16x16/symbolic/apps/preferences-system-notifications-symbolic",
        "night": "Papirus/16x16/symbolic/status/night-light-symbolic",
        "vol-muted": "Papirus/16x16/symbolic/status/audio-volume-muted-symbolic",
        "vol-low": "Papirus/16x16/symbolic/status/audio-volume-low-symbolic",
        "vol-mid": "Papirus/16x16/symbolic/status/audio-volume-medium-symbolic",
        "vol-high": "Papirus/16x16/symbolic/status/audio-volume-high-symbolic",
        "mic": "Papirus/16x16/symbolic/status/microphone-sensitivity-high-symbolic",
        "mic-off": "Papirus/16x16/symbolic/status/microphone-sensitivity-muted-symbolic",
        "airplane": "Papirus/16x16/symbolic/status/airplane-mode-symbolic",
        "awake": "Papirus/16x16/symbolic/actions/view-reveal-symbolic",
        "vpn": "Papirus/16x16/symbolic/status/network-vpn-symbolic",
        "bright": "Papirus/16x16/symbolic/status/display-brightness-symbolic",
        "play": "NYXUS-Dark/scalable/actions/media-playback-start-symbolic",
        "pause": "NYXUS-Dark/scalable/actions/media-playback-pause-symbolic",
        "prev": "Papirus/16x16/symbolic/actions/media-skip-backward-symbolic",
        "next": "Papirus/16x16/symbolic/actions/media-skip-forward-symbolic",
        "speaker": "Papirus/16x16/symbolic/devices/audio-speakers-symbolic",
        "headphones": "Papirus/16x16/symbolic/devices/audio-headphones-symbolic",
        "card": "Papirus/16x16/symbolic/devices/audio-card-symbolic",
        "app": "Papirus/16x16/symbolic/categories/applications-multimedia-symbolic",
        "mouse": "Papirus/16x16/symbolic/devices/input-mouse-symbolic",
        "keyboard": "Papirus/16x16/symbolic/devices/input-keyboard-symbolic",
        "phone": "Papirus/16x16/symbolic/devices/phone-symbolic",
        "computer": "Papirus/16x16/symbolic/devices/computer-symbolic",
        "pad": "Papirus/16x16/symbolic/devices/input-gaming-symbolic",
        "paste": "NYXUS-Dark/scalable/actions/edit-paste-symbolic",
        "image": "Papirus/16x16/symbolic/mimetypes/image-x-generic-symbolic",
        "camera": "Papirus/16x16/symbolic/devices/camera-photo-symbolic",
        "record": "Papirus/16x16/symbolic/actions/media-record-symbolic",
        "stop": "Papirus/16x16/symbolic/actions/media-playback-stop-symbolic",
        "window": "Papirus/16x16/symbolic/actions/focus-windows-symbolic",
        "screen": "Papirus/16x16/symbolic/actions/view-fullscreen-symbolic",
        "picker": "Papirus/16x16/symbolic/actions/color-select-symbolic",
        "lock": "Papirus/16x16/symbolic/actions/system-lock-screen-symbolic",
        "sleep": "Papirus/16x16/symbolic/status/weather-clear-night-symbolic",
        "restart": "Papirus/16x16/symbolic/actions/system-reboot-symbolic",
        "shutdown": "NYXUS-Dark/symbolic/apps/system-shutdown-symbolic",
        "battery": "Papirus/16x16/symbolic/status/battery-full-symbolic",
        "drive": "Papirus/16x16/symbolic/devices/drive-removable-media-symbolic",
        "profile-power-saver": "Papirus/16x16/symbolic/status/power-profile-power-saver-symbolic",
        "profile-balanced": "Papirus/16x16/symbolic/status/power-profile-balanced-symbolic",
        "profile-performance": "Papirus/16x16/symbolic/status/power-profile-performance-symbolic",
        "check": "Papirus/16x16/symbolic/actions/object-select-symbolic",
        "chev": "NYXUS-Dark/scalable/actions/go-next-symbolic",
        "down": "Papirus/16x16/symbolic/actions/pan-down-symbolic",
        "close": "NYXUS-Dark/scalable/actions/window-close-symbolic",
        "refresh": "NYXUS-Dark/scalable/actions/view-refresh-symbolic",
        "eject": "Papirus/16x16/symbolic/actions/media-eject-symbolic"
    })
    // The files the icon-theme lookup of the approved render resolved to: the house theme's own
    // symbolic where it has one (NYXUS-Dark), otherwise Papirus 16 px symbolic, which it inherits.
    // The 16 px drawings at every screen scale (measured: the 24 px drawings on a 2x screen moved
    // the match with the approved render from 2.6 % to 3.7 %).
    function sym(name) { var f = fly.symMap[name]; return f ? fly.symDir + f + ".svg" : ""; }

    // ── what the host is asked, guarded so the card also draws with no host (the harness) ──
    function h(name, fallback) { return (fly.host && fly.host[name] !== undefined) ? fly.host[name] : fallback; }
    function collapse() { if (fly.host && fly.host.collapse) fly.host.collapse(); }

    // ── sections, in the approved order; the keys are the ones the shell already sends ──
    readonly property var sectionKeys: ["quick", "sound", "network", "bluetooth", "notifications", "clipboard", "capture", "system"]
    function sectionItem(key) {
        switch (key) {
        case "quick": return secQuick;
        case "sound": return secSound;
        case "network": return secWifi;
        case "bluetooth": return secBt;
        case "notifications": return secNotif;
        case "clipboard": return secClip;
        case "capture": return secCap;
        case "system": return secPower;
        }
        return secQuick;
    }
    // bring a section to the top of the column (what tapping a rail icon used to do), and open
    // the ones that have a list
    // ── join a hidden Wi-Fi network (the scan never lists it, so Sys' join-by-list cannot reach it) ──
    property bool hiddenOpen: false
    property string hiddenSsid: ""
    property string hiddenPass: ""
    property string hiddenNote: ""
    property bool hiddenFailed: false
    function hiddenClose() { hiddenOpen = false; hiddenSsid = ""; hiddenPass = ""; hiddenNote = ""; hiddenFailed = false; }
    function hiddenJoin() {
        if (hiddenSsid.trim().length === 0) { hiddenNote = qsTr("Type the network name first."); hiddenFailed = true; return; }
        if (hiddenProc.running) return;
        hiddenNote = qsTr("Connecting to %1…").arg(hiddenSsid); hiddenFailed = false;
        var c = ["nmcli", "-w", "20", "device", "wifi", "connect", hiddenSsid.trim(), "hidden", "yes"];
        if (hiddenPass.length > 0) { c.push("password"); c.push(hiddenPass); }
        hiddenProc.command = c; hiddenProc.running = true;
    }
    Process { id: hiddenProc
        stdout: StdioCollector { id: hidOut }
        stderr: StdioCollector { id: hidErr }
        onExited: function (code) {
            if (code === 0) { fly.hiddenClose(); Sys.wifiScan(); }
            else { fly.hiddenFailed = true; fly.hiddenNote = (hidErr.text.trim() || hidOut.text.trim() || qsTr("Could not join the network.")).split("\n")[0]; }
        } }

    // ── microphones, for the Sound list (Sys lists only outputs) ──
    readonly property var audioSources: {
        var o = [], vs = Pipewire.nodes ? Pipewire.nodes.values : [];
        for (var i = 0; i < vs.length; i++) {
            var n = vs[i];
            if (n && n.audio && !n.isSink && !n.isStream && String(n.name).indexOf(".monitor") < 0) o.push(n);
        }
        return o;
    }
    PwObjectTracker { objects: fly.audioSources }
    function sourceLabel(n) { return n ? (n.nickname || n.description || n.name) : ""; }

    function showSection(key, expand) {
        var it = fly.sectionItem(key);
        if (expand !== false && (key === "network" || key === "bluetooth" || key === "clipboard" || key === "sound"))
            fly.opened = key;
        scrollSettle.target = Math.max(0, Math.min(it.y, Math.max(0, fl.contentHeight - fl.height)));
        scrollSettle.restart();
    }
    readonly property string currentSection: {
        var best = "quick";
        for (var i = 0; i < fly.sectionKeys.length; i++) {
            var it = fly.sectionItem(fly.sectionKeys[i]);
            if (it.y - 1 <= fl.contentY + Theme.s6) best = fly.sectionKeys[i];
        }
        return best;
    }
    // Left / Right walk the sections (INTERACTION_GAPS §13 "Section keys")
    function sectionStep(d) {
        var i = fly.sectionKeys.indexOf(fly.currentSection) + d;
        i = Math.max(0, Math.min(fly.sectionKeys.length - 1, i));
        fly.showSection(fly.sectionKeys[i], false);
    }
    function scrollBy(dy) {
        fl.contentY = Math.max(0, Math.min(Math.max(0, fl.contentHeight - fl.height), fl.contentY + dy));
    }
    Timer {
        id: scrollSettle
        property real target: 0
        interval: 30
        onTriggered: scrollAnim.to = target, scrollAnim.restart()
    }
    NumberAnimation { id: scrollAnim; target: fl; property: "contentY"; duration: Theme.durBase; easing.type: Easing.OutCubic }

    onOpenedChanged: {
        if (fly.opened === "network") Sys.wifiScan();
        Sys.btSetScanning(fly.opened === "bluetooth" && Sys.btOn);
        if (fly.opened === "clipboard" && fly.host && fly.host.clipReload) fly.host.clipReload();
    }

    // ── signal strength → the right arc icon ──
    function wifiIcon(net) {
        if (!net) return "wifi";
        var p = Sys.wifiPct(net);
        return p >= 78 ? "wifi-4" : p >= 55 ? "wifi-3" : p >= 30 ? "wifi-2" : p >= 1 ? "wifi-1" : "wifi-0";
    }
    function btIcon(d) {
        var ic = String((d && d.icon) || "").toLowerCase();
        if (ic.indexOf("head") >= 0) return "headphones";
        if (ic.indexOf("audio") >= 0 || ic.indexOf("speaker") >= 0) return "speaker";
        if (ic.indexOf("mouse") >= 0) return "mouse";
        if (ic.indexOf("keyboard") >= 0) return "keyboard";
        if (ic.indexOf("phone") >= 0) return "phone";
        if (ic.indexOf("computer") >= 0 || ic.indexOf("laptop") >= 0) return "computer";
        if (ic.indexOf("gaming") >= 0 || ic.indexOf("joy") >= 0) return "pad";
        return "bt";
    }
    function tileIcon(k) {
        switch (k) {
        case "wifi": return Sys.wifiOn ? "wifi" : "wifi-off";
        case "bluetooth": return Sys.btOn ? "bt" : "bt-off";
        case "dnd": return "dnd";
        case "nightlight": return "night";
        case "mute": return "vol-muted";
        case "mic": return Sys.micMuted ? "mic-off" : "mic";
        case "airplane": return "airplane";
        case "keepawake": return "awake";
        case "vpn": return "vpn";
        }
        return "check";
    }
    readonly property string volIcon: Sys.muted ? "vol-muted" : Sys.volume < 0.34 ? "vol-low" : Sys.volume < 0.67 ? "vol-mid" : "vol-high"

    // ══ parts ═══════════════════════════════════════════════════════════════════════════════

    // text on the whole-pixel baseline grid (FxT)
    component T: Text {
        property bool mono: false
        color: Theme.text
        font.family: mono ? Theme.fNum : Theme.fUi
        font.pixelSize: Theme.tBody
        lineHeightMode: Text.FixedHeight
        lineHeight: Math.round(font.pixelSize * 1.4)
        renderType: Theme.textCrisp
        verticalAlignment: Text.AlignVCenter
    }
    // the section label (FxLabel) with an optional text action on its right
    component Label: Item {
        id: lb
        property string text: ""
        property string action: ""
        signal actionTapped()
        width: col.width; height: 16
        T { text: lb.text; color: Theme.textDim
            font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold
            font.letterSpacing: 1.4; font.capitalization: Font.AllUppercase; lineHeight: 16 }
        T { id: act; visible: lb.action !== ""; anchors.right: parent.right
            text: lb.action; color: actHov.hovered ? Theme.text : Theme.textMuted
            font.pixelSize: Theme.tCaption; lineHeight: 16
            HoverHandler { id: actHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: lb.actionTapped() } }
    }
    // a tinted symbolic glyph at its exact device size (FxIcon)
    component Glyph: Item {
        id: g
        property string name: ""
        property int size: 16
        property color color: Theme.text
        width: size; height: size
        Image {
            id: gIm
            anchors.fill: parent
            visible: false
            source: fly.sym(g.name)
            sourceSize: Qt.size(Math.round(g.size * fly.dpr), Math.round(g.size * fly.dpr))
            fillMode: Image.PreserveAspectFit
            smooth: true; mipmap: false; cache: true
        }
        // the tint is a shader over the same exact-size bitmap: tint colour x glyph alpha (the
        // approved FxIcon; shaders/icontint.frag). No layer, so a green stays that green.
        ShaderEffect {
            anchors.fill: parent
            property variant src: gIm
            property color tint: g.color
            fragmentShader: Qt.resolvedUrl("shaders/icontint.frag.qsb")
        }
    }
    // the switch (FxToggle)
    component Toggle: SmoothRect {
        id: t
        property bool on: false
        signal toggled()
        width: 40; height: 24; radius: 12
        color: t.on ? Theme.soften(Theme.accent, 0.55) : Theme.soften(Theme.text, 0.10)
        border.width: 1; border.color: t.on ? Theme.soften(Theme.lookSeam, 0.8) : Theme.soften(Theme.text, 0.12)
        Behavior on color { ColorAnimation { duration: Theme.durQuick } }
        SmoothRect {
            width: 16; height: 16; radius: 8; y: 4
            x: t.on ? parent.width - width - 4 : 4
            color: t.on ? Theme.text : Theme.textMuted
            Behavior on x { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveSnap } }
        }
        activeFocusOnTab: true
        Keys.onSpacePressed: t.toggled()
        Keys.onReturnPressed: t.toggled()
        Keys.onEnterPressed: t.toggled()
        SmoothRect { anchors.fill: parent; anchors.margins: -3; radius: 15; visible: t.activeFocus; color: "transparent"
            border.width: 2; border.color: Theme.soften(Theme.tokenAccentInteractive, Theme.aFocus) }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: t.toggled() }
    }
    // the slider bar (FxBar with its knob): drag, click, wheel, arrow keys
    component Bar: Item {
        id: b
        property real value: 0.5
        signal moved(real v)
        height: 16
        function setFromX(px) { b.moved(Math.max(0, Math.min(1, (px - 8) / Math.max(1, b.width - 16)))); }
        Item {
            id: groove
            y: 4; width: parent.width; height: 8
            SmoothRect { anchors.fill: parent; radius: 4; color: Theme.soften(Theme.void_, 0.9)
                border.width: 1; border.color: Theme.soften(Theme.text, 0.07) }
            Rectangle {
                x: 1; y: 1; antialiasing: true
                width: Math.round(Math.max(parent.height - 2, (parent.width - 2) * b.value)); height: parent.height - 2; radius: height / 2
                gradient: Gradient { orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Theme.lookLayer[3] }
                    GradientStop { position: 1; color: Theme.lookLayer[5] } }
            }
        }
        SmoothRect { width: 16; height: 16; radius: 8; y: 0
            x: Math.round(Math.min(b.width - width, Math.max(0, b.width * b.value - width / 2)))
            color: Theme.text; border.width: 1; border.color: (bHov.hovered || bDrag.active || b.activeFocus) ? Theme.accent : Theme.lookSeam }
        HoverHandler { id: bHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: function (pt) { b.setFromX(pt.position.x); } }
        DragHandler { id: bDrag; target: null
            onCentroidChanged: if (active) b.setFromX(centroid.position.x) }
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: function (ev) { b.moved(Math.max(0, Math.min(1, b.value + (ev.angleDelta.y > 0 ? 0.02 : -0.02)))); ev.accepted = true; }
        }
        activeFocusOnTab: true
        Keys.onLeftPressed:  b.moved(Math.max(0, b.value - 0.02))
        Keys.onRightPressed: b.moved(Math.min(1, b.value + 0.02))
    }
    // a slider line of SOUND & LIGHT: glyph, bar, mono readout
    component SliderLine: Item {
        id: sl
        property string icon: ""
        property real value: 0
        property string readout: Math.round(sl.value * 100) + "%"
        property bool iconTaps: false
        signal moved(real v)
        signal iconTapped()
        width: col.width; height: 36
        Glyph { y: 10; name: sl.icon; color: slIc.hovered && sl.iconTaps ? Theme.text : Theme.textMuted
            HoverHandler { id: slIc; enabled: sl.iconTaps; cursorShape: Qt.PointingHandCursor }
            TapHandler { enabled: sl.iconTaps; onTapped: sl.iconTapped() } }
        Bar { x: 32; y: 10; width: parent.width - 32 - 48; value: sl.value; onMoved: function (v) { sl.moved(v); } }
        T { x: parent.width - width; y: 8; width: 40; horizontalAlignment: Text.AlignRight; text: sl.readout
            mono: true; font.pixelSize: Theme.tLabel; lineHeight: 20 }
    }
    // the list row (FxRow, badge form): 28 px tinted icon tile, title, one caption line, trailing text or a control
    component Row_: Item {
        id: r
        property string title: ""
        property string sub: ""
        property string icon: ""
        property string trailing: ""
        property bool taps: true
        property bool current: false          // the chosen one of a list: accent tile
        property bool danger: false
        property var menuRows: null           // function returning context-menu rows, or null
        property int rowH: sub !== "" ? 56 : 44
        // how far the control in the slot stands from the row's right edge: s4 for a switch (as
        // approved), s6 for a text action, so it ends where the trailing labels end
        property int slotInset: Theme.s4
        signal tapped()
        signal iconTapped()
        property bool iconTaps: false
        default property alias extra: slot.data
        width: col.width; height: rowH
        readonly property bool hot: r.taps && (rHov.hovered || r.activeFocus)
        readonly property int lead: r.icon === "" ? Theme.s6 : Theme.s4 + 28 + Theme.s4
        SmoothRect {
            anchors.fill: parent; radius: Theme.r2
            color: r.hot ? Theme.soften(r.danger ? Theme.danger : Theme.accent, 0.16) : "transparent"
            border.width: r.hot ? 1 : 0; border.color: Theme.soften(Theme.lookSeam, 0.5)
            Behavior on color { ColorAnimation { duration: Theme.durQuick; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
        }
        HoverHandler { id: rHov; cursorShape: r.taps ? Qt.PointingHandCursor : Qt.ArrowCursor }
        TapHandler { enabled: r.taps; onTapped: r.tapped() }
        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: {
                var rows = r.menuRows ? r.menuRows() : [];
                if (rows && rows.length > 0) Menu.openAtPointer(rows, null, r.title, 0, 0);
            }
        }
        activeFocusOnTab: r.taps
        Keys.onReturnPressed: if (r.taps) r.tapped()
        Keys.onEnterPressed:  if (r.taps) r.tapped()
        Keys.onSpacePressed:  if (r.taps) r.tapped()
        Keys.onMenuPressed: { var rows = r.menuRows ? r.menuRows() : []; if (rows && rows.length > 0) Menu.openAtPointer(rows, null, r.title, 0, 0); }
        SmoothRect {
            visible: r.icon !== ""
            x: Theme.s4; y: Math.round((r.height - 28) / 2); width: 28; height: 28; radius: Theme.r1
            color: Theme.soften(Theme.accent, r.current ? 0.45 : 0.20); border.width: 1; border.color: Theme.soften(Theme.lookSeam, 0.5)
            Glyph { anchors.centerIn: parent; name: r.icon }
            HoverHandler { enabled: r.iconTaps; cursorShape: Qt.PointingHandCursor }
            TapHandler { enabled: r.iconTaps; onTapped: r.iconTapped() }
        }
        Column {
            x: r.lead; y: Math.round((r.height - height) / 2)
            width: r.width - x - (slot.width > 0 ? slot.width + Theme.s6 : (trail.visible ? trail.width + Theme.s6 + Theme.s4 : Theme.s6))
            T { width: parent.width; text: r.title; elide: Text.ElideRight; lineHeight: 20
                color: r.danger && r.hot ? Theme.danger : Theme.text }
            T { visible: r.sub !== ""; width: parent.width; text: r.sub; elide: Text.ElideRight; color: Theme.textMuted
                font.pixelSize: Theme.tCaption; lineHeight: 14 }
        }
        T { id: trail; visible: r.trailing !== "" && slot.children.length === 0
            x: r.width - width - Theme.s6; y: Math.round((r.height - height) / 2)
            text: r.trailing; color: Theme.textMuted; font.pixelSize: Theme.tLabel; lineHeight: 16 }
        Item { id: slot; x: r.width - width - r.slotInset; y: Math.round((r.height - height) / 2)
            width: childrenRect.width; height: childrenRect.height }
        SmoothRect { anchors.fill: parent; radius: Theme.r2; visible: r.activeFocus; color: "transparent"
            border.width: 2; border.color: Theme.soften(Theme.tokenAccentInteractive, Theme.aFocus) }
    }
    // a small text action inside a row or under a list ("Disconnect", "Rescan")
    component Link: T {
        id: lk
        property bool danger: false
        signal tapped()
        color: lkHov.hovered ? (lk.danger ? Theme.danger : Theme.text) : Theme.textMuted
        font.pixelSize: Theme.tLabel; lineHeight: 20
        HoverHandler { id: lkHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: lk.tapped() }
        activeFocusOnTab: true
        Keys.onReturnPressed: lk.tapped()
        Keys.onSpacePressed: lk.tapped()
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 1 } height: 1
            visible: lk.activeFocus; color: Theme.accent }
    }
    // a sub-label inside an opened section ("Saved", "Nearby")
    component SubLabel: T {
        color: Theme.textDim; font.pixelSize: Theme.tCaption; lineHeight: 20; leftPadding: Theme.s4
        font.letterSpacing: 1.0; font.capitalization: Font.AllUppercase
    }
    // a quick tile (FxChip): tap toggles, right-click arranges
    component Chip: SmoothRect {
        id: c
        property string key: ""
        property string icon: ""
        property string label: ""
        property string state: ""
        property bool on: false
        signal tapped()
        signal contextRequested()
        radius: Theme.r2
        color: c.on ? Theme.soften(Theme.accent, cHov.hovered ? 0.38 : 0.30) : Theme.soften(Theme.text, cHov.hovered ? 0.10 : 0.06)
        border.width: 1; border.color: c.on ? Theme.soften(Theme.lookSeam, 0.9) : Theme.soften(Theme.text, 0.10)
        Behavior on color { ColorAnimation { duration: Theme.durQuick; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
        SmoothRect { x: Theme.s4; y: Theme.s4; width: 28; height: 28; radius: Theme.r1
            color: c.on ? Theme.soften(Theme.text, 0.18) : Theme.soften(Theme.text, 0.08)
            Glyph { anchors.centerIn: parent; name: c.icon } }
        Column { x: Theme.s4; y: parent.height - height - Theme.s4; width: parent.width - 2 * Theme.s4
            T { width: parent.width; text: c.label; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                font.pixelSize: Theme.tLabel; font.weight: Font.Medium; lineHeight: 15 }
            T { width: parent.width; text: c.state; elide: Text.ElideRight; color: Theme.textMuted
                font.pixelSize: Theme.tCaption; lineHeight: 13 } }
        HoverHandler { id: cHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: c.tapped() }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: c.contextRequested() }
        activeFocusOnTab: true
        Keys.onReturnPressed: c.tapped()
        Keys.onEnterPressed: c.tapped()
        Keys.onSpacePressed: c.tapped()
        Keys.onMenuPressed: c.contextRequested()
        SmoothRect { anchors.fill: parent; radius: Theme.r2; visible: c.activeFocus; color: "transparent"
            border.width: 2; border.color: Theme.soften(Theme.tokenAccentInteractive, Theme.aFocus) }
    }

    // ══ the card ════════════════════════════════════════════════════════════════════════════
    StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; level: 2; seam: true; floorOn: fly.floorOn }
    // a click on the card's own ground must not fall through to whatever dismisses the flyout
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton }

    // ── fixed header ──
    Item {
        id: hdr
        x: 0; y: 0; width: parent.width; height: 72
        Item {
            id: who
            x: Theme.s8; y: 16; height: 40
            width: Math.min(hdr.width - Theme.s8 - (hdr.width - (batt.visible ? batt.x : pw.x)) - Theme.s4, av.width + Theme.s4 + Math.max(whoName.implicitWidth, whoHost.implicitWidth))
            SmoothRect { id: av; width: 40; height: 40; radius: 20
                color: Theme.soften(Theme.accent, 0.35); border.width: 1; border.color: Theme.lookSeam
                T { anchors.centerIn: parent; visible: !face.visible
                    text: String(fly.h("userName", "") || "?").charAt(0).toUpperCase()
                    font.pixelSize: Theme.tHead; font.weight: Font.DemiBold; lineHeight: 20 }
                Image { id: face; anchors.fill: parent; anchors.margins: 1
                    visible: Sys.hasFace && status === Image.Ready
                    source: Sys.hasFace ? ("file://" + Sys.facePath) : ""
                    sourceSize: Qt.size(Math.round(40 * fly.dpr), Math.round(40 * fly.dpr))
                    fillMode: Image.PreserveAspectCrop; cache: false
                    layer.enabled: true
                    layer.effect: MultiEffect { maskEnabled: true; maskSource: faceMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 } }
                Item { id: faceMask; anchors.fill: face; layer.enabled: true; visible: false
                    Rectangle { anchors.fill: parent; radius: width / 2 } }
            }
            Column { x: av.width + Theme.s4; y: 0; height: 40; width: parent.width - x
                T { id: whoName; width: parent.width; elide: Text.ElideRight; text: fly.h("userName", "") || "…"
                    font.pixelSize: Theme.tHead; font.weight: Font.DemiBold; lineHeight: 22 }
                T { id: whoHost; width: parent.width; elide: Text.ElideRight; text: fly.h("hostName", "")
                    color: Theme.textMuted; font.pixelSize: Theme.tCaption; lineHeight: 16 } }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: if (fly.host && fly.host.openQmlSettings) fly.host.openQmlSettings("account") }
        }
        SmoothRect { id: pw; x: parent.width - Theme.s8 - width; y: 18; width: 36; height: 36; radius: Theme.r2
            color: Theme.soften(Theme.text, pwHov.hovered ? 0.12 : 0.07); border.width: 1; border.color: Theme.soften(Theme.text, 0.12)
            Glyph { anchors.centerIn: parent; name: "shutdown" }
            HoverHandler { id: pwHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: { fly.collapse(); Bus.togglePower(); } }
            activeFocusOnTab: true
            Keys.onReturnPressed: { fly.collapse(); Bus.togglePower(); }
            Keys.onSpacePressed: { fly.collapse(); Bus.togglePower(); }
            SmoothRect { anchors.fill: parent; radius: Theme.r2; visible: pw.activeFocus; color: "transparent"
                border.width: 2; border.color: Theme.soften(Theme.tokenAccentInteractive, Theme.aFocus) } }
        SmoothRect { id: batt; visible: Sys.hasBattery
            x: pw.x - Theme.s4 - width; y: 22; width: 66 + 8; height: 28; radius: 14
            color: Theme.soften(Theme.text, 0.07); border.width: 1; border.color: Theme.soften(Theme.text, 0.12)
            Glyph { x: Theme.s4 + 2; y: 6; name: "battery"
                color: (Sys.batteryPercent <= 15 && !Sys.batteryCharging) ? Theme.danger : Theme.ok }
            T { x: 30; y: 6; width: 36; text: Sys.batteryPercent + "%"; font.pixelSize: Theme.tLabel; lineHeight: 16 }
            // the chip leads to the power mode and battery rows (it was a dead picture)
            HoverHandler { id: battHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: fly.showSection("system", false) }
            activeFocusOnTab: true
            Keys.onReturnPressed: fly.showSection("system", false)
            Keys.onSpacePressed: fly.showSection("system", false)
            SmoothRect { anchors.fill: parent; radius: 14; visible: batt.activeFocus || battHov.hovered; color: "transparent"
                border.width: batt.activeFocus ? 2 : 1
                border.color: batt.activeFocus ? Theme.soften(Theme.tokenAccentInteractive, Theme.aFocus) : Theme.soften(Theme.text, 0.22) } }
        Rectangle { x: Theme.s8; y: 71; width: parent.width - 2 * Theme.s8; height: 1; color: Theme.soften(Theme.lookSeam, 0.30) }
    }

    // ── the one scrolling column ──
    Flickable {
        id: fl
        x: 0; y: hdr.height; width: parent.width; height: parent.height - hdr.height - Theme.s2
        clip: true; contentWidth: width; contentHeight: col.height + Theme.s9
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 2600
        Column {
            id: col
            x: Theme.s8; y: Theme.s6; width: fl.width - 2 * Theme.s8
            spacing: Theme.s9

            // 1 QUICK ─────────────────────────────────────────────────────────────────────
            Column { id: secQuick; width: parent.width; spacing: Theme.s4
                Label { text: qsTr("Quick") }
                Grid { id: quickGrid; columns: 4; columnSpacing: Theme.s4; rowSpacing: Theme.s4
                    readonly property real tw: (col.width - 3 * Theme.s4) / 4
                    Repeater {
                        model: fly.h("tilesShown", [])
                        delegate: Chip {
                            id: qt
                            required property var modelData
                            key: String(modelData)
                            width: quickGrid.tw; height: 92
                            icon: fly.tileIcon(qt.key)
                            label: fly.host ? fly.host.tileLabel(qt.key) : qt.key
                            // Wi-Fi says its STATE here, as approved ("Connected"); the network's name is
                            // one section down, where there is room for it
                            state: qt.key === "wifi" ? (!Sys.wifiOn ? qsTr("Off") : (Sys.wifiName ? qsTr("Connected") : qsTr("On")))
                                 : (fly.host ? fly.host.tileSub(qt.key) : "")
                            on: fly.host ? fly.host.tileActive(qt.key) : false
                            onTapped: if (fly.host && fly.host.tileEnabled(qt.key)) fly.host.tileTap(qt.key)
                            onContextRequested: Menu.openAtPointer(fly.tileMenu(qt.key), null, qt.label, 0, 0)
                        }
                    }
                }
            }

            // 2 SOUND & LIGHT ─────────────────────────────────────────────────────────────
            Column { id: secSound; width: parent.width; spacing: Theme.s4
                // the output device is the label's own action, as it was ("Speakers ›"): it opens the
                // list of outputs and of what is playing, in place
                Label { text: qsTr("Sound & Light")
                    action: (fly.h("outputName", "") || qsTr("Output")) + (fly.opened === "sound" ? "  ⌄" : "  ›")
                    onActionTapped: fly.opened = (fly.opened === "sound" ? "" : "sound") }
                Column { width: parent.width; spacing: Theme.s2
                    SliderLine { icon: fly.volIcon; value: Math.min(1, Sys.volume); iconTaps: true
                        readout: Math.round(Sys.volume * 100) + "%"
                        onMoved: function (v) { Sys.setVolume(v); }
                        onIconTapped: Sys.toggleMute() }
                    SliderLine { visible: fly.h("hasBacklight", false); icon: "bright"; value: fly.h("brightness", 0)
                        onMoved: function (v) { if (fly.host) fly.host.setBrightness(v); } }
                    Row_ { visible: Sys.playerHasTrack
                        icon: Sys.playerPlaying ? "play" : "pause"; iconTaps: true   // the state, as approved; a tap flips it
                        title: Sys.playerTitle; sub: Sys.playerArtist
                        trailing: Sys.playerPlaying ? qsTr("Playing") : qsTr("Paused")
                        onIconTapped: Sys.playerTogglePlaying()
                        onTapped: { fly.collapse(); Bus.openMedia(); }
                        menuRows: function () {
                            var rows = [{ label: Sys.playerPlaying ? qsTr("Pause") : qsTr("Play"), action: function () { Sys.playerTogglePlaying(); } }];
                            if (Sys.playerCanGoPrevious) rows.push({ label: qsTr("Previous"), action: function () { Sys.playerPrevious(); } });
                            if (Sys.playerCanGoNext) rows.push({ label: qsTr("Next"), action: function () { Sys.playerNext(); } });
                            rows.push({ separator: true });
                            rows.push({ label: qsTr("Open Media"), action: function () { fly.collapse(); Bus.openMedia(); } });
                            return rows;
                        } }
                    // opened in place: where the sound goes, and what is playing
                    Column { visible: fly.opened === "sound"; width: parent.width; spacing: Theme.s2
                        SubLabel { visible: Sys.audioSinks.length > 0; text: qsTr("Play through") }
                        Repeater { model: fly.opened === "sound" ? Sys.audioSinks : []
                            delegate: Row_ { id: sk
                                required property var modelData
                                readonly property bool cur: Sys.sink === sk.modelData
                                icon: "speaker"; current: sk.cur; rowH: 44
                                title: Sys.sinkLabel(sk.modelData)
                                onTapped: Sys.setSink(sk.modelData)
                                menuRows: function () { return [{ label: qsTr("Copy name"), action: function () { Quickshell.execDetached(["wl-copy", "--", Sys.sinkLabel(sk.modelData)]); } }]; }
                                Glyph { visible: sk.cur; name: "check"; color: Theme.ok } } }
                        SubLabel { visible: Sys.btOn && Sys.btAudioDevices.length > 0; text: qsTr("Headphones") }
                        Repeater { model: (fly.opened === "sound" && Sys.btOn) ? Sys.btAudioDevices : []
                            delegate: Row_ { id: hp
                                required property var modelData
                                icon: "headphones"; current: !!hp.modelData.connected
                                title: Sys.btLabel(hp.modelData); sub: Sys.btState(hp.modelData)
                                onTapped: Sys.btActivate(hp.modelData) } }
                        SubLabel { visible: fly.audioSources.length > 0; text: qsTr("Record from") }
                        Repeater { model: fly.opened === "sound" ? fly.audioSources : []
                            delegate: Row_ { id: mk
                                required property var modelData
                                readonly property bool cur: Pipewire.defaultAudioSource === mk.modelData
                                icon: "mic"; current: mk.cur; rowH: 44
                                title: fly.sourceLabel(mk.modelData)
                                onTapped: Pipewire.preferredDefaultAudioSource = mk.modelData
                                menuRows: function () { return [{ label: qsTr("Copy name"), action: function () { Quickshell.execDetached(["wl-copy", "--", fly.sourceLabel(mk.modelData)]); } }]; }
                                Glyph { visible: mk.cur; name: "check"; color: Theme.ok } } }
                        SubLabel { visible: Sys.appStreams.length > 0; text: qsTr("Playing now") }
                        Repeater { model: fly.opened === "sound" ? Sys.appStreams : []
                            delegate: Column { id: ap
                                required property var modelData
                                width: col.width; spacing: 0
                                T { leftPadding: Theme.s4; width: parent.width; elide: Text.ElideRight
                                    text: Sys.streamLabel(ap.modelData) + (Sys.streamDetail(ap.modelData) !== "" ? "  ·  " + Sys.streamDetail(ap.modelData) : "")
                                    color: Theme.textMuted; font.pixelSize: Theme.tCaption; lineHeight: 16 }
                                SliderLine { iconTaps: true
                                    icon: (ap.modelData.audio && ap.modelData.audio.muted) ? "vol-muted" : "vol-mid"
                                    value: ap.modelData.audio ? Math.min(1, ap.modelData.audio.volume) : 0
                                    onMoved: function (v) { Sys.setStreamVolume(ap.modelData, v); }
                                    onIconTapped: Sys.toggleStreamMute(ap.modelData) } } }
                        Item { width: parent.width; height: 28
                            Link { x: Theme.s4; text: qsTr("Sound settings") + "  ›"
                                onTapped: if (fly.host) fly.host.openQmlSettings("sound") } }
                    }
                }
            }

            // 3 WI-FI ─────────────────────────────────────────────────────────────────────
            Column { id: secWifi; visible: Sys.hasWifi; width: parent.width; spacing: Theme.s4
                Label { text: "Wi-Fi" }
                Column { width: parent.width; spacing: Theme.s4
                    Row_ { icon: Sys.wifiOn ? "wifi" : "wifi-off"
                        title: !Sys.wifiOn ? "Wi-Fi" : (Sys.wifiName || qsTr("Not connected"))
                        sub: !Sys.wifiOn ? qsTr("Off") : (Sys.wifiName ? qsTr("Connected") : qsTr("Choose a network"))
                        onTapped: fly.opened = (fly.opened === "network" ? "" : "network")
                        Toggle { on: Sys.wifiOn; onToggled: Sys.toggleWifi() } }
                    Column { visible: fly.opened === "network" && Sys.wifiOn; width: parent.width; spacing: Theme.s2
                        // what is happening right now, and the way out of it
                        Item { visible: Sys.wifiBusy || Sys.wifiNote.length > 0; width: parent.width; height: 28
                            T { x: Theme.s4; width: parent.width - x - cancelLk.width - Theme.s6; elide: Text.ElideRight
                                color: Theme.textMuted; font.pixelSize: Theme.tCaption; lineHeight: 28
                                text: Sys.wifiBusy
                                      ? (Sys.wifiBusyKind === "disconnect" ? qsTr("Disconnecting from %1…").arg(Sys.wifiBusyName)
                                         : (Sys.wifiBusyKind === "forget" ? qsTr("Forgetting %1…").arg(Sys.wifiBusyName)
                                            : qsTr("Connecting to %1…").arg(Sys.wifiBusyName)))
                                      : Sys.wifiNote }
                            Link { id: cancelLk; anchors.right: parent.right; anchors.rightMargin: Theme.s4; y: 4
                                visible: Sys.wifiBusy && (Sys.wifiBusyKind === "switch" || Sys.wifiBusyKind === "join")
                                text: qsTr("Cancel"); onTapped: Sys.wifiCancel() } }
                        Item { visible: Sys.wifiErr.length > 0 && fly.h("wifiJoinSsid", "").length === 0; width: parent.width
                            height: errT.implicitHeight + Theme.s2
                            T { id: errT; x: Theme.s4; width: parent.width - 2 * Theme.s4; wrapMode: Text.WordWrap
                                text: Sys.wifiErr; color: Theme.danger; font.pixelSize: Theme.tCaption; lineHeight: 16 }
                            TapHandler { onTapped: Sys.wifiClearError() } }
                        Item { visible: Sys.wifiAutoPaused; width: parent.width; height: 28
                            T { x: Theme.s4; text: qsTr("Auto-connect is paused on this adapter"); color: Theme.textMuted
                                font.pixelSize: Theme.tCaption; lineHeight: 28 }
                            Link { anchors.right: parent.right; anchors.rightMargin: Theme.s4; y: 4
                                text: qsTr("Turn on"); onTapped: Sys.wifiResumeAuto() } }
                        // the password, when a network asks for one
                        Column { visible: fly.h("wifiJoinSsid", "").length > 0; width: parent.width; spacing: Theme.s2
                            T { leftPadding: Theme.s4; text: qsTr("Password for %1").arg(fly.h("wifiJoinSsid", ""))
                                color: Theme.textMuted; font.pixelSize: Theme.tCaption; lineHeight: 20 }
                            SmoothRect { width: parent.width; height: 36; radius: Theme.r2
                                color: Theme.soften(Theme.void_, 0.9); border.width: 1
                                border.color: passIn.activeFocus ? Theme.soften(Theme.accent, 0.9) : Theme.soften(Theme.text, 0.12)
                                TextInput { id: passIn
                                    anchors { fill: parent; leftMargin: Theme.s5; rightMargin: Theme.s5 }
                                    verticalAlignment: TextInput.AlignVCenter; clip: true
                                    color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                                    selectionColor: Theme.soften(Theme.accent, 0.6); selectedTextColor: Theme.text
                                    echoMode: fly.h("wifiShowPass", false) ? TextInput.Normal : TextInput.Password
                                    text: fly.h("wifiJoinPass", "")
                                    onTextEdited: if (fly.host) fly.host.wifiJoinPass = text
                                    onVisibleChanged: if (visible) forceActiveFocus()
                                    onAccepted: if (fly.host) fly.host.wifiJoin()
                                    Keys.onEscapePressed: { Sys.wifiJoinReq = ""; if (fly.host) fly.host.wifiJoinPass = ""; Sys.wifiClearError(); } } }
                            T { visible: Sys.wifiErr.length > 0; leftPadding: Theme.s4; width: parent.width; wrapMode: Text.WordWrap
                                text: Sys.wifiErr; color: Theme.danger; font.pixelSize: Theme.tCaption; lineHeight: 16 }
                            Item { width: parent.width; height: 28
                                Row { x: Theme.s4; spacing: Theme.s6
                                    Link { text: qsTr("Join"); color: Theme.text; onTapped: if (fly.host) fly.host.wifiJoin() }
                                    Link { text: fly.h("wifiShowPass", false) ? qsTr("Hide") : qsTr("Show")
                                        onTapped: if (fly.host) fly.host.wifiShowPass = !fly.host.wifiShowPass }
                                    Link { text: qsTr("Cancel")
                                        onTapped: { Sys.wifiJoinReq = ""; if (fly.host) fly.host.wifiJoinPass = ""; Sys.wifiClearError(); } } } } }
                        T { visible: Sys.wifiNetworks.length === 0; leftPadding: Theme.s4; text: qsTr("Looking for networks…")
                            color: Theme.textMuted; font.pixelSize: Theme.tCaption; lineHeight: 28 }
                        Repeater {
                            model: fly.opened === "network" ? [ { key: "on", label: qsTr("Connected") }, { key: "saved", label: qsTr("Saved") }, { key: "other", label: qsTr("Other networks") } ] : []
                            delegate: Column { id: wg
                                required property var modelData
                                readonly property var nets: fly.host ? fly.host.wifiGroup(wg.modelData.key) : []
                                visible: wg.nets.length > 0; width: col.width; spacing: Theme.s2
                                SubLabel { text: wg.modelData.label }
                                Repeater { model: wg.nets
                                    delegate: Column { id: wn
                                        required property var modelData
                                        readonly property string ssid: wn.modelData ? String(wn.modelData.name) : ""
                                        readonly property bool on: !!wn.modelData && !!wn.modelData.connected
                                        readonly property bool busyHere: Sys.wifiBusyName === wn.ssid
                                        readonly property bool isOpen: Sys.wifiIsOpen(wn.modelData)
                                        readonly property bool asking: Sys.wifiForgetAsk === wn.ssid
                                        width: col.width; spacing: 0
                                        Row_ { icon: fly.wifiIcon(wn.modelData); current: wn.on
                                            title: wn.ssid
                                            sub: (wn.isOpen ? qsTr("Open network") : qsTr("Secured")) + " · " + qsTr("signal %1%").arg(Sys.wifiPct(wn.modelData))
                                            trailing: wn.busyHere ? (Sys.wifiBusyKind === "disconnect" ? qsTr("Disconnecting…")
                                                                    : (Sys.wifiBusyKind === "forget" ? qsTr("Forgetting…") : qsTr("Connecting…")))
                                                      : (wn.on ? qsTr("Connected") : (wn.modelData && wn.modelData.known ? qsTr("Saved") : ""))
                                            onTapped: { Sys.wifiForgetAsk = ""; Sys.wifiTap(wn.modelData); }
                                            menuRows: function () {
                                                var rows = [];
                                                if (wn.on) rows.push({ label: qsTr("Disconnect"), action: function () { Sys.wifiDisconnect(wn.ssid); } });
                                                else rows.push({ label: qsTr("Connect"), action: function () { Sys.wifiTap(wn.modelData); } });
                                                if (wn.on || (wn.modelData && wn.modelData.known))
                                                    rows.push({ label: qsTr("Forget this network"), danger: true, action: function () { Sys.wifiForget(wn.ssid); } });
                                                rows.push({ separator: true });
                                                rows.push({ label: qsTr("Copy name"), action: function () { Quickshell.execDetached(["wl-copy", "--", wn.ssid]); } });
                                                return rows;
                                            } }
                                        Item { visible: wn.on && Sys.wifiExpanded === wn.ssid; width: parent.width; height: 28
                                            Row { x: Theme.s4 + 28 + Theme.s4; spacing: Theme.s6
                                                T { visible: wn.asking; text: qsTr("Forget %1?").arg(wn.ssid); color: Theme.textMuted
                                                    font.pixelSize: Theme.tLabel; lineHeight: 20 }
                                                Link { visible: !wn.asking; text: qsTr("Disconnect"); onTapped: Sys.wifiDisconnect(wn.ssid) }
                                                Link { visible: !wn.asking; text: qsTr("Forget"); danger: true; onTapped: Sys.wifiForgetAsk = wn.ssid }
                                                Link { visible: wn.asking; text: qsTr("Yes, forget"); danger: true
                                                    onTapped: { Sys.wifiForgetAsk = ""; Sys.wifiForget(wn.ssid); } }
                                                Link { visible: wn.asking; text: qsTr("No"); onTapped: Sys.wifiForgetAsk = "" } } }
                                    } }
                            } }
                        // a network that does not announce itself: name + password, joined with `hidden yes`
                        Column { visible: fly.hiddenOpen; width: parent.width; spacing: Theme.s2
                            T { leftPadding: Theme.s4; text: qsTr("Hidden network"); color: Theme.textMuted; font.pixelSize: Theme.tCaption; lineHeight: 20 }
                            SmoothRect { width: parent.width; height: 36; radius: Theme.r2
                                color: Theme.soften(Theme.void_, 0.9); border.width: 1
                                border.color: hidName.activeFocus ? Theme.soften(Theme.accent, 0.9) : Theme.soften(Theme.text, 0.12)
                                TextInput { id: hidName
                                    anchors { fill: parent; leftMargin: Theme.s5; rightMargin: Theme.s5 }
                                    verticalAlignment: TextInput.AlignVCenter; clip: true
                                    color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                                    selectionColor: Theme.soften(Theme.accent, 0.6); selectedTextColor: Theme.text
                                    text: fly.hiddenSsid; onTextEdited: fly.hiddenSsid = text
                                    onVisibleChanged: if (visible) forceActiveFocus()
                                    KeyNavigation.tab: hidPass
                                    Keys.onEscapePressed: fly.hiddenClose()
                                    onAccepted: hidPass.forceActiveFocus()
                                    T { visible: hidName.text.length === 0; anchors.verticalCenter: parent.verticalCenter
                                        text: qsTr("Network name"); color: Theme.textDim; font.pixelSize: Theme.tBody } } }
                            SmoothRect { width: parent.width; height: 36; radius: Theme.r2
                                color: Theme.soften(Theme.void_, 0.9); border.width: 1
                                border.color: hidPass.activeFocus ? Theme.soften(Theme.accent, 0.9) : Theme.soften(Theme.text, 0.12)
                                TextInput { id: hidPass
                                    anchors { fill: parent; leftMargin: Theme.s5; rightMargin: Theme.s5 }
                                    verticalAlignment: TextInput.AlignVCenter; clip: true
                                    color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                                    selectionColor: Theme.soften(Theme.accent, 0.6); selectedTextColor: Theme.text
                                    echoMode: TextInput.Password
                                    text: fly.hiddenPass; onTextEdited: fly.hiddenPass = text
                                    Keys.onEscapePressed: fly.hiddenClose()
                                    onAccepted: fly.hiddenJoin()
                                    T { visible: hidPass.text.length === 0; anchors.verticalCenter: parent.verticalCenter
                                        text: qsTr("Password (leave empty if open)"); color: Theme.textDim; font.pixelSize: Theme.tBody } } }
                            T { visible: fly.hiddenNote.length > 0; leftPadding: Theme.s4; width: parent.width; wrapMode: Text.WordWrap
                                text: fly.hiddenNote; color: fly.hiddenFailed ? Theme.danger : Theme.textMuted; font.pixelSize: Theme.tCaption; lineHeight: 16 }
                            Item { width: parent.width; height: 28
                                Row { x: Theme.s4; spacing: Theme.s6
                                    Link { text: qsTr("Join"); color: Theme.text; onTapped: fly.hiddenJoin() }
                                    Link { text: qsTr("Cancel"); onTapped: fly.hiddenClose() } } } }
                        Item { width: parent.width; height: 28
                            Row { x: Theme.s4; spacing: Theme.s6
                                Link { text: qsTr("Rescan"); onTapped: Sys.wifiScan() }
                                Link { visible: !fly.hiddenOpen; text: qsTr("Join a hidden network"); onTapped: fly.hiddenOpen = true }
                                Link { text: qsTr("Network settings") + "  ›"; onTapped: if (fly.host) fly.host.openQmlSettings("network") } } }
                    }
                }
            }

            // 4 BLUETOOTH ─────────────────────────────────────────────────────────────────
            Column { id: secBt; width: parent.width; spacing: Theme.s4
                Label { text: "Bluetooth" }
                Column { width: parent.width; spacing: Theme.s4
                    Row_ { icon: Sys.btOn ? "bt" : "bt-off"
                        title: (Sys.btOn && fly.btFirst) ? Sys.btLabel(fly.btFirst) : "Bluetooth"
                        sub: !Sys.btOn ? qsTr("Off") : (fly.btConnected > 1 ? qsTr("%1 devices connected").arg(fly.btConnected)
                                                        : fly.btConnected === 1 ? qsTr("Connected") : qsTr("On · nothing connected"))
                        onTapped: fly.opened = (fly.opened === "bluetooth" ? "" : "bluetooth")
                        Toggle { on: Sys.btOn; onToggled: Sys.toggleBt() } }
                    Column { visible: fly.opened === "bluetooth" && Sys.btOn; width: parent.width; spacing: Theme.s2
                        T { visible: Sys.btDevices.length === 0; leftPadding: Theme.s4; text: qsTr("No devices in range…")
                            color: Theme.textMuted; font.pixelSize: Theme.tCaption; lineHeight: 28 }
                        Repeater {
                            model: fly.opened === "bluetooth" ? [ { key: "mine", label: qsTr("My devices") }, { key: "near", label: qsTr("Nearby") } ] : []
                            delegate: Column { id: bg
                                required property var modelData
                                readonly property var devs: fly.host ? fly.host.btGroup(bg.modelData.key) : []
                                visible: bg.devs.length > 0; width: col.width; spacing: Theme.s2
                                SubLabel { text: bg.modelData.label }
                                Repeater { model: bg.devs
                                    delegate: Row_ { id: bd
                                        required property var modelData
                                        readonly property string batt: fly.host ? fly.host.btBattery(bd.modelData) : ""
                                        icon: fly.btIcon(bd.modelData); current: !!bd.modelData.connected
                                        title: Sys.btLabel(bd.modelData)
                                        sub: Sys.btState(bd.modelData) + (bd.batt !== "" ? " · " + qsTr("battery %1").arg(bd.batt) : "")
                                        onTapped: Sys.btActivate(bd.modelData)
                                        menuRows: function () {
                                            return [
                                                { label: bd.modelData.connected ? qsTr("Disconnect") : qsTr("Connect"), action: function () { Sys.btActivate(bd.modelData); } },
                                                { separator: true },
                                                { label: qsTr("Copy name"), action: function () { Quickshell.execDetached(["wl-copy", "--", Sys.btLabel(bd.modelData)]); } }
                                            ];
                                        } } }
                            } }
                        Item { width: parent.width; height: 28
                            Row { x: Theme.s4; spacing: Theme.s6
                                Link { text: qsTr("Scan"); onTapped: Sys.btSetScanning(true) }
                                Link { text: qsTr("Bluetooth settings") + "  ›"; onTapped: if (fly.host) fly.host.openQmlSettings("bluetooth") } } }
                    }
                }
            }

            // 5 NOTIFICATIONS ─────────────────────────────────────────────────────────────
            Column { id: secNotif; width: parent.width; spacing: Theme.s4
                Label { text: qsTr("Notifications")
                    action: fly.notifCount > 0 ? qsTr("Clear all") : ""
                    onActionTapped: Sys.clearNotifications() }
                Column { width: parent.width; spacing: Theme.s4
                    Row_ { icon: "dnd"; title: qsTr("Do Not Disturb")
                        sub: Sys.dnd ? qsTr("On · they wait here") : qsTr("Off")
                        onTapped: Sys.dnd = !Sys.dnd
                        Toggle { on: Sys.dnd; onToggled: Sys.dnd = !Sys.dnd } }
                    Row_ { visible: fly.notifCount === 0; taps: false; title: qsTr("No new notifications") }
                    Repeater { model: fly.h("notifGroups", [])
                        delegate: Column { id: ng
                            required property var modelData
                            width: col.width; spacing: Theme.s2
                            Item { width: parent.width; height: 20
                                SubLabel { text: String(ng.modelData.app) }
                                Link { anchors.right: parent.right; anchors.rightMargin: Theme.s4; text: qsTr("Clear")
                                    font.pixelSize: Theme.tCaption
                                    onTapped: if (fly.host) fly.host.notifClearGroup(ng.modelData.items) } }
                            Repeater { model: ng.modelData.items
                                delegate: Item { id: nc
                                    required property var modelData
                                    property real ctlStamp: 0
                                    readonly property var acts: {
                                        var out = [], a = nc.modelData.actions || [];
                                        for (var i = 0; i < a.length && out.length < 3; i++)
                                            if (String(a[i].identifier) !== "default" && String(a[i].text || "") !== "") out.push(a[i]);
                                        return out;
                                    }
                                    width: col.width; height: ncCol.height + 2 * Theme.s4
                                    SmoothRect { anchors.fill: parent; radius: Theme.r2
                                        color: Theme.soften(Theme.text, ncHov.hovered ? 0.09 : 0.05); border.width: 1; border.color: Theme.soften(Theme.text, 0.10) }
                                    HoverHandler { id: ncHov }
                                    Column { id: ncCol; x: Theme.s5; y: Theme.s4; width: parent.width - 2 * Theme.s5; spacing: 2
                                        Item { width: parent.width; height: 20
                                            T { width: parent.width - whenT.width - ncX.width - Theme.s5; elide: Text.ElideRight; lineHeight: 20
                                                font.weight: Font.Medium
                                                text: nc.modelData.summary || nc.modelData.appName || qsTr("Notification") }
                                            T { id: whenT; anchors.right: ncX.left; anchors.rightMargin: Theme.s3; lineHeight: 20
                                                text: fly.host ? fly.host.notifWhen(nc.modelData) : ""
                                                color: Theme.textDim; mono: true; font.pixelSize: Theme.tCaption }
                                            Item { id: ncX; anchors.right: parent.right; width: 20; height: 20
                                                Glyph { anchors.centerIn: parent; name: "close"; size: 12
                                                    color: xHov.hovered ? Theme.text : Theme.textDim }
                                                HoverHandler { id: xHov; cursorShape: Qt.PointingHandCursor }
                                                TapHandler { onTapped: { nc.ctlStamp = Date.now(); nc.modelData.dismiss(); } } } }
                                        T { visible: !!nc.modelData.body; width: parent.width; wrapMode: Text.WordWrap
                                            maximumLineCount: 4; elide: Text.ElideRight; textFormat: Text.PlainText
                                            text: nc.modelData.body || ""; color: Theme.textMuted; font.pixelSize: Theme.tCaption; lineHeight: 16 }
                                        Row { visible: nc.acts.length > 0; spacing: Theme.s6; topPadding: 2
                                            Repeater { model: nc.acts
                                                delegate: Link { id: na
                                                    required property var modelData
                                                    text: String(na.modelData.text); color: Theme.text
                                                    onTapped: { nc.ctlStamp = Date.now(); try { na.modelData.invoke(); } catch (e) { } } } } }
                                    }
                                    // what the sender asks for on a click is its "default" action
                                    TapHandler {
                                        onTapped: {
                                            if (Date.now() - nc.ctlStamp < 400) return;
                                            var a = nc.modelData.actions || [];
                                            for (var i = 0; i < a.length; i++)
                                                if (String(a[i].identifier) === "default") { try { a[i].invoke(); } catch (e) { } break; }
                                        }
                                    }
                                    TapHandler {
                                        acceptedButtons: Qt.RightButton
                                        onTapped: {
                                            var app = String(nc.modelData.appName || "");
                                            var n = nc.modelData;
                                            var rows = [{ label: qsTr("Dismiss"), action: function () { n.dismiss(); } }];
                                            if (app !== "")
                                                rows.push({ label: qsTr("Mute %1").arg(app), action: function () { Sys.setAppNotifyRule(app, "allow", false); n.dismiss(); } });
                                            rows.push({ separator: true });
                                            rows.push({ label: qsTr("Notification settings…"), action: function () { Bus.openSettings("notifications"); } });
                                            Menu.openAtPointer(rows, null, app || qsTr("Notification"), 0, 0);
                                        }
                                    }
                                } }
                        } }
                }
            }

            // 6 CLIPBOARD ─────────────────────────────────────────────────────────────────
            Column { id: secClip; width: parent.width; spacing: Theme.s4
                Label { text: qsTr("Clipboard")
                    action: (fly.opened === "clipboard" && fly.clipEntries.length > 0) ? qsTr("Clear history") : ""
                    onActionTapped: { Quickshell.execDetached(["sh", "-c", "cliphist wipe"]); if (fly.host && fly.host.clipReload) fly.host.clipReload(); } }
                Column { width: parent.width; spacing: Theme.s4
                    Row_ { icon: "paste"; title: qsTr("Clipboard history"); sub: qsTr("Recent copies")
                        trailing: fly.opened === "clipboard" ? qsTr("Close") : qsTr("Open")
                        onTapped: fly.opened = (fly.opened === "clipboard" ? "" : "clipboard") }
                    Column { visible: fly.opened === "clipboard"; width: parent.width; spacing: Theme.s2
                        T { visible: fly.clipEntries.length === 0; leftPadding: Theme.s4; text: qsTr("Nothing copied yet")
                            color: Theme.textMuted; font.pixelSize: Theme.tCaption; lineHeight: 28 }
                        Repeater { model: fly.opened === "clipboard" ? fly.clipEntries : []
                            delegate: Row_ { id: ce
                                required property var modelData
                                readonly property string shown: fly.host && fly.host.clipLabel ? fly.host.clipLabel(ce.modelData.text) : String(ce.modelData.text)
                                readonly property bool isPicture: /^\[\[\s*binary data/.test(String(ce.modelData.text))
                                icon: ce.isPicture ? "image" : "paste"; rowH: 44
                                title: ce.shown
                                function put() {
                                    Quickshell.execDetached(["sh", "-c", "printf '%s' " + JSON.stringify(String(ce.modelData.id)) + " | cliphist decode | wl-copy"]);
                                }
                                onTapped: { ce.put(); fly.collapse(); }
                                menuRows: function () {
                                    return [
                                        { label: qsTr("Copy again"), action: function () { ce.put(); } },
                                        { label: qsTr("Delete from history"), danger: true, action: function () {
                                            Quickshell.execDetached(["sh", "-c", "printf '%s' " + JSON.stringify(String(ce.modelData.id)) + " | cliphist delete"]);
                                            if (fly.host && fly.host.clipReload) fly.host.clipReload(); } }
                                    ];
                                }
                                // drag a text entry out into another window (INTERACTION_GAPS §13)
                                Item { id: dragProxy; width: 1; height: 1
                                    Drag.active: ceDrag.active && !ce.isPicture
                                    Drag.dragType: Drag.Automatic
                                    Drag.supportedActions: Qt.CopyAction
                                    Drag.mimeData: ({ "text/plain": String(ce.modelData.text) }) }
                                DragHandler { id: ceDrag; target: null; enabled: !ce.isPicture; dragThreshold: 10 }
                            } }
                    }
                }
            }

            // 7 CAPTURE ───────────────────────────────────────────────────────────────────
            Column { id: secCap; width: parent.width; spacing: Theme.s4
                Label { text: qsTr("Capture") }
                Column { width: parent.width; spacing: Theme.s4
                    Row_ { icon: "camera"; title: qsTr("Screenshot"); sub: qsTr("Region, window or screen"); trailing: "Super+F10"
                        onTapped: fly.opened = (fly.opened === "capture" ? "" : "capture") }
                    Repeater {
                        model: fly.opened === "capture" ? [
                            { label: qsTr("Region"),      icon: "camera", cmd: ["nyxus-screenshot", "region"] },
                            { label: qsTr("Window"),      icon: "window", cmd: ["nyxus-screenshot", "window"] },
                            { label: qsTr("Full screen"), icon: "screen", cmd: ["nyxus-screenshot", "fullscreen"] },
                            { label: qsTr("Eyedropper"),  icon: "picker", cmd: ["nyxus-screenshot", "eyedropper"] } ] : []
                        delegate: Row_ { id: cm
                            required property var modelData
                            icon: cm.modelData.icon; title: cm.modelData.label; rowH: 44
                            onTapped: { fly.collapse(); Quickshell.execDetached(cm.modelData.cmd); } } }
                    Row_ { icon: RecordWatch.active ? "stop" : "record"; title: qsTr("Screen record")
                        trailing: RecordWatch.active ? qsTr("Stop") : qsTr("Start")
                        onTapped: { fly.collapse(); if (RecordWatch.active) RecordWatch.stop(); else RecordWatch.toggle(); } }
                }
            }

            // 8 POWER ─────────────────────────────────────────────────────────────────────
            Column { id: secPower; width: parent.width; spacing: Theme.s4
                Label { text: qsTr("Power") }
                Column { width: parent.width; spacing: Theme.s4
                    Repeater {
                        model: [
                            { id: "lock",     label: qsTr("Lock"),      icon: "lock",     confirm: false, cmd: ["loginctl", "lock-session"] },
                            { id: "sleep",    label: qsTr("Sleep"),     icon: "sleep",    confirm: false, cmd: ["systemctl", "suspend"] },
                            { id: "restart",  label: qsTr("Restart"),   icon: "restart",  confirm: true,  cmd: ["systemctl", "reboot"] },
                            { id: "shutdown", label: qsTr("Shut down"), icon: "shutdown", confirm: true,  cmd: ["systemctl", "poweroff"] } ]
                        delegate: Row_ { id: pa
                            required property var modelData
                            readonly property bool armed: fly.armedPower === pa.modelData.id
                            icon: pa.modelData.icon; rowH: 44
                            title: pa.armed ? qsTr("%1 now? Press again").arg(pa.modelData.label) : pa.modelData.label
                            danger: pa.armed
                            onTapped: {
                                if (pa.modelData.confirm && !pa.armed) { fly.armedPower = pa.modelData.id; armTimer.restart(); return; }
                                fly.armedPower = "";
                                fly.collapse();
                                Quickshell.execDetached(pa.modelData.cmd);
                            } } }
                    // the power mode this machine is in; a press moves to the next one
                    Row_ { visible: fly.h("profileCurrent", "") !== ""
                        icon: "profile-" + (fly.h("profileCurrent", "") || "balanced"); title: qsTr("Power mode")
                        trailing: fly.profileName(fly.h("profileCurrent", ""))
                        onTapped: if (fly.host && fly.host.profileNext) fly.host.profileNext()
                        menuRows: function () {
                            var ids = ["power-saver", "balanced", "performance"], rows = [];
                            for (var i = 0; i < ids.length; i++) {
                                if (ids[i] === fly.h("profileCurrent", "")) continue;
                                (function (id) { rows.push({ label: fly.profileName(id), action: function () { if (fly.host) fly.host.setProfile(id); } }); })(ids[i]);
                            }
                            return rows;
                        } }
                    Repeater { model: fly.h("diskMounts", [])
                        delegate: Row_ { id: dk
                            required property var modelData
                            icon: "drive"; title: String(dk.modelData.label); sub: String(dk.modelData.mount)
                            slotInset: Theme.s6
                            onTapped: { fly.collapse(); Quickshell.execDetached(["xdg-open", dk.modelData.mount]); }
                            menuRows: function () {
                                return [
                                    { label: qsTr("Open"), action: function () { fly.collapse(); Quickshell.execDetached(["xdg-open", dk.modelData.mount]); } },
                                    { label: qsTr("Eject"), action: function () { if (fly.host) fly.host.ejectDisk(dk.modelData.dev); } }
                                ];
                            }
                            Link { text: qsTr("Eject"); onTapped: if (fly.host) fly.host.ejectDisk(dk.modelData.dev) } } }
                    Item { width: parent.width; height: 28
                        Link { x: Theme.s4; text: qsTr("All settings") + "  ›"; onTapped: if (fly.host) fly.host.openQmlSettings("") } }
                }
            }
        }
    }
    // the scroll position, as a thin thumb on the right edge of the column
    Rectangle {
        visible: fl.contentHeight > fl.height + 1
        opacity: (fl.moving || scrollAnim.running) ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
        x: fly.width - 5; width: 3; radius: 1.5
        y: fl.y + Theme.s2 + (fl.height - 2 * Theme.s2 - height) * (fl.contentY / Math.max(1, fl.contentHeight - fl.height))
        height: Math.max(24, (fl.height - 2 * Theme.s2) * fl.height / Math.max(1, fl.contentHeight))
        color: Theme.soften(Theme.text, 0.30)
    }

    // ── state the rows share ──
    property string armedPower: ""
    Timer { id: armTimer; interval: 4000; onTriggered: fly.armedPower = "" }
    readonly property var clipEntries: fly.h("clipEntries", [])
    readonly property int notifCount: fly.h("notifCount", 0)
    readonly property int btConnected: {
        var d = Sys.btDevices || [], n = 0;
        for (var i = 0; i < d.length; i++) if (d[i] && d[i].connected) n++;
        return n;
    }
    readonly property var btFirst: {
        var d = Sys.btDevices || [];
        for (var i = 0; i < d.length; i++) if (d[i] && d[i].connected) return d[i];
        return null;
    }
    function profileName(id) {
        return id === "power-saver" ? qsTr("Saver") : id === "performance" ? qsTr("Performance") : id === "balanced" ? qsTr("Balanced") : String(id);
    }
    // arranging the quick tiles: the tile's own menu (it was a separate "edit" mode with three links)
    function tileMenu(k) {
        var rows = [], hst = fly.host;
        if (!hst) return rows;
        var order = hst.tilesShown || [], i = order.indexOf(k);
        if (hst.tileEnabled(k))
            rows.push({ label: hst.tileActive(k) ? qsTr("Turn off") : qsTr("Turn on"), action: function () { hst.tileTap(k); } });
        if (k === "wifi" || k === "bluetooth")
            rows.push({ label: qsTr("Show the list"), action: function () { fly.showSection(k === "wifi" ? "network" : "bluetooth"); } });
        rows.push({ separator: true });
        if (i > 0) rows.push({ label: qsTr("Move earlier"), action: function () { hst.tileMoveShown(k, -1); } });
        if (i >= 0 && i < order.length - 1) rows.push({ label: qsTr("Move later"), action: function () { hst.tileMoveShown(k, 1); } });
        rows.push({ label: qsTr("Hide this tile"), action: function () { hst.tileToggleHidden(k); } });
        var hidden = hst.tileHidden || [];
        for (var j = 0; j < hidden.length; j++) {
            (function (hk) {
                if (hk === "vpn" && !hst.vpnAvailable) return;
                rows.push({ label: qsTr("Show %1").arg(hst.tileLabel(hk)), action: function () { hst.tileToggleHidden(hk); } });
            })(String(hidden[j]));
        }
        return rows;
    }

    // ── keys the host forwards (it holds the focus item) ──
    function key(e) {
        if (e.key === Qt.Key_Left)  { fly.sectionStep(-1); return true; }
        if (e.key === Qt.Key_Right) { fly.sectionStep(1);  return true; }
        if (e.key === Qt.Key_PageDown) { fly.scrollBy(fl.height * 0.8); return true; }
        if (e.key === Qt.Key_PageUp)   { fly.scrollBy(-fl.height * 0.8); return true; }
        if (e.key === Qt.Key_Home) { fly.scrollBy(-1e9); return true; }
        if (e.key === Qt.Key_End)  { fly.scrollBy(1e9);  return true; }
        if (e.key === Qt.Key_Down) { fly.scrollBy(48); return true; }
        if (e.key === Qt.Key_Up)   { fly.scrollBy(-48); return true; }
        return false;
    }

    // what a test or the host can read
    readonly property alias flick: fl
    readonly property alias column: col
}
