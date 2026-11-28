// Nyxus Suxyn — the Rail. One place to change things.
//
// WIP-127. Spec and reasoning: docs/PLAN_SIDE_PANEL.md.
//
// ── WHY IT IS A RAIL AND NOT A HIDDEN DRAWER ──────────────────────────────
//
// The owner asked for a panel that "hides when you aren't using it at all"
// and opens on a click. Those two cannot both be true — if it is fully hidden
// there is nothing to click, and the usual substitutes are both wrong here:
//
//   · a screen-edge hover trigger fires every time the pointer is thrown at a
//     scrollbar, and WIP-88 is an OPEN bug about edge input not reaching a
//     surface on this compositor. Resting a primary surface on edge detection
//     means resting it on the one mechanism known to be broken.
//   · a keybind is invisible to anyone who was not told it exists.
//
// All five reference images he sent answer it the same way, and not one of
// them is actually hidden: each shows a narrow icon rail beside its expanded
// state. That is not "hidden", it is "narrow" — always visible, always
// clickable, and it shows you what is inside before you open it.
//
// So the rail is permanent and the PANEL is what hides. Clicking the icon you
// are already on collapses it again, which is the "same click opens and
// closes" he described.
//
// ── THE RULE THIS SURFACE EXISTS TO ENFORCE ───────────────────────────────
//
// He asked for no duplication — "I don't want double of the setting, like the
// same one there but then have it on the taskbar too". Stated flatly that
// would delete the bar, so the rule is three tiers:
//
//     the BAR shows STATE · this panel is where you CHANGE it ·
//     Settings is where you CONFIGURE it
//
// A bar glyph is a readout. The slider lives here. The device list, the EQ and
// the per-app volume live in Settings. Nothing appears twice at the same tier.
//
// ── PHASE 2 · THE FLYOUT'S SECTIONS LIVE HERE NOW ─────────────────────────
//
// WIP-127 phase 2, per the spec's §3.1: every section the bottom-right Flyout
// held has moved into this panel — the toggles, the sliders, the output
// picker, the Wi-Fi and Bluetooth lists, now-playing, the notification stack,
// the calendar with its day reminders, and the machine vitals. Nothing was
// dropped; this is a move, so no capability is lost on the day it lands.
//
// The routing is the part that makes it invisible to the rest of the shell:
// Bus.openFlyoutAt() / Bus.toggleFlyout() keep their names and their callers
// (the Gauge, the Crest, the Launcher's @flyout: entries, the IPC keybind) and
// this panel now ANSWERS them — the alias map below translates the section
// names the bar has always sent into rail sections. Bus.flyoutOpen still
// means "the quick panel is open", so every glyph that lights up with it
// still lights up.
//
// The one thing that did NOT move is the power row. The header's ⏻ opens the
// real PowerMenu, which already holds Lock and Sleep — that surface is the
// one ceremony in this system and there must not be a second, quieter copy.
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

    // ── geometry ─────────────────────────────────────────────────────
    // TRK-1801: none of 46 / 6 / 340 sat on the 4 px grid. 48 + 8 + 344 = 400.
    // The rail also now matches the 48 px tile the Start menu's rail uses, so
    // the two vertical strips in the build are the same width.
    readonly property int railW: 48
    readonly property int panelW: 344
    readonly property int gap: Theme.s4

    // ── TRK-2901 · THE PANEL IS AS TALL AS ITS SECTION, AND NO TALLER ──
    //
    // The window used to be anchored top AND bottom so a width animation
    // would not re-negotiate the layer every frame. That left `nyxus-side`
    // at exclusive-zone height (400×996 on 1080p) with a compact card
    // floating in a full-height invisible hit layer — the remaining
    // TRK-2987 defect after the card itself learned `panelH`. Width is a
    // constant 400; height is the one axis that must change, and it is
    // derived from the SCREEN, never from `root.height` (that would be
    // the y=-59 loop: implicitHeight → height → cap → implicitHeight).
    //
    // On the owner's 1920x1080 panel the ZONE is still:
    //
    //     zone     1080 - 84 (the bar's exclusive zone)          =  996
    //
    // but the mapped layer is `winH`, not the zone. Empty Clipboard is
    // chrome + one line, then the window floors at the packed rail so
    // ten 40 px icons still fit. A long Quick/Sound list still stops at
    // `panelCap`. Sound, Media, Calendar, System and Quick overflow a
    // short card and scroll.
    //
    // THE ARITHMETIC NEVER READS `panel.height` or `root.height`. Every
    // term below is the panel's WIDTH (a constant 344), the SCREEN minus
    // the bar, or a Flickable's column implicitHeight at that fixed width:
    //
    //   * a Flickable section publishes `contentHeight`, which is its column's
    //     implicitHeight at a width the panel fixes. Never its own height.
    //   * a ColumnLayout section publishes NO `contentHeight` -- that is the
    //     signal that it holds a fillHeight child and wants the whole body.
    //     MAX_VALUE clamps to `panelCap`, i.e. a long list still stops at
    //     the derived ceiling rather than eating the desktop.
    //   * `sideHeaderRow` / `sideSectionTitle` report implicit heights, which
    //     a Layout computes from its children, not from the space it is given.
    //
    // `zoneH` in `panelCap` is the screen minus the bar, not this window.
    // Nothing in the chain reads `panel.height` or `root.height`.
    readonly property int panelChrome:
        Theme.s6 * 2                       // the column's own margins
        + sideHeaderRow.implicitHeight     // avatar + name + power
        + 1                                // hairline under the header
        + sideSectionTitle.implicitHeight  // the section's name
        + 1                                // hairline above the footer
        + 32                               // the footer strip (TRK-1801)
        + Theme.s5 * 5                     // six children, five gaps
    // `as Flickable` and NOT `sideBody.item.contentHeight`: reading a member
    // off a bare `Loader.item` is exactly the shape gate `audit.sh` fails on
    // by name (missing-property — the warning that shipped the unusable
    // 2026.08.07 ISO), because qmllint sees a QObject and cannot know what is
    // on it. The cast is also the DISCRIMINATOR this needs for free: it
    // resolves to the section itself when the section is a Flickable and to
    // null when it is a ColumnLayout, which is precisely the two cases.
    //
    // Launcher.qml § the Wake records a typed cast off `Loader.item`
    // resolving to null at runtime and silently killing a feature, so the
    // failure direction is chosen deliberately: null means MAX_VALUE means
    // `panelCap`, never a collapsed stub. A cast that misfires costs the
    // compact empty-state, never the panel.
    readonly property Flickable sideSection: sideBody.item as Flickable
    readonly property real bodyNatural:
        !root.sideSection || root.sideSection.contentHeight <= 0
        ? Number.MAX_VALUE : root.sideSection.contentHeight
    readonly property int zoneH:
        Math.max(1, (screen ? screen.height : 1080) - Theme.chromeH)
    readonly property int panelAvail: root.zoneH - Theme.s5 * 2
    // panelFloor is the cap's lower bound on a short window, NOT a min-height
    // for empty cards. TRK-2901 used panelW so a stub still read as a square
    // card; on the ISO that left empty Clipboard / Notifications as a 344 px
    // hollow with one line of type. TRK-2988: empty is chrome + contentHeight.
    // Capture is already 177 + 172 = 349 and is unchanged. Lists grow to
    // panelCap. Nothing here reads panel.height — same y=-59 discipline.
    readonly property int panelFloor: root.panelW
    // TRK-2987 · THE CEILING IS NO LONGER THE ZONE, AND THE WINDOW
    // FOLLOWS THE CARD. `panelAvail` is 996 − 2×s5 = 972 on 1080p. Owner
    // 2026-08-24: "Right side Bar/Flyout the length is too long." Cap is
    // zone minus one panel-width: 996 − 344 = 652. Empty clipboard is
    // chrome + the empty-state line, not the 344 floor. The mapped layer
    // is `winH`, not 996 — dropping top+bottom anchors so Hyprland does
    // not keep a 400×996 hit plate.
    readonly property int panelCap: Math.min(root.panelAvail,
                                             Math.max(root.panelFloor,
                                                      root.zoneH - root.panelW))
    readonly property int panelH:
        Math.min(root.panelCap, root.panelChrome + root.bodyNatural)
    // Ten 40 px rail tiles, s2 between, s6 column pad, s5 rail air.
    // A 188 px empty card cannot host that column, so the window floors
    // here; the card stays `panelH` and the mask does not claim the
    // slack in the 344-wide column.
    readonly property int railPacked:
        Theme.s5 * 2 + Theme.s6 * 2
        + root.sections.length * 40
        + Math.max(0, root.sections.length - 1) * Theme.s2
    readonly property int winH: root.expanded
        ? Math.max(root.panelH, root.railPacked) : root.railPacked

    // Which section is showing. -1 is collapsed: the rail alone.
    property int active: -1
    readonly property bool expanded: root.active >= 0

    // ── HIDDEN UNTIL ASKED FOR (owner, 2026-08-08) ───────────────────
    // The header above argues the rail should be permanent, and it argues it
    // well. The owner has now decided otherwise — "the slide out, that too is
    // suppose to be hidden then when i hoover over it or whatever then it
    // appers" — and chose edge-hover AND hotkey together when asked. His call;
    // the reasoning above is kept rather than deleted because the two risks it
    // names are real and this is where they will show up.
    //
    // The mitigations for those two risks:
    //   · accidental triggers — the trigger strip is `edgeW` px, the pointer
    //     must REST there for `revealDelay` before anything moves, and a
    //     scrollbar flick does not survive that. Retraction has its own grace
    //     period so crossing a gap does not slam it shut.
    //   · discoverability — Super+A already exists and already works
    //     (hyprland.conf: `qs ipc call nyxus flyout`), so the keybind half of
    //     his answer needed no new code, only this comment so the next reader
    //     knows it is deliberate.
    readonly property int  edgeW:        4     // the invisible hover strip
    readonly property int  revealDelay:  180   // rest this long before it opens
    readonly property int  retractDelay: 420   // grace before it hides again
    property bool revealed: false
    // Opening a section by any route must also bring the rail out, or the
    // hotkey would expand a panel hanging off an invisible handle.
    onExpandedChanged: if (root.expanded) root.revealed = true
    readonly property string activeKey: root.active >= 0
                                        ? root.sections[root.active].key : ""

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
                                        "mute", "mic", "airplane", "keepawake", "vpn"]
    // r2 polish · ONE row height and ONE small-button height for the whole panel, both on the
    // 4 px grid the panel's own geometry uses (TRK-1801). Rows were 34 (and one 46, one 30).
    readonly property int rowH: 36
    readonly property int btnH: 28
    property bool tileEdit: false
    property string tileSel: ""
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
            if (root.tileEdit) { out.push(k); continue; }
            if (root.tileIsHidden(k)) continue;
            // a VPN tile with no profile behind it is a control that does nothing
            if (k === "vpn" && !root.vpnAvailable) continue;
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
            if (d[i] && d[i].connected) names.push(Sys.btLabel(d[i]));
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
        }
        return k;
    }
    function tileIcon(k) {
        switch (k) {
        case "wifi": return "";
        case "bluetooth": return "";
        case "dnd": return "";
        case "nightlight": return "";
        case "mute": return Sys.muted ? "" : "";
        case "mic": return "";
        case "airplane": return "";
        case "keepawake": return "";
        case "vpn": return "";
        }
        return "";
    }
    // each pill keeps the tone it has always had
    function tileTone(k) {
        var t = { wifi: 0.0, bluetooth: 0.15, airplane: 0.3, vpn: 0.3, nightlight: 0.45,
                  dnd: 0.6, keepawake: 0.75, mute: 0.9, mic: 0.95 };
        return t[k] === undefined ? 0.35 : t[k];
    }
    function tileActive(k) {
        switch (k) {
        case "wifi": return Sys.wifiOn;
        case "bluetooth": return Sys.btOn;
        case "dnd": return Sys.dnd;
        case "nightlight": return SettingsStore.boolValue("display_nightlight", false);
        case "mute": return Sys.muted;
        case "mic": return !Sys.micMuted;
        case "airplane": return !Sys.wifiOn && !Sys.btOn;
        case "keepawake": return idle.running;
        case "vpn": return root.vpnActive;
        }
        return false;
    }
    function tileEnabled(k) {
        return k === "vpn" ? (root.vpnAvailable && !root.vpnBusy) : true;
    }
    function tileSub(k) {
        switch (k) {
        case "wifi": return Sys.wifiOn ? (Sys.wifiName || qsTr("On")) : qsTr("Off");
        case "bluetooth": return root.btSub;
        case "mic": return Sys.micMuted ? qsTr("Muted") : qsTr("On");
        case "vpn": return !root.vpnAvailable ? qsTr("No profile")
                         : (root.vpnActive ? (root.vpnName || qsTr("On")) : qsTr("Off"));
        }
        return root.tileActive(k) ? qsTr("On") : qsTr("Off");
    }
    // Wi-Fi and Bluetooth have a list behind them: the chevron opens it.
    function tileHasMore(k) { return k === "wifi" || k === "bluetooth"; }
    function tileMore(k) { root.openKey(k); }
    function tileTap(k) {
        switch (k) {
        case "wifi": Sys.toggleWifi(); break;
        case "bluetooth": Sys.toggleBt(); break;
        case "dnd": Sys.dnd = !Sys.dnd; break;
        case "nightlight":
            SettingsStore.setValue("display_nightlight",
                !SettingsStore.boolValue("display_nightlight", false));
            HyprApply.applyNight();
            break;
        case "mute": Sys.toggleMute(); break;
        case "mic": Sys.toggleMic(); break;
        case "airplane":
            // unchanged from the original pill: all radios, then the adapter
            var goingOn = !root.tileActive("airplane");
            Quickshell.execDetached(["sh", "-c", "nmcli radio all " + (goingOn ? "off" : "on")]);
            if (Sys.btAdapter)
                Sys.btAdapter.enabled = !goingOn;
            break;
        case "keepawake": idle.running = !idle.running; break;
        case "vpn": root.toggleVpn(); break;
        }
    }

    // Where the sound is going, for the one-line link beside SOUND & LIGHT.
    readonly property string outputName: {
        var n = Sys.playbackSink || Sys.sink;
        return n ? Sys.sinkLabel(n) : "";
    }

    // Battery, in words. No timer: read when the panel is drawn.
    function battGlyph(p) {
        return p >= 88 ? "" : (p >= 63 ? "" : (p >= 38 ? "" : (p >= 13 ? "" : "")));
    }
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
    function btGroup(kind) {
        var all = Sys.btDevices || [], out = [];
        for (var i = 0; i < all.length; i++) {
            var d = all[i];
            if (((d.paired || d.connected) ? "mine" : "near") === kind)
                out.push(d);
        }
        return out;
    }
    function btGlyph(d) {
        var ic = String((d && d.icon) || "").toLowerCase();
        if (ic.indexOf("head") >= 0) return "";
        if (ic.indexOf("audio") >= 0 || ic.indexOf("speaker") >= 0) return "";
        if (ic.indexOf("mouse") >= 0) return "";
        if (ic.indexOf("keyboard") >= 0) return "";
        if (ic.indexOf("phone") >= 0) return "";
        if (ic.indexOf("computer") >= 0 || ic.indexOf("laptop") >= 0) return "";
        if (ic.indexOf("gaming") >= 0 || ic.indexOf("joy") >= 0) return "";
        return "";
    }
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

    // A section heading: small capitals and the hairline, exactly the pair Quick has
    // always drawn for SOUND & LIGHT. Anything placed inside lands at the right end.
    component FlyHead: RowLayout {
        id: fh
        property string label: ""
        Layout.fillWidth: true
        spacing: Theme.s4
        Text {
            renderType: Theme.textCrisp
            text: fh.label
            color: Theme.textDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Font.Medium
            font.letterSpacing: Theme.trackMicro
        }
        Rail { Layout.fillWidth: true; tone: 0.3; strength: 0.22; waist: 0.9 }
    }
    // A text link. `quiet` rests grey and lights on hover; `danger` is magma at rest.
    component FlyLink: Text {
        id: lk
        property bool danger: false
        property bool quiet: false
        signal clicked
        renderType: Theme.textCrisp
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        color: lk.danger ? (lkHov.hovered || lk.activeFocus ? root.magmaInteractive : root.magmaPrimary)
             : (lk.quiet && !lkHov.hovered && !lk.activeFocus ? Theme.textDim : root.iceInteractive)
        opacity: lkTap.pressed ? 0.6 : 1.0
        Behavior on color { ColorAnimation { duration: Theme.durQuick } }
        activeFocusOnTab: true
        Keys.onReturnPressed: lk.clicked()
        Keys.onEnterPressed: lk.clicked()
        Keys.onSpacePressed: lk.clicked()
        // the keyboard's mark: a 1 px rule under the word
        Rectangle {
            visible: lk.activeFocus
            anchors.left: parent.left
            anchors.right: parent.right
            y: Math.round(lk.baselineOffset) + 2
            height: 1
            color: lk.color
        }
        HoverHandler { id: lkHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: lkTap; onTapped: lk.clicked() }
    }
    // A small button: the shape the notification action buttons already had, now used
    // for Disconnect / Forget as well. Width is rounded so its label sits on whole pixels.
    component PillBtn: Rectangle {
        id: pb
        property string label: ""
        property bool danger: false
        signal clicked
        readonly property color ink: pb.danger ? root.magmaPrimary : root.unreadInteractive
        implicitHeight: root.btnH
        implicitWidth: Math.round(pbLbl.implicitWidth) + Theme.s5 * 2
        radius: height / 2
        // rest, hover, pressed: three steps of the same ink
        color: Theme.soften(pb.ink, pbTap.pressed ? 0.42 : (pbHov.hovered ? 0.28 : 0.16))
        border.width: 1
        border.color: pb.activeFocus ? Theme.text : pb.ink
        activeFocusOnTab: true
        Keys.onReturnPressed: pb.clicked()
        Keys.onEnterPressed: pb.clicked()
        Keys.onSpacePressed: pb.clicked()
        // a hairline of light under the top edge: the small button is glass too
        Rectangle {
            x: pb.height / 2
            y: 1
            width: pb.width - pb.height
            height: 1
            color: Theme.soften(Theme.text, pbTap.pressed ? 0.04 : 0.16)
        }
        Text {
            id: pbLbl
            renderType: Theme.textCrisp
            anchors.centerIn: parent
            text: pb.label
            color: Theme.text
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
        }
        HoverHandler { id: pbHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: pbTap; onTapped: pb.clicked() }
    }

    // One Wi-Fi row. Every action goes through the same Sys functions the 2026-11-27
    // Wi-Fi fix introduced (wifiTap, wifiDisconnect, wifiForget with its question).
    component WifiRow: ColumnLayout {
        id: wr
        property var net
        readonly property string ssid: wr.net ? String(wr.net.name) : ""
        readonly property bool on: !!wr.net && !!wr.net.connected
        readonly property bool busyHere: Sys.wifiBusyName === wr.ssid
        readonly property bool isOpen: Sys.wifiIsOpen(wr.net)
        readonly property bool asking: Sys.wifiForgetAsk === wr.ssid
        Layout.fillWidth: true
        spacing: Theme.s2
        Pane {
            id: wrRow
            Layout.fillWidth: true
            Layout.preferredHeight: wr.on ? 48 : root.rowH
            elevation: 1
            livingPaint: true
            radius: Theme.r1
            fill: Theme.soften(Theme.void_, wr.on || wrTap.pressed ? 0.66 : 0.34)
            focusLevel: wrTap.pressed ? 0.70 : (wr.on ? 1.0 : (wrHov.hovered ? 0.45 : 0.0))
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Theme.s5
                anchors.rightMargin: Theme.s5
                spacing: Theme.s4
                // four signal bars, every edge on a whole pixel
                Item {
                    Layout.preferredWidth: 18
                    Layout.preferredHeight: 14
                    Repeater {
                        model: 4
                        delegate: Rectangle {
                            id: wbar
                            required property int index
                            x: wbar.index * 5
                            width: 3
                            height: 5 + wbar.index * 3
                            y: 14 - height
                            radius: 1
                            color: Sys.wifiPct(wr.net) >= [1, 30, 55, 78][wbar.index]
                                   ? (wr.on ? root.iceInteractive : Theme.textMuted)
                                   : Theme.soften(Theme.text, 0.14)
                        }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: wr.ssid
                        color: wr.on ? Theme.text : Theme.textMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        font.weight: wr.on ? Font.Medium : Font.Normal
                        elide: Text.ElideRight
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        visible: wr.on
                        text: (wr.isOpen ? qsTr("Open network") : qsTr("Secured"))
                              + "  ·  " + qsTr("signal %1%").arg(Sys.wifiPct(wr.net))
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    visible: !wr.isOpen && !wr.on
                    text: ""
                    font.family: Theme.fIcon
                    font.pixelSize: Theme.tMicro
                    color: Theme.textDim
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.topMargin: 2   // r2 polish: onto its neighbour's baseline
                    text: wr.busyHere ? (Sys.wifiBusyKind === "disconnect" ? qsTr("Disconnecting…")
                                      : (Sys.wifiBusyKind === "forget" ? qsTr("Forgetting…") : qsTr("Connecting…")))
                        : (wr.on ? qsTr("Connected")
                        : (wr.net && wr.net.known ? qsTr("Saved")
                        : (wr.isOpen ? qsTr("Open") : "")))
                    visible: text.length > 0
                    color: wr.on || wr.busyHere ? root.iceInteractive : Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                }
            }
            HoverHandler { id: wrHov; cursorShape: Qt.PointingHandCursor }
            // r2 polish: Tab reaches it, Enter or Space does what a tap does
            activeFocusOnTab: true
            Keys.onReturnPressed: wrTap.act()
            Keys.onEnterPressed: wrTap.act()
            Keys.onSpacePressed: wrTap.act()
            Rectangle {
                anchors.fill: parent
                z: 9
                radius: Theme.r1
                color: "transparent"
                border.width: 1
                border.color: Theme.soften(root.iceInteractive, 0.80)
                visible: parent.activeFocus
            }
            TapHandler {
                id: wrTap
                function act() {
                    Sys.wifiForgetAsk = "";
                    root.wifiJoinPass = "";
                    root.wifiShowPass = false;
                    // Active network: open its details. Saved: switch to it.
                    // Open network: join. Anything else: ask for the password.
                    Sys.wifiTap(wr.net);
                }
                onTapped: wrTap.act()
            }
        }
        // Details of the network you are on: Disconnect, and Forget behind a question.
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Theme.s2
            Layout.bottomMargin: Theme.s2
            spacing: Theme.s4
            visible: wr.on && Sys.wifiExpanded === wr.ssid
            Text {
                renderType: Theme.textCrisp
                visible: wr.asking
                Layout.fillWidth: true
                text: qsTr("Forget %1?").arg(wr.ssid)
                color: Theme.text
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
            }
            PillBtn { visible: !wr.asking; label: qsTr("Disconnect"); onClicked: Sys.wifiDisconnect(wr.ssid) }
            PillBtn { visible: !wr.asking; label: qsTr("Forget"); danger: true; onClicked: Sys.wifiForgetAsk = wr.ssid }
            Item { Layout.fillWidth: true; visible: !wr.asking }
            PillBtn {
                visible: wr.asking
                label: qsTr("Yes, forget")
                danger: true
                onClicked: { Sys.wifiForgetAsk = ""; Sys.wifiForget(wr.ssid); }
            }
            PillBtn { visible: wr.asking; label: qsTr("No"); onClicked: Sys.wifiForgetAsk = "" }
        }
    }

    // One Bluetooth row: what kind of thing it is, its name, its battery when the
    // device reports one, and its state. One tap does the right thing (Sys.btActivate).
    component BtRow: Pane {
        id: br
        property var dev
        readonly property bool on: !!br.dev && !!br.dev.connected
        Layout.fillWidth: true
        Layout.preferredHeight: root.rowH
        elevation: 1
        livingPaint: true
        radius: Theme.r1
        fill: Theme.soften(Theme.void_, br.on || brTap.pressed ? 0.66 : 0.34)
        focusLevel: brTap.pressed ? 0.70 : (br.on ? 1.0 : (brHov.hovered ? 0.45 : 0.0))
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.s5
            anchors.rightMargin: Theme.s5
            spacing: Theme.s4
            Text {
                renderType: Theme.textCrisp
                Layout.preferredWidth: 18
                horizontalAlignment: Text.AlignHCenter
                text: root.btGlyph(br.dev)
                font.family: Theme.fIcon
                font.pixelSize: Theme.tLabel
                color: br.on ? root.iceInteractive : Theme.textDim
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: Sys.btLabel(br.dev)
                color: br.on ? Theme.text : Theme.textMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                elide: Text.ElideRight
            }
            Text {
                renderType: Theme.textCrisp
                visible: text.length > 0
                Layout.topMargin: 2   // r2 polish: onto its neighbour's baseline
                text: root.btBattery(br.dev)
                color: Theme.textMuted
                font.family: Theme.fNum
                font.pixelSize: Theme.tCaption
            }
            Text {
                renderType: Theme.textCrisp
                Layout.topMargin: 2   // r2 polish: onto its neighbour's baseline
                text: Sys.btState(br.dev)
                color: br.on ? root.iceInteractive : Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
            }
        }
        HoverHandler { id: brHov; cursorShape: Qt.PointingHandCursor }
        // r2 polish: Tab reaches it, Enter or Space does what a tap does
        activeFocusOnTab: true
        Keys.onReturnPressed: brTap.act()
        Keys.onEnterPressed: brTap.act()
        Keys.onSpacePressed: brTap.act()
        Rectangle {
            anchors.fill: parent
            z: 9
            radius: Theme.r1
            color: "transparent"
            border.width: 1
            border.color: Theme.soften(root.iceInteractive, 0.80)
            visible: parent.activeFocus
        }
        TapHandler { id: brTap; function act() { Sys.btActivate(br.dev); }
            onTapped: brTap.act()}
    }

    // A media transport button for the Now playing card.
    component MediaBtn: Item {
        id: mb
        property string glyph: ""
        property bool lead: false
        signal clicked
        Layout.preferredWidth: 28
        Layout.preferredHeight: 28
        activeFocusOnTab: true
        Keys.onReturnPressed: mb.clicked()
        Keys.onEnterPressed: mb.clicked()
        Keys.onSpacePressed: mb.clicked()
        Rectangle {
            anchors.fill: parent
            radius: Theme.r1
            color: Theme.soften(root.iceInteractive, mbTap.pressed ? 0.26 : (mbHov.hovered ? 0.12 : 0.0))
            border.width: mb.activeFocus ? 1 : 0
            border.color: Theme.soften(root.iceInteractive, 0.80)
            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
        }
        Text {
            renderType: Theme.textCrisp
            anchors.centerIn: parent
            text: mb.glyph
            font.family: Theme.fIcon
            font.pixelSize: mb.lead ? Theme.tHead : Theme.tLabel
            color: mbHov.hovered || mbTap.pressed || mb.lead ? root.iceInteractive : Theme.textMuted
            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
        }
        HoverHandler { id: mbHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: mbTap; onTapped: mb.clicked() }
    }

    // One notification card (the original card, unchanged in look).
    component NotifCard: SetSlab {
        id: notif
        property var n
        property real ctlStamp: 0   // when one of the card's own controls was last tapped
        Layout.fillWidth: true
        // TRK-1801: the RowLayout below insets by Theme.s5 top AND
        // bottom (24), but this reserved Theme.s7 (20), so every
        // notification clipped by 4 px.
        Layout.preferredHeight: notifCol.implicitHeight + Theme.s5 * 2
        // TRK-3370 — section card onto the widgets' stack.
        level: 1
        cornerRadius: Theme.r2

        RowLayout {
            anchors.fill: parent
            anchors.margins: Theme.s5
            spacing: Theme.s5

            Rectangle {
                Layout.alignment: Qt.AlignTop
                Layout.topMargin: Theme.s1
                Layout.preferredWidth: 4
                Layout.preferredHeight: notifCol.implicitHeight
                radius: 2
                // Owner 2026-08-19: critical is magma, unread/
                // routine is violet. Same map as Toasts.qml.
                // One family on the bar — never ice+magma, never
                // Theme.danger (rose-adjacent red).
                color: notif.n.urgency === 2
                       ? Theme.paintLayers.magma[5]
                       : root.unreadInteractive
            }
            ColumnLayout {
                id: notifCol
                Layout.fillWidth: true
                spacing: Theme.s1

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: notif.n.summary || notif.n.appName || qsTr("Notification")
                        color: Theme.text
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }
                    Text {
                        renderType: Theme.textCrisp
                        // the group heading carries the app's name; this is when it came
                        text: root.notifWhen(notif.n)
                        color: Theme.textDim
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        clip: true
                        Layout.maximumWidth: 120
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: notif.n.body || ""
                    color: Theme.textMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.WordWrap
                    visible: !!notif.n.body
                }
                // The sender's own action buttons (Reply, Open,
                // Snooze...), up to three, same as the toast.
                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    visible: notifActs.count > 0
                    Repeater {
                        id: notifActs
                        model: {
                            var out = [];
                            var acts = notif.n.actions || [];
                            for (var i = 0; i < acts.length && out.length < 3; i++)
                                if (String(acts[i].identifier) !== "default" && String(acts[i].text || "") !== "")
                                    out.push(acts[i]);
                            return out;
                        }
                        delegate: Rectangle {
                            id: actBtn
                            required property var modelData
                            height: root.btnH
                            width: Math.round(actLbl.implicitWidth) + Theme.s5 * 2   // whole pixels
                            radius: height / 2
                            color: Theme.soften(root.unreadInteractive, actTap.pressed ? 0.42 : (actHov.hovered ? 0.28 : 0.16))
                            Rectangle {
                                x: actBtn.height / 2
                                y: 1
                                width: actBtn.width - actBtn.height
                                height: 1
                                color: Theme.soften(Theme.text, actTap.pressed ? 0.04 : 0.16)
                            }
                            border.width: 1
                            border.color: root.unreadInteractive
                            Text {
                                id: actLbl
                                renderType: Theme.textCrisp
                                anchors.centerIn: parent
                                text: String(actBtn.modelData.text)
                                color: Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                            }
                            HoverHandler { id: actHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler {
                                id: actTap
                                onTapped: { notif.ctlStamp = Date.now(); try { actBtn.modelData.invoke(); } catch (e) { } }
                            }
                        }
                    }
                }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.alignment: Qt.AlignTop
                text: ""
                font.family: Theme.fIcon
                color: xTap.pressed ? root.magmaPrimary : (xHov.hovered ? root.magmaInteractive : Theme.textDim)
                font.pixelSize: Theme.tCaption
                HoverHandler { id: xHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: xTap; onTapped: { notif.ctlStamp = Date.now(); notif.n.dismiss(); } }
            }
        }
        // A Quickshell Notification has no `activate()`: the old tap
        // did nothing. What a sender asks for on click is its
        // "default" action; run that, as the toast does.
        TapHandler {
            onTapped: {
                if (Date.now() - notif.ctlStamp < 400)
                    return;   // the tap belonged to a button or the x
                var acts = notif.n.actions || [];
                for (var i = 0; i < acts.length; i++) {
                    if (String(acts[i].identifier) === "default") {
                        try { acts[i].invoke(); } catch (e) { }
                        break;
                    }
                }
            }
        }
        // Right-click: Dismiss / Mute this app / Notification settings.
        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: function (pt) {
                var gp = notif.mapToItem(null, pt.position.x, pt.position.y);
                var app = String(notif.n.appName || "");
                var rows = [
                    { label: qsTr("Dismiss"),
                      action: function () { notif.n.dismiss(); } }
                ];
                if (app.length)
                    rows.push({ label: qsTr("Mute %1").arg(app),
                                action: function () {
                                    Sys.setAppNotifyRule(app, "allow", false);
                                    notif.n.dismiss();
                                } });
                rows.push({ separator: true });
                rows.push({ label: qsTr("Notification settings…"),
                            action: function () { Bus.openSettings("notifications"); } });
                Menu.openAtPointer(rows, root.screen, app || qsTr("Notification"), gp.x, gp.y);
            }
        }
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
    onRevealedChanged: if (root.revealed) brightGet.running = true

    // 2026-08-19 · owner: glacier/ice chrome only, drop rose.
    readonly property color iceInteractive: Theme.stateLayer[0]
    readonly property color icePrimary:     Theme.stateLayer[5]
    readonly property color iceHairline:    Theme.lookSeam
    // Owner 2026-08-19 palette map: magma = record / destructive;
    // violet = notifications / unread. Ice stays on rest / hover / Settings.
    readonly property color magmaInteractive: Theme.paintLayers.magma[0]
    // TRK-2935 · the RESTING danger rung, the pair to magmaInteractive above.
    // `SetButton` names these `markDanger` / `markDangerCap` and orders them
    // rest -> hover; the flyout's destructive text links now use the same two
    // so a magma control reads the same wherever it sits.
    //
    // ONLY magma[5] AND magma[0] MAY BE A MARK. magma[1]-[4] are GROUND
    // stops: measured against this panel's real composite bed (rgb 57,40,78,
    // sampled from the render, brighter than a card body because the panel
    // is translucent over the wallpaper) magma[4] `#a33214` is 1.90:1 and
    // magma[1] `#7a1e0c` is 1.27:1, against a 3:1 mark floor. magma[5] is
    // 5.06:1 and magma[0] is 6.69:1. Putting a ground rung on a mark is the
    // `#891955` failure AGENTS.md records.
    readonly property color magmaPrimary:     Theme.paintLayers.magma[5]
    // ── TRK-2406 · UNREAD LEAVES VIOLET ──────────────────────────────
    // SUPERSEDED, and by a later ruling from the same person. The 08-19 map
    // put notifications on violet; the 2026-08-22 redesign rules are "ONE
    // ladder — glacier does all of it" and "NO PURPLE, per the owner ruling
    // to ship the 87da09fe bake palette", and the mockup draws the unread
    // bar in `--gl-0` with amber and crimson reserved for warn and critical.
    //
    // The two names stay, pointed at glacier, rather than being deleted at
    // seven call sites: the SEMANTIC ("this is the unread rung") is still
    // real and still wanted, it is only the hue that the newer ruling
    // changed. Critical is untouched — it was magma on 08-19 and it is
    // crimson in the mockup, which is the same thing said twice.
    readonly property color unreadInteractive: Theme.stateLayer[0]
    readonly property color unreadPrimary:     Theme.stateLayer[5]

    // Sections, in rail order. `key` is what a bar glyph asks for through
    // Bus.openFlyoutAt — see the alias map beside the Connections below.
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
        // Same icon twice collapses. One control, both directions.
        root.active = (root.active === i) ? -1 : i;
        // WIP-640(d): re-ask whether ~/.face exists as the panel opens, so
        // the header avatar keeps the "changed in Settings, shown next open"
        // behaviour its `cache: false` was written for.
        if (root.active >= 0)
            Sys.refreshFace();
        // Reflect into the Bus so every glyph bound to flyoutOpen still
        // lights, and so Bus.openFlyoutAt's same-section-closes logic keeps
        // working. Writing the value the Bus already holds does not re-emit
        // changed, so this cannot loop through the Connections below.
        Bus.flyoutSection = root.expanded ? root.activeKey : "";
        Bus.flyoutOpen = root.expanded;
    }
    function openKey(k) {
        const raw = String(k || "");
        // Those subjects already have a real window. Opening them here
        // was a second copy of Media / Calendar.
        if (raw === "media") {
            root.collapse();
            Bus.openMedia();
            return;
        }
        if (raw === "calendar" || raw === "day") {
            root.collapse();
            Bus.openCalendar();
            return;
        }
        const key = root.sectionAliases[k] || "quick";
        for (let i = 0; i < root.sections.length; i++) {
            if (root.sections[i].key === key) {
                root.active = i;
                Bus.flyoutSection = key;
                Bus.flyoutOpen = true;
                root.revealed = true;
                return;
            }
        }
    }
    function collapse() {
        root.active = -1;
        Bus.flyoutSection = "";
        Bus.flyoutOpen = false;
    }

    // Glass Settings via Bus.openSettings (emit-only, TRK-3090). Never exec
    // PATH `nyxus-settings` — on this host that is NYXUS Panel (stars + orbs).
    function openQmlSettings(key) {
        root.collapse();
        Bus.openSettings(key || "");
    }

    // The panel answers the same Bus traffic the Flyout answered, so nothing
    // that opens quick settings had to learn a new name. Guarded on the
    // CURRENT state so the write-backs in show()/collapse() are no-ops when
    // they arrive back here.
    Connections {
        target: Bus
        function onFlyoutOpenChanged() {
            if (Bus.flyoutOpen && !root.expanded)
                root.openKey(Bus.flyoutSection || "quick");
            else if (!Bus.flyoutOpen && root.expanded)
                root.active = -1;
        }
        // Re-aiming an already-open panel: Wi-Fi then Bluetooth without a
        // close in between. onFlyoutOpenChanged does not fire for that.
        function onFlyoutRetarget(section) {
            // A second tap on the glyph whose section is already showing
            // closes it (the Bus compares raw names, "wifi" vs "network").
            if (Bus.flyoutOpen && root.expanded
                    && (root.sectionAliases[section] || "") === root.activeKey) {
                root.collapse();
                return;
            }
            if (Bus.flyoutOpen)
                root.openKey(section);
        }
    }

    // Nothing polls /proc unless somebody is looking at the numbers. Same
    // Binding the Launcher carries for its own vitals readouts.
    Binding {
        target: Sys
        property: "vitalsActive"
        value: true
        // TRK-2202: Quick now carries a THIS MACHINE meter block, so the
        // probe has to be live for Quick as well or those two meters would
        // sit at zero — a dead readout is worse than no readout.
        when: root.expanded && root.activeKey === "system"
    }

    Connections {
        target: root
        function onActiveKeyChanged() {
            if (root.activeKey === "network")
                Sys.wifiScan();
            if (root.activeKey === "quick")
                vpnProbe.running = true;
            if (root.activeKey === "bluetooth")
                Sys.btSetScanning(true);
            else
                Sys.btSetScanning(false);
        }
    }
    Connections {
        target: Sys
        function onWifiOnChanged() {
            if (root.activeKey === "network" && Sys.wifiOn)
                Sys.wifiScan();
        }
        function onBtOnChanged() {
            if (root.activeKey === "bluetooth")
                Sys.btSetScanning(Sys.btOn);
        }
    }

    // The join request, the busy flag and the error text live in Sys (one
    // copy for this panel and Settings). Only the password box text is local.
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

    // Click on anything that is not this surface collapses the panel — the
    // same grab the Flyout used. The rail is part of this window, so rail
    // clicks are inside the grab and unaffected.
    // (QA 2026-11-20: Hyprland's focus grab swallows the click that clears
    // it, so a tap on a different bar glyph while this is open closes the
    // panel; the next tap opens that glyph's section.)
    HyprlandFocusGrab {
        windows: [root]
        active: root.expanded
        onCleared: root.collapse()
    }

    // ── the surface ──────────────────────────────────────────────────
    // Right edge only. Width is a constant 400, so dropping top+bottom does
    // not re-negotiate width. An unanchored vertical axis is centred by the
    // compositor (same rule Clock.qml uses on the horizontal). Height is
    // `winH` — the card, floored at the packed rail — not the 996 zone.
    anchors { right: true }
    implicitWidth: root.railW + root.panelW + root.gap
    implicitHeight: root.winH
    // The rail reserves its own strip so a maximised window stops beside it
    // rather than under it. The PANEL does not — it is transient, and pushing
    // every window sideways each time it opens would be unusable.
    // Nothing is reserved while it is hidden — a maximised window gets the
    // whole screen, which is the point of hiding it. It reclaims its strip only
    // while it is actually out.
    exclusiveZone: root.revealed ? root.railW : 0
    // Live 08-20 15:38: window was y=0 h=912, bar at y=996. `margins.bottom:
    // chromeH` (84) stacked on the bar's exclusive zone (also 84), so the
    // pane sat 12 px from the top and 96 px from the bar. exclusiveZone 0
    // still *considers* other zones (wlr: only -1 ignores them), and
    // ExclusionMode.Ignore lost to the 0/46 binding. Take chromeH from the
    // bar once; panel/rail Theme.s5 is the equal 12 px air, same as Start.
    margins.bottom: 0
    color: "transparent"
    visible: !Prefs.arcadeMode
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "nyxus-side"
    WlrLayershell.keyboardFocus: root.expanded ? WlrKeyboardFocus.OnDemand
                                               : WlrKeyboardFocus.None

    // Right-anchored, vertically centred. SkyBehind uses this so the
    // Headliner lattice matches the chips on the same screen.
    readonly property int winScreenX: (screen ? screen.width : 1920) - implicitWidth
    readonly property int winScreenY: {
        var sh = screen ? screen.height : 1080
        return Math.round((sh - implicitHeight) / 2)
    }

    // Only the rail takes input while collapsed. Without this the invisible
    // 340px of panel would eat every click down the right side of the screen —
    // the same class of bug Frame.qml's empty mask exists to avoid.
    // Expanded: union of the card and the rail, never the slack above/below
    // a short card in the 344-wide column (that slack was the 400×996 hit
    // plate). Hidden: the `edgeW` strip on this short window, not the zone.
    mask: Region {
        Region { item: root.expanded ? panel : null }
        Region { item: root.revealed ? rail : null }
        Region {
            x: root.width - root.edgeW
            y: 0
            width: root.revealed ? 0 : root.edgeW
            height: root.height
        }
    }

    // ── the edge trigger ─────────────────────────────────────────────
    // Sits inside the masked strip while hidden. A HoverHandler rather than a
    // MouseArea so it never swallows a click that was meant for the window
    // underneath.
    Item {
        anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
        width: root.edgeW
        HoverHandler {
            id: edgeHover
            enabled: !root.revealed
            onHoveredChanged: if (hovered) revealTimer.restart(); else revealTimer.stop()
        }
    }
    Timer {
        id: revealTimer
        interval: root.revealDelay
        onTriggered: root.revealed = true
    }

    // While it is out, keep it out as long as the pointer is anywhere on the
    // rail or the panel; retract on a grace period once it leaves.
    HoverHandler {
        id: surfaceHover
        enabled: root.revealed
        onHoveredChanged: {
            if (hovered) retractTimer.stop();
            else if (!root.expanded) retractTimer.restart();
        }
    }
    Timer {
        id: retractTimer
        interval: root.retractDelay
        // An expanded panel is a deliberate act and outlives the pointer; it
        // closes by click-away or by the same control that opened it.
        onTriggered: if (!root.expanded) root.revealed = false
    }
    // (The retract-on-collapse hook lives in the existing onActiveChanged
    // handler further down — QML allows only one handler per signal, and a
    // second declaration takes the whole config down with "Property value set
    // multiple times".)

    // Click anywhere outside to collapse.
    MouseArea {
        anchors.fill: parent
        enabled: root.expanded
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPressed: root.collapse()
    }
    Item {
        anchors.fill: parent
        focus: root.expanded
        Keys.onEscapePressed: root.collapse()
    }

    // ══════════════════════════════════════════════════════════════════
    //  THE PANEL
    // ══════════════════════════════════════════════════════════════════
    Item {
        id: panel
        // Centred, not top-anchored: the rail's own icons were centred on the
        // owner's 2026-08-15 ruling ("centre all of these so the gap's evenly
        // through the top and bottom"), and a panel that grows out of the
        // rail's middle is the same ruling applied to the thing the rail
        // opens. A short section is now a card beside the switcher instead of
        // a column of air.
        anchors.verticalCenter: parent.verticalCenter
        width: root.panelW
        height: root.panelH
        // Snaps while hidden (so opening never plays a resize), animates while
        // out (so switching sections reads as one surface changing shape).
        Behavior on height {
            enabled: panel.visible
            NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic }
        }
        // Slides out from behind the rail rather than fading in place: the
        // panel should read as coming OUT OF the rail, which is what makes the
        // rail read as its handle.
        x: root.expanded ? 0 : root.panelW * 0.35
        opacity: root.expanded ? 1 : 0
        visible: opacity > 0.004
        Behavior on x { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }

        // TRK-3082: overlay plates sit on WINDOWS. Widget chips sit on
        // the sky, so panelMid+swell reads solid there and see-through
        // here. Opaque elevated `#071318` was the first cut and made a
        // dark teal box. SkyBehind is the chip's actual backdrop, cropped
        // into this pane; the glass above it stays WidgetChip's recipe.
        SkyBehind {
            visible: false   // the component stays; this surface just stops using it
            anchors.fill: parent
            live: false   // Direction A token floor: no sky crop here
            paneScreenX: root.winScreenX + panel.x
            paneScreenY: root.winScreenY + panel.y
            screenW: root.screen ? root.screen.width : 1920
            screenH: root.screen ? root.screen.height : 1080
            radius: Theme.r3
        }

        // Direction A floor mode "token": the one shared floor, not the sky crop.
        SurfaceFloor { cornerRadius: Theme.r3 }

        Pane {
            anchors.fill: parent
            elevation: 2
            fill: Theme.panelMid
            radiusTL: Theme.r3
            radiusTR: Theme.r3
            radiusBR: Theme.r3
            radiusBL: Theme.r3
        }
        // ── the living paint (Launcher.qml § the living paint is the twin) ──
        // The Flyout had NO paint at all — which is why it opened as an empty
        // transparent rectangle you could read the desktop through, while the
        // bar six inches below it was alive. The owner's 2026-08-09 ruling for
        // the Start Menu ("anywhere you move your mouse the swirls activate")
        // is a ruling about the build's surfaces, not about one file, so the
        // Flyout gets the same treatment and the same levels.
        //
        // Under the GlassEdge and the ReactiveEdge on purpose: the paint is
        // this surface's BODY, and the edges are what say it is a pane. Paint
        // over the rim would drown both.
        //
        // ── the Swell body, MOVED UNDER THE PAINT (WIP-265) ──────────
        // WIP-259 gave `GlassEdge` an opt-in `body` and set it to 1 here to
        // stop windows reading through the pane. The density was right and
        // it stays exactly as it was — but `GlassEdge` draws ABOVE this
        // Loader, so the darkening landed on top of the living paint and
        // dimmed the thing it was never aimed at. The owner's report was
        // "the side flyout the swirls are very faint … put it back to
        // exactly how they were".
        //
        // The three lines directly above this block already state the rule
        // that resolves it: the paint is this surface's BODY and the edges
        // are what say it is a pane. A legibility darkener is not an edge —
        // it is ground — so it belongs UNDER the paint, blocking the window
        // while the paint plays over it. Same tokens, same three stops,
        // same composited density as WIP-259 measured; only the depth
        // changed, and `GlassEdge.body` drops to 0 so the density is not
        // applied twice.
        CutRect {
            anchors.fill: parent
            radius: Theme.r3
            gradTop:  Theme.swellGroundTop
            gradMid:  Theme.swellGroundMid
            gradFoot: Theme.swellGroundFoot
        }

        // ⚠ Loaded ON DEMAND — a ShaderEffectSource in a never-exposed window
        // segfaults the scene graph.
        // ── OWNER RULING 2026-08-24 · the panel's paint is OFF ───────────
        // He asked whether the swirls belong in the side panel and the flyout
        // or only in the bottom bar and the toggles/buttons, and approved the
        // second. The reasons were already written down in this tree:
        //   · `theme/accent.json` `_swirl` RULE 5 — "colour never goes behind
        //     text". SetIceFace.qml, SetButton.qml and SetChoice.qml each cite
        //     that rule as the reason their own swirl is masked away from the
        //     label. This one sat behind a whole panel of text and was the one
        //     place the rule was not honoured.
        //   · `SwirlChip.qml` — "the bar is THE one lit thing there (Bar.qml,
        //     WIP-265) and a wall of chips independently breathing would take
        //     that status away from it." Written about chips; it applies harder
        //     to a full page.
        //   · In a toggle the paint says THIS IS ON. On a panel it says nothing,
        //     which is the decorative-colour case his 08-23 ruling killed.
        //   · Cost: this is a full fluid solver per open panel.
        // MEASURED, this session (docs/proof/falloff-0824/): the flyout body is
        // 88-96% opaque to the wallpaper — `panelTop/Mid/Deep` 0.27/0.34/0.48
        // under `swellGround*` 0.84/0.89/0.93 gives a backdrop transmittance of
        // 11.7% / 7.3% / 3.6% top to foot. So the saturated plum he read as
        // "seeing the true design, the colours" behind the panel was never the
        // picture behind it: it was THIS, the drift slice at offset 0.45, drawn
        // ABOVE the ground with only the Glaze (alpha 0.05/0.012/0.13) over it.
        // The darkening falloff was never the thing that was missing.
        //
        // `active: false` rather than a deletion, which is the house form for
        // exactly this ruling — Launcher.qml's `cardSwirl` has carried the
        // owner's 08-20 "Start swirl stays off" the same way, and the baked ISO
        // ships that line. The numbers below stay as the measurement record for
        // the narrow-panel correction and the drift slice, and one line turns it
        // back on. `Prefs.swirlEnabled` is deliberately NOT repurposed: it still
        // gates the bar and the chips and SetPageAppearance.qml still writes it.
        Loader {
            id: sideSwirl
            anchors.fill: parent
            active: false   // owner 2026-08-24 — see the ruling above
            sourceComponent: Swirl {
                intensity: Prefs.swirlIntensity
                cornerRadius: Theme.r3
                // interactive TRUE, and this is what fixes the paint
                // vanishing on its own. Swirl's `_stimulus` is
                // `interactive && hover.hovered`, so with it false the field
                // was awake ONLY for lingerMs (12 s) after the last feedAt().
                // Open the menu, rest your hand, and twelve seconds later the
                // paint had decayed to nothing -- which is exactly what the
                // owner kept reporting: "working now", then "swirls are gone
                // again in the start menu". It was never the drift the second
                // time; it was the linger running out.
                // The Swirl fills the card exactly here (unlike the bar, whose
                // paint band is smaller than its chrome zone -- the reason
                // Bar.qml passes false), so its own HoverHandler covers the
                // right area. HoverHandler is passive and does not block, so
                // every tile, row and field keeps its own hover. The Wake
                // below still feeds position; both write the same _pxCur, so
                // there is no double dye -- one stroke per frame either way.
                interactive: true
                playIntroOnLoad: true
                // Launcher.qml § the levels carries the full reasoning and the
                // measurements. Same numbers, because this is the same
                // material at the same scale — a page, not the bar's clipped
                // strip — and a second set of tuning knobs is how the surfaces
                // drifted apart in the first place.
                introStrength: 0.22
                opacity: 0.85
                exposure: 0.85
                // See Launcher.qml: a parked pointer injects nothing, so the
                // ambient stirrers have to hold the field up between gestures.
                decayRate: 0.38
                ambientAmp: 0.95
                curlAmp: 0.64
                force: 4400
                simShort: 128
                bloom: 0.80
                // ── the narrow-panel correction ──────────────────────
                // The Start Menu's levels applied here verbatim still came out
                // a pink slab (measured: mean luminance 114.5 against the Start
                // Menu's 34.6 on the same numbers). The levels were not the
                // fault — the GEOMETRY is.
                //
                // `impulseRadius` is in NORMALISED units, so the same 0.245
                // that is a modest dab across a 1040 px page is half the width
                // of a 430 px column. Every splat, every ambient stirrer and
                // the intro dollop were each covering most of the panel, so the
                // dye had nowhere to be thin and the field went uniform — the
                // same "no dark to be bright against" failure the Start Menu
                // hit from the other direction.
                //
                // Scaled to the panel rather than guessed: 0.245 × (430/1040)
                // ≈ 0.10, rounded to 0.11 so a stroke still reads as a ribbon
                // and not a thread. Injection drops with it, because a smaller
                // splat repeated along a stroke still accumulates.
                // Owner, 2026-08-09: "flyout needs the swirls smaller though."
                // 0.11 was scaled off the panel's WIDTH, which was the wrong
                // axis — swirl_splat.frag's gauss() aspect-corrects x only, so
                // a splat is measured in units of HEIGHT. Sigma is roughly
                // impulseRadius/√2 × height, so 0.11 on this 890 px column was
                // ~69 px against the Start Menu's ~40 px: bigger than the
                // surface he was comparing it to, not smaller.
                // 0.065 × 890 / √2 ≈ 41 px — the Start Menu's strand, matched
                // on the axis that actually governs it.
                impulseRadius: 0.065
                injectGain: 0.20
                // HORIZON §2.2: hue is a function of horizontal position. The
                // Flyout lives at the RIGHT edge of the screen, where the sweep
                // is plum — the opposite end from the Start Menu on the left.
                // That is the coordinate system doing its job: you can tell
                // where a surface came from by the colour of its light.
                // First cut used sweepLo 0.62 with no upper bound and the panel
                // came out a milky pink slab at levels that were CORRECT on the
                // Start Menu. Not a brightness fault — a slice fault.
                // swirl_splat.frag's ramp ends "...plum -> rose -> pale rose";
                // starting at 0.62 and running to 1.0 spends the whole panel in
                // the top two stops, which are the palest in the palette, so
                // every filament was drawn in near-white and there was nothing
                // dark left for it to be a filament against.
                // 0.52 → 0.88 keeps the plum identity this end of the screen
                // owns and stops before the pale end.
                // ── the Drift (Theme.qml § THE DRIFT) ────────────────
                // Was the fixed 0.52 → 0.88 plum slice reasoned about just
                // above. The owner has since asked for the colour to keep
                // moving through the theme, so the slice is the shell-wide
                // drift read at THIS surface's offset. 0.45 is nearly half the
                // ramp away from the Start Menu's 0.0, which is what keeps the
                // two panels different colours from each other at every
                // instant while both are always changing — the half of
                // HORIZON §2.2 that survives the ruling.
                sweepLo: Theme.lookMagma ? 0.0 : Theme.driftLo(0.45)
                sweepHi: Theme.lookMagma ? 1.0 : Theme.driftHi(0.45)
                sweepGamma: 1.0
                audioBass: Beat.bass
                audioMid: Beat.mid
                audioHigh: Beat.high
                audioPulse: Beat.pulse
                musicActive: Beat.hot
            }
        }

        GlassEdge {
            anchors.fill: parent
            radiusTL: Theme.r3; radiusTR: Theme.r3
            radiusBR: Theme.r3; radiusBL: Theme.r3
            body: 0                     // WIP-265 — the Swell body moved UNDER the paint; see the Rectangle above the swirl Loader
            wash: 0
            // WidgetChip loud rung (TRK-3081). Default edging 1.0 is the
            // full bar lip; chips sit at 0.85 so the plate stays laid back.
            edging: 0.85
        }

        // The living border (owner ruling 2026-08-09) — see ReactiveEdge.qml.
        ReactiveEdge {
            livingEdgeEnabled: false   // owner 2026-09-07: not the side bar
            radiusTL: Theme.r3; radiusTR: Theme.r3
            radiusBR: Theme.r3; radiusBL: Theme.r3
        }

        // The mirror rim. 08-14 "system wide" still holds — the WEIGHT is
        // WidgetChip's swell rung (TRK-3081), not the old page-scale 20/1.0
        // that made this plate shinier than the chips beside it.
        MirrorEdge {
            radiusTL: Theme.r3; radiusTR: Theme.r3
            radiusBR: Theme.r3; radiusBL: Theme.r3
            depth: 10
            strength: 0.58
        }

        // ── 4 · THE SEAM (TRK-3372) ──────────────────────────────────────
        // 1 px glacier[4]. The panel's five section cards went onto
        // `SetSlab` in TRK-3370 and each grew a seam; the panel they sit ON
        // did not, so the cards were edged and their host was not. Same
        // rung, SetSlab's resting alpha.
        CutRect {
            anchors.fill: parent
            radius: Theme.r3
            color: "transparent"
            borderWidth: Theme.lookOutlineW
            borderColor: Theme.soften(Theme.lookSeam, 0.45)
        }

        // Owner 2026-08-19: edge motion when the flyout OPENS — same
        // GlassMaterial as Start (`focused:` is the on-switch). On the
        // PANEL only, never the 46 px rail (a full rim there IS the face).
        // Recipe: shell/GlassMaterial.qml § USE. Bar is BQ; do not copy here.
        GlassMaterial {
            anchors.fill: parent
            focused: root.expanded
            driftOffset: 0.45
            paneScreenX: (root.screen ? root.screen.width : 1920)
                         - root.implicitWidth + panel.x
            paneScreenY: panel.y
            screenW: root.screen ? root.screen.width : 1920
            screenH: root.screen ? root.screen.height : 1080
            radiusTL: Theme.r3
            radiusTR: Theme.r3
            radiusBR: Theme.r3
            radiusBL: Theme.r3
        }

        // ── the Wake · the paint answers your hand anywhere on the panel ──
        // Bar.qml § the Wake, and the Start Menu's twin. Only feeds on REAL
        // movement: `pointChanged` also fires for velocity decay and frame
        // callbacks, and feeding a stationary pointer 60 times a second holds
        // the solver awake forever for nothing.
        property real _wakeX: -1
        property real _wakeY: -1
        // Typed for the same reason the Start Menu's is — see Launcher.qml
        // § the Wake. `Loader.item` is QObject, and an untyped feedAt() call
        // raises the exact warning class that cost the 2026.08.07 ISO.
        // A `var` for the reason Launcher.qml § the Wake now records: the
        // typed cast resolved to null at runtime and silently killed the Wake.
        property var paint: sideSwirl.item
        HoverHandler {
            onHoveredChanged: if (!hovered) { panel._wakeX = -1; panel._wakeY = -1; }
            onPointChanged: {
                if (!hovered || !Prefs.swirlEnabled || !panel.paint)
                    return;
                var px = point.position.x;
                var py = point.position.y;
                if (Math.abs(px - panel._wakeX) < 1.0 && Math.abs(py - panel._wakeY) < 1.0)
                    return;
                panel._wakeX = px;
                panel._wakeY = py;
                panel.paint.feedAt(px / Math.max(panel.width, 1),
                                   py / Math.max(panel.height, 1));
            }
        }

        // Swallow clicks so the collapse handler behind does not fire.
        MouseArea { anchors.fill: parent; onPressed: mouse => mouse.accepted = true }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.s6
            spacing: Theme.s5

            // ── header ───────────────────────────────────────────────
            RowLayout {
                id: sideHeaderRow
                Layout.fillWidth: true
                spacing: Theme.s4

                // The identity circle is a BUTTON, the same contract as the
                // Start menu's account tile (owner, 2026-08-14: clicking your
                // face anywhere takes you to the part of Settings where you
                // choose your name and photo): shows ~/.face when one is set,
                // rings on hover, and opens Settings ▸ Account through
                // Face opens QML Settings ▸ Account — same bind as Start.
                Item {
                    // TRK-2901: `width`/`height` on an item a layout manages is
                    // the undefined-behaviour case `scripts/audit.sh` greps the
                    // lint output for by name, and it costs a real number here:
                    // an item that sizes ITSELF contributes 0 to the RowLayout's
                    // implicitHeight, which is now the term `panelChrome` reads.
                    Layout.preferredWidth: 34
                    Layout.preferredHeight: root.rowH

                    CrystalGem {
                        anchors.fill: parent
                        visible: sideFace.status !== Image.Ready
                        hot: sideAvatarHover.hovered
                        on: false
                    }
                    Rectangle {
                        anchors.fill: parent
                        visible: sideFace.status === Image.Ready
                        radius: width / 2
                        color: "transparent"
                        border.width: sideAvatarHover.hovered ? 2 : 1
                        border.color: sideAvatarHover.hovered
                                      ? root.iceInteractive
                                      : root.iceHairline
                    }
                    // The account photo, cropped and masked to the circle —
                    // the Launcher's construction, at this header's size.
                    // cache:false so a picture changed in Settings shows on
                    // the next open, not a stale one.
                    Image {
                        id: sideFace
                        anchors.fill: parent
                        // WIP-640(d): asked only when the file is really
                        // there. Pointing an Image at a missing path is what
                        // logged an avatar warning on every shell start;
                        // Sys probes once and `Bus.flyoutOpen` re-probes, so
                        // a photo set in Settings still shows next open.
                        source: Sys.hasFace ? ("file://" + Sys.facePath) : ""
                        sourceSize.width: 68; sourceSize.height: 68
                        fillMode: Image.PreserveAspectCrop
                        cache: false
                        visible: false      // drawn masked below
                    }
                    MultiEffect {
                        anchors.fill: sideFace
                        source: sideFace
                        visible: sideFace.status === Image.Ready
                        maskEnabled: true
                        maskSource: sideFaceMask
                    }
                    Item {
                        id: sideFaceMask
                        anchors.fill: parent
                        layer.enabled: true
                        visible: false
                        Rectangle { anchors.fill: parent; radius: width / 2; color: "black" }
                    }
                    HoverHandler { id: sideAvatarHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        onTapped: root.openQmlSettings("account")
                    }
                }
                Item {
                    Layout.fillWidth: true
                    implicitHeight: nameCol.implicitHeight
                    // TRK-2411 (same class as the Lintel's): the Item's height
                    // is bound to this column's, so this column may not be
                    // filled BY the Item — that is the child sizing the parent
                    // that sizes the child. Left / right / top only, and the
                    // intrinsic height stays intrinsic. Found by gate `13x3`
                    // reading the flyout for the shape it had just rejected in
                    // Lintel.qml, which is the point of computing a rule rather
                    // than checking one file.
                    ColumnLayout {
                        id: nameCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        spacing: 0
                        Text {
                            renderType: Theme.textCrisp
                            text: userProc.name.length > 0 ? userProc.name : "…"
                            color: Theme.text
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tHead
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        Text {
                            renderType: Theme.textCrisp
                            text: userProc.host
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        onTapped: root.openQmlSettings("account")
                    }
                }
                // r2 · battery at a glance (only on a machine that has one). Tap = Power.
                Item {
                    visible: Sys.hasBattery
                    Layout.preferredWidth: Math.ceil(battRow.implicitWidth)
                    Layout.preferredHeight: 28
                    RowLayout {
                        id: battRow
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.s3
                        Text {
                            renderType: Theme.textCrisp
                            text: Sys.batteryChargingNow ? "" : root.battGlyph(Sys.batteryPercent)
                            font.family: Theme.fIcon
                            font.pixelSize: Theme.tLabel
                            color: (Sys.batteryPercent <= 15 && !Sys.batteryCharging) ? root.magmaPrimary
                                 : (battHov.hovered ? root.iceInteractive : Theme.textMuted)
                        }
                        Text {
                            renderType: Theme.textCrisp
                            text: Sys.batteryPercent + "%"
                            color: battHov.hovered ? Theme.text : Theme.textMuted
                            font.family: Theme.fNum
                            font.pixelSize: Theme.tCaption
                        }
                    }
                    HoverHandler { id: battHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: root.openKey("battery") }
                }
                // Opens the real PowerMenu rather than reimplementing it —
                // that surface is the one ceremony in this system and there
                // must not be a second, quieter way to shut the machine down.
                Item {
                    // TRK-2901, the same correction as the avatar above.
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 28
                    Text {
                        renderType: Theme.textCrisp
                        anchors.centerIn: parent
                        text: ""
                        color: powHov.hovered ? root.magmaInteractive : Theme.textMuted
                        font.family: Theme.fIcon
                        font.pixelSize: Theme.tHead
                        scale: powHov.hovered ? 1.14 : 1.0
                        Behavior on color {
                            ColorAnimation {
                                duration: Theme.durQuick
                                easing.type: Easing.OutQuint
                            }
                        }
                        Behavior on scale {
                            NumberAnimation {
                                duration: Theme.durQuick
                                easing.type: Easing.OutQuint
                            }
                        }
                    }
                    HoverHandler { id: powHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: { root.collapse(); Bus.togglePower(); } }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: root.iceHairline
            }

            Text {
                renderType: Theme.textCrisp
                id: sideSectionTitle
                text: root.active >= 0 ? root.sections[root.active].title : ""
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                font.letterSpacing: Theme.trackMicro
                font.capitalization: Font.AllUppercase
            }

            // ── body ─────────────────────────────────────────────────
            Loader {
                id: sideBody
                Layout.fillWidth: true
                Layout.fillHeight: true
                active: root.expanded
                sourceComponent: {
                    switch (root.activeKey) {
                    case "quick":         return secQuick;
                    case "sound":         return secSound;
                    case "network":       return secNetwork;
                    case "bluetooth":     return secBt;
                    case "notifications": return secNotifs;
                    case "clipboard":     return secClip;
                    case "capture":       return secCapture;
                    case "system":        return secSystem;
                    default:              return null;
                    }
                }
            }

            // ── footer ───────────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: root.iceHairline
            }
            Item {
                Layout.fillWidth: true
                // TRK-1801: `height` is not a layout hint. In a ColumnLayout this
                // row collapsed to 0 and its label rendered straddling the
                // hairline above it. Layout.preferredHeight is what the layout
                // actually reads.
                Layout.preferredHeight: 32
                Text {
                    renderType: Theme.textCrisp
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("   Settings")
                    color: setHov.hovered ? Theme.text : Theme.textMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    scale: setHov.hovered ? 1.03 : 1.0
                    transformOrigin: Item.Left
                    Behavior on color {
                        ColorAnimation {
                            duration: Theme.durQuick
                            easing.type: Easing.OutQuint
                        }
                    }
                    Behavior on scale {
                        NumberAnimation {
                            duration: Theme.durQuick
                            easing.type: Easing.OutQuint
                        }
                    }
                }
                HoverHandler { id: setHov; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    onTapped: {
                        root.openQmlSettings("");
                    }
                }
            }
        }
    }

    // ══════════════════════════════════════════════════════════════════
    //  THE RAIL — 46px, the handle the panel comes out of
    // ══════════════════════════════════════════════════════════════════
    // ── IT HAS TO HIDE VISUALLY, NOT JUST STOP TAKING CLICKS ─────────────
    // `revealed` was wired into the input region, the exclusive zone and both
    // timers — and into nothing that PAINTS. `mask: Region` sets the input
    // region only; it does not clip what the surface draws. So the rail
    // rendered permanently while being clickable through a 4 px strip: you
    // could see ten icons and hit none of them, which is worse than either
    // state on its own and is exactly what the owner kept photographing after
    // asking for it to hide.
    //
    // Fixed by mirroring the panel's own pattern twelve lines up — slide plus
    // fade, driven off `revealed` the way the panel's is driven off
    // `expanded`. It travels its full width so it reads as leaving the screen
    // rather than dimming in place, and `visible` is gated on opacity so a
    // fully faded rail costs no compositing.
    Item {
        id: rail
        anchors { top: parent.top; bottom: parent.bottom }
        anchors.topMargin: Theme.s5
        anchors.bottomMargin: Theme.s5
        width: root.railW
        // Not anchored right: it has to be able to sit OFF the right edge.
        x: parent.width - root.railW + (root.revealed ? 0 : root.railW)
        opacity: root.revealed ? 1 : 0
        visible: opacity > 0.004
        Behavior on x { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }

        // ── TRK-2404 · THE ONE THING THAT WELDS ──────────────────────────
        // The mockup's single geometric law: every surface floats clear and is
        // rounded on every FREE corner, and the one exception is this rail,
        // which meets the screen's own edge and squares off against it
        // (`.srail{border-radius:var(--r2) 0 0 var(--r2)}` — 14 on the left,
        // 0 on the right). It was r3 on all four, so it read as a floating
        // capsule parked NEAR the edge rather than as part of it, and the two
        // right-hand corners left a wedge of desktop showing through.
        //
        // A QML Rectangle carries ONE radius, so the right two corners are
        // squared by a filler strip `Theme.r2` wide carrying the identical
        // vertical gradient. Identical stops on the same axis means the seam
        // is invisible — this is not a patch over the gradient, it is the
        // same gradient continued.
        // TRK-3082: the PANEL crops the live sky. This 46 px handle is
        // too narrow for fibres to read, and it is mapped whenever the
        // rail is out — a second full-screen HeadlinerSky here would
        // run all session. True-black floor is the Headliner void.
        CutRect {
            anchors.fill: parent
            radius: Theme.r2
            color: "black"
        }
        Rectangle {
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
            width: Theme.r2
            color: "black"
        }
        CutRect {
            anchors.fill: parent
            radius: Theme.r2
            color: Theme.panelMid
            borderWidth: 0
        }
        Rectangle {
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
            width: Theme.r2
            color: Theme.panelMid
        }
        // The ground under the paint — the panel's own WIP-265 construction
        // at the rail's size, so the paint plays over density instead of
        // being dimmed by an edge drawn above it.
        CutRect {
            anchors.fill: parent
            radius: Theme.r2
            gradTop:  Theme.swellGroundTop
            gradMid:  Theme.swellGroundMid
            gradFoot: Theme.swellGroundFoot
        }
        Rectangle {
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
            width: Theme.r2
            gradient: Gradient {
                GradientStop { position: 0.00; color: Theme.swellGroundTop }
                GradientStop { position: 0.50; color: Theme.swellGroundMid }
                GradientStop { position: 1.00; color: Theme.swellGroundFoot }
            }
        }
        // ── the living paint, ON THE RAIL (owner, 2026-08-15: "I also want
        // to add the swirls to the sidebar flyout — the bar before you click
        // on something to open it"). The panel's block above is the source;
        // only the geometry numbers differ, because a 46 px column is the
        // narrowest surface in the build and a splat is measured in units of
        // HEIGHT (see the panel's narrow-panel correction): the panel's 0.065
        // is a 41 px strand, wider than this whole rail, so the rail takes
        // 0.030 ≈ 19 px — a thread that fits the column it lives in.
        //
        // ⚠ Loaded ON DEMAND — a ShaderEffectSource in a never-exposed window
        // segfaults the scene graph (WIP-245); `rail.visible` is already
        // gated on the reveal fade, so a hidden rail costs nothing and the
        // loader tears down while the surface is still mapped.
        // OFF under the same 2026-08-24 ruling as the panel's paint — the full
        // reasoning sits above `sideSwirl`. The rail is the panel's own handle
        // and the two were deliberately given one drift offset (0.45) so they
        // read as one surface at two widths; leaving the 46 px column lit while
        // the page it summons is dark would break exactly that.
        Loader {
            id: railSwirl
            anchors.fill: parent
            active: false   // owner 2026-08-24 — see the ruling above sideSwirl
            sourceComponent: Swirl {
                intensity: Prefs.swirlIntensity
                cornerRadius: Theme.r2
                // interactive TRUE for the panel's reason: this paint fills
                // its surface exactly, so its own HoverHandler covers the
                // right area, and the handler is passive — every rail icon
                // keeps its own hover and tap.
                interactive: true
                playIntroOnLoad: true
                introStrength: 0.22
                opacity: 0.85
                exposure: 0.85
                decayRate: 0.38
                ambientAmp: 0.95
                curlAmp: 0.64
                force: 4400
                simShort: 64
                bloom: 0.80
                impulseRadius: 0.030
                injectGain: 0.20
                // Same drift offset as the panel it summons (0.45): the rail
                // and its panel are one surface at two widths, and HORIZON
                // §2.2 keys hue to HORIZONTAL position — both live on the
                // right edge, so they wear the same slice of the drift.
                sweepLo: Theme.lookMagma ? 0.0 : Theme.driftLo(0.45)
                sweepHi: Theme.lookMagma ? 1.0 : Theme.driftHi(0.45)
                sweepGamma: 1.0
                audioBass: Beat.bass
                audioMid: Beat.mid
                audioHigh: Beat.high
                audioPulse: Beat.pulse
                musicActive: Beat.hot
            }
        }
        // TRK-2404 — the free corners take r2; the two that meet the screen
        // edge take r0. Same law the Lintel obeys against the top edge.
        GlassEdge {
            anchors.fill: parent
            radiusTL: Theme.r2; radiusTR: Theme.r0
            radiusBR: Theme.r0; radiusBL: Theme.r2
            body: 0                     // WIP-265 — the Swell body moved UNDER the paint; see the Rectangle above the swirl Loader
            wash: 0
            edging: 0.85                // TRK-3081 WidgetChip loud rung
        }
        // The living border (owner ruling 2026-08-09) — see ReactiveEdge.qml.
        ReactiveEdge {
            livingEdgeEnabled: false   // owner 2026-09-07: not the side bar
            radiusTL: Theme.r2; radiusTR: Theme.r0
            radiusBR: Theme.r0; radiusBL: Theme.r2
        }

        // Small-card mirror: WidgetChip default zRole 1 (TRK-3081), not
        // SetCard 12/0.62. A 46 px column still cannot wear page-scale depth.
        MirrorEdge {
            radiusTL: Theme.r2; radiusTR: Theme.r0
            radiusBR: Theme.r0; radiusBL: Theme.r2
            depth: 10
            strength: 0.46
        }

        // ── 4 · THE SEAM (TRK-3372) ──────────────────────────────────────
        // 1 px glacier[4], on the rail's own mixed radii — rounded where it
        // is free, flush where it meets the panel — so the seam traces this
        // surface and not a different outline.
        Rectangle {
            anchors.fill: parent
            color: "transparent"
            antialiasing: true
            topLeftRadius: Theme.r2
            topRightRadius: Theme.r0
            bottomRightRadius: Theme.r0
            bottomLeftRadius: Theme.r2
            border.width: 1
            border.color: Theme.soften(Theme.lookSeam, 0.45)
        }

        ColumnLayout {
            anchors.fill: parent
            // The mockup pads the rail 16 top and bottom and spaces its tiles
            // by 4: `.srail{padding:16 0; gap:4}`. It was 8 / 2.
            anchors.topMargin: Theme.s6
            anchors.bottomMargin: Theme.s6
            spacing: Theme.s2

            // Owner, 2026-08-15: the icons were "all pushed to the top and
            // there's a big gap below everything — center all of these so the
            // gap's evenly through the top and bottom." A filler above to
            // match the one below is what centers the group.
            Item { Layout.fillHeight: true }

            Repeater {
                model: root.sections
                delegate: Item {
                    id: railBtn
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    readonly property bool isOn: root.active === railBtn.index

                    // ── TRK-2405 · ON IS A GROUND, FOCUS IS A RING ────────
                    // ON fills glacier[3] at .34 and keeps the 2 px key bar.
                    // Hover is a glacier[0] rim only — not a pale fill.
                    Rectangle {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s2
                        anchors.rightMargin: Theme.s2
                        radius: Theme.r1
                        antialiasing: true
                        color: railBtn.isOn
                               ? Theme.soften(Theme.paintLayers.glacier[3], 0.34)
                               : "transparent"
                        border.width: btnHov.hovered && !railBtn.isOn ? 1 : 0
                        border.color: root.iceInteractive
                        Behavior on color {
                            ColorAnimation {
                                duration: Theme.durQuick
                                easing.type: Easing.OutQuint
                            }
                        }
                        Behavior on border.width {
                            NumberAnimation {
                                duration: Theme.durQuick
                                easing.type: Easing.OutQuint
                            }
                        }
                    }

                    // The active mark is a bar of the sweep on the INNER edge.
                    // Position is carried by light at an edge, which is this
                    // build's whole premise; it now sits ON the ground rather
                    // than being asked to carry the state by itself.
                    Rectangle {
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        width: 2
                        height: railBtn.isOn ? 22 : 0
                        radius: 1
                        color: root.icePrimary
                        Behavior on height {
                            NumberAnimation {
                                duration: Theme.durQuick
                                easing.type: Easing.OutQuint
                            }
                        }
                    }

                    Text {
                        renderType: Theme.textCrisp
                        id: railGlyph
                        anchors.centerIn: parent
                        text: railBtn.modelData.icon
                        color: railTap.pressed || railBtn.isOn ? root.iceInteractive
                               : (btnHov.hovered ? Theme.textMuted : Theme.textDim)
                        font.family: Theme.fIcon
                        font.pixelSize: Theme.tHead
                        // r2: the ON icon is no longer held at 1.10 (a glyph scaled all the
                        // time is drawn soft). Its colour, ground and key bar carry "on".
                        scale: railTap.pressed ? 0.90 : (btnHov.hovered ? 1.10 : 1.0)
                        Behavior on color {
                            ColorAnimation {
                                duration: Theme.durQuick
                                easing.type: Easing.OutQuint
                            }
                        }
                        Behavior on scale {
                            NumberAnimation {
                                duration: Theme.durQuick
                                easing.type: Easing.OutQuint
                            }
                        }
                    }
                    // The icons' mirrored fall (Reflection.qml) — the dock
                    // icons six inches away carry it; a rail is the same
                    // idea stood upright, and now it wears the same light.
                    Reflection {
                        anchors.top: railGlyph.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: railGlyph.width
                        height: railGlyph.height
                        Text {
                            renderType: Theme.textCrisp
                            anchors.fill: parent
                            text: railGlyph.text
                            font: railGlyph.font
                            color: railGlyph.color
                        }
                    }

                    // Unread badge. The cheapest way to make the COLLAPSED
                    // state carry information, which is what both IMG_0705 and
                    // IMG_0708 do and the reason a rail beats a hidden drawer.
                    // On the Notifications icon, now that it has its own
                    // section — it sat on Quick only while phase 1 had no
                    // notifications section to put it on.
                    Rectangle {
                        visible: railBtn.modelData.key === "notifications"
                                 && root.notifCount > 0
                        anchors { right: parent.right; top: parent.top }
                        anchors.rightMargin: Theme.s3
                        anchors.topMargin: Theme.s2
                        width: 6; height: 6; radius: 3
                        color: root.unreadPrimary
                    }

                    // r2 · the icon's name, beside it, while the panel is closed (the bar's
                    // icons have had captions since 2026-11-27; the rail had none).
                    Rectangle {
                        visible: opacity > 0.01
                        opacity: btnHov.hovered && !root.expanded ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }
                        anchors.verticalCenter: parent.verticalCenter
                        x: -width - Theme.s3
                        width: Math.round(railCap.implicitWidth) + Theme.s5 * 2
                        height: 26
                        radius: Theme.r1
                        color: Theme.soften(Theme.void_, 0.90)
                        border.width: 1
                        border.color: Theme.soften(Theme.lookSeam, 0.45)
                        Text {
                            id: railCap
                            renderType: Theme.textCrisp
                            anchors.centerIn: parent
                            text: railBtn.modelData.title
                            color: Theme.text
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                        }
                    }
                    HoverHandler { id: btnHov; cursorShape: Qt.PointingHandCursor }
                    // r2 polish: Tab reaches it, Enter or Space does what a tap does
                    activeFocusOnTab: true
                    Keys.onReturnPressed: railTap.act()
                    Keys.onEnterPressed: railTap.act()
                    Keys.onSpacePressed: railTap.act()
                    Rectangle {
                        anchors.fill: parent
                        z: 9
                        radius: Theme.r1
                        color: "transparent"
                        border.width: 1
                        border.color: Theme.soften(root.iceInteractive, 0.80)
                        visible: parent.activeFocus
                    }
                    TapHandler { id: railTap; function act() { root.show(railBtn.index); }
                        onTapped: railTap.act()}
                }
            }

            Item { Layout.fillHeight: true }
        }
    }

    // ══════════════════════════════════════════════════════════════════
    //  SECTIONS
    // ══════════════════════════════════════════════════════════════════

    // ── QUICK ────────────────────────────────────────────────────────
    // The Flyout's CONTROLS grid plus phase 1's own two. Airplane Mode reads
    // the real radios rather than a local boolean — the old version tracked
    // its own flag, so it showed Off after a shell restart with the radios
    // still down. Night Light is wlsunset, not gammastep: gammastep is not in
    // packages.x86_64 and never was, so that pill lit up and changed nothing;
    // wlsunset has no constant mode, so day and night are pinned one kelvin
    // apart. DND is handled in-process by Sys, because this shell IS the
    // notification daemon.
    Component {
        id: secQuick
        // ⚠ A GridLayout, and it MUST be a Layout — not the Flow this was.
        //
        // Every one of these pills was INVISIBLE on screen: the Quick section
        // drew its "QUICK" heading and then nothing at all, which is why the
        // Flyout opened as an empty transparent rectangle. TogglePill sizes
        // itself with `Layout.fillWidth` and `Layout.preferredHeight` (see
        // TogglePill.qml), and those are Layout ATTACHED PROPERTIES: they are
        // read by RowLayout/ColumnLayout/GridLayout and ignored by everything
        // else. `Flow` is a positioner, not a layout, so every pill fell back
        // to its implicit size — 0 × 0 — and the section rendered as air.
        //
        // ── TRK-2402 · WHAT QUICK IS, AND WHY IT IS NOW A COLUMN ──────────
        //
        // Photographed 2026-08-22 at 1920×1080 (docs/proof/flyout-0822/
        // before/before-flyout-quick-crop.png): seven pills occupied the top
        // 300 px of a 984 px panel and the remaining 610 px was EMPTY — a
        // measured 62% of the surface carrying nothing. That is what the
        // owner has been looking at, and no defect row named it, because
        // every individual control in it was correct.
        //
        // The mockup's Side-flyout tab draws the answer and states it twice
        // over: "It scrolls as one column", `.sp-body{gap:20}` with
        // `.grp{gap:12}` inside. Quick is the OVERVIEW pane — the eight
        // toggles, then sound and light, then now-playing, then the machine,
        // then what is waiting — and the rail still switches to a deeper,
        // single-subject section for each of those. The rail remains the
        // switcher (owner's standing ruling); what changed is that its first
        // stop is no longer three-fifths empty.
        //
        // The Loader resizes what it loads to its own (fill-height) size, so
        // a Flickable is what lets a column longer than the panel scroll
        // instead of being clipped — the same construction secCalendar uses,
        // and the fix for "Sound and System overflow silently" applied at the
        // one place every section now passes through.
        Flickable {
            id: quickRoot
            ScrollRail { flick: quickRoot }
            clip: true
            contentWidth: width
            contentHeight: quickCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: quickCol
                width: quickRoot.width
                // 20 BETWEEN sections; 12 inside each one. The mockup's
                // one grid, and the two numbers are not interchangeable:
                // equal gaps make five groups read as one list.
                spacing: Theme.s7

                // ── the quick toggles ────────────────────────────────
                // Release item 55, 2026-09-16: VPN joins this grid through
                // `nyxus-vpn`, the wrapper that already owns nmcli import/up/down.
                // It is a state toggle only when at least one VPN profile exists.
                //
                // EIGHT, not seven. TRK-1801 closed the 151×62 hole by
                // giving Mute `columnSpan: 2` and wrote that inventing an
                // eighth toggle "would mean shipping a control with nothing
                // behind it". That was right about invention and wrong about
                // the inventory: `RecordWatch` is a shipped singleton with a
                // real `toggle()`, a real `active` read off
                // $XDG_RUNTIME_DIR/nyxus-record.pid, and its own HUD. The
                // mockup draws Record as a quick toggle for that reason. So
                // the eighth pill is not invented, it is the control this
                // build already has. Item 55 adds VPN for the same reason:
                // `nyxus-vpn` is shipped, so the real control belongs here
                // even if the grid now spills into a fifth row.
                // r2 · the same pills in the same two columns, drawn from a list so their
                // order and which ones show can be chosen. An odd count: the last pill
                // takes the whole row (TRK-1801's rule), so there is never a hole.
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: Theme.s4
                        rowSpacing: Theme.s4
                        Repeater {
                            model: root.tilesShown
                            delegate: TogglePill {
                                id: qTile
                                required property string modelData
                                required property int index
                                Layout.columnSpan: (qTile.index === root.tilesShown.length - 1
                                                    && root.tilesShown.length % 2 === 1) ? 2 : 1
                                label: root.tileLabel(qTile.modelData)
                                sub: root.tileSub(qTile.modelData)
                                icon: root.tileIcon(qTile.modelData)
                                tone: root.tileTone(qTile.modelData)
                                active: root.tileEdit ? root.tileSel === qTile.modelData
                                                      : root.tileActive(qTile.modelData)
                                enabled: root.tileEdit || root.tileEnabled(qTile.modelData)
                                more: root.tileHasMore(qTile.modelData)
                                editMark: !root.tileEdit ? ""
                                        : (root.tileIsHidden(qTile.modelData) ? "hidden" : "shown")
                                onToggled: {
                                    if (root.tileEdit)
                                        root.tileSel = qTile.modelData;
                                    else
                                        root.tileTap(qTile.modelData);
                                }
                                onMoreTapped: root.tileMore(qTile.modelData)
                            }
                        }
                    }
                    // Edit: pick a tile, then move it or hide it. Saved at once.
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s6
                        Text {
                            renderType: Theme.textCrisp
                            visible: root.tileEdit && root.tileSel === ""
                            Layout.fillWidth: true
                            text: qsTr("Pick a tile, then move or hide it.")
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            elide: Text.ElideRight
                        }
                        FlyLink {
                            visible: root.tileEdit && root.tileSel !== ""
                            text: "‹  " + qsTr("Earlier")
                            onClicked: root.tileMove(root.tileSel, -1)
                        }
                        FlyLink {
                            visible: root.tileEdit && root.tileSel !== ""
                            text: qsTr("Later") + "  ›"
                            onClicked: root.tileMove(root.tileSel, 1)
                        }
                        FlyLink {
                            visible: root.tileEdit && root.tileSel !== ""
                            text: root.tileIsHidden(root.tileSel) ? qsTr("Show") : qsTr("Hide")
                            onClicked: root.tileToggleHidden(root.tileSel)
                        }
                        Item { Layout.fillWidth: true; visible: !(root.tileEdit && root.tileSel === "") }
                        FlyLink {
                            quiet: !root.tileEdit
                            text: root.tileEdit ? qsTr("Done") : qsTr("Edit tiles")
                            onClicked: { root.tileEdit = !root.tileEdit; root.tileSel = ""; }
                        }
                    }
                }

                // ── SOUND & LIGHT ────────────────────────────────────
                // The two sliders you actually open a quick panel for. The
                // Sound section keeps the DEEP half — the output picker, the
                // headphone list, per-app volume — so this is the tier split
                // this file's header states (bar shows, panel changes,
                // Settings configures), not a second copy of it.
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s5
                    // r2 · the heading also says where the sound is going; one tap opens Sound.
                    FlyHead {
                        label: qsTr("SOUND & LIGHT")
                        FlyLink {
                            quiet: true
                            visible: root.outputName !== ""
                            text: root.outputName + "  \u203a"
                            onClicked: root.openKey("output")
                        }
                    }
                    SliderRow {
                        Layout.fillWidth: true
                        icon: Sys.muted ? "" : ""
                        label: qsTr("Volume"); showReadout: true
                        value: Sys.volume
                        onMoved: v => Sys.setVolume(v)
                    }
                    SliderRow {
                        Layout.fillWidth: true
                        icon: ""; label: "Brightness"; showReadout: true
                        visible: root.hasBacklight
                        value: root.brightness
                        onMoved: v => root.setBrightness(v)
                    }
                }

                // ── NOW PLAYING ──────────────────────────────────────
                // r2 · back, and only while a track is loaded (Sys.playerHasTrack: paused
                // is not gone). Art, title, artist, and previous / play / next. No
                // progress line: a line that moves needs a timer, and this panel adds none.
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s5
                    visible: Sys.playerHasTrack
                    FlyHead {
                        label: qsTr("NOW PLAYING")
                        Text {
                            renderType: Theme.textCrisp
                            visible: Sys.playerIdentity !== ""
                            text: Sys.playerIdentity
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                        }
                    }
                    SetSlab {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 76
                        level: 1
                        cornerRadius: Theme.r2
                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: Theme.s5
                            spacing: Theme.s5
                            Rectangle {
                                Layout.preferredWidth: 50
                                Layout.preferredHeight: 50
                                radius: Theme.r1
                                clip: true
                                color: Theme.soften(Theme.void_, 0.34)
                                Text {
                                    renderType: Theme.textCrisp
                                    anchors.centerIn: parent
                                    text: ""
                                    font.family: Theme.fIcon
                                    color: root.iceInteractive
                                    font.pixelSize: Theme.tHead
                                    visible: quickArt.status !== Image.Ready
                                }
                                Image {
                                    id: quickArt
                                    anchors.fill: parent
                                    sourceSize.width: 50    // r2 polish: decoded at the size drawn
                                    sourceSize.height: 50
                                    fillMode: Image.PreserveAspectCrop
                                    source: (Sys.hasPlayer && Sys.player.trackArtUrl)
                                            ? Sys.player.trackArtUrl : ""
                                    visible: status === Image.Ready
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    radius: Theme.r1
                                    color: "transparent"
                                    border.width: 1
                                    border.color: Theme.soften(Theme.lookSeam, 0.55)
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s1
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    text: Sys.playerTitle
                                    color: Theme.text
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tLabel
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    text: Sys.playerArtist
                                    color: Theme.textDim
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    elide: Text.ElideRight
                                }
                            }
                            RowLayout {
                                spacing: 0
                                MediaBtn {
                                    glyph: ""
                                    opacity: Sys.playerCanGoPrevious ? 1 : 0.35
                                    onClicked: Sys.playerPrevious()
                                }
                                MediaBtn {
                                    lead: true
                                    glyph: Sys.playerPlaying ? "" : ""
                                    onClicked: Sys.playerTogglePlaying()
                                }
                                MediaBtn {
                                    glyph: ""
                                    opacity: Sys.playerCanGoNext ? 1 : 0.35
                                    onClicked: Sys.playerNext()
                                }
                            }
                        }
                    }
                }

                // ── THIS MACHINE ─────────────────────────────────────
                // MeterRow is a label and a readout on one line ABOVE a
                // full-width track (TRK-1808), which is the shape the mockup
                // draws and the reason these can live in the overview at all:
                // the old row form gave the track ~90 px of 284.
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s5
                    visible: false
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("THIS MACHINE")
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            font.weight: Font.Medium
                            font.letterSpacing: Theme.trackMicro
                        }
                        Rail { Layout.fillWidth: true; tone: 0.3; strength: 0.22; waist: 0.9 }
                    }
                    MeterRow {
                        Layout.fillWidth: true
                        label: qsTr("Processor")
                        value: Sys.cpuPercent / 100
                        readout: Sys.cpuPercent + "%"
                        hot: Sys.cpuPercent >= 90
                    }
                    MeterRow {
                        Layout.fillWidth: true
                        label: qsTr("Memory")
                        value: Sys.memPercent / 100
                        readout: Sys.memText
                        hot: Sys.memPercent >= 90
                    }
                    TempMeters { Layout.fillWidth: true }
                }

                // ── NOTIFICATIONS ────────────────────────────────────
                // The two most recent, and a row that says how many more.
                // The full stack, with dismiss and clear-all, stays in the
                // Notifications section — this is a glance, not a second
                // inbox.
                //
                // TRK-2988: hide the whole group when the inbox is empty.
                // "Nothing waiting" under a NOTIFICATIONS heading was the
                // one little bar at the top of a tall Quick card. The
                // dedicated Notifications section still exists for the
                // empty inbox; this glance only earns its chrome when it
                // has something to say.
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s5
                    visible: false
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("NOTIFICATIONS")
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            font.weight: Font.Medium
                            font.letterSpacing: Theme.trackMicro
                        }
                        Rail { Layout.fillWidth: true; tone: 0.3; strength: 0.22; waist: 0.9 }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: root.notifCount === 0
                        text: Sys.dnd ? qsTr("Do Not Disturb — they wait here")
                                      : qsTr("Nothing waiting")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                    }
                    Repeater {
                        model: root.recentNotifs
                        delegate: Pane {
                            id: qNotif
                            required property var modelData
                            Layout.fillWidth: true
                            // The delegate reserves what its padding actually
                            // costs: the RowLayout insets Theme.s5 top AND
                            // bottom, so the reservation is s5*2 (TRK-1801).
                            Layout.preferredHeight: qNotifCol.implicitHeight + Theme.s5 * 2
                            elevation: 1
                            radius: Theme.r2
                            fill: Theme.soften(Theme.void_, 0.55)
                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: Theme.s5
                                spacing: Theme.s5
                                Rectangle {
                                    Layout.alignment: Qt.AlignTop
                                    Layout.topMargin: Theme.s1
                                    Layout.preferredWidth: 4
                                    Layout.preferredHeight: qNotifCol.implicitHeight
                                    radius: 2
                                    color: qNotif.modelData.urgency === 2
                                           ? Theme.paintLayers.magma[5]
                                           : root.iceInteractive
                                }
                                ColumnLayout {
                                    id: qNotifCol
                                    Layout.fillWidth: true
                                    spacing: Theme.s1
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        text: qNotif.modelData.summary
                                              || qNotif.modelData.appName || qsTr("Notification")
                                        color: Theme.text
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tLabel
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        text: qNotif.modelData.body || ""
                                        visible: !!qNotif.modelData.body
                                        color: Theme.textMuted
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: root.notifCount > root.recentNotifs.length
                        text: qsTr("%1 more waiting").arg(root.notifCount - root.recentNotifs.length)
                        color: root.iceInteractive
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: root.openKey("notifications") }
                    }
                }
            }
        }
    }
    // ── SOUND ────────────────────────────────────────────────────────
    // The two sliders you actually open a quick panel for, then the rest of
    // the volume control: every real Pipewire output device, the current one
    // lit, one tap to switch. Streams are excluded — those are apps playing
    // audio, not places to send it.
    Component {
        id: secSound
        // TRK-2402: the Sound section scrolls. It never did, and it is one of
        // the two sections the mockup's defect table names for overflowing
        // silently — the output picker, the headphone list and per-app volume
        // together are taller than the panel on any machine with more than
        // two sinks, and everything past the fold simply was not reachable.
        Flickable {
            id: soundRoot
            ScrollRail { flick: soundRoot }
            clip: true
            contentWidth: width
            contentHeight: soundCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
        ColumnLayout {
            id: soundCol
            width: soundRoot.width
            spacing: Theme.s5
            SliderRow {
                Layout.fillWidth: true
                icon: Sys.muted ? "" : ""
                label: qsTr("Volume"); showReadout: true
                value: Sys.volume
                onMoved: v => Sys.setVolume(v)
            }
            SliderRow {
                Layout.fillWidth: true
                icon: ""; label: "Brightness"; showReadout: true
                // TRK-2403: the writer, the value and the probe moved to
                // panel scope so Quick's copy of this slider and this one are
                // the SAME control. See SidePanel.qml § BRIGHTNESS.
                visible: root.hasBacklight
                value: root.brightness
                onMoved: v => root.setBrightness(v)
            }

            // GAP-932 — connect headphones here, not only in the Bluetooth
            // section. A volume flyout that cannot reach the headset you
            // just put on is the missing half of WIP-102's output naming.
            // TRK-1808: the mockup's section head is a micro label followed
            // by a hairline that eats the rest of the row -- the same shape
            // Launcher.qml already uses. These were bare labels.
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                visible: Sys.btOn && Sys.btAudioDevices.length > 0
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("HEADPHONES")
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.weight: Font.Medium
                    font.letterSpacing: Theme.trackMicro
                }
                Rail { Layout.fillWidth: true; tone: 0.3; strength: 0.22; waist: 0.9 }
            }
            Repeater {
                model: Sys.btOn ? Sys.btAudioDevices : []
                delegate: Pane {
                    id: hpRow
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.rowH
                    elevation: 1
                    livingPaint: true
                    radius: Theme.r1
                    fill: Theme.soften(Theme.void_, hpRow.modelData.connected || hpTap.pressed ? 0.66 : 0.34)
                    focusLevel: hpTap.pressed ? 0.70
                              : (hpRow.modelData.connected ? 1.0 : (hpHov.hovered ? 0.45 : 0.0))
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s5
                        spacing: Theme.s4
                        Rectangle {
                            Layout.preferredWidth: 6
                            Layout.preferredHeight: 6
                            radius: 3
                            color: hpRow.modelData.connected ? root.iceInteractive : Theme.soften(Theme.text, 0.18)
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: Sys.btLabel(hpRow.modelData)
                            color: hpRow.modelData.connected ? Theme.text : Theme.textMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            elide: Text.ElideRight
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.topMargin: 2   // r2 polish: onto its neighbour's baseline
                            text: Sys.btState(hpRow.modelData)
                            color: hpRow.modelData.connected ? root.iceInteractive : Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                        }
                    }
                    HoverHandler { id: hpHov; cursorShape: Qt.PointingHandCursor }
                    // r2 polish: Tab reaches it, Enter or Space does what a tap does
                    activeFocusOnTab: true
                    Keys.onReturnPressed: hpTap.act()
                    Keys.onEnterPressed: hpTap.act()
                    Keys.onSpacePressed: hpTap.act()
                    Rectangle {
                        anchors.fill: parent
                        z: 9
                        radius: Theme.r1
                        color: "transparent"
                        border.width: 1
                        border.color: Theme.soften(root.iceInteractive, 0.80)
                        visible: parent.activeFocus
                    }
                    TapHandler { id: hpTap; function act() { Sys.btActivate(hpRow.modelData); }
                        onTapped: hpTap.act()}
                }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: Sys.btOn && Sys.btAudioDevices.length === 0
                text: qsTr("No Bluetooth headphones in range")
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
            }

            // TRK-1808: the mockup's section head is a micro label followed
            // by a hairline that eats the rest of the row -- the same shape
            // Launcher.qml already uses. These were bare labels.
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                visible: Sys.audioSinks.length > 0
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("OUTPUT")
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.weight: Font.Medium
                    font.letterSpacing: Theme.trackMicro
                }
                Rail { Layout.fillWidth: true; tone: 0.3; strength: 0.22; waist: 0.9 }
            }
            Repeater {
                model: Sys.audioSinks
                delegate: Pane {
                    id: sinkRow
                    required property var modelData
                    readonly property bool current: Sys.sink === sinkRow.modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.rowH
                    elevation: 1
                    livingPaint: true
                    radius: Theme.r1
                    fill: Theme.soften(Theme.void_, sinkRow.current || sinkTap.pressed ? 0.66 : 0.34)
                    focusLevel: sinkTap.pressed ? 0.70
                              : (sinkRow.current ? 1.0 : (sinkHov.hovered ? 0.45 : 0.0))

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s5
                        spacing: Theme.s4

                        Rectangle {
                            Layout.preferredWidth: 6
                            Layout.preferredHeight: 6
                            radius: 3
                            color: sinkRow.current ? root.iceInteractive : Theme.soften(Theme.text, 0.18)
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: Sys.sinkLabel(sinkRow.modelData)
                            color: sinkRow.current ? Theme.text : Theme.textMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            elide: Text.ElideRight
                        }
                    }
                    HoverHandler { id: sinkHov; cursorShape: Qt.PointingHandCursor }
                    // r2 polish: Tab reaches it, Enter or Space does what a tap does
                    activeFocusOnTab: true
                    Keys.onReturnPressed: sinkTap.act()
                    Keys.onEnterPressed: sinkTap.act()
                    Keys.onSpacePressed: sinkTap.act()
                    Rectangle {
                        anchors.fill: parent
                        z: 9
                        radius: Theme.r1
                        color: "transparent"
                        border.width: 1
                        border.color: Theme.soften(root.iceInteractive, 0.80)
                        visible: parent.activeFocus
                    }
                    TapHandler { id: sinkTap; function act() { Sys.setSink(sinkRow.modelData); }
                        onTapped: sinkTap.act()}
                }
            }

            // ── PER-APP VOLUME (WIP-702 · GAP-926) ───────────────────
            // The point is NOT to launch pavucontrol. It is a slider per
            // playing application in the panel the person already opened —
            // what Windows and macOS both give you, and what "turn the
            // video down without turning the music down" actually requires.
            // `pavucontrol` stays installed as the deep tool; it is a GTK2
            // window in nobody's theme and it is not the answer to a quick
            // panel.
            //
            // The model is `Sys.appStreams`, a live binding over
            // `Pipewire.nodes`. Apps come and go, and that is handled by
            // the model being a binding rather than a list somebody
            // maintains: a stream that vanishes re-evaluates the property,
            // the Repeater destroys its delegate, and `Sys`'s
            // `PwObjectTracker` untracks it in the same pass. NO TIMER
            // ANYWHERE — nothing here polls, and there is nothing left
            // behind to leak when the section closes.
            // TRK-1808: the mockup's section head is a micro label followed
            // by a hairline that eats the rest of the row -- the same shape
            // Launcher.qml already uses. These were bare labels.
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                visible: Sys.appStreams.length > 0
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("APPS")
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.weight: Font.Medium
                    font.letterSpacing: Theme.trackMicro
                }
                Rail { Layout.fillWidth: true; tone: 0.3; strength: 0.22; waist: 0.9 }
            }
            // An honest empty state rather than a heading over nothing.
            // "Nothing is playing" is a fact; a blank gap is a page that
            // looks broken.
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: Sys.appStreams.length === 0
                text: qsTr("Nothing is playing right now")
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
            }
            Repeater {
                model: Sys.appStreams
                delegate: ColumnLayout {
                    id: appRow
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: Theme.s2

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: Sys.streamLabel(appRow.modelData)
                            color: Theme.text
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            elide: Text.ElideRight
                        }
                        // What is playing, when the app told us something
                        // that is not just its own name back again.
                        Text {
                            renderType: Theme.textCrisp
                            Layout.maximumWidth: 150
                            Layout.topMargin: 2   // r2 polish: onto its neighbour's baseline
                            text: Sys.streamDetail(appRow.modelData)
                            visible: text.length > 0
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            elide: Text.ElideRight
                        }
                    }
                    SliderRow {
                        Layout.fillWidth: true
                        showReadout: true
                        // The glyph is the mute button, which is why it is
                        // wrapped rather than left as SliderRow's plain
                        // icon: a per-app row without a mute is the one
                        // control people actually want on a browser tab.
                        icon: (appRow.modelData.audio && appRow.modelData.audio.muted)
                              ? "" : ""
                        value: appRow.modelData.audio ? appRow.modelData.audio.volume : 0
                        onMoved: v => Sys.setStreamVolume(appRow.modelData, v)
                        TapHandler {
                            // Only the icon column, so a tap on the track
                            // still moves the slider. Theme.s7 is the exact
                            // width SliderRow gives its glyph.
                            onTapped: function (pt) {
                                if (pt.position.x <= Theme.s7)
                                    Sys.toggleStreamMute(appRow.modelData);
                            }
                        }
                    }
                }
            }
        }
        }
    }

    // ── NETWORK ──────────────────────────────────────────────────────
    // Real NetworkManager scan results, strongest first, the connected one
    // lit. Saved networks connect in one tap. A new one asks for a password
    // in this list (Join), and Manage still opens the full network page.
    Component {
        id: secNetwork
        // TRK-2988: a Flickable, not a fillHeight ListView. The empty
        // inbox ("Wi-Fi is off" / "Looking for networks…") is a compact
        // card; a real scan still grows to panelCap and scrolls. Same
        // discriminator TRK-2901 uses: contentHeight from the column, never
        // from the panel.
        Flickable {
            id: netRoot
            ScrollRail { flick: netRoot }
            clip: true
            contentWidth: width
            contentHeight: netCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
        ColumnLayout {
            id: netCol
            width: netRoot.width
            spacing: Theme.s5

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("Wi-Fi")
                    color: Theme.text
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    font.weight: Font.Medium
                }
                SetSwitch {
                    checked: Sys.wifiOn
                    onToggled: function (v) {
                        if (v !== Sys.wifiOn)
                            Sys.toggleWifi();
                    }
                }
                Item { Layout.fillWidth: true }
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("Rescan")
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    color: root.iceInteractive
                    TapHandler { onTapped: Sys.wifiScan() }
                }
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("Manage  ›")
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    color: root.iceInteractive
                    TapHandler {
                        onTapped: {
                            root.openQmlSettings("network");
                        }
                    }
                }
            }

            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: qsTr("Looking for networks…")
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                visible: Sys.wifiOn && Sys.hasWifi && Sys.wifiNetworks.length === 0
            }

            // r2 · the same rows, grouped the way every desktop groups them: the network
            // you are on, the ones this machine knows, everything else.
            Repeater {
                model: [
                    { key: "on",    label: qsTr("CONNECTED") },
                    { key: "saved", label: qsTr("SAVED") },
                    { key: "other", label: qsTr("OTHER NETWORKS") }
                ]
                delegate: ColumnLayout {
                    id: wg
                    required property var modelData
                    readonly property var nets: root.wifiGroup(wg.modelData.key)
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    visible: wg.nets.length > 0
                    FlyHead { label: wg.modelData.label; Layout.bottomMargin: Theme.s2 }
                    Repeater {
                        model: wg.nets
                        delegate: WifiRow {
                            required property var modelData
                            net: modelData
                        }
                    }
                }
            }

            // Connecting… with a way out, a plain result line, and the
            // "auto-connect is paused" repair.
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                visible: Sys.wifiBusy || Sys.wifiNote.length > 0
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: Sys.wifiBusy
                          ? (Sys.wifiBusyKind === "disconnect" ? qsTr("Disconnecting from %1…").arg(Sys.wifiBusyName)
                             : (Sys.wifiBusyKind === "forget" ? qsTr("Forgetting %1…").arg(Sys.wifiBusyName)
                                : qsTr("Connecting to %1…").arg(Sys.wifiBusyName)))
                          : Sys.wifiNote
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    wrapMode: Text.Wrap
                    elide: Text.ElideRight
                }
                Text {
                    renderType: Theme.textCrisp
                    visible: Sys.wifiBusy && (Sys.wifiBusyKind === "switch" || Sys.wifiBusyKind === "join")
                    text: qsTr("Cancel")
                    color: root.iceInteractive
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    TapHandler { onTapped: Sys.wifiCancel() }
                }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: Sys.wifiErr.length > 0 && root.wifiJoinSsid.length === 0
                text: Sys.wifiErr
                color: root.magmaPrimary
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                wrapMode: Text.Wrap
                TapHandler { onTapped: Sys.wifiClearError() }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                visible: Sys.wifiAutoPaused
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: qsTr("Auto-connect is paused on this adapter.")
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    wrapMode: Text.Wrap
                }
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("Turn on")
                    color: root.iceInteractive
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    TapHandler { onTapped: Sys.wifiResumeAuto() }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                visible: root.wifiJoinSsid.length > 0
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: qsTr("Password for %1").arg(root.wifiJoinSsid)
                    color: Theme.text
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    elide: Text.ElideRight
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 32   // r2 polish: grid
                        radius: Theme.r1
                        color: Theme.soften(Theme.void_, 0.50)
                        border.width: 1
                        border.color: Theme.soften(
                            wifiPass.activeFocus ? root.iceInteractive : root.iceHairline,
                            wifiPass.activeFocus ? 0.80 : 0.45)
                        TextInput {
                            renderType: Theme.textCrisp
                            id: wifiPass
                            anchors.fill: parent
                            anchors.leftMargin: Theme.s3
                            anchors.rightMargin: Theme.s3
                            color: Theme.text
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            echoMode: root.wifiShowPass ? TextInput.Normal : TextInput.Password
                            clip: true
                            text: root.wifiJoinPass
                            Keys.onEscapePressed: { Sys.wifiJoinReq = ""; root.wifiJoinPass = ""; Sys.wifiClearError(); }
                            onTextChanged: root.wifiJoinPass = text
                            onAccepted: root.wifiJoin()
                            onVisibleChanged: if (visible) wifiPass.forceActiveFocus()
                        }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        text: root.wifiShowPass ? qsTr("Hide") : qsTr("Show")
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        color: root.iceInteractive
                        TapHandler { onTapped: root.wifiShowPass = !root.wifiShowPass }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("Join")
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        color: root.iceInteractive
                        TapHandler { onTapped: root.wifiJoin() }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("Cancel")
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        color: root.iceInteractive
                        TapHandler {
                            onTapped: {
                                Sys.wifiJoinReq = "";
                                root.wifiJoinPass = "";
                                Sys.wifiClearError();
                            }
                        }
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: Sys.wifiErr.length > 0
                    text: Sys.wifiErr
                    color: root.magmaPrimary
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    wrapMode: Text.Wrap
                }
            }
        }
        }
    }

    // ── BLUETOOTH ────────────────────────────────────────────────────
    // WIP-101's list, moved whole. A toggle answers "is the radio on"; the
    // question a person actually has is "which of my things is connected, and
    // can I connect this one". One tap does the right thing per state
    // (Sys.btActivate): pair if unpaired, connect if paired, disconnect if
    // connected. The row never asks the user to know the difference.
    Component {
        id: secBt
        // TRK-2988: Flickable + contentHeight, not a fillHeight ListView.
        // "Bluetooth is off" / "No devices in range…" is a compact card.
        Flickable {
            id: btRoot
            ScrollRail { flick: btRoot }
            clip: true
            contentWidth: width
            contentHeight: btCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
        ColumnLayout {
            id: btCol
            width: btRoot.width
            spacing: Theme.s5

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("Bluetooth")
                    color: Theme.text
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    font.weight: Font.Medium
                }
                SetSwitch {
                    checked: Sys.btOn
                    onToggled: function (v) {
                        if (v !== Sys.btOn)
                            Sys.toggleBt();
                    }
                }
                Item { Layout.fillWidth: true }
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("Scan")
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    color: root.iceInteractive
                    visible: Sys.btOn
                    TapHandler { onTapped: Sys.btSetScanning(true) }
                }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: !Sys.btOn ? qsTr("Bluetooth is off")
                    : (Sys.btDevices.length === 0 ? qsTr("No devices in range…") : "")
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                visible: text.length > 0
            }

            // r2 · your own devices first, then what is merely nearby.
            Repeater {
                model: [
                    { key: "mine", label: qsTr("MY DEVICES") },
                    { key: "near", label: qsTr("NEARBY") }
                ]
                delegate: ColumnLayout {
                    id: bg
                    required property var modelData
                    readonly property var devs: root.btGroup(bg.modelData.key)
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    visible: bg.devs.length > 0
                    FlyHead { label: bg.modelData.label; Layout.bottomMargin: Theme.s2 }
                    Repeater {
                        model: bg.devs
                        delegate: BtRow {
                            required property var modelData
                            dev: modelData
                        }
                    }
                }
            }
        }
        }
    }

    // ── NOW PLAYING · first MPRIS player ─────────────────────────────
    Component {
        id: secMedia
        // TRK-2402: this section scrolls, for the reason Sound and System
        // now do. Gate 13x4 computes the rule over EVERY section instead of
        // checking the two the mockup's defect table happened to name.
        Flickable {
            id: medRoot
            ScrollRail { flick: medRoot }
            clip: true
            contentWidth: width
            contentHeight: mediaCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
        ColumnLayout {
            spacing: Theme.s5

            function fmt(sec) {
                if (!sec || sec < 0)
                    return "0:00";
                var s = Math.floor(sec % 60);
                return Math.floor(sec / 60) + ":" + (s < 10 ? "0" + s : s);
            }
            id: mediaCol
            width: medRoot.width

            // TRK-3370 — section card onto the widgets' stack.
            SetSlab {
                Layout.fillWidth: true
                Layout.preferredHeight: 92
                level: 1
                cornerRadius: Theme.r2

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.s5
                    spacing: Theme.s5

                    Rectangle {
                        Layout.preferredWidth: 58
                        Layout.preferredHeight: 58
                        radius: Theme.r1
                        clip: true
                        color: Theme.soften(Theme.void_, 0.34)
                        opacity: Sys.hasPlayer ? 1 : 0.35

                        Text {
                            renderType: Theme.textCrisp
                            anchors.centerIn: parent
                            text: ""
                            font.family: Theme.fIcon
                            color: root.iceInteractive
                            font.pixelSize: Theme.tHead
                            visible: albumArt.status !== Image.Ready
                        }
                        Image {
                            id: albumArt
                            anchors.fill: parent
                            fillMode: Image.PreserveAspectCrop
                            source: (Sys.hasPlayer && Sys.player.trackArtUrl) ? Sys.player.trackArtUrl : ""
                            visible: status === Image.Ready
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s1

                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            // WIP-640(b): `hasPlayer` is "an app registered",
                            // not "there is a track" — an idle registered
                            // player printed "Unknown track" with nothing
                            // playing. Sys.playerHasTrack is the question.
                            text: Sys.playerHasTrack ? Sys.playerTitle : qsTr("Nothing playing")
                            color: Theme.text
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: Sys.playerHasTrack ? Sys.playerArtist
                                                     : "Start something to see it here"
                            color: Theme.textMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            elide: Text.ElideRight
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: Theme.s1
                            spacing: Theme.s3
                            visible: Sys.hasPlayer

                            Text {
                                renderType: Theme.textCrisp
                                text: mediaCol.fmt(Sys.hasPlayer ? Sys.player.position : 0)
                                color: Theme.textDim
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tMicro
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 2
                                radius: 1
                                color: Theme.soften(Theme.text, 0.12)

                                Rectangle {
                                    width: parent.width * ((Sys.hasPlayer && Sys.player.length > 0)
                                                           ? Math.min(1, Sys.player.position / Sys.player.length) : 0)
                                    height: parent.height
                                    radius: 1
                                    color: root.icePrimary
                                }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                text: mediaCol.fmt(Sys.hasPlayer ? Sys.player.length : 0)
                                color: Theme.textDim
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tMicro
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                // TRK-1808: media transport was the only 20 px gap in the file; the mockup's transport row is 16
                spacing: Theme.s6
                opacity: Sys.hasPlayer ? 1 : 0.35

                Item {
                    Layout.preferredWidth: 36
                    Layout.preferredHeight: 36
                    Text {
                        renderType: Theme.textCrisp
                        anchors.centerIn: parent
                        text: ""
                        font.family: Theme.fIcon
                        color: prevHov.hovered || prevTap.pressed
                               ? root.iceInteractive : Theme.textMuted
                        font.pixelSize: Theme.tBody
                        scale: prevTap.pressed ? 0.90 : (prevHov.hovered ? 1.12 : 1.0)
                        Behavior on color {
                            ColorAnimation {
                                duration: Theme.durQuick
                                easing.type: Easing.OutQuint
                            }
                        }
                        Behavior on scale {
                            NumberAnimation {
                                duration: Theme.durQuick
                                easing.type: Easing.OutQuint
                            }
                        }
                    }
                    HoverHandler { id: prevHov; enabled: Sys.hasPlayer; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: prevTap; enabled: Sys.hasPlayer; onTapped: Sys.playerPrevious() }
                }
                Item {
                    Layout.preferredWidth: 40
                    Layout.preferredHeight: 40
                    Text {
                        renderType: Theme.textCrisp
                        anchors.centerIn: parent
                        text: (Sys.hasPlayer && Sys.player.isPlaying) ? "" : ""
                        font.family: Theme.fIcon
                        color: playTap.pressed ? root.icePrimary : root.iceInteractive
                        font.pixelSize: Theme.tHead
                        scale: playTap.pressed ? 0.92 : (playHov.hovered ? 1.10 : 1.0)
                        Behavior on scale {
                            NumberAnimation {
                                duration: Theme.durQuick
                                easing.type: Easing.OutQuint
                            }
                        }
                    }
                    HoverHandler { id: playHov; enabled: Sys.hasPlayer; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: playTap; enabled: Sys.hasPlayer; onTapped: Sys.playerTogglePlaying() }
                }
                Item {
                    Layout.preferredWidth: 36
                    Layout.preferredHeight: 36
                    Text {
                        renderType: Theme.textCrisp
                        anchors.centerIn: parent
                        text: ""
                        font.family: Theme.fIcon
                        color: nextHov.hovered || nextTap.pressed
                               ? root.iceInteractive : Theme.textMuted
                        font.pixelSize: Theme.tBody
                        scale: nextTap.pressed ? 0.90 : (nextHov.hovered ? 1.12 : 1.0)
                        Behavior on color {
                            ColorAnimation {
                                duration: Theme.durQuick
                                easing.type: Easing.OutQuint
                            }
                        }
                        Behavior on scale {
                            NumberAnimation {
                                duration: Theme.durQuick
                                easing.type: Easing.OutQuint
                            }
                        }
                    }
                    HoverHandler { id: nextHov; enabled: Sys.hasPlayer; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: nextTap; enabled: Sys.hasPlayer; onTapped: Sys.playerNext() }
                }
            }
        }
        }
    }

    // ── NOTIFICATIONS ────────────────────────────────────────────────
    // The inbox. Toasts.qml is ephemeral; this list is `Sys.notifications`
    // (tracked). A toast that fades is still here. Do not scroll this list
    // inside Bar.qml — the bar is too thin and BQ owns it.
    Component {
        id: secNotifs
        // TRK-2988: empty inbox is a compact card ("Missed toasts wait
        // here"), not a 972 px hollow. A real queue still grows to panelCap.
        Flickable {
            id: notifRoot
            ScrollRail { flick: notifRoot }
            clip: true
            contentWidth: width
            contentHeight: notifBody.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
        ColumnLayout {
            id: notifBody
            width: notifRoot.width
            spacing: Theme.s5

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                Text {
                    renderType: Theme.textCrisp
                    visible: root.notifCount === 0
                    text: Sys.dnd ? qsTr("Do Not Disturb — they wait here")
                                  : "Missed toasts wait here"
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                }
                Rectangle {
                    visible: root.notifCount > 0
                    Layout.preferredWidth: 6
                    Layout.preferredHeight: 6
                    radius: 3
                    color: root.unreadPrimary
                }
                Text {
                    renderType: Theme.textCrisp
                    visible: root.notifCount > 0
                    text: root.notifCount === 1 ? qsTr("1 waiting")
                                                : (root.notifCount + " waiting")
                    color: root.unreadPrimary
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                }
                Item { Layout.fillWidth: true }
                // r2 · silence from where the notices are, without going back to Quick
                FlyLink {
                    quiet: !Sys.dnd
                    text: Sys.dnd ? qsTr("Do Not Disturb is on") : qsTr("Do Not Disturb")
                    onClicked: Sys.dnd = !Sys.dnd
                }
                // TRK-2935: Clear all is destructive, so it is magma at rest; one tap,
                // no arming (the reasoning is kept in the live file's history).
                FlyLink {
                    visible: root.notifCount > 0
                    danger: true
                    text: qsTr("Clear all")
                    onClicked: Sys.clearNotifications()
                }
            }

            // r2 · grouped by the app that sent them; each group clears on its own.
            Repeater {
                model: root.notifGroups
                delegate: ColumnLayout {
                    id: ng
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    FlyHead {
                        label: String(ng.modelData.app).toUpperCase()
                               + (ng.modelData.items.length > 1 ? "   " + ng.modelData.items.length : "")
                        FlyLink {
                            quiet: true
                            text: qsTr("Clear")
                            onClicked: root.notifClearGroup(ng.modelData.items)
                        }
                    }
                    Repeater {
                        model: ng.modelData.items
                        delegate: NotifCard {
                            required property var modelData
                            n: modelData
                        }
                    }
                }
            }
        }
        }
    }

    // ── CALENDAR ─────────────────────────────────────────────────────
    // The month grid and its day reminders, moved whole from the Flyout —
    // this is the only surface in the shell that has the GRID; Clock.qml
    // carries the upcoming list, and both read and write `Reminders`, the
    // same singleton, so a reminder filed here appears there without either
    // knowing the other exists.
    Component {
        id: secCalendar
        Flickable {
            id: calRoot
            ScrollRail { flick: calRoot }
            clip: true
            contentWidth: width
            contentHeight: calCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds

            // Which day is open. -1 is none. Local to the section: the panel
            // is transient and always opens at its beginning, the same reason
            // the Flyout reset its scroll on open.
            property int selYear: 0
            property int selMonth: 0
            property int selDay: -1

            ColumnLayout {
                id: calCol
                width: calRoot.width
                // TRK-1808: calendar column: 12 is the in-section gap everywhere else now
                spacing: Theme.s5

                // TRK-3370 — section card onto the widgets' stack.
                SetSlab {
                    Layout.fillWidth: true
                    Layout.preferredHeight: cal.implicitHeight + Theme.s8
                    level: 1
                    cornerRadius: Theme.r2

                    // Left/right/top only. Anchoring the height as well while
                    // the Pane's height is bound to `cal.implicitHeight` is a
                    // binding loop: the child would size the parent that sizes
                    // the child.
                    MonthCalendar {
                        id: cal
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.top
                            margins: Theme.s5
                        }
                        // WIP-103. The calendar reports the tap; this decides
                        // what happens, because a month grid is the wrong
                        // place to host an editor. Tapping the open day closes
                        // it, so a second tap is always "put that away".
                        onDaySelected: function (y, m, d) {
                            if (calRoot.selDay === d && calRoot.selMonth === m && calRoot.selYear === y) {
                                calRoot.selDay = -1;
                                return;
                            }
                            calRoot.selYear = y; calRoot.selMonth = m; calRoot.selDay = d;
                            addField.text = "";
                        }
                    }
                }

                // ── the selected day ─────────────────────────────────
                // Everything here reads and writes `Reminders`, the same
                // singleton the dots above read. No second copy of the truth.
                RowLayout {
                    Layout.fillWidth: true
                    visible: calRoot.selDay > 0
                    Text {
                        renderType: Theme.textCrisp
                        text: calRoot.selDay > 0
                              ? cal.monthNames[calRoot.selMonth].toUpperCase() + " " + calRoot.selDay
                              : ""
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Font.Medium
                        font.letterSpacing: Theme.trackMicro
                        color: Theme.textDim
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("Close")
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        color: root.iceInteractive
                        TapHandler { onTapped: calRoot.selDay = -1 }
                    }
                }

                Repeater {
                    model: calRoot.selDay > 0
                           ? Reminders.forDay(calRoot.selYear, calRoot.selMonth, calRoot.selDay)
                           : []
                    delegate: Pane {
                        id: remRow
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 32   // r2 polish: grid
                        elevation: 1
                        livingPaint: true
                        radius: Theme.r1
                        fill: Theme.soften(Theme.void_, 0.34)
                        focusLevel: remHov.hovered ? 0.45 : 0.0

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.s5
                            anchors.rightMargin: Theme.s5
                            spacing: Theme.s4

                            Rectangle {
                                Layout.preferredWidth: 8; Layout.preferredHeight: 8
                                radius: 4
                                color: remRow.modelData.done ? root.iceInteractive : "transparent"
                                border.width: remRow.modelData.done ? 0 : 1
                                border.color: Theme.textMuted
                                TapHandler { onTapped: Reminders.toggleDone(remRow.modelData.id) }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                text: remRow.modelData.text
                                color: remRow.modelData.done ? Theme.textDim : Theme.textMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                font.strikeout: remRow.modelData.done
                                elide: Text.ElideRight
                            }
                            Text {
                                renderType: Theme.textCrisp
                                text: "×"
                                color: Theme.textDim
                                font.pixelSize: Theme.tCaption
                                TapHandler { onTapped: Reminders.remove(remRow.modelData.id) }
                            }
                        }
                        HoverHandler { id: remHov }
                    }
                }

                Pane {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    visible: calRoot.selDay > 0
                    elevation: 1
                    radius: Theme.r1
                    fill: Theme.soften(Theme.void_, 0.34)
                    TextInput {
                        renderType: Theme.textCrisp
                        id: addField
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s5
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.text
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        clip: true
                        // Same class as the sticky note: the flyout already
                        // has OnDemand + a focus grab, but the composer is
                        // a late child and does not take Qt focus until
                        // something asks. A selected day with a dead field
                        // reads as "reminders do not work".
                        onVisibleChanged: if (visible) addField.forceActiveFocus()
                        // 09:00 on the chosen day. A reminder without a time
                        // is still a reminder, and demanding one before
                        // anything can be written is how a quick note stops
                        // being quick.
                        onAccepted: {
                            if (!text.trim() || calRoot.selDay <= 0) return;
                            var when = new Date(calRoot.selYear, calRoot.selMonth, calRoot.selDay, 9, 0, 0);
                            Reminders.add(when.getTime(), text);
                            text = "";
                        }
                        Text {
                            renderType: Theme.textCrisp
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("Add a reminder…")
                            color: Theme.textDim
                            font: addField.font
                            visible: addField.text.length === 0 && !addField.activeFocus
                        }
                    }
                }
            }
        }
    }

    // ── CLIPBOARD ────────────────────────────────────────────────────
    //
    // The headline of phase 1. `cliphist` has been recording into a live
    // store since WIP-109 wired `wl-paste --watch` into the services shard,
    // Settings has had a Clipboard page over it for weeks — and NOTHING in
    // shell/ had ever read it. A history you cannot see is a history you do
    // not have.
    Component {
        id: secClip
        // TRK-2988: "Nothing copied yet." is a compact card, not a 972 px
        // hollow with one line of type at the foot of a fillHeight ListView.
        Flickable {
            id: clipRoot
            ScrollRail { flick: clipRoot }
            clip: true
            contentWidth: width
            contentHeight: clipCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
        ColumnLayout {
            id: clipCol
            width: clipRoot.width
            spacing: Theme.s5

            Text {
                renderType: Theme.textCrisp
                visible: clip.entries.length === 0
                Layout.fillWidth: true
                text: qsTr("Nothing copied yet.")
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                visible: clip.entries.length > 0
                Repeater {
                    model: clip.entries
                    delegate: Pane {
                        id: clipRow
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.rowH
                    elevation: 1
                    livingPaint: true
                    radius: Theme.r1
                    fill: Theme.soften(Theme.void_, clipHov.hovered || clipTap.pressed ? 0.66 : 0.34)
                    focusLevel: clipTap.pressed ? 0.70 : (clipHov.hovered ? 0.45 : 0.0)
                    Text {
                        renderType: Theme.textCrisp
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s5
                        text: root.clipLabel(clipRow.modelData.text)   // r2: a picture says so
                        color: Theme.textMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        elide: Text.ElideRight
                        verticalAlignment: Text.AlignVCenter
                    }
                    HoverHandler { id: clipHov; cursorShape: Qt.PointingHandCursor }
                    // r2 polish: Tab reaches it, Enter or Space does what a tap does
                    activeFocusOnTab: true
                    Keys.onReturnPressed: clipTap.act()
                    Keys.onEnterPressed: clipTap.act()
                    Keys.onSpacePressed: clipTap.act()
                    Rectangle {
                        anchors.fill: parent
                        z: 9
                        radius: Theme.r1
                        color: "transparent"
                        border.width: 1
                        border.color: Theme.soften(root.iceInteractive, 0.80)
                        visible: parent.activeFocus
                    }
                    TapHandler {
                        id: clipTap
                        function act() {
                            // Decode by the entry's cliphist id and put it back
                            // on the clipboard. `cliphist decode` takes the id
                            // on stdin, which is why this is a shell pipeline
                            // rather than an argv.
                            Quickshell.execDetached(["sh", "-c",
                                "printf '%s' " + JSON.stringify(clipRow.modelData.id)
                                + " | cliphist decode | wl-copy"]);
                            root.collapse();
                        }
                        onTapped: clipTap.act()
                    }
                }
                }
            }

            // ── TRK-2935 · CLEAR HISTORY IS THE SAME WIPE PRIVACY ARMS ──
            // `cliphist wipe` is irreversible and it is the EXACT action
            // Settings > Privacy already marks `danger: true` and arms with
            // two taps. Here it was a bare text link: `Theme.textDim` at
            // rest — the same grey as "Nothing copied yet." two rows up —
            // with magma appearing only once the pointer was already on it,
            // and NO arming at all. One click wiped the history.
            //
            // That is the owner's 2026-08-24 complaint in its purest form:
            // the colour told you the truth only AFTER you had acted on it,
            // and here there was no second chance behind it.
            //
            // The fix is not a new interaction. `SetButton` already owns the
            // ruled two-tap pattern — magma at rest, arm, confirm label that
            // says what will happen, 4 s auto-disarm — so this becomes a
            // `SetButton` rather than a re-implementation of one. Nothing
            // about what the action DOES changed: same `cliphist wipe`, same
            // `clip.reload()`.
            //
            // TRK-2988: hidden when the list is empty — a wipe control with
            // nothing to wipe was the second bar in a hollow card.
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                visible: clip.entries.length > 0
                SetButton {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Clear history")
                    danger: true
                    // Say what will happen, never "Are you sure?" — the count
                    // is the honest thing to put in front of someone about to
                    // destroy it.
                    confirmText: clip.entries.length === 1
                                 ? qsTr("Wipe 1 entry")
                                 : qsTr("Wipe %1 entries").arg(clip.entries.length)
                    onClicked: {
                        Quickshell.execDetached(["sh", "-c", "cliphist wipe"]);
                        clip.reload();
                    }
                }
            }
        }
        }
    }

    // ── CAPTURE ──────────────────────────────────────────────────────
    // Four screenshot keybinds exist and always have. A person who does not
    // know the keybind has had no way in at all.
    Component {
        id: secCapture
        // TRK-2402: this section scrolls, for the reason Sound and System
        // now do. Gate 13x4 computes the rule over EVERY section instead of
        // checking the two the mockup's defect table happened to name.
        Flickable {
            id: capRoot
            ScrollRail { flick: capRoot }
            clip: true
            contentWidth: width
            contentHeight: capRootCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
        ColumnLayout {
            id: capRootCol
            width: capRoot.width
            spacing: Theme.s5
            Repeater {
                model: [
                    { label: qsTr("Region"),      icon: "", cmd: ["nyxus-screenshot", "region"] },
                    { label: qsTr("Window"),      icon: "", cmd: ["nyxus-screenshot", "window"] },
                    { label: qsTr("Full screen"), icon: "", cmd: ["nyxus-screenshot", "fullscreen"] },
                    { label: qsTr("Eyedropper"),  icon: "", cmd: ["nyxus-screenshot", "eyedropper"] }
                ]
                delegate: Pane {
                    id: capRow
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.rowH
                    elevation: 1
                    livingPaint: true
                    radius: Theme.r1
                    fill: Theme.soften(Theme.void_, capHov.hovered || capTap.pressed ? 0.66 : 0.34)
                    focusLevel: capTap.pressed ? 0.70 : (capHov.hovered ? 0.45 : 0.0)
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s5
                        spacing: Theme.s4
                        Text {
                            renderType: Theme.textCrisp
                            text: capRow.modelData.icon
                            color: capHov.hovered || capTap.pressed
                                   ? root.iceInteractive
                                   : Theme.textDim
                            font.family: Theme.fIcon
                            font.pixelSize: Theme.tBody
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: capRow.modelData.label
                            color: capHov.hovered || capTap.pressed ? Theme.text : Theme.textMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                        }
                    }
                    HoverHandler { id: capHov; cursorShape: Qt.PointingHandCursor }
                    // r2 polish: Tab reaches it, Enter or Space does what a tap does
                    activeFocusOnTab: true
                    Keys.onReturnPressed: capTap.act()
                    Keys.onEnterPressed: capTap.act()
                    Keys.onSpacePressed: capTap.act()
                    Rectangle {
                        anchors.fill: parent
                        z: 9
                        radius: Theme.r1
                        color: "transparent"
                        border.width: 1
                        border.color: Theme.soften(root.iceInteractive, 0.80)
                        visible: parent.activeFocus
                    }
                    TapHandler {
                        id: capTap
                        function act() {
                            // Collapse FIRST — a region selector that opens
                            // under this panel is unusable.
                            root.collapse();
                            Quickshell.execDetached(capRow.modelData.cmd);
                        }
                        onTapped: capTap.act()
                    }
                }
            }
            Pane {
                id: recRow
                Layout.fillWidth: true
                Layout.preferredHeight: root.rowH
                elevation: 1
                livingPaint: true
                radius: Theme.r1
                fill: Theme.soften(Theme.void_, recHov.hovered || recTap.pressed ? 0.66 : 0.34)
                focusLevel: recTap.pressed ? 0.70 : (recHov.hovered ? 0.45 : 0.0)
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s5
                    anchors.rightMargin: Theme.s5
                    spacing: Theme.s4
                    Text {
                        renderType: Theme.textCrisp
                        text: ""
                        color: recHov.hovered || recTap.pressed || RecordWatch.active
                               ? root.magmaInteractive : Theme.textDim
                        font.family: Theme.fIcon
                        font.pixelSize: Theme.tBody
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: RecordWatch.active ? qsTr("Stop recording") : qsTr("Record")
                        color: recHov.hovered || recTap.pressed ? Theme.text : Theme.textMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                    }
                }
                HoverHandler { id: recHov; cursorShape: Qt.PointingHandCursor }
                // r2 polish: Tab reaches it, Enter or Space does what a tap does
                activeFocusOnTab: true
                Keys.onReturnPressed: recTap.act()
                Keys.onEnterPressed: recTap.act()
                Keys.onSpacePressed: recTap.act()
                Rectangle {
                    anchors.fill: parent
                    z: 9
                    radius: Theme.r1
                    color: "transparent"
                    border.width: 1
                    border.color: Theme.soften(root.iceInteractive, 0.80)
                    visible: parent.activeFocus
                }
                TapHandler {
                    id: recTap
                    function act() {
                        root.collapse();
                        if (RecordWatch.active)
                            RecordWatch.stop();
                        else
                            RecordWatch.toggle();
                    }
                    onTapped: recTap.act()
                }
            }
        }
        }
    }

    // ── SYSTEM ───────────────────────────────────────────────────────
    // Phase 1's power profile and removable media, plus THIS MACHINE from the
    // Flyout — real numbers from /proc, polled only while this section is on
    // screen (the vitalsActive Binding above).
    Component {
        id: secSystem
        // TRK-2402: System scrolls. The mockup's defect table names it and
        // Sound as the two sections with no `ScrollRail` -- the vitals card,
        // the update row, the power profiles and removable media together
        // overrun the panel, and everything past the fold was unreachable.
        Flickable {
            id: sysRoot
            ScrollRail { flick: sysRoot }
            clip: true
            contentWidth: width
            contentHeight: sysCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
        ColumnLayout {
            id: sysCol
            width: sysRoot.width
            spacing: Theme.s5

            // TRK-3370 — section card onto the widgets' stack.
            SetSlab {
                Layout.fillWidth: true
                implicitHeight: sysVitalsCol.implicitHeight + Theme.s5 * 2
                level: 1
                cornerRadius: Theme.r2

                ColumnLayout {
                    id: sysVitalsCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.s5
                    spacing: Theme.s4

                    // r2 · the section is called Power and never said how much was left.
                    MeterRow {
                        Layout.fillWidth: true
                        visible: Sys.hasBattery
                        label: qsTr("Battery")
                        value: Sys.batteryPercent / 100
                        readout: Sys.batteryPercent + "%"
                                 + (root.battLine() !== "" ? "  ·  " + root.battLine() : "")
                        warn: Sys.batteryPercent <= 25 && !Sys.batteryCharging
                        hot: Sys.batteryPercent <= 10 && !Sys.batteryCharging
                    }
                    MeterRow {
                        Layout.fillWidth: true
                        label: qsTr("Processor")
                        value: Sys.cpuPercent / 100
                        readout: Sys.cpuPercent + "%"
                        warn: Sys.cpuPercent >= 75
                        hot: Sys.cpuPercent >= 90
                    }
                    MeterRow {
                        Layout.fillWidth: true
                        visible: Sys.hasGpu
                        label: qsTr("Graphics")
                        value: Sys.gpuPercent / 100
                        readout: Sys.gpuText
                        warn: Sys.gpuPercent >= 75
                        hot: Sys.gpuPercent >= 90
                    }
                    TempMeters { Layout.fillWidth: true }
                    MeterRow {
                        Layout.fillWidth: true
                        label: qsTr("Memory")
                        value: Sys.memPercent / 100
                        readout: Sys.memText
                        warn: Sys.memPercent >= 75
                        hot: Sys.memPercent >= 90
                    }
                    MeterRow {
                        Layout.fillWidth: true
                        visible: Sys.hasNet
                        label: qsTr("Network")
                        value: Sys.netPercent / 100
                        readout: Sys.netText
                    }
                    MeterRow {
                        Layout.fillWidth: true
                        visible: Sys.cpuFanRpm > 0
                        label: qsTr("CPU fan")
                        value: Sys.fanBar(Sys.cpuFanRpm)
                        readout: Sys.cpuFanRpm + " rpm"
                        warn: Sys.fanNear(Sys.cpuFanRpm)
                        hot: Sys.fanLimit(Sys.cpuFanRpm)
                    }
                    MeterRow {
                        Layout.fillWidth: true
                        visible: Sys.gpuFanRpm > 0
                        label: qsTr("GPU fan")
                        value: Sys.fanBar(Sys.gpuFanRpm)
                        readout: Sys.gpuFanRpm + " rpm"
                        warn: Sys.fanNear(Sys.gpuFanRpm)
                        hot: Sys.fanLimit(Sys.gpuFanRpm)
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            renderType: Theme.textCrisp
                            text: "Up " + Sys.uptimeText
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            renderType: Theme.textCrisp
                            text: Quickshell.env("USER") || ""
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                Pane {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    elevation: 1
                    livingPaint: true
                    radius: Theme.r1
                    fill: Theme.soften(Theme.void_, updHov.hovered || updTap.pressed ? 0.66 : 0.40)
                    focusLevel: updTap.pressed ? 0.70 : (updHov.hovered ? 0.45 : 0.0)
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s5
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: UpdateWatch.label
                            color: UpdateWatch.hasUpdates ? Theme.ok : Theme.text
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                        }
                        Text {
                            renderType: Theme.textCrisp
                            visible: UpdateWatch.hasUpdates
                            text: qsTr("Install")
                            color: root.iceInteractive
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                        }
                    }
                    HoverHandler { id: updHov; cursorShape: Qt.PointingHandCursor }
                    // r2 polish: Tab reaches it, Enter or Space does what a tap does
                    activeFocusOnTab: true
                    Keys.onReturnPressed: updTap.act()
                    Keys.onEnterPressed: updTap.act()
                    Keys.onSpacePressed: updTap.act()
                    Rectangle {
                        anchors.fill: parent
                        z: 9
                        radius: Theme.r1
                        color: "transparent"
                        border.width: 1
                        border.color: Theme.soften(root.iceInteractive, 0.80)
                        visible: parent.activeFocus
                    }
                    TapHandler {
                        id: updTap
                        function act() {
                            root.collapse();
                            if (UpdateWatch.hasUpdates)
                                UpdateWatch.openStore();
                            else
                                UpdateWatch.openSettings();
                        }
                        onTapped: updTap.act()
                    }
                }
                Pane {
                    Layout.preferredWidth: 88
                    Layout.preferredHeight: 40
                    elevation: 1
                    livingPaint: true
                    radius: Theme.r1
                    fill: Theme.soften(Theme.void_, rbHov.hovered || rbTap.pressed ? 0.66 : 0.40)
                    focusLevel: rbTap.pressed ? 0.70 : (rbHov.hovered ? 0.45 : 0.0)
                    Text {
                        renderType: Theme.textCrisp
                        anchors.centerIn: parent
                        text: qsTr("Rollback")
                        color: Theme.textMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                    }
                    HoverHandler { id: rbHov; cursorShape: Qt.PointingHandCursor }
                    // r2 polish: Tab reaches it, Enter or Space does what a tap does
                    activeFocusOnTab: true
                    Keys.onReturnPressed: rbTap.act()
                    Keys.onEnterPressed: rbTap.act()
                    Keys.onSpacePressed: rbTap.act()
                    Rectangle {
                        anchors.fill: parent
                        z: 9
                        radius: Theme.r1
                        color: "transparent"
                        border.width: 1
                        border.color: Theme.soften(root.iceInteractive, 0.80)
                        visible: parent.activeFocus
                    }
                    TapHandler {
                        id: rbTap
                        function act() {
                            root.collapse();
                            UpdateWatch.openBackup();
                        }
                        onTapped: rbTap.act()
                    }
                }
            }

            // TRK-1808: the mockup's section head is a micro label followed
            // by a hairline that eats the rest of the row -- the same shape
            // Launcher.qml already uses. These were bare labels.
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("POWER PROFILE")
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.weight: Font.Medium
                    font.letterSpacing: Theme.trackMicro
                }
                Rail { Layout.fillWidth: true; tone: 0.3; strength: 0.22; waist: 0.9 }
            }
            // power-profiles-daemon has been installed and running with
            // nothing exposing it.
            // A Layout for the same reason secQuick is one: TogglePill sizes
            // itself with Layout attached properties, which a Flow does not
            // read, so these three profile pills were 0 × 0 too.
            GridLayout {
                Layout.fillWidth: true
                columns: 3
                columnSpacing: Theme.s3
                rowSpacing: Theme.s3
                Repeater {
                    model: [
                        { id: "power-saver", label: qsTr("Saver"),   icon: "", tone: 0.0 },
                        { id: "balanced",    label: qsTr("Balanced"), icon: "", tone: 0.4 },
                        { id: "performance", label: qsTr("Performance"), icon: "", tone: 0.85 }
                    ]
                    delegate: TogglePill {
                        required property var modelData
                        // r2: three pills share 312 px; with the icon cell "Balanced" and
                        // "Performance" were cut to "Balan…" / "Perfor…". The word wins.
                        bare: true
                        label: modelData.label
                        icon: modelData.icon
                        tone: modelData.tone
                        active: profile.current === modelData.id
                        onToggled: {
                            Quickshell.execDetached(
                                ["powerprofilesctl", "set", modelData.id]);
                            profile.reload();
                            // execDetached returns before the daemon switches;
                            // read again once it has (QA 2026-11-20).
                            profileSettle.restart();
                        }
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1
                        color: root.iceHairline }

            // TRK-1808: the mockup's section head is a micro label followed
            // by a hairline that eats the rest of the row -- the same shape
            // Launcher.qml already uses. These were bare labels.
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("REMOVABLE MEDIA")
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.weight: Font.Medium
                    font.letterSpacing: Theme.trackMicro
                }
                Rail { Layout.fillWidth: true; tone: 0.3; strength: 0.22; waist: 0.9 }
            }
            Text {
                renderType: Theme.textCrisp
                visible: disks.mounts.length === 0
                text: qsTr("Nothing plugged in.")
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
            }
            Repeater {
                model: disks.mounts
                delegate: Pane {
                    id: diskRow
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.rowH
                    elevation: 1
                    livingPaint: true
                    radius: Theme.r1
                    fill: Theme.soften(Theme.void_, diskHov.hovered || diskTap.pressed ? 0.66 : 0.34)
                    focusLevel: diskTap.pressed ? 0.70 : (diskHov.hovered ? 0.45 : 0.0)
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s5
                        spacing: Theme.s4
                        Text {
                            renderType: Theme.textCrisp
                            text: ""
                            color: Theme.textDim
                            font.family: Theme.fIcon
                            font.pixelSize: Theme.tLabel
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: diskRow.modelData.label
                            color: Theme.textMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            elide: Text.ElideRight
                        }
                        // ── TRK-2935 · EJECT CARRIES MAGMA AT REST ──────
                        // Eject unmounts and then powers off the device.
                        // It interrupts something — a copy in flight is the
                        // case that costs — which is the `danger` definition
                        // `SetButton.qml`'s own header gives. It was
                        // `Theme.textDim` at rest, the same grey as the
                        // device label beside it, and only found its magma
                        // once the pointer was on it.
                        //
                        // Colour only, no arming: unlike a wipe this is
                        // undone by plugging the device back in, and the
                        // control is a caption inside a per-device row where
                        // a confirm label has nowhere to go. rest magma[5],
                        // hover magma[0] — the same two rungs as the row
                        // above.
                        Text {
                            renderType: Theme.textCrisp
                            Layout.topMargin: 2   // r2 polish: onto its neighbour's baseline
                            text: qsTr("Eject")
                            color: ejHov.hovered ? root.magmaInteractive : root.magmaPrimary
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                            HoverHandler { id: ejHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler {
                                onTapped: {
                                    Quickshell.execDetached(["sh", "-c",
                                        "udisksctl unmount -b "
                                        + JSON.stringify(diskRow.modelData.dev)
                                        + " && udisksctl power-off -b "
                                        + JSON.stringify(diskRow.modelData.dev)]);
                                    disks.reload();
                                }
                            }
                        }
                    }
                    HoverHandler { id: diskHov; cursorShape: Qt.PointingHandCursor }
                    // r2 polish: Tab reaches it, Enter or Space does what a tap does
                    activeFocusOnTab: true
                    Keys.onReturnPressed: diskTap.act()
                    Keys.onEnterPressed: diskTap.act()
                    Keys.onSpacePressed: diskTap.act()
                    Rectangle {
                        anchors.fill: parent
                        z: 9
                        radius: Theme.r1
                        color: "transparent"
                        border.width: 1
                        border.color: Theme.soften(root.iceInteractive, 0.80)
                        visible: parent.activeFocus
                    }
                    TapHandler {
                        id: diskTap
                        function act() {
                            if (!diskRow.modelData.mount)
                                return;
                            root.collapse();
                            Quickshell.execDetached(["xdg-open", diskRow.modelData.mount]);
                        }
                        onTapped: diskTap.act()
                    }
                }
            }
        }
        }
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

    // Idle inhibitor. `systemd-inhibit --what=idle sleep infinity` holds the
    // lock for exactly as long as this child lives, so `running` IS the state
    // — there is no flag to fall out of sync with reality, and a crashed shell
    // releases the lock rather than leaving the machine awake forever.
    Process { id: idle
        command: ["systemd-inhibit", "--what=idle:sleep",
                  "--who=Nyxus Suxyn", "--why=Keep awake",
                  "sleep", "infinity"] }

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
    onActiveChanged: {
        if (root.active < 0) {
            // Collapsing by any route hands the rail back to the pointer's
            // grace period rather than stranding it on screen.
            if (!surfaceHover.hovered)
                retractTimer.restart();
            return;
        }
        // Read the key from `sections` directly: `activeKey` is a binding on
        // `active` and may not have re-evaluated yet inside this handler, so
        // the Clipboard section never reloaded and always read "Nothing
        // copied yet" (QA 2026-11-20).
        const k = root.sections[root.active] ? root.sections[root.active].key : "";
        if (k === "clipboard") clip.reload();
        else if (k === "system") { profile.reload(); disks.reload(); }
    }
}
