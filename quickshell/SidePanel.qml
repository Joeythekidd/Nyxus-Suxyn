// Nyxus Suxyn — the flyout's host (redesign build phase, 2026-11-28).
//
// The FLYOUT IS FlyCard.qml, ported from the approved mockup (.preview-home/shell/FxFlyoutPanel.qml):
// one card, 400 wide, a fixed header over one scrolling column of eight sections. This file is what
// stays of the old SidePanel: the window, when it shows, and the data and actions the card asks for.
//
// WHAT WAS HERE (kept in git, `surface/…` before this commit): a 48 px rail of eight icons beside a
// 344 px pane showing one section at a time, 4818 lines. The approved design has no rail
// (LAYOUT_GRAMMAR "One scrolling column per surface"; rule 6 "The flyout has no rail; its eight
// sections stack and scroll"). The rail, the pane, its swirl frame and the ten section bodies are
// removed whole; nothing of them is left to sit beside the new card.
//
// HOW IT OPENS, unchanged for everything that opened it before:
//   · the bar's glyphs, Start's entries and Super+A  -> Bus.openFlyoutAt / toggleFlyout (as before;
//     the section names they send scroll the column to that section and open its list)
//   · resting the pointer on the right screen edge   -> the owner's ruling of 2026-08-08 ("hidden,
//     then when I hover over it … it appears"), with the same 4 px strip, 180 ms rest and 420 ms
//     grace it had. It used to bring out the rail; with no rail it brings out the flyout, which
//     goes away again when the pointer leaves, unless you opened it properly meanwhile.
//   · Escape, a click anywhere else, or the same key again closes it.
//
// THE THREE TIERS still hold: the BAR shows state · this is where you CHANGE it · Settings is where
// you CONFIGURE it.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts

PanelWindow {
    id: root

    // ── geometry: the approved card, s8 from the right and top, as tall as the screen above the bar ──
    readonly property int cardW: Theme.wFlyout
    readonly property int gap: Theme.s8
    readonly property int zoneH: Math.max(1, (screen ? screen.height : 1080) - Theme.chromeH)
    readonly property int cardH: Math.max(320, root.zoneH - 2 * root.gap)

    // `open` = opened on purpose (key, bar, Start). `revealed` = brought out by resting on the edge.
    property bool open: false
    property bool revealed: false
    readonly property bool expanded: root.open || root.revealed
    readonly property int  edgeW:        4     // the invisible hover strip
    readonly property int  revealDelay:  180   // rest this long before it opens
    readonly property int  retractDelay: 420   // grace before it hides again
    readonly property string activeKey: root.expanded ? card.currentSection : ""

    // F1 (T-0097): it opens on the screen you are using. One window that moves, not one per screen like Start: the
    // tiles hold live state (Keep awake, Project to a second screen) that must exist once. It moves only when it opens on
    // another screen, or when its own goes or comes back; an open flyout stays put. The hover strip goes with it.
    // `settle` takes the window down itself, and always names the screen. Left to a plain `screen` binding, Quickshell
    // counts every move as the window being closed until the keeper speaks up 350 ms later, and if the new screen went in
    // that time (monitors do that while they wake up) the flyout never came back.
    property string homeName: ""            // the screen it was last opened on; until then, or while that is away, the first
    property var homeScreen: null
    property bool moving: false
    screen: root.homeScreen
    readonly property var usedMon: WinCtl.focusedMon() || Hyprland.focusedMonitor     // a binding: known before the first open
    function aim() { if (root.usedMon) { root.homeName = root.usedMon.name; root.settle(); } }
    function settle() {
        const to = Quickshell.screens.find(function (s) { return s.name === root.homeName; }) || Quickshell.screens[0];
        if (!to || to === root.homeScreen) return;      // no screen at all: the keeper waits for one
        root.moving = true;
        root.homeScreen = to;
        root.moving = false;
    }
    Component.onCompleted: root.settle()
    Connections { target: Quickshell; function onScreensChanged() { root.settle(); } }

    anchors { top: true; right: true }
    margins.top: root.gap
    implicitWidth: root.cardW + root.gap
    implicitHeight: root.cardH
    exclusiveZone: 0
    color: "transparent"
    // Q-010f: mapped again after an unplug closes it (see SurfaceKeeper.qml)
    SurfaceKeeper { id: surfKeep; window: root }
    visible: surfKeep.gen >= 0 && !root.moving && !Prefs.arcadeMode
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "nyxus-side"
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    // read by the shell's `flyoutGeom` debug door (shell.qml), which names the old pane's figures
    readonly property int panelCap: root.cardH
    readonly property int panelH: root.cardH
    readonly property int panelChrome: 72
    readonly property real bodyNatural: card.flick.contentHeight
    // the section last asked for by name; asking for it again closes the flyout (as a rail icon did)
    property string lastKey: ""

    // where the card is on the screen, for anything that positions against it
    readonly property int winScreenX: (screen ? screen.width : 1920) - implicitWidth
    readonly property int winScreenY: root.gap

    // input: the card while it is out; otherwise only the 4 px strip on the screen edge
    mask: Region {
        Region { item: root.expanded ? card : null }
        Region {
            x: root.width - root.edgeW; y: 0
            width: root.expanded ? 0 : root.edgeW
            height: root.height
        }
    }

    // `Sys.notifications` is Quickshell's ObjectModel, whose array lives on
    // `.values` — reading `.length` off the model itself returns undefined,
    // and `undefined > 0` is false, so the badge would never appear and
    // nothing would say why. Both shapes are accepted because a binding that
    // throws takes the ENTIRE surface down in QML, not just the one property;
    // the same reasoning Sys.btDevices records for the Bluetooth list.
    readonly property int notifCount: root.notifList.length

    // The two most recent notifications, for Quick's glance. Reads through
    // the same two shapes `notifCount` accepts and for the same reason: a
    // binding that throws takes the ENTIRE surface down in QML.
    readonly property var recentNotifs: {
        const n = Sys.notifications;
        if (!n) return [];
        const a = (n.values !== undefined && n.values !== null) ? n.values : n;
        if (!a || a.length === undefined) return [];
        return Array.prototype.slice.call(a, 0, 2);
    }


    // ══ r2 2026-11-27 · THE REFINED FLYOUT: helpers and small shared parts ══════════
    // Nothing here paints the panel: the glass stack, the rail and every colour token
    // are untouched. These are the data behind the tiles and four small parts that the
    // sections share, so a heading, a text link and a small button are drawn ONE way.

    // Quick tiles are data, so their order and which ones show can be chosen (settings
    // keys flyout_tiles / flyout_tiles_hidden). Unknown keys are ignored and new tiles
    // are appended, so an old settings file can never lose a control.
    readonly property var tileDefault: ["wifi", "bluetooth", "dnd", "nightlight",
                                        "mute", "mic", "airplane", "keepawake", "vpn", "hotspot", "nearby", "access", "project"]
    // r2 polish · ONE row height and ONE small-button height for the whole panel, both on the
    // 4 px grid the panel's own geometry uses (TRK-1801). Rows were 34 (and one 46, one 30).
    readonly property var tileOrder: {
        var saved = (SettingsStore.doc && SettingsStore.doc.flyout_tiles) || [];
        var out = [];
        for (var i = 0; i < saved.length; i++) {
            var k = String(saved[i]);
            if (root.tileDefault.indexOf(k) >= 0 && out.indexOf(k) < 0)
                out.push(k);
        }
        for (var j = 0; j < root.tileDefault.length; j++)
            if (out.indexOf(root.tileDefault[j]) < 0)
                out.push(root.tileDefault[j]);
        return out;
    }
    readonly property var tileHidden: (SettingsStore.doc && SettingsStore.doc.flyout_tiles_hidden) || []
    function tileIsHidden(k) { return root.tileHidden.indexOf(k) >= 0; }
    readonly property var tilesShown: {
        var out = [];
        for (var i = 0; i < root.tileOrder.length; i++) {
            var k = root.tileOrder[i];
            if (root.tileIsHidden(k)) continue;
            // a VPN tile with no profile behind it is a control that does nothing
            if (k === "vpn" && !root.vpnAvailable) continue;
            if (k === "project" && (root.intName === "" || root.extName === "")) continue;      // fewer than two screens: nothing to project to
            if (k === "hotspot" && !Sys.hasWifi) continue;          // no Wi-Fi adapter: nothing to share from
            out.push(k);
        }
        return out;
    }
    function tileMove(k, d) {
        var a = root.tileOrder.slice();
        var i = a.indexOf(k);
        var j = i + d;
        if (i < 0 || j < 0 || j >= a.length) return;
        a[i] = a[j];
        a[j] = k;
        SettingsStore.setValue("flyout_tiles", a);
    }
    // move a tile among the ones that are SHOWN (what the tile's menu offers): swap it with its
    // shown neighbour, wherever that neighbour sits in the saved order
    function tileMoveShown(k, d) {
        var shown = root.tilesShown, i = shown.indexOf(k), j = i + d;
        if (i < 0 || j < 0 || j >= shown.length) return;
        var a = root.tileOrder.slice();
        var ia = a.indexOf(k), ja = a.indexOf(shown[j]);
        if (ia < 0 || ja < 0) return;
        a[ia] = shown[j]; a[ja] = k;
        SettingsStore.setValue("flyout_tiles", a);
    }
    function tileToggleHidden(k) {
        var h = root.tileHidden.slice();
        var i = h.indexOf(k);
        if (i >= 0) h.splice(i, 1); else h.push(k);
        SettingsStore.setValue("flyout_tiles_hidden", h);
    }
    readonly property string btSub: {
        if (!Sys.btOn) return qsTr("Off");
        var d = Sys.btDevices || [], names = [];
        for (var i = 0; i < d.length; i++)
            if (d[i] && Sys.btLinked(d[i])) names.push(Sys.btLabel(d[i]));
        if (names.length === 1) return names[0];
        if (names.length > 1) return qsTr("%1 devices").arg(names.length);
        return qsTr("On");
    }
    function tileLabel(k) {
        switch (k) {
        case "wifi": return "Wi-Fi";
        case "bluetooth": return "Bluetooth";
        case "dnd": return qsTr("Do Not Disturb");
        case "nightlight": return qsTr("Night Light");
        case "mute": return qsTr("Mute");
        case "mic": return qsTr("Mic");
        case "airplane": return qsTr("Airplane");
        case "keepawake": return qsTr("Keep Awake");
        case "vpn": return "VPN";
        case "hotspot": return qsTr("Hotspot");
        case "nearby": return qsTr("Nearby");
        case "access": return qsTr("Access");
        case "project": return qsTr("Project");
        }
        return k;
    }
    // each pill keeps the tone it has always had
    function tileActive(k) {
        switch (k) {
        case "wifi": return Sys.wifiOn;
        case "bluetooth": return Sys.btOn;
        case "dnd": return Sys.dnd;
        case "nightlight": return SettingsStore.boolValue("display_nightlight", false);
        case "mute": return Sys.muted;
        case "mic": return !Sys.micMuted;
        case "airplane": return NetWatch.airplaneOn;
        case "keepawake": return Sys.keepAwake;
        case "vpn": return root.vpnActive;
        case "hotspot": return root.hsActive;
        case "nearby": return NearbyShare.enabled && NearbyShare.ready;
        case "project": return root.projMode !== "pc";
        case "access": return SettingsStore.boolValue("high_contrast", false) || SettingsStore.boolValue("reduced_motion", false);
        }
        return false;
    }
    function tileEnabled(k) {
        if (k === "hotspot") return !root.hsBusy;
        if (k === "airplane") return !NetWatch.apBusy;
        return k === "vpn" ? (root.vpnAvailable && !root.vpnBusy) : true;
    }
    function tileSub(k) {
        switch (k) {
        case "wifi": return !Sys.wifiOn ? qsTr("Off") : NetWatch.portal ? qsTr("Sign in") : (Sys.wifiConnected ? Sys.wifiName : qsTr("On"));
        case "airplane": return NetWatch.apBusy ? qsTr("Working…") : NetWatch.airplanePartial ? qsTr("Partly on") : (NetWatch.airplaneOn ? qsTr("On") : qsTr("Off"));
        case "nearby": return !NearbyShare.enabled ? qsTr("Off") : NearbyShare.error !== "" ? qsTr("Unavailable") : !NearbyShare.ready ? qsTr("Starting…")
                              : NearbyShare.deviceCount > 0 ? qsTr("%1 nearby").arg(NearbyShare.deviceCount) : qsTr("Visible");
        case "bluetooth": return root.btSub;
        case "mic": return Sys.micMuted ? qsTr("Muted") : qsTr("On");
        case "vpn": return !root.vpnAvailable ? qsTr("No profile")
                         : (root.vpnActive ? (root.vpnName || qsTr("On")) : qsTr("Off"));
        case "hotspot": return !root.hsAvailable ? qsTr("Set up") : (root.hsBusy ? qsTr("Working…") : (root.hsActive ? qsTr("Sharing") : qsTr("Off")));
        case "access": return root.tileActive("access") ? qsTr("On") : qsTr("Open");
        case "project": return root.projLabel(root.projMode);
        }
        return root.tileActive(k) ? qsTr("On") : qsTr("Off");
    }
    // Wi-Fi and Bluetooth have a list behind them: the chevron opens it.
    // Keep Awake over a reload of the shell. The reload builds Sys.qml anew with the switch off, and nobody switched it
    // off: this keeps what it was and puts it back. It has to be a direct child of a window (or of the shell's root):
    // Quickshell hands nothing over to an object inside a plain Item. Not in Sys, which other processes load too.
    PersistentProperties {
        id: keptAwake
        reloadableId: "nyxKeepAwake"
        property bool on: false
        onReloaded: if (keptAwake.on && !Sys.keepAwake) Sys.toggleKeepAwake()
    }
    Connections {
        target: Sys
        function onKeepAwakeChanged() { keptAwake.on = Sys.keepAwake; }
    }
    // direct = the tile menu's own "Turn on / off" row: it always switches, it never opens the sign-in page
    function tileTap(k, direct) {
        switch (k) {
        case "wifi": if (NetWatch.portal && Sys.wifiOn && direct !== true) NetWatch.portalOpen(); else Sys.toggleWifi(); break;
        case "bluetooth": Sys.toggleBt(); break;
        case "dnd": Sys.dnd = !Sys.dnd; break;
        case "nightlight":
            SettingsStore.setValue("display_nightlight",
                !SettingsStore.boolValue("display_nightlight", false));
            HyprApply.applyNight();
            break;
        case "mute": Sys.toggleMute(); break;
        case "mic": Sys.toggleMic(); break;
        case "airplane": NetWatch.airplaneToggle(); break;
        case "nearby": NearbyShare.setEnabled(!NearbyShare.enabled); break;
        case "keepawake": Sys.toggleKeepAwake(); break;
        case "vpn": root.toggleVpn(); break;
        case "hotspot": root.toggleHotspot(); break;
        case "access": root.openAccessMenu(); break;
        case "project": root.openProjectMenu(); break;
        }
    }
    // ── Project / Cast picker (audit D1): PC screen only · Duplicate · Extend · Second screen only ──
    // The same four choices as Windows' Win+P. It reads the outputs (hyprctl monitors all), applies with the shell's
    // own Hyprland helper (works on 0.56 and the 0.57 Lua build), and — the one way this can strand a person — if the
    // external screen is unplugged while the built-in one is off, the built-in one is switched back on at once.
    property string intName: ""
    property string extName: ""
    property string projMode: "pc"                 // pc | duplicate | extend | second
    function projLabel(m) {
        return m === "duplicate" ? qsTr("Duplicate") : m === "extend" ? qsTr("Extend") : m === "second" ? qsTr("Second only") : qsTr("PC screen only");
    }
    Process {
        id: projProbe
        running: false
        command: ["hyprctl", "monitors", "all", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                var ms = [];
                try { ms = JSON.parse(String(this.text)); } catch (e) { ms = []; }
                if (!Array.isArray(ms)) ms = [];
                var inn = "", ext = "", intOff = false, extOff = false, mirrored = false;
                for (var i = 0; i < ms.length; i++) {
                    var m = ms[i], n = String(m.name || ""), off = m.disabled === true;
                    if (/^(eDP|LVDS|DSI)/i.test(n)) { inn = inn || n; if (n === inn) intOff = off; }
                    else if (ext === "" || (!off && extOff)) { ext = n; extOff = off; mirrored = !!(m.mirrorOf && String(m.mirrorOf) !== "none"); }
                }
                if (inn === "") {
                    // Desktop PC (no internal eDP/LVDS/DSI panel): pair the first two outputs only when 2+ displays exist.
                    if (ms.length >= 2) {
                        var m0 = ms[0], m1 = ms[1];
                        inn = String(m0.name || "");
                        intOff = m0.disabled === true;
                        ext = String(m1.name || "");
                        extOff = m1.disabled === true;
                        mirrored = (!!m1.mirrorOf && String(m1.mirrorOf) !== "none")
                                || (!!m0.mirrorOf && String(m0.mirrorOf) !== "none");
                    } else {
                        ext = "";
                        extOff = false;
                        mirrored = false;
                    }
                }
                root.intName = inn;
                root.extName = ext;
                root.projMode = (inn === "" || ext === "") ? "pc" : (extOff ? "pc" : (intOff ? "second" : (mirrored ? "duplicate" : "extend")));
                var healTarget = "";
                if (inn !== "" && ext === "" && intOff)
                    healTarget = inn;
                else if (inn === "" && ext === "" && ms.length === 1 && ms[0] && ms[0].disabled === true && String(ms[0].name || "") !== "")
                    healTarget = String(ms[0].name);
                if (root.projHealing && healTarget !== "") {      // the other screen left while the remaining one was off
                    Quickshell.execDetached(HyprCompat.batchCommand("keyword monitor " + healTarget + ",preferred,auto,1"));
                    root.projMode = "pc";
                }
                root.projHealing = false;
            }
        }
    }
    property bool projHealing: false
    Connections {
        target: Hyprland
        function onRawEvent(ev) {
            if (ev.name === "monitorremoved" || ev.name === "monitorremovedv2") { root.projHealing = true; projProbe.running = false; projProbe.running = true; }
            else if (ev.name === "monitoradded" || ev.name === "monitoraddedv2") { projProbe.running = false; projProbe.running = true; }
        }
    }
    function projectTo(mode) {
        var i = root.intName, e = root.extName;
        if (e === "" || i === "") { return; }
        var b = "";
        if (mode === "pc") b = "keyword monitor " + i + ",preferred,auto,1 ; keyword monitor " + e + ",disable";
        else if (mode === "duplicate") b = "keyword monitor " + i + ",preferred,auto,1 ; keyword monitor " + e + ",preferred,auto,1,mirror," + i;
        else if (mode === "extend") b = "keyword monitor " + i + ",preferred,auto,1 ; keyword monitor " + e + ",preferred,auto,1";
        else b = "keyword monitor " + e + ",preferred,auto,1 ; keyword monitor " + i + ",disable";           // the new screen first, then the old one off
        root.projLast = b;
        Quickshell.execDetached(HyprCompat.batchCommand(b));
        root.projMode = mode;
        projRecheck.restart();
    }
    property string projLast: ""
    Timer { id: projRecheck; interval: 1500; onTriggered: { projProbe.running = false; projProbe.running = true; } }
    function openProjectMenu() {
        var cur = root.projMode, rows = [];
        var modes = ["pc", "duplicate", "extend", "second"];
        for (var k = 0; k < modes.length; k++) {
            (function (m) {
                rows.push({ label: (cur === m ? "\u2713  " : "     ") + root.projLabel(m), icon: "window", action: function () { root.projectTo(m); } });
            })(modes[k]);
        }
        Menu.openAtPointer(rows, null, qsTr("Project to a second screen"), 0, 0);
    }
    IpcHandler {
        target: "project"
        function menu(): string { projProbe.running = false; projProbe.running = true; root.openProjectMenu(); return "menu"; }
        function mode(m: string): string { root.projectTo(m); return root.projLast; }
        function probe(): string { projProbe.running = false; projProbe.running = true; return "probing"; }
        function state(): string { return JSON.stringify({ internal: root.intName, external: root.extName, mode: root.projMode, last: root.projLast }); }
    }
    // ── Mobile hotspot (audit D2): the profile Settings > Network made; this tile only switches it ──
    property bool hsAvailable: false
    property bool hsActive: false
    property bool hsBusy: false
    readonly property string hsName: "Nyxus hotspot"
    Process {
        id: hsProbe
        running: false
        command: ["nmcli", "-t", "-f", "NAME,DEVICE", "connection", "show"]
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).split("\n"), have = false, act = false;
                for (var i = 0; i < lines.length; i++) {
                    var p = lines[i].split(":");
                    if (p[0] === root.hsName) { have = true; act = (p[1] || "").length > 0; }
                }
                root.hsAvailable = have;
                root.hsActive = act;
            }
        }
    }
    Process {
        id: hsToggle
        running: false
        onRunningChanged: { root.hsBusy = running; if (!running) hsProbe.running = true; }
    }
    function toggleHotspot() {
        if (root.hsBusy) return;
        if (!root.hsAvailable) { Bus.openSettings("network"); return; }       // not set up yet: Settings makes the profile
        hsToggle.command = ["nmcli", "-w", "30", "connection", root.hsActive ? "down" : "up", "id", root.hsName];
        hsToggle.running = true;
    }
    // ── Accessibility (audit D2): the few switches people reach for in a hurry, and the page for the rest ──
    // P1-A11y1: these switches used to write only the shell key. SetPageAccess tells GTK / libadwaita apps
    // (gsettings) when IT commits, but that page exists only while Settings is open, so a flip from here left every
    // app on the old contrast / motion. The flyout now tells the apps itself, with the same two gsettings keys the page
    // writes. No gsettings (a dev checkout without gsettings-desktop-schemas) is a clean no-op, as on the page.
    function a11yToApps(schema, key, value) {
        Run.cmd(["sh", "-c", 'command -v gsettings >/dev/null 2>&1 || exit 0; exec gsettings set "$1" "$2" "$3"',
                 "sh", schema, key, value], null,
                function (why) { console.warn("Accessibility flyout: apps were not told " + key + " · " + why); });
    }
    function setHighContrast(on) {
        SettingsStore.setValue("high_contrast", on);
        root.a11yToApps("org.gnome.desktop.a11y.interface", "high-contrast", on ? "true" : "false");
    }
    function setReducedMotion(on) {
        SettingsStore.setValue("reduced_motion", on);
        root.a11yToApps("org.gnome.desktop.interface", "enable-animations", on ? "false" : "true");
    }
    // The on-screen keyboard row is a real switch: it says whether squeekboard runs, turns it OFF as well as on
    // (it could only start it, and the one way to close it was its own button), and is not drawn on a machine
    // without squeekboard (grammar 9c: no row that cannot act). One probe when the menu is asked for.
    property bool oskHere: false
    property bool oskOn: false
    Process {
        id: accessProbe
        running: false
        command: ["sh", "-c", 'command -v squeekboard >/dev/null 2>&1 && echo here; pgrep -x squeekboard >/dev/null 2>&1 && echo on; exit 0']
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text).split("\n");
                root.oskHere = t.indexOf("here") >= 0;
                root.oskOn = t.indexOf("on") >= 0;
                root.showAccessMenu();
            }
        }
    }
    function setOsk(on) {
        if (on)
            Quickshell.execDetached(["sh", "-c", "pgrep -x squeekboard >/dev/null 2>&1 || setsid -f squeekboard >/dev/null 2>&1 </dev/null"]);
        else
            // pkill's 1 is "nothing to stop" (already closed), not a failure; 2+ is a real error
            Run.cmd(["sh", "-c", 'pkill -x squeekboard; [ $? -le 1 ]', "sh"], null, function (why) { console.warn("Accessibility flyout: squeekboard did not stop · " + why); });
    }
    function openAccessMenu() {
        if (accessProbe.running)
            return;
        accessProbe.running = true;
    }
    function showAccessMenu() {
        var hc = SettingsStore.boolValue("high_contrast", false), rm = SettingsStore.boolValue("reduced_motion", false);
        var osk = root.oskOn;
        var rows = [
            { label: hc ? qsTr("High contrast: on") : qsTr("High contrast: off"), icon: "access", action: function () { root.setHighContrast(!hc); } },
            { label: rm ? qsTr("Reduce motion: on") : qsTr("Reduce motion: off"), icon: "access", action: function () { root.setReducedMotion(!rm); } }
        ];
        if (root.oskHere)
            rows.push({ label: osk ? qsTr("On-screen keyboard: on") : qsTr("On-screen keyboard: off"), icon: "kb", action: function () { root.setOsk(!osk); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Accessibility settings…"), icon: "gear", action: function () { Bus.openSettings("access"); } });
        Menu.openAtPointer(rows, null, qsTr("Accessibility"), 0, 0);
    }

    // Where the sound is going, for the flyout's Sound output row (SOUND & LIGHT).
    readonly property string outputName: {
        var n = Sys.playbackSink || Sys.sink;
        return n ? Sys.sinkLabel(n) : "";
    }

    // Battery, in words. No timer: read when the panel is drawn.
    function battLine() {
        var w = Sys.batteryStatusWord;
        var b = Sys.battery;
        var t = b ? Number(Sys.batteryChargingNow ? b.timeToFull : b.timeToEmpty) : 0;
        var left = "";
        if (isFinite(t) && t >= 60) {
            var h = Math.floor(t / 3600), m = Math.round((t % 3600) / 60);
            var span = h > 0 ? (h + " h " + m + " min") : (m + " min");
            left = Sys.batteryChargingNow ? qsTr("full in %1").arg(span) : qsTr("%1 left").arg(span);
        }
        if (w !== "" && left !== "") return w + ", " + left;
        return w !== "" ? w : left;
    }

    // Notifications as one plain list, then grouped by the app that sent them
    // (newest group first, newest card first inside a group).
    readonly property var notifList: {
        const n = Sys.notifications;
        if (!n) return [];
        const a = (n.values !== undefined && n.values !== null && typeof n.values !== "function")
                ? n.values : n;
        if (!a || a.length === undefined) return [];
        return Array.prototype.slice.call(a, 0);
    }
    readonly property var notifGroups: {
        var list = root.notifList, by = {}, order = [];
        for (var i = list.length - 1; i >= 0; i--) {
            var a = String(list[i].appName || qsTr("Other"));
            if (by[a] === undefined) { by[a] = []; order.push(a); }
            by[a].push(list[i]);
        }
        var out = [];
        for (var j = 0; j < order.length; j++)
            out.push({ app: order[j], items: by[order[j]] });
        return out;
    }
    // When it arrived, as a clock time (never goes stale while the panel is open).
    // Sys already stamps every notification for its cap (notifBorn); nothing new runs.
    function notifWhen(n) {
        var b = n ? Sys.notifBorn["" + n.id] : null;
        if (!b || !b.t) return "";
        var d = new Date(b.t);
        var fmt = SettingsStore.boolValue("clock_24h", false) ? "HH:mm" : "h:mm AP";
        if (d.toDateString() === (new Date()).toDateString())
            return Qt.formatTime(d, fmt);
        return Qt.formatDate(d, "ddd") + " " + Qt.formatTime(d, fmt);
    }
    function notifClearGroup(items) {
        var c = (items || []).slice();
        for (var i = 0; i < c.length; i++) {
            try { c[i].dismiss(); } catch (e) { }
        }
    }

    function wifiGroup(kind) {
        var all = Sys.wifiNetworks || [], out = [];
        for (var i = 0; i < all.length; i++) {
            var n = all[i];
            if ((n.connected ? "on" : (n.known ? "saved" : "other")) === kind)
                out.push(n);
        }
        return out;
    }
    // bt-flyout-1204: the two lists are Sys.btMine / Sys.btNearby (BtModel rules: paired vs heard-this-scan)
    function btGroup(kind) { return (kind === "mine" ? Sys.btMine : kind === "saved" ? Sys.btSaved : kind === "distant" ? Sys.btDistant : Sys.btNearby) || []; }
    // ── now-playing keys for the flyout's media card (read-only views of MediaSource; a press is one call) ──
    readonly property string mpArt: MediaSource.artUrl
    readonly property string mpAlbum: MediaSource.album || ""
    readonly property string mpSource: MediaSource.sourceLabel
    readonly property real mpLenSec: MediaSource.lengthSec
    function mpPosNow() { return MediaSource.positionSec(); }
    function mpSeek(f) { MediaSource.seekFraction(f); }
    function btBattery(d) {
        if (!d || !d.connected || d.batteryAvailable !== true) return "";
        var v = Number(d.battery);
        if (!isFinite(v) || v <= 0) return "";
        return Math.round(v <= 1 ? v * 100 : v) + "%";
    }
    // cliphist prints a picture as "[[ binary data 412 KiB png 1920x1200 ]]"
    function clipLabel(t) {
        var m = /^\[\[\s*binary data\s+([0-9.]+\s*\w+)\s+(\w+)\s+(\d+)x(\d+)\s*\]\]$/.exec(String(t));
        if (!m) return String(t);
        return qsTr("Picture") + "  ·  " + m[3] + " × " + m[4] + "  ·  " + m[1];
    }


    // ── BRIGHTNESS · ONE WRITER, TWO SLIDERS (TRK-2403) ──────────────
    // The mockup's overview pane carries Volume and Brightness, and the
    // Sound section keeps them too. TRK-980's rule is that there is exactly
    // ONE writer to the backlight for the whole build — so the writer, the
    // value and the probe live HERE, at panel scope, and both sliders bind
    // to them. Two sliders each owning a coalescing Process would be two
    // writers racing, which is the defect TRK-980 was opened to remove.
    property real brightness: 0.7
    property bool hasBacklight: false
    function setBrightness(v) {
        root.brightness = v;
        brightSet.want(Math.round(v * 100));
    }
    Process {
        id: brightSet
        running: false
        property int pending: -1
        function want(pct) {
            pending = pct;
            if (!running)
                kick();
        }
        function kick() {
            if (pending < 0)
                return;
            // TRK-980: `nyxus-brightness` picks the backlight-class device
            // with the largest max_brightness (never brightnessctl's own
            // first-found pick, which on the 08-20 Alienware boot drove the
            // panel dark at 100%), clamps to a floor, and logs
            // device/max/requested/applied to stderr.
            command = ["nyxus-brightness", "set", String(pending)];
            pending = -1;
            running = true;
        }
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "")
                    console.warn("SidePanel: brightness — " + m);
            }
        }
        // `running` flips false when the helper exits — that is the "done,
        // run the newest value" signal. Not onExited: qmllint cannot resolve
        // its ExitStatus parameter here and this file must not gain a
        // warning (TRK-980 acceptance 4).
        onRunningChanged: {
            if (!running)
                brightSet.kick();
        }
    }
    // Read the real backlight when the panel is brought out — event-driven,
    // never a poll. `get` prints the percent of the SAME device the writer
    // uses; with no backlight it prints nothing, and `hasBacklight` stays
    // false so neither slider offers a control that does nothing.
    Process {
        id: brightGet
        command: ["nyxus-brightness", "get"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var n = parseInt(this.text.trim());
                if (!isNaN(n)) {
                    root.brightness = n / 100;
                    root.hasBacklight = true;
                }
            }
        }
    }

    readonly property var sections: [
        { key: "quick",         icon: "", title: qsTr("Quick")         },
        { key: "sound",         icon: "", title: qsTr("Sound")         },
        { key: "network",       icon: "", title: "Wi-Fi"         },
        { key: "bluetooth",     icon: "", title: "Bluetooth"     },
        { key: "notifications", icon: "", title: qsTr("Notifications") },
        { key: "clipboard",     icon: "", title: qsTr("Clipboard")     },
        { key: "capture",       icon: "", title: qsTr("Capture")       },
        { key: "system",        icon: "", title: qsTr("Power")          }
    ]

    // The names the rest of the shell has sent since WIP-101, mapped to rail
    // sections. The FLYOUT owned this mapping when it owned the layout; the
    // layout lives here now, so the map does too. An unknown name opens the
    // panel at Quick rather than guessing — an unknown section is a wiring
    // bug, and opening somewhere arbitrary would hide it.
    readonly property var sectionAliases: ({
        "quick":         "quick",
        "controls":      "quick",
        "volume":        "sound",
        "output":        "sound",
        "sound":         "sound",
        "brightness":    "sound",
        "wifi":          "network",
        "network":       "network",
        "bluetooth":     "bluetooth",
        "media":         "media",
        "notifications": "notifications",
        "calendar":      "calendar",
        "day":           "calendar",
        "clipboard":     "clipboard",
        "capture":       "capture",
        "battery":       "system",
        "machine":       "system",
        "system":        "system"
    })


    function show(i) {
        // kept for callers that toggle by index: same section again closes
        var key = (root.sections[i] || {}).key || "quick";
        if (root.open && root.lastKey === key) { root.collapse(); return; }
        root.openKey(key);
    }
    function openKey(k) {
        const raw = String(k || "");
        // Those subjects already have a real window.
        if (raw === "media") { root.collapse(); Bus.openMedia(); return; }
        if (raw === "calendar" || raw === "day") { root.collapse(); Bus.openCalendar(); return; }
        const key = root.sectionAliases[k] || "quick";
        if (!root.open) root.aim();     // before `open`: the click-away grab below then takes the window on the new screen
        root.open = true;
        root.lastKey = key;
        Bus.flyoutSection = key;
        Bus.flyoutOpen = true;
        card.showSection(key, key !== "quick");
    }
    function collapse() {
        root.open = false;
        root.revealed = false;
        root.lastKey = "";
        Bus.flyoutSection = "";
        Bus.flyoutOpen = false;
    }
    // Glass Settings via Bus.openSettings (emit-only, TRK-3090). Never exec PATH `nyxus-settings`.
    function openQmlSettings(key) {
        root.collapse();
        Bus.openSettings(key || "");
    }

    // The flyout answers the same Bus traffic it always did. Guarded on the CURRENT state so the
    // write-backs in openKey()/collapse() are no-ops when they arrive back here.
    Connections {
        target: Bus
        function onFlyoutOpenChanged() {
            if (Bus.flyoutOpen && !root.open)
                root.openKey(Bus.flyoutSection || "quick");
            else if (!Bus.flyoutOpen && root.open) {
                root.open = false;
                root.revealed = false;
                root.lastKey = "";
            }
        }
        function onFlyoutRetarget(section) {
            if (Bus.flyoutOpen && root.open
                    && (root.sectionAliases[section] || "") === root.lastKey) {
                root.collapse();
                return;
            }
            if (Bus.flyoutOpen)
                root.openKey(section);
        }
    }

    // what is read when the flyout comes out, and stopped when it goes (nothing here polls)
    onExpandedChanged: {
        if (root.expanded) {
            Sys.refreshFace();
            brightGet.running = true;
            vpnProbe.running = true;
            hsProbe.running = true;
            projProbe.running = true;
            profile.reload();
            disks.reload();
        } else {
            Sys.btSetScanning(false, "flyout");
            card.opened = "";
            card.disarmPower();
        }
    }
    Connections {
        target: Sys
        function onWifiOnChanged() { if (card.opened === "network" && Sys.wifiOn) Sys.wifiScan(); }
        // switched on with the list open: look again (bt-scan waits for Powered=true itself, so this cannot
        // land in the adapter's power-up window the way the old one-shot write did)
        function onBtOnChanged()   { if (card.opened === "bluetooth" && Sys.btOn) BtScan.rescan(); }
    }

    // ── what FlyCard asks its host, beyond the functions above ──
    readonly property string userName: userProc.name
    readonly property string hostName: userProc.host
    readonly property var clipEntries: clip.entries
    function clipReload() { clip.reload(); }
    readonly property string profileCurrent: profile.current
    function setProfile(id) {
        Run.cmd(["powerprofilesctl", "set", id], function () { profileSettle.restart(); }, function (why) {
            profileSettle.restart();   // re-read the real profile so the tile stops lying
            Sys.announce(qsTr("Power profile did not change"), qsTr("Couldn't set the profile — %1").arg(why), "Nyxus", "notification", true);
        });
    }
    function profileNext() {
        var ids = ["power-saver", "balanced", "performance"];
        root.setProfile(ids[(ids.indexOf(profile.current) + 1) % ids.length]);
    }
    readonly property var diskMounts: disks.mounts
    function ejectDisk(dev) {
        // m-20: the device is a positional argument ($1), never spliced into the script text
        Quickshell.execDetached(["sh", "-c", "udisksctl unmount -b \"$1\" && udisksctl power-off -b \"$1\"", "sh", String(dev)]);
        diskSettle.restart();
    }
    Timer { id: diskSettle; interval: 1500; onTriggered: disks.reload() }

    // Click on anything that is not this surface closes it (the grab the flyout always used). Only
    // while it is OPEN: a flyout that merely peeked out under the pointer takes no grab and no focus.
    HyprlandFocusGrab {
        windows: [root]
        active: root.open
        onCleared: root.collapse()
    }

    // ── the edge: rest on it and the flyout comes out; leave and it goes ──
    Item {
        anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
        width: root.edgeW
        HoverHandler {
            id: edgeHover
            enabled: !root.expanded
            onHoveredChanged: if (hovered) revealTimer.restart(); else revealTimer.stop()
        }
    }
    Timer { id: revealTimer; interval: root.revealDelay; onTriggered: root.revealed = true }
    HoverHandler {
        id: surfaceHover
        enabled: root.revealed && !root.open
        onHoveredChanged: {
            if (hovered) retractTimer.stop();
            else retractTimer.restart();
        }
    }
    Timer { id: retractTimer; interval: root.retractDelay; onTriggered: if (!root.open) root.revealed = false }

    // ── the card ──
    Item {
        anchors.fill: parent
        focus: root.open
        Keys.onEscapePressed: root.collapse()
        Keys.onPressed: function (e) { if (card.key(e)) e.accepted = true; }

        // OPEN / CLOSE (owner's polish): the floor and the card come and go TOGETHER in one Presence, the
        // house open: a fade with a Theme.openRisePx rise over Theme.durOpen (160 ms) on Theme.curveRise,
        // closing on curveSink; no slide, no bounce. Reduced motion (durOpen 0) shows and hides at once.
        // (It was a slide in from 25 % of the card's width over 260 ms with a 150 ms fade.)
        Presence {
            id: stage
            anchors.fill: parent
            shown: root.expanded

            // Direction A floor mode "token": the ONE floor under the card (Theme.floorAlpha), the same
            // SurfaceFloor every floating surface stands on. FlyCard draws none of its own.
            Item {
                x: card.x; y: card.y; width: card.width; height: card.height
                SurfaceFloor { cornerRadius: Theme.r3 }
            }

            FlyCard {
                id: card
                host: root
                width: root.cardW
                height: root.cardH
            }
        }
    }

    readonly property string wifiJoinSsid: Sys.wifiJoinReq
    property string wifiJoinPass: ""
    property bool wifiShowPass: false
    onWifiJoinSsidChanged: if (!root.wifiJoinSsid.length) { root.wifiJoinPass = ""; root.wifiShowPass = false; }

    property var vpnRows: []
    property string vpnName: ""
    property bool vpnActive: false
    property bool vpnBusy: false
    readonly property bool vpnAvailable: root.vpnRows.length > 0
    Process {
        id: vpnProbe
        running: false
        command: ["sh", "-c",
                  'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '
                  + "if command -v nyxus-vpn >/dev/null 2>&1; then exec nyxus-vpn --json; fi; echo '[]'"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var rows = JSON.parse(String(this.text).trim() || "[]");
                    root.vpnRows = rows;
                    root.vpnActive = false;
                    root.vpnName = rows.length > 0 ? String(rows[0].name || "") : "";
                    for (var i = 0; i < rows.length; ++i) {
                        if (rows[i].active || rows[i].state === "up" || rows[i].state === "activated") {
                            root.vpnActive = true;
                            root.vpnName = String(rows[i].name || root.vpnName);
                            break;
                        }
                    }
                } catch (e) {
                    root.vpnRows = [];
                    root.vpnActive = false;
                    root.vpnName = "";
                }
            }
        }
    }
    Process {
        id: vpnToggle
        running: false
        onRunningChanged: {
            root.vpnBusy = running;
            if (!running)
                vpnProbe.running = true;
        }
    }
    function toggleVpn() {
        if (!root.vpnAvailable || root.vpnName === "" || vpnToggle.running)
            return;
        vpnToggle.command = ["sh", "-c",
                             'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '
                             + "exec nyxus-vpn " + (root.vpnActive ? "--down" : "--up") + " \"$1\"",
                             "sh", root.vpnName];
        vpnToggle.running = true;
    }

    function wifiJoin() {
        if (!root.wifiJoinSsid.length)
            return;
        Sys.wifiJoin(root.wifiJoinSsid, root.wifiJoinPass);
    }


    // ══════════════════════════════════════════════════════════════════
    //  DATA — every one of these is event- or open-driven. Nothing polls.
    // ══════════════════════════════════════════════════════════════════

    // Who is logged in. Read once; it cannot change within a session.
    QtObject {
        id: userProc
        property string name: ""
        property string host: ""
    }
    Process {
        running: true
        command: ["sh", "-c", "id -un; hostname 2>/dev/null || cat /etc/hostname"]
        stdout: StdioCollector {
            onStreamFinished: {
                const L = this.text.trim().split("\n");
                userProc.name = (L[0] || "").trim();
                userProc.host = (L[1] || "").trim();
            }
        }
    }

    // ── clipboard ────────────────────────────────────────────────────
    // Re-read when the section OPENS, not on a timer. A clipboard history is
    // only ever looked at at the moment it is opened, so anything else is a
    // wake for nothing — and this repo's hardest rule is that nothing polls.
    QtObject { id: clip; property var entries: []
               function reload() { clipProc.running = false; clipProc.running = true; } }
    Process {
        id: clipProc
        command: ["sh", "-c", "cliphist list 2>/dev/null | head -40"]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = [];
                for (const line of this.text.split("\n")) {
                    if (!line.trim())
                        continue;
                    // cliphist emits "<id>\t<preview>". Split on the FIRST tab
                    // only: a copied string can itself contain tabs, and
                    // splitting on all of them truncates the preview at the
                    // first one in the user's own text.
                    const t = line.indexOf("\t");
                    if (t < 0)
                        continue;
                    out.push({ id: line.slice(0, t),
                               text: line.slice(t + 1).trim() });
                }
                clip.entries = out;
            }
        }
    }

    // ── power profile ────────────────────────────────────────────────
    Timer { id: profileSettle; interval: 600; onTriggered: profile.reload() }
    QtObject { id: profile; property string current: ""
               function reload() { profProc.running = false; profProc.running = true; } }
    Process {
        id: profProc
        command: ["sh", "-c", "powerprofilesctl get 2>/dev/null"]
        stdout: StdioCollector { onStreamFinished: profile.current = this.text.trim() }
    }

    // ── removable media ──────────────────────────────────────────────
    QtObject { id: disks; property var mounts: []
               function reload() { diskProc.running = false; diskProc.running = true; } }
    Process {
        id: diskProc
        // Removable, mounted, with a mountpoint. `lsblk -J` would be tidier
        // but its schema differs across versions; the -P form is stable.
        command: ["sh", "-c",
            "lsblk -P -o NAME,PATH,LABEL,MOUNTPOINT,RM,TYPE 2>/dev/null "
            + "| grep 'RM=\"1\"' | grep 'TYPE=\"part\"' | grep -v 'MOUNTPOINT=\"\"'"]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = [];
                for (const line of this.text.split("\n")) {
                    if (!line.trim())
                        continue;
                    const f = {};
                    // 2026-11-27: this engine has no String.matchAll; the old line threw on
                    // every read, so REMOVABLE MEDIA never listed anything.
                    const re = /([A-Z]+)="([^"]*)"/g;
                    let m;
                    while ((m = re.exec(line)) !== null)
                        f[m[1]] = m[2];
                    if (!f.PATH)
                        continue;
                    out.push({ dev: f.PATH,
                               mount: f.MOUNTPOINT,
                               label: f.LABEL || f.MOUNTPOINT || f.NAME });
                }
                disks.mounts = out;
            }
        }
    }

    // One place that refreshes whatever the newly-opened section needs. A
    // section that reads stale data on open is the whole reason this is here.
}
