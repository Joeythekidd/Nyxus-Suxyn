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
// ICONS: every icon is a SYSTEM glyph named by its house name (SetIcons.js names): the glyph alone at
// 20 px or less, the disc with the look's ring above (grammar 9c2 / 9d / 9c3). T-0133: a small glyph
// that nyxus-4k draws is the theme's one-colour twin (component Glyph below, outlines from LookIcons);
// every other one is SetGlyph from the house set. No file path is loaded here. Each state has its own drawing (muted is not unmuted, the microphone is not
// the speaker, a network shows its own strength); a Quick tile for a feature draws the feature (Do Not
// Disturb the struck bell, Mute the struck speaker) and its lit ground says on / off.
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Io

Item {
    id: fly
    width: Theme.wFlyout

    property var host: null
    property bool floorOn: false
    // which section is opened in place: "" | "sound" | "network" | "bluetooth" | "clipboard" | "capture"
    property string opened: ""
    // Bluetooth list: the collapsed "Saved devices" line and the distant devices open only on request, and
    // close again every time the list opens (not remembered)
    property bool btSavedOpen: false
    property bool btShowDistant: false
    property string btForgetAsk: ""        // saved device waiting for "Yes, forget"

    // PRP-0490 / T-0309: nothing reads /proc unless somebody is looking at the numbers.
    // Bind Sys.vitalsActive while the flyout is open/visible so LinkCard Throughput
    // (Sys.netText / Sys.histNet) populates immediately without opening Start first.
    Binding {
        target: Sys
        property: "vitalsActive"
        value: true
        when: fly.host && fly.host.expanded !== undefined ? Boolean(fly.host.expanded) : fly.visible
    }

    readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
    // The flyout draws SYSTEM controls, so every icon is a SetGlyph from the house set. The names below
    // are SetIcons.js names (or the aliases it keeps for this card: "dnd" = bell-off, "vol-*" = sound-*,
    // "airplane" = the plane, "camera" = cam ...); none is mapped here, so a name that means nothing is
    // logged by SetGlyph ("unknown name") instead of quietly drawing something else.

    // ── what the host is asked, guarded so the card also draws with no host (the harness) ──
    function h(name, fallback) { return (fly.host && fly.host[name] !== undefined) ? fly.host[name] : fallback; }
    function collapse() { if (fly.host && fly.host.collapse) fly.host.collapse(); }
    // The clipboard section works through the Clipboard app's own helper: Clear and Delete take the picture previews with
    // them, and a failure is said instead of only logged.
    readonly property string clipIo: Quickshell.shellPath("clip-io.py")
    property bool clipKnown: false
    property bool clipPaused: false
    function clipFailed(what, why) {
        console.warn("[FlyCard] clipboard: " + what + ": " + why);
        Quickshell.execDetached(["notify-send", "-a", "Clipboard", what]);
    }
    function clipDo(args, failed) {
        var after = function () {
            if (args[0] !== "paste" && args[0] !== "copy" && fly.host && fly.host.clipReload) fly.host.clipReload();
            if (args[0] === "recording") clipState.running = true;
        };
        Run.cmd(["python3", fly.clipIo].concat(args), after, function (why) {
            fly.clipFailed(failed, why);
            after();
        });
    }
    Process {
        id: clipState
        running: false
        command: ["python3", fly.clipIo, "recording"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { fly.clipPaused = JSON.parse(String(this.text)).recording !== true; fly.clipKnown = true; } catch (e) { fly.clipKnown = false; }
            }
        }
    }
    // Stored account display name (Welcome / SettingsStore), falling back to the
    // host's OS login name when unset or blank.
    readonly property string displayName: {
        const saved = SettingsStore.stringValue("account_display_name", "").trim();
        if (saved.length > 0) return saved;
        const login = String(fly.h("userName", "") || "").trim();
        return login.length > 0 ? login : "";
    }
    // ROSE: rows bleed past the column and their chips sit ON its edges, so the small print (sub-labels, links, notes) does
    // too; today's rows keep their s4 inset
    readonly property int inX: Theme.rose ? 0 : Theme.s4
    readonly property int inSlot: Theme.rose ? 0 : Theme.s6      // a text action or a status chip in a row's slot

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
        // P1-T11: the notifications list scrolls in its own box, so the keys walk THROUGH it: while the whole box is in view
        // and has more that way, a step scrolls the list; then the flyout again. (Home / End are the flyout's.)
        // A PAGE is 0.8 of the flyout, which is two or three times the box. Two rules keep it from skipping notifications
        // (Stage 1, verifier-sonnet-2, 12-18: Page Down showed 5 of 24; the rules and their numbers are that review's):
        //   1. inside the list a step is never more than 0.8 of the BOX, so each page overlaps the last;
        //   2. a flyout step never jumps over the stretch where the whole box is in view while the list still has more
        //      that way: it stops at the far end of that stretch, and the next press goes into the list.
        var target = fl.contentY + dy;
        if (Math.abs(dy) < 1e8 && fly.notifOverflow && notifView.visible
                && (dy > 0 ? nfl.contentY < nfl.contentHeight - nfl.height - 0.5 : nfl.contentY > 0.5)) {
            var top = notifView.mapToItem(fl.contentItem, 0, 0).y;
            var lo = top + notifView.height - fl.height, hi = top;          // the flyout positions with the whole box in view
            if (fl.contentY >= lo - 0.5 && fl.contentY <= hi + 0.5) {
                var step = (dy > 0 ? 1 : -1) * Math.min(Math.abs(dy), nfl.height * 0.8);
                nfl.contentY = Math.max(0, Math.min(Math.max(0, nfl.contentHeight - nfl.height), nfl.contentY + step));
                return;
            }
            if (dy > 0 && fl.contentY < lo && target > hi) target = hi;
            if (dy < 0 && fl.contentY > hi && target < lo) target = lo;
        }
        fl.contentY = Math.max(0, Math.min(Math.max(0, fl.contentHeight - fl.height), target));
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
        Sys.btSetScanning(fly.opened === "bluetooth", "flyout");
        fly.btSavedOpen = false;
        fly.btShowDistant = false;
        fly.btForgetAsk = "";
        if (fly.opened === "clipboard" && fly.host && fly.host.clipReload) fly.host.clipReload();
        if (fly.opened === "clipboard") clipState.running = true;
        // leaving the clipboard section ends a pending "Clear all? Again" (it can only act while open)
        if (fly.opened !== "clipboard" && fly.armedPower === "clip-wipe") fly.disarmPower();
    }

    // ── signal strength → the right arc icon (wifi-0 = on, no arc lit: not connected) ──
    function wifiIcon(net) {
        if (!net) return "wifi-0";
        var p = Sys.wifiPct(net);
        return p >= 78 ? "wifi-4" : p >= 55 ? "wifi-3" : p >= 30 ? "wifi-2" : p >= 1 ? "wifi-1" : "wifi-0";
    }
    // the network this machine is on now (null when none): its strength is the Wi-Fi tile's and row's picture
    readonly property var wifiNow: {
        const a = Sys.wifiNetworks || [];
        for (let i = 0; i < a.length; i++) if (a[i] && a[i].connected) return a[i];
        return null;
    }
    // T-0133: on with nothing joined is its own sign ("wifi-none": the fan dimmed and a cross, as on the bar), so it is
    // not taken for a network without signal. The house set has no such name: Glyph draws "wifi-0" for it there.
    readonly property string wifiStateIcon: !Sys.wifiOn ? "wifi-off" : fly.wifiNow ? fly.wifiIcon(fly.wifiNow) : "wifi-none"
    // the output the sound goes to now. The same node object on the machine; by id, else by name, where a
    // list hands back copies (so the mark can never silently vanish)
    function isActiveSink(n) {
        const c = Sys.sink;
        if (!c || !n) return false;
        if (c === n) return true;
        if (c.id !== undefined && n.id !== undefined) return c.id === n.id;
        return c.name !== undefined && c.name === n.name;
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
    // A tile draws the STATE it is in, as the signs beside it do: Wi-Fi its strength or off, Bluetooth on / off,
    // the microphone on / off. Do Not Disturb is the plain bell and Mute the plain speaker while off, and the
    // struck one only while on (T-0165: a struck sign on a tile that is off read as "muted").
    // (The volume glyph beside the slider is not a tile: it draws the speaker's level, struck when muted.)
    function tileIcon(k) {
        switch (k) {
        case "wifi": return fly.wifiStateIcon;
        case "bluetooth": return Sys.btOn ? "bt" : "bt-off";
        case "dnd": return Sys.dnd ? "dnd" : "bell";
        case "nightlight": return "night";
        case "mute": return Sys.muted ? "vol-muted" : "vol-high";
        case "mic": return Sys.micMuted ? "mic-off" : "mic";
        case "airplane": return "airplane";
        case "keepawake": return "awake";
        case "vpn": return "vpn";
        case "hotspot": return "broadcast";
        case "nearby": return "share";
        case "access": return "access";
        case "project": return "screen";
        }
        return "check";
    }

    // ── what a quick tile says about the thing it switches: the live detail, not just on / off ──
    function btBatt() {
        if (!Sys.btOn || !fly.btFirst || !fly.host || !fly.host.btBattery) return "";
        return fly.host.btBattery(fly.btFirst);
    }
    function tileState(k) {
        switch (k) {
        // a computer without Wi-Fi that is on a cable is not "Not connected"
        case "wifi": return !Sys.hasWifi && Sys.netKind === "wired" && !NetWatch.portal ? qsTr("Wired") : !Sys.wifiOn ? qsTr("Off") : (NetWatch.portal ? qsTr("Sign in") : (Sys.wifiConnected ? Sys.wifiName : qsTr("Not connected")));
        case "bluetooth": return !Sys.btOn ? qsTr("Off") : (fly.btFirst ? Sys.btLabel(fly.btFirst) : qsTr("Nothing connected"));
        case "dnd": return Sys.dnd ? (Sys.modeHold ? (fly.notifCount > 0 ? qsTr("%1 · %2 held").arg(Sys.modeShort).arg(fly.notifCount) : qsTr("%1 · quiet").arg(Sys.modeShort)) : (fly.notifCount > 0 ? qsTr("On · %1 held").arg(fly.notifCount) : qsTr("On · quiet"))) : qsTr("Off");
        case "mute": return Sys.muted ? qsTr("Muted") : qsTr("Sound on");
        }
        return fly.host ? fly.host.tileSub(k) : "";
    }
    function tileBadge(k) {
        switch (k) {
        case "wifi": return (Sys.wifiOn && fly.wifiNow) ? Sys.wifiPct(fly.wifiNow) + "%" : "";
        case "bluetooth": return fly.btBatt();
        case "dnd": return (!Sys.dnd && fly.notifCount > 0) ? String(fly.notifCount) : "";
        case "mute": return Math.round(Sys.volume * 100) + "%";
        }
        return "";
    }
    function fmtTime(sec) {
        var t = Math.max(0, Math.round(sec)), m = Math.floor(t / 60), r = t % 60;
        return m + ":" + (r < 10 ? "0" : "") + r;
    }
    readonly property string volIcon: Sys.muted ? "vol-muted" : Sys.volume < 0.34 ? "vol-low" : Sys.volume < 0.67 ? "vol-mid" : "vol-high"

    // ══ parts ═══════════════════════════════════════════════════════════════════════════════

    // text on the whole-pixel baseline grid (FxT)
    component T: Text {
        textFormat: Text.PlainText
        property bool mono: false          // a number: tabular figures (T-0253: one face, never the fixed-width one)
        color: Theme.swText
        font.family: Theme.fUi
        font.features: mono ? ({ "tnum": 1 }) : ({})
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
        Accessible.role: Accessible.StaticText
        Accessible.name: lb.text
        T { id: lbName; text: lb.text; color: Theme.swLabel
            font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold
            font.letterSpacing: 1.4; font.capitalization: Font.AllUppercase; lineHeight: 16 }
        // T-0215: the Control Board's wine line after the section's name (BoardRule): it runs to the section's action
        // where there is one and dissolves into the glass where there is none.
        BoardRule {
            x: Math.ceil(lbName.contentWidth)
            width: Math.max(0, lb.width - x - (lb.action !== "" ? Math.ceil(act.contentWidth) : 0))
            height: lb.height
            fade: lb.action === ""
        }
        T { id: act; visible: lb.action !== ""; anchors.right: parent.right
            text: lb.action; color: actHov.hovered ? Theme.swText : Theme.swBody
            font.pixelSize: Theme.tCaption; lineHeight: 16
            HoverHandler { id: actHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: lb.actionTapped() } }
    }
    // a system glyph from the house set (SetGlyph): ring-less at 20 px or less, the disc with the look's ring
    // above. 16 px unless asked; ink Theme.swBase (the house ink) unless a call site asks for another token
    // T-0133: where nyxus-4k draws the sign (Wi-Fi and its strength, Bluetooth, the speaker's level, the
    // microphone, the bell, brightness, the battery, the player's and the power buttons) the small glyph is the
    // theme's one-colour twin, filled in the same ink the house glyph took, so nothing on the card gains a hue.
    // A name the theme does not draw, and every size above Theme.iconSmallMax (the disc), is SetGlyph as before; so is
    // every glyph on the Magma look, where LookIcons hands out no twin.
    // T-0165: a sign that stands for a thing or a state (Wi-Fi, Bluetooth, the speaker, the microphone, the bell,
    // brightness, the battery) is in the theme's own strong colours, the same sign and the same colours as on the bar:
    // LookIcons.Sign paints both. The glyphs of buttons (the player, the power row, search) are controls and keep the
    // card's ink; so does a sign on a coloured fill (`plain`), and every sign with "White app icons" on.
    component Glyph: Item {
        id: gl
        property string name: "gear"
        property int size: 16
        property color color: Theme.mxBleed ? Theme.mbT1 : Theme.swBase
        // the theme's name of the sign (LookIcons), or "" for the house glyph; a call site may hand in its own (the battery's level)
        property string sign: gl.size <= Theme.iconSmallMax ? LookIcons.signName(gl.name) : ""
        property bool plain: false      // on a filled or coloured button: the ink that reads there
        property bool lit: false        // the pointer is on it
        readonly property bool twin: gl.sign !== "" && LookIcons.sign(gl.sign) !== null
        implicitWidth: size; implicitHeight: size
        width: size; height: size
        Component { id: glTwin; LookIcons.Sign { box: gl.size; name: gl.sign; ink: gl.color; plain: gl.plain; lit: gl.lit } }
        Component { id: glHouse; SetGlyph { name: gl.name === "wifi-none" ? "wifi-0" : gl.name; size: gl.size; color: gl.color } }
        Loader { sourceComponent: gl.twin ? glTwin : glHouse }
    }
    // the switch (FxToggle)
    component Toggle: SmoothRect {
        id: t
        property bool on: false
        signal toggled()
        width: 40; height: 24; radius: 12
        MbSwitch { visible: Theme.mxBleed; y: 1; on: t.on; hovered: tHov.hovered || t.rowHot; focused: t.activeFocus }
        color: Theme.mxBleed ? "transparent" : Theme.rose ? "transparent" : (t.on ? Theme.soften(Theme.accent, Theme.aBorder) : Theme.soften(Theme.swText, Theme.aWash))
        border.width: Theme.rose || Theme.mxBleed ? 0 : 1; border.color: t.on ? Theme.soften(Theme.weave, 0.85) : Theme.soften(Theme.swText, Theme.aWash)
        Behavior on color { ColorAnimation { duration: Theme.durQuick } }
        // ROSE (PORT.md 3.2): a well with the rim at .56 + .44 * rim; ON = the light rising + lip + a small spill.
        // Hovering the switch OR its row wakes the rim (the row is the slot's parent's parent).
        readonly property bool rowHot: !!(t.parent && t.parent.parent && t.parent.parent.hot === true)
        Loader { active: Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
            sourceComponent: RimLight { mx: Theme.mx; radius: 12; well: true; small: true; rimFloor: 0.56; spill: 0.55
                on: t.on; hot: tHov.hovered || t.rowHot
                mxEdge: tHov.hovered || t.rowHot ? 0.24 : 0.13 } }   // 2e: OFF reads as a track on the glass (as SetSwitch)
        Loader { active: !Theme.mxBleed; visible: active; width: 16; height: 16; y: 4; x: t.on ? parent.width - width - 4 : 4
            sourceComponent: SmoothRect {
                radius: 8;
                color: Theme.rose ? "transparent" : (t.on ? Theme.swText : Theme.swBody)
                Behavior on x { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveSnap } }
                // ROSE knob: off a cool pearl, on white -> lavender, lit from 30 % down, with a fine ink ring
                // 12-11 CRYSTAL: the knob is the clear sapphire crystal (catches the cream light when ON)
                CrystalCap { visible: Theme.rose && Theme.threeBlacks; anchors.fill: parent; radius: 8; on: t.on; hot: tHov.hovered || t.rowHot }
                Rectangle { visible: Theme.rose && !Theme.threeBlacks; anchors.fill: parent; anchors.margins: -1; radius: 9; color: Theme.soften(Theme.roseInk, t.on ? 0.70 : 0.55) }
                Rectangle { visible: Theme.rose && !Theme.threeBlacks; anchors.fill: parent; radius: 8; antialiasing: true
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: t.on ? Theme.roseWhite : Theme.roseKnobTop }
                        GradientStop { position: 0.3; color: t.on ? Theme.roseWhite : Theme.roseKnobTop }
                        GradientStop { position: 1.0; color: t.on ? Theme.rosePearl : Theme.roseKnobFoot } } }
            } }
        activeFocusOnTab: true
        Accessible.role: Accessible.CheckBox
        Accessible.name: Theme.a11yLabel(t)
        Accessible.checkable: true
        Accessible.checked: t.on
        Accessible.focusable: true
        Accessible.onToggleAction: t.toggled()
        Accessible.onPressAction: t.toggled()
        Keys.onSpacePressed: t.toggled()
        Keys.onReturnPressed: t.toggled()
        Keys.onEnterPressed: t.toggled()
        Loader { active: t.activeFocus && !Theme.mxBleed; visible: active; anchors.fill: parent; anchors.margins: Theme.rose ? -2 - Theme.focusW : -3
            sourceComponent: SmoothRect { radius: Theme.rose ? 12 + 2 + Theme.focusW : 15; color: "transparent"
                border.width: Theme.focusW; border.color: Theme.rose ? Theme.weaveGlow : Theme.soften(Theme.tokenAccentInteractive, Theme.focusA) } }
        HoverHandler { id: tHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: t.toggled() }
    }
    // the slider bar (FxBar with its knob): drag, click, arrow keys (NOT wheel: the wheel scrolls the panel).
    // ONE-WAY: `value` is what the system says and is never written back from here. While the knob is
    // held the bar shows the pointer's own position (`held`), so the knob can not fight the hand.
    // LIVE: while it is held the position is also SENT (`moved`) as it changes, at most once per 60 ms
    // (`live`), so the sound and the backlight follow the hand during the drag, as they did before
    // b746134; the last position is sent on release if the timer has not sent it yet. A click
    // or an arrow key is a whole gesture of its own and is sent at once. (The bar before b746134
    // sent on every pixel and drew `value` back from Sys, which made the knob chase itself; the one-way
    // display stays, only the sending is live.)
    component Bar: Item {
        id: b
        property real value: 0.5
        property bool dragging: false
        property real held: 0
        property real sent: -1              // the last position sent during this drag (-1: none yet)
        readonly property real shown: b.dragging ? b.held : b.value
        signal moved(real v)
        height: 16
        function send() { if (b.held !== b.sent) { b.sent = b.held; b.moved(b.held); } }
        Timer { id: live; interval: 60; repeat: true; running: b.dragging; onTriggered: b.send() }
        function clamp(v) { return Math.max(0, Math.min(1, v)); }
        function fromX(px) { return b.clamp((px - 8) / Math.max(1, b.width - 16)); }
        Item {
            id: groove
            y: 4; width: parent.width; height: 8
            Loader { active: !Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
                sourceComponent: SmoothRect { radius: 4; color: Theme.soften(Theme.void_, Theme.aFocus)
                    border.width: 1; border.color: Theme.soften(Theme.swText, Theme.aFaint) } }
            Loader { active: !Theme.rose && !Theme.mxBleed; visible: active; x: 1; y: 1; width: Math.round(Math.max(parent.height - 2, (parent.width - 2) * b.shown)); height: parent.height - 2
                sourceComponent: Rectangle {
                    antialiasing: true
                    radius: height / 2
                    gradient: Gradient { orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Theme.lookLayer[3] }
                        GradientStop { position: 1; color: Theme.weaveGlow } }
                } }
            // ROSE (PORT.md 3.3 slider): the carved groove, the ramp across the fill to the thumb, a lit tip
            MbBar { visible: Theme.mxBleed; anchors.fill: parent; value: b.shown; knob: false }
            Loader { active: Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
                sourceComponent: RoseGroove { mx: Theme.mx; slider: true
                    fillW: Math.round(Math.min(b.width - 8, Math.max(0, b.width * b.shown - 8))) + 8 } }
            // THEME ROLLOUT 12-11: a warm hairline names the empty groove on the plum glass (the master well's shade line vanishes there)
            Rectangle { visible: Theme.rose && Theme.mx && !Theme.mxBleed; anchors.fill: parent; radius: height / 2; antialiasing: true; color: "transparent"; border.width: 1
                border.color: Theme.mxA(Theme.mxWarm, 0.12) }
        }
        Item { visible: Theme.mxBleed; y: 0; width: 16; height: 16
            x: Math.round(Math.min(b.width - width, Math.max(0, b.width * b.shown - width / 2)))
            Rectangle { anchors.centerIn: parent; width: (bHov.hovered || b.dragging ? 12 : 10) + 6; height: width; radius: width / 2; color: Theme.mbK0; antialiasing: true }
            Rectangle { anchors.centerIn: parent; width: bHov.hovered || b.dragging ? 12 : 10; height: width; radius: width / 2; color: Theme.mbW; antialiasing: true }
            FocusRing { active: b.activeFocus; anchors.centerIn: parent; width: 24; height: 24; radius: 12 } }      // T-0187: the one outline
        Loader { active: !Theme.rose && !Theme.mxBleed; visible: active; width: 16; height: 16; y: 0; x: Math.round(Math.min(b.width - width, Math.max(0, b.width * b.shown - width / 2)))
            sourceComponent: SmoothRect { radius: 8;
                color: Theme.swText; border.width: 1; border.color: (bHov.hovered || b.dragging || b.activeFocus) ? Theme.weaveGlow : Theme.weave } }
        Loader { active: Theme.rose && !Theme.mxBleed; visible: active; y: 0; x: Math.round(Math.min(b.width - width, Math.max(0, b.width * b.shown - width / 2)))
            sourceComponent: RosePearl {
                hot: bHov.hovered || b.activeFocus; held: b.dragging } }
        HoverHandler { id: bHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: function (pt) { b.moved(b.fromX(pt.position.x)); } }
        DragHandler { id: bDrag; target: null; yAxis.enabled: false
            onActiveChanged: {
                if (active) { b.held = b.fromX(centroid.position.x); b.sent = -1; b.dragging = true; }
                else if (b.dragging) { b.send(); b.dragging = false; b.sent = -1; }
            }
            onCentroidChanged: if (active) b.held = b.fromX(centroid.position.x) }
        // no WheelHandler: a wheel / trackpad scroll over a slider must scroll the panel, never move the slider
        activeFocusOnTab: true
        Accessible.role: Accessible.Slider
        Accessible.name: Theme.a11yLabel(b)
        Accessible.description: Math.round(b.value * 100) + "%"
        Accessible.focusable: true
        Accessible.onIncreaseAction: b.moved(b.clamp(b.value + 0.02))
        Accessible.onDecreaseAction: b.moved(b.clamp(b.value - 0.02))
        Keys.onLeftPressed:  b.moved(b.clamp(b.value - 0.02))
        Keys.onRightPressed: b.moved(b.clamp(b.value + 0.02))
        // Phase 10: the rest of a real slider's keys — Up/Down step like Left/Right, Page Up/Down
        // move 10 %, Home/End go to 0 / 100 %.
        Keys.onUpPressed:    b.moved(b.clamp(b.value + 0.02))
        Keys.onDownPressed:  b.moved(b.clamp(b.value - 0.02))
        Keys.onPressed: function (e) {
            if (e.key === Qt.Key_PageUp) { b.moved(b.clamp(b.value + 0.10)); e.accepted = true; }
            else if (e.key === Qt.Key_PageDown) { b.moved(b.clamp(b.value - 0.10)); e.accepted = true; }
            else if (e.key === Qt.Key_Home) { b.moved(0); e.accepted = true; }
            else if (e.key === Qt.Key_End) { b.moved(1); e.accepted = true; }
        }
    }
    // a slider line of SOUND & LIGHT: glyph, bar, mono readout
    component SliderLine: Item {
        id: sl
        property string icon: ""
        // whose level this is, for a line the icon alone cannot name (a per-app volume under "Playing now")
        property string who: ""
        // B7: a slider line has an icon, not a title: the screen reader says what the icon is.
        // P1-A11y1: the lines are drawn with the STATE glyphs (vol-low / vol-mid / vol-high / vol-muted, bright),
        // which the old exact-name map never matched, so Orca read "vol-mid" and "bright". Matched by family now.
        readonly property bool muted: sl.icon === "vol-muted"
        readonly property string kind: /^(vol|sound|speaker)/.test(sl.icon) ? qsTr("Volume")
                                       : /^(bright|sun)/.test(sl.icon) ? qsTr("Brightness")
                                       : /^mic/.test(sl.icon) ? qsTr("Microphone") : sl.icon
        readonly property string label: sl.who !== "" ? qsTr("%1 for %2").arg(sl.kind).arg(sl.who) : sl.kind
        property real value: 0
        property string readout: Math.round(sbar.shown * 100) + "%"
        readonly property bool dragging: sbar.dragging
        readonly property real shown: sbar.shown
        property bool iconTaps: false
        signal moved(real v)
        signal iconTapped()
        width: col.width; height: 36
        Glyph { id: slGlyph; y: 10; name: sl.icon; color: (slIc.hovered || slGlyph.activeFocus) && sl.iconTaps ? Theme.swText : Theme.swBody
            lit: (slIc.hovered || slGlyph.activeFocus) && sl.iconTaps
            HoverHandler { id: slIc; enabled: sl.iconTaps; cursorShape: Qt.PointingHandCursor }
            TapHandler { enabled: sl.iconTaps; onTapped: sl.iconTapped() }
            // the tappable glyph is the mute button: on the Tab chain and named for Orca only when it acts
            FocusRing { anchors.fill: parent; anchors.margins: -4; radius: Theme.r1; active: slGlyph.activeFocus }
            activeFocusOnTab: sl.iconTaps
            Accessible.ignored: !sl.iconTaps
            Accessible.role: Accessible.Button
            Accessible.name: sl.who !== "" ? (sl.muted ? qsTr("Unmute %1").arg(sl.who) : qsTr("Mute %1").arg(sl.who))
                                           : (sl.muted ? qsTr("Unmute") : qsTr("Mute"))
            Accessible.focusable: sl.iconTaps
            Accessible.onPressAction: if (sl.iconTaps) sl.iconTapped()
            Keys.onSpacePressed: if (sl.iconTaps) sl.iconTapped()
            Keys.onReturnPressed: if (sl.iconTaps) sl.iconTapped()
            Keys.onEnterPressed: if (sl.iconTaps) sl.iconTapped() }
        Bar { id: sbar; x: 32; y: 10; width: parent.width - 32 - 48; value: sl.value; onMoved: function (v) { sl.moved(v); } }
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
        property bool empty: false            // ROSE: an empty state ("No new notifications"): the icon chip drawn as a well
        property var menuRows: null           // function returning context-menu rows, or null
        property int rowH: sub !== "" ? 56 : 44
        // how far the control in the slot stands from the row's right edge: s4 for a switch (as
        // approved), s6 for a text action, so it ends where the trailing labels end
        // (ROSE, PORT.md 3.6: the row bleeds 8 px past the column, so the chip, the labels and the switch sit ON
        // the column's edges: inset 0)
        property int slotInset: Theme.rose ? 0 : Theme.s4
        signal tapped()
        signal iconTapped()
        property bool iconTaps: false
        default property alias extra: slot.data
        width: col.width; height: rowH
        readonly property bool hot: r.taps && (rHov.hovered || r.activeFocus)
        readonly property int lead: Theme.rose ? (r.icon === "" ? 0 : 28 + Theme.s4 + Theme.s1)
                                               : (r.icon === "" ? Theme.s6 : Theme.s4 + 28 + Theme.s4)
        readonly property int bleed: Theme.rose ? Theme.s4 : 0
        MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: "none"; radius: Theme.r2; hover: r.hot && !r.current; wear: false; feather: Theme.mbRow; focused: r.activeFocus; strength: rTap.pressed ? 1 : 0.9
            MbPool { visible: r.current; anchors.fill: parent; kind: "deep"; radius: Theme.r2; wear: false; feather: Theme.mbRow; reading: false } }
        Loader { active: !Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
            sourceComponent: SmoothRect {
                radius: Theme.r2
                color: r.hot ? Theme.soften(r.danger ? Theme.dangerMi : Theme.accent, Theme.gVeil) : "transparent"
                border.width: r.hot ? 1 : 0; border.color: Theme.soften(Theme.uiSeam, Theme.aBorder)
                Behavior on color { ColorAnimation { duration: Theme.durQuick; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
            } }
        // the house hover (wash + 1 px sheen over Theme.durHover) and press dim, as every row and tile
        Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent; anchors.leftMargin: -r.bleed; anchors.rightMargin: -r.bleed
            sourceComponent: HoverWash {
                radius: Theme.rose ? Theme.rPlate : Theme.r2; rose: Theme.rose
                hovered: r.taps && (rHov.hovered || (Theme.rose && r.activeFocus)); pressed: r.taps && rTap.pressed } }
        HoverHandler { id: rHov; cursorShape: r.taps ? Qt.PointingHandCursor : Qt.ArrowCursor }
        // a tap that lands on the row's own control (the switch in the slot) belongs to that control, not to the row:
        // both handlers fire for one click, so a switch row (Do Not Disturb) toggled twice and did nothing
        TapHandler { id: rTap; enabled: r.taps
            onTapped: function (pt) { if (slot.width > 0 && pt.position.x >= slot.x - Theme.s2) return; r.tapped(); } }
        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: {
                var rows = r.menuRows ? r.menuRows() : [];
                if (rows && rows.length > 0) Menu.openAtPointer(rows, null, r.title, 0, 0);
            }
        }
        activeFocusOnTab: r.taps
        Accessible.role: r.taps ? Accessible.Button : Accessible.ListItem
        Accessible.name: r.sub !== "" ? r.title + ", " + r.sub : r.title
        Accessible.description: r.trailing
        Accessible.focusable: r.taps
        Accessible.checkable: r.current
        Accessible.checked: r.current
        Accessible.onPressAction: if (r.taps) r.tapped()
        // one key press is one tap: a held key's repeats are dropped (a held Enter must never answer the
        // question its first press asked on a danger row, nor flip a switch row back and forth)
        function keyTap(e) { e.accepted = true; if (r.taps && !e.isAutoRepeat) r.tapped(); }
        Keys.onReturnPressed: function (e) { r.keyTap(e); }
        Keys.onEnterPressed:  function (e) { r.keyTap(e); }
        Keys.onSpacePressed:  function (e) { r.keyTap(e); }
        Keys.onMenuPressed: { var rows = r.menuRows ? r.menuRows() : []; if (rows && rows.length > 0) Menu.openAtPointer(rows, null, r.title, 0, 0); }
        Loader { active: r.icon !== "" && !Theme.rose && !Theme.mxBleed; visible: active; x: Theme.s4; y: Math.round((r.height - 28) / 2)
            sourceComponent: Glyph {
                name: r.icon; size: 28
                HoverHandler { enabled: r.iconTaps; cursorShape: Qt.PointingHandCursor }
                TapHandler { enabled: r.iconTaps; onTapped: r.iconTapped() }
            } }
        // ROSE (PORT.md 3.6): the row's icon is THE icon chip (decision #95) in the rose tint; a blush ring on hover.
        // An empty state's chip is a well with a dim glyph.
        MbPool { visible: Theme.mxBleed && r.icon !== ""; x: 0; y: Math.round((r.height - 28) / 2); width: 28; height: 28; kind: "chip"; radius: 9; wear: false
            Glyph { anchors.centerIn: parent; name: r.icon; size: 16; color: r.empty ? Theme.mbT3 : Theme.mbW }
            HoverHandler { enabled: r.iconTaps; cursorShape: Qt.PointingHandCursor }
            TapHandler { enabled: r.iconTaps; onTapped: r.iconTapped() } }
        MbDot { visible: Theme.mxBleed && r.current; x: r.width - 5 - (slot.width > 0 ? slot.width + Theme.s6 : (trail.visible ? trail.width + Theme.s6 : Theme.s4)); y: Math.round((r.height - 5) / 2) }
        Loader { active: r.icon !== "" && Theme.rose && !r.empty && !Theme.mxBleed; visible: active; x: 0; y: Math.round((r.height - 28) / 2)
            sourceComponent: IconChip { mx: Theme.mx; matte: true;
                size: 28; inset: 0
                glyph: Theme.rose && !r.empty ? r.icon : ""
                hot: r.hot || r.current; tone: r.current ? Theme.weaveGlow : Theme.roseBlush      // the one in use wears copper
                HoverHandler { enabled: r.iconTaps; cursorShape: Qt.PointingHandCursor }
                TapHandler { enabled: r.iconTaps; onTapped: r.iconTapped() }
            } }
        Item {
            visible: r.icon !== "" && Theme.rose && r.empty && !Theme.mxBleed
            x: 0; y: Math.round((r.height - 28) / 2); width: 28; height: 28
            CutRectFine { anchors.fill: parent; radius: Math.round(28 * Theme.chipRadiusK)
                gradTop: Theme.wellTop; gradMid: Theme.wellTop; gradFoot: Theme.wellFoot
                borderWidth: 1; borderColor: Theme.roseEdgeCool }
            Glyph { anchors.centerIn: parent; name: r.icon; size: 16; color: Theme.swLabel }
        }
        Column {
            x: r.lead; y: Math.round((r.height - height) / 2)
            width: r.width - x - (slot.width > 0 ? slot.width + Theme.s6 : (trail.visible ? trail.width + Theme.s6 + (Theme.rose ? 0 : Theme.s4) : (Theme.rose ? 0 : Theme.s6)))
            T { width: parent.width; text: r.title; elide: Text.ElideRight; lineHeight: 20
                color: Theme.mxBleed ? (r.empty ? Theme.mbT3 : Theme.mbW) : r.danger && r.hot ? Theme.dangerMi : (Theme.rose && r.empty ? Theme.swLabel : Theme.swText) }
            T { visible: r.sub !== ""; width: parent.width; text: r.sub; elide: Text.ElideRight; color: Theme.mxBleed ? Theme.mbT3 : Theme.swBody
                font.pixelSize: Theme.tCaption; lineHeight: 14 }
        }
        T { id: trail; visible: r.trailing !== "" && slot.children.length === 0
            x: r.width - width - (Theme.rose ? 0 : Theme.s6); y: Math.round((r.height - height) / 2)
            text: r.trailing; color: Theme.mxBleed ? (r.hot ? Theme.mbW : Theme.mbT2) : Theme.rose && r.hot ? Theme.swText : Theme.swBody; font.pixelSize: Theme.tLabel; lineHeight: 16 }
        Item { id: slot; x: r.width - width - r.slotInset; y: Math.round((r.height - height) / 2)
            width: childrenRect.width; height: childrenRect.height }
        Loader { active: r.activeFocus && !Theme.mxBleed; visible: active; anchors.fill: parent; anchors.leftMargin: -r.bleed - (Theme.rose ? 2 + Theme.focusW : 0); anchors.rightMargin: anchors.leftMargin; anchors.topMargin: Theme.rose ? -2 - Theme.focusW : 0; anchors.bottomMargin: anchors.topMargin
            sourceComponent: SmoothRect {
                radius: Theme.rose ? Theme.rPlate + 2 + Theme.focusW : Theme.r2; color: "transparent"
                border.width: Theme.focusW; border.color: Theme.rose ? Theme.weaveGlow : Theme.soften(Theme.tokenAccentInteractive, Theme.focusA) } }
    }
    // a small text action inside a row or under a list ("Disconnect", "Rescan")
    component Link: T {
        id: lk
        property bool danger: false
        signal tapped()
        color: Theme.mxBleed ? (lkHov.hovered ? Theme.mbW : Theme.mbT2) : lkHov.hovered ? (lk.danger ? Theme.dangerMi : (Theme.rose ? Theme.roseWhite : Theme.swText)) : Theme.swBody
        font.pixelSize: Theme.tLabel; lineHeight: 20
        // ROSE (PORT.md 3.6): a link is white on hover with a 1 px blush underline 3 px under the text
        Rectangle { visible: Theme.rose && !lk.danger && !Theme.mxBleed; x: 0; width: Math.ceil(lk.contentWidth); height: 1
            y: Math.round(lk.baselineOffset) + 3; color: Theme.soften(Theme.roseBlush, 0.75)
            opacity: lkHov.hovered || lk.activeFocus ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.durHover; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } } }
        HoverHandler { id: lkHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: lk.tapped() }
        activeFocusOnTab: true
        Accessible.role: Accessible.Link
        Accessible.name: lk.text
        Accessible.onPressAction: lk.tapped()
        Keys.onReturnPressed: lk.tapped()
        Keys.onSpacePressed: lk.tapped()
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 1 } height: 1
            visible: lk.activeFocus && !Theme.rose; color: Theme.accent }
    }
    // a sub-label inside an opened section ("Saved", "Nearby")
    component SubLabel: T {
        color: Theme.swLabel; font.pixelSize: Theme.tCaption; lineHeight: 20; leftPadding: fly.inX
        font.letterSpacing: 1.0; font.capitalization: Font.AllUppercase
    }
    // four rising bars: how well the radio hears a nearby device (BtModel.signal), quiet when unknown
    component SignalBars: Item {
        id: sbars
        property int bars: 0
        width: 18; height: 13
        Accessible.role: Accessible.Indicator
        Accessible.name: qsTr("Signal %1 of 4").arg(sbars.bars)
        Repeater { model: 4
            Rectangle { required property int index
                x: index * 5; width: 3; radius: 1
                height: 4 + index * 3; y: sbars.height - height
                color: index < sbars.bars ? Theme.swText : Theme.soften(Theme.swLabel, 0.35) } }
    }
    // a quick tile (FxChip): tap toggles, right-click arranges
    component Chip: SmoothRect {
        id: c
        property string key: ""
        property string icon: ""
        property string label: ""
        property string state: ""
        property string stateFull: ""         // the unabbreviated state, for the accessible description
        property string badge: ""             // a live figure top right (signal %, battery, held count)
        property bool on: false
        signal tapped()
        signal contextRequested()
        radius: Theme.rose ? Theme.rPlate : Theme.r2
        MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: c.on ? "deep" : (Theme.glassRich ? "soft" : "tile"); plain: false; radius: Theme.r2; hover: cHov.hovered; focused: c.activeFocus; wear: false; strength: cTap.pressed ? 1 : 0.92
            MbDot { visible: c.on; x: parent.width - 5 - Theme.s4; y: Theme.s4 + 8; z: 2 } }
        // the ground says the STATE (lit = the look's accent); hover and press are HoverWash's, the same on a
        // lit and an unlit tile: a wash and a 1 px sheen in over Theme.durHover, a dim while pressed
        // ROSE (#97, PORT.md 3.1): the plate is RimLight (rest = the rim, hover = the rim wakes, on = the light
        // rises from the foot); press sinks the whole tile 1 px
        color: Theme.mxBleed ? "transparent" : Theme.rose ? "transparent" : (c.on ? Theme.soften(Theme.accent, Theme.aHover) : Theme.soften(Theme.swText, Theme.aFaint))
        border.width: Theme.rose || Theme.mxBleed ? 0 : 1; border.color: c.on ? Theme.soften(Theme.weave, 0.80) : Theme.soften(Theme.swText, Theme.aWash)
        Behavior on color { ColorAnimation { duration: Theme.durQuick; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
        readonly property bool roseLit: Theme.rose && (c.on || cHov.hovered)
        transform: Translate { y: Theme.rose && cTap.pressed ? 1 : 0 }
        Loader { active: Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
            sourceComponent: RimLight { mx: Theme.mx; radius: Theme.rPlate; on: c.on; hot: cHov.hovered; pressed: cTap.pressed } }
        Loader { active: !Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
            sourceComponent: HoverWash { radius: c.radius; hovered: cHov.hovered; pressed: cTap.pressed } }
        Glyph { x: Theme.s4 + Theme.s2; y: Theme.s4 + Theme.s2; size: 20; name: c.icon
            plain: c.on && !Theme.mxBleed      // a lit tile is a coloured fill there: the ink that reads on it
            lit: cHov.hovered
            color: Theme.mxBleed ? Theme.mbW : Theme.rose ? (c.roseLit ? Theme.roseWhite : Theme.swBody) : Theme.swBase
            Behavior on color { enabled: Theme.rose && !Theme.mxBleed; ColorAnimation { duration: Theme.durHover; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } } }
        SmoothRect { visible: c.badge !== "" && !Theme.mxBleed; height: 18; width: (Theme.rose ? Math.ceil(bdg.implicitWidth) : bdg.implicitWidth) + 12; radius: 9
            x: parent.width - width - Theme.s4; y: Theme.s4 + 1
            color: Theme.rose ? Theme.roseBadgeInk : (c.on ? Theme.soften(Theme.accent, Theme.aHover) : Theme.soften(Theme.swText, Theme.aFaint))
            border.width: 1; border.color: Theme.rose ? (c.on ? Theme.soften(Theme.weaveGlow, 0.70) : Theme.soften(Theme.roseLavender, 0.20))
                                                      : Theme.soften(c.on ? Theme.uiSeam : Theme.swText, c.on ? Theme.aFocus : Theme.aWash)
            T { id: bdg; anchors.centerIn: parent; text: c.badge; mono: true; lineHeight: 14
                font.pixelSize: Theme.tCaption; color: c.on ? (Theme.rose ? Theme.roseWhite : Theme.swText) : Theme.swBody } }
        MbT { visible: Theme.mxBleed && c.badge !== ""; anchors.right: parent.right; anchors.rightMargin: Theme.s4 + (c.on ? 11 : 0); y: Theme.s4 + 4; text: c.badge; px: 10; tone: 2 }
        Column { x: Theme.s4; y: parent.height - height - Theme.s4; width: parent.width - 2 * Theme.s4
            T { width: parent.width; text: c.label; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                font.pixelSize: Theme.tLabel; font.weight: Font.Medium; lineHeight: 15
                color: Theme.mxBleed ? Theme.mbW : Theme.rose && c.on ? Theme.roseWhite : Theme.swText
                style: Theme.rose && c.on ? Text.Raised : Text.Normal; styleColor: Theme.roseShadowInk }
            T { width: parent.width; text: c.state; elide: Text.ElideRight
                color: Theme.mxBleed ? Theme.mbT3 : Theme.rose ? (c.on ? Theme.roseWhite : Theme.swLabel) : Theme.swBody
                style: Theme.rose && c.on ? Text.Raised : Text.Normal; styleColor: Theme.roseShadowInk
                font.pixelSize: Theme.tCaption; lineHeight: 13 } }
        HoverHandler { id: cHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: cTap; onTapped: c.tapped() }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: c.contextRequested() }
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: c.label
        Accessible.description: { var st = c.stateFull !== "" ? c.stateFull : c.state; return c.badge !== "" ? st + ", " + c.badge : st; }
        Accessible.checkable: true
        Accessible.checked: c.on
        Accessible.focusable: true
        Accessible.onPressAction: c.tapped()
        Keys.onReturnPressed: c.tapped()
        Keys.onEnterPressed: c.tapped()
        Keys.onSpacePressed: c.tapped()
        Keys.onMenuPressed: c.contextRequested()
        Loader { active: c.activeFocus && !Theme.mxBleed; visible: active; anchors.fill: parent; anchors.margins: Theme.rose ? -2 - Theme.focusW : 0
            sourceComponent: SmoothRect { radius: Theme.rose ? Theme.rPlate + 2 + Theme.focusW : Theme.r2
                color: "transparent"
                border.width: Theme.focusW; border.color: Theme.rose ? Theme.weaveGlow : Theme.soften(Theme.tokenAccentInteractive, Theme.focusA) } }
    }


    // a transport button: 36 px tile, glyph, the house hover
    component TBtn: SmoothRect {
        id: tb
        property string icon: ""
        property bool big: false
        property bool lit: true
        signal tapped()
        width: big ? 44 : 36; height: big ? 44 : 36; radius: big ? width / 2 : (Theme.rose ? Theme.rPlate : Theme.r2)
        color: Theme.mxBleed ? (big && tb.lit ? (tbTap.pressed ? Theme.mbT2 : tbHov.hovered ? Theme.mbT1 : Theme.mbW) : "transparent") : Theme.rose ? "transparent" : (big ? Theme.soften(Theme.accent, tbHov.hovered ? Theme.gVeil : Theme.aHover) : "transparent")
        border.width: Theme.rose || Theme.mxBleed ? 0 : (big ? 1 : 0); border.color: Theme.soften(Theme.uiSeam, Theme.aFocus)
        opacity: tb.lit ? 1 : 0.35
        // ROSE (PORT.md 3.1): the play key is a round plate, lit while it plays; prev / next are bare icons that get a
        // 40 px r 10 plate on hover. Press sinks the key 1 px.
        transform: Translate { y: Theme.rose && tbTap.pressed && tb.lit ? 1 : 0 }
        MbPool { visible: Theme.mxBleed && !tb.big; anchors.centerIn: parent; width: 36; height: 36; kind: "none"; radius: 12; hover: tbHov.hovered && tb.lit; wear: false; feather: Theme.mbRow }
        Loader { active: Theme.rose && tb.big && !Theme.mxBleed; visible: active; anchors.fill: parent
            sourceComponent: RimLight { mx: Theme.mx; radius: width / 2; playKey: true
                on: MediaSource.playing; hot: tbHov.hovered && tb.lit; pressed: tbTap.pressed && tb.lit } }
        Loader { active: Theme.rose && !tb.big && !Theme.mxBleed; visible: active; anchors.centerIn: parent; width: 40; height: 40
            sourceComponent: RimLight { mx: Theme.mx; radius: Theme.rPlate
                hot: tbHov.hovered && tb.lit; pressed: tbTap.pressed && tb.lit; spill: 0
                opacity: tbHov.hovered && tb.lit ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.durHover; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } } } }
        Accessible.role: Accessible.Button
        Accessible.name: ({ "prev": qsTr("Previous track"), "next": qsTr("Next track"), "play": qsTr("Play"), "pause": qsTr("Pause") })[tb.icon] || tb.icon
        Accessible.focusable: tb.lit
        Accessible.onPressAction: if (tb.lit) tb.tapped()
        activeFocusOnTab: tb.lit
        Keys.onReturnPressed: if (tb.lit) tb.tapped()
        Keys.onSpacePressed: if (tb.lit) tb.tapped()
        Loader { active: tb.activeFocus && !Theme.mxBleed; visible: active; anchors.fill: parent; anchors.margins: Theme.rose ? -2 - Theme.focusW : -2
            sourceComponent: SmoothRect { radius: tb.radius + (Theme.rose ? 2 + Theme.focusW : 2); color: "transparent"
                border.width: Theme.focusW; border.color: Theme.rose ? Theme.weaveGlow : Theme.soften(Theme.tokenAccentInteractive, Theme.focusA) } }
        Loader { active: !Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
            sourceComponent: HoverWash { radius: tb.radius; hovered: tbHov.hovered && tb.lit; pressed: tbTap.pressed && tb.lit } }
        Glyph { anchors.centerIn: parent; name: tb.icon; size: tb.big ? 20 : 18
            color: Theme.mxBleed ? (tb.big ? Theme.mbK0 : Theme.mbW) : Theme.rose && (tb.big || (tbHov.hovered && tb.lit)) ? Theme.roseWhite : Theme.swBase }
        HoverHandler { id: tbHov; cursorShape: tb.lit ? Qt.PointingHandCursor : Qt.ArrowCursor }
        TapHandler { id: tbTap; enabled: tb.lit; onTapped: tb.tapped() }
    }
    // the now-playing face: art, source, title / artist / album, a scrubber with elapsed and remaining,
    // and the transport (the same content as the Now Playing widget, as a control)
    component NowCard: Item {
        id: np
        width: col.width; height: 182
        readonly property real len: Number(fly.h("mpLenSec", 0))
        property real pos: 0
        Timer { interval: 1000; repeat: true; triggeredOnStart: true; running: np.visible && MediaSource.hasPlayer
            onTriggered: if (fly.host && fly.host.mpPosNow) np.pos = fly.host.mpPosNow() }
        MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: "tile"; radius: Theme.r2; wear: false }
        Loader { active: !Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
            sourceComponent: SmoothRect { radius: Theme.r2
                color: Theme.soften(Theme.swText, Theme.aFaint); border.width: 1; border.color: Theme.soften(Theme.swText, Theme.aWash) } }
        Loader { active: !Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
            sourceComponent: Rectangle { radius: Theme.r2; color: "transparent"; antialiasing: true
                gradient: Gradient { orientation: Gradient.Vertical
                    GradientStop { position: 0; color: Theme.soften(Theme.accent, Theme.aFaint) }
                    GradientStop { position: 1; color: "transparent" } } } }
        // ROSE (PORT.md 3.1): the Now Playing card is a still plate, its rim at .56
        Loader { active: Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
            sourceComponent: RimLight { mx: Theme.mx; radius: Theme.rPlate; still: true; rimFloor: 0.56; spill: 0 } }
        MediaArt { x: Theme.s5; y: Theme.s5; width: 76; height: 76; art: fly.h("mpArt", ""); seed: MediaSource.title + MediaSource.artist
            radius: Theme.rose ? Theme.rIn : Theme.r2 }
        Column { x: Theme.s5 + 76 + Theme.s5; y: Theme.s5; width: parent.width - x - Theme.s5; spacing: 1
            Row { spacing: Theme.s3; height: 16
                // four bars that move with the song while it plays (the house "playing" mark)
                Row { spacing: 2; height: 12; y: 2
                    Repeater { model: 4
                        delegate: Rectangle { required property int index
                            width: 2; radius: 1; anchors.bottom: parent.bottom
                            height: MediaSource.playing ? 4 + Math.round(8 * Math.abs(Math.sin(np.pos * (1.3 + index * 0.7) + index))) : 3
                            color: Theme.mxBleed ? (MediaSource.playing ? Theme.mbW : Theme.mbT3) : MediaSource.playing ? (Theme.rose ? Theme.roseAt(index / 3) : Theme.accent) : Theme.swLabel } } }
                T { text: (fly.h("mpSource", "") || qsTr("Player")) + " · " + (MediaSource.playing ? qsTr("Playing") : qsTr("Paused"))
                    color: Theme.swLabel; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold; font.letterSpacing: 1.0
                    font.capitalization: Font.AllUppercase; lineHeight: 16; elide: Text.ElideRight } }
            T { width: parent.width; text: MediaSource.displayTitle; elide: Text.ElideRight; font.weight: Font.Medium
                font.pixelSize: Theme.tBody + 1; lineHeight: 22 }
            T { width: parent.width; text: MediaSource.displaySubtitle; elide: Text.ElideRight; color: Theme.swBody; lineHeight: 18 }
            T { visible: fly.h("mpAlbum", "") !== ""; width: parent.width; text: fly.h("mpAlbum", ""); elide: Text.ElideRight
                color: Theme.swLabel; font.pixelSize: Theme.tCaption; lineHeight: 16 }
        }
        Bar { id: scrub; x: Theme.s5; y: 94; width: parent.width - 2 * Theme.s5
            value: np.len > 0 ? Math.min(1, np.pos / np.len) : 0
            opacity: MediaSource.canSeek ? 1 : 0.4
            onMoved: function (v) { if (MediaSource.canSeek) { np.pos = v * np.len; MediaSource.seekFraction(v); } } }
        T { x: Theme.s5; y: 112; mono: true; text: fly.fmtTime(scrub.dragging ? scrub.shown * np.len : np.pos)
            color: Theme.swBody; font.pixelSize: Theme.tCaption; lineHeight: 14 }
        T { x: parent.width - width - Theme.s5; y: 112; mono: true; text: np.len > 0 ? "-" + fly.fmtTime(np.len - np.pos) : "live"
            color: Theme.swLabel; font.pixelSize: Theme.tCaption; lineHeight: 14 }
        Row { x: Math.round((parent.width - width) / 2); y: 130; spacing: Theme.s6
            TBtn { icon: "prev"; lit: MediaSource.canGoPrevious; onTapped: MediaSource.previous() }
            TBtn { big: true; icon: MediaSource.playing ? "pause" : "play"; lit: MediaSource.canTogglePlaying; onTapped: MediaSource.togglePlaying() }
            TBtn { icon: "next"; lit: MediaSource.canGoNext; onTapped: MediaSource.next() } }
        Link { x: Theme.s5; y: 144; text: qsTr("Open Media"); font.pixelSize: Theme.tCaption
            onTapped: { fly.collapse(); Bus.openMedia(); } }
        T { x: parent.width - width - Theme.s5; y: 144; text: fly.h("outputName", "") || ""; color: Theme.swLabel
            font.pixelSize: Theme.tCaption; lineHeight: 28; visible: text !== "" }
        TapHandler { acceptedButtons: Qt.RightButton
            onTapped: Menu.openAtPointer([
                { label: MediaSource.playing ? qsTr("Pause") : qsTr("Play"), action: function () { MediaSource.togglePlaying(); } },
                { label: qsTr("Open Media"), action: function () { fly.collapse(); Bus.openMedia(); } } ], null, MediaSource.title, 0, 0) }
    }
    // the link card: what the Wi-Fi is doing now (throughput line) and how strong it is
    component LinkCard: Item {
        id: lc
        width: col.width; height: 84
        readonly property var hist: Sys.histNet || []
        MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: "tile"; radius: Theme.r2; wear: false }
        Loader { active: !Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
            sourceComponent: SmoothRect { radius: Theme.r2
                color: Theme.soften(Theme.swText, Theme.aFaint); border.width: 1; border.color: Theme.soften(Theme.swText, Theme.aWash) } }
        // ROSE (PORT.md 3.3): what holds data is a carved well
        Loader { active: Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
            sourceComponent: RoseWell { mx: Theme.mx; radius: Theme.rPlate } }
        Column { x: Theme.s5; y: Theme.s4; width: 120; spacing: 0
            T { text: qsTr("Throughput"); color: Theme.swLabel; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold
                font.letterSpacing: 1.0; font.capitalization: Font.AllUppercase; lineHeight: 16 }
            T { text: Sys.netText || "—"; mono: true; font.pixelSize: Theme.tBody + 3; lineHeight: 26 }
            T { text: fly.wifiNow ? qsTr("Signal %1%").arg(Sys.wifiPct(fly.wifiNow)) : ""; color: Theme.swBody
                font.pixelSize: Theme.tCaption; lineHeight: 16 } }
        SetSpark { x: 140; y: Theme.s4; width: parent.width - 140 - Theme.s5; height: parent.height - 2 * Theme.s4
            values: lc.hist; lo: 0; hi: 100 }
    }

    // ══ the card ════════════════════════════════════════════════════════════════════════════
    DeepShadow { anchors.fill: parent; radius: Theme.r3 }
    StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; level: 2; seam: true; floorOn: false }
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
            // it opens Account, so it answers the pointer like a row: the house wash + sheen and press dim,
            // s2 around the avatar and the name (it stays s2 clear of the battery chip: `width` keeps s4)
            MbPool { visible: Theme.mxBleed; anchors.fill: parent; anchors.margins: -Theme.s2; kind: "none"; radius: Theme.r2; hover: whoHov.hovered || whoTap.pressed; wear: false; feather: Theme.mbRow }
            Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent; anchors.margins: -Theme.s2
                sourceComponent: HoverWash { radius: Theme.rose ? Theme.rPlate : Theme.r2; rose: Theme.rose
                    radiusL: Theme.rose ? height / 2 : -1          // round on the avatar's side
                    hovered: whoHov.hovered; pressed: whoTap.pressed } }
            MbPool { visible: Theme.mxBleed; x: 0; y: 0; width: 40; height: 40; kind: "deep"; plain: true; radius: 20; wear: false; reading: false
                // glass_tone (12-12, the owner: the avatar "still looks weird"): no feathered black hole. A crisp avatar disc: the
                // glass's own plum lit from the upper left (as every glass body is), a fine white rim, the initial in white.
                strength: Theme.glassTone ? 0 : 1
                Rectangle { visible: Theme.glassTone; anchors.fill: parent; radius: width / 2; antialiasing: true
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Theme.poolGlass }                     // T-0185: the wine pool (it was a violet, #3E1839 to #14061A)
                        GradientStop { position: 1.0; color: Qt.darker(Theme.poolGlass, 2.6) } }
                    border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.16) }
                // richglass-1212: the initial (av is hidden in this look, and its letter went with it: an empty black circle)
                T { visible: Theme.mxBleed && !(Sys.hasFace && face.status === Image.Ready); anchors.fill: parent; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    text: (fly.displayName || "?").charAt(0).toUpperCase(); color: Theme.mbW; font.pixelSize: Theme.tHead; font.weight: Font.DemiBold }
                Image { visible: Theme.mxBleed && Sys.hasFace && status === Image.Ready; anchors.fill: parent; anchors.margins: 1; source: Theme.mxBleed ? face.source : ""; sourceSize: face.sourceSize; fillMode: Image.PreserveAspectCrop; cache: false
                    layer.enabled: true; layer.effect: MultiEffect { maskEnabled: true; maskSource: faceMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 } } }
            SmoothRect { id: av; width: 40; height: 40; radius: 20; opacity: Theme.mxBleed ? 0 : 1
                color: Theme.rose ? Theme.roseInk : Theme.soften(Theme.accent, Theme.aHover); border.width: Theme.rose ? 0 : 1; border.color: Theme.uiSeam
                // ROSE (PORT.md 3.6): a dark disc, cobalt leaning in from the lower left and rose from the upper right,
                // the rim at full
                Loader { active: Theme.rose; anchors.fill: parent
                    sourceComponent: Item {
                        Shape { anchors.fill: parent; preferredRendererType: Shape.CurveRenderer
                            ShapePath { strokeColor: "transparent"
                                fillGradient: RadialGradient { centerX: 3; centerY: 37; focalX: 3; focalY: 37; centerRadius: 24
                                    GradientStop { position: 0; color: Theme.soften(Theme.roseCobalt, 0.62) }
                                    GradientStop { position: 1; color: Theme.soften(Theme.roseCobalt, 0) } }
                                PathRectangle { x: 0; y: 0; width: 40; height: 40; radius: 20 } } }
                        Shape { anchors.fill: parent; preferredRendererType: Shape.CurveRenderer
                            ShapePath { strokeColor: "transparent"
                                fillGradient: RadialGradient { centerX: 37; centerY: 3; focalX: 37; focalY: 3; centerRadius: 24
                                    GradientStop { position: 0; color: Theme.soften(Theme.rosePink, 0.56) }
                                    GradientStop { position: 1; color: Theme.soften(Theme.rosePink, 0) } }
                                PathRectangle { x: 0; y: 0; width: 40; height: 40; radius: 20 } } }
                        RimLight { mx: Theme.mx; anchors.fill: parent; radius: 20; body: false; still: true; rimRest: 1; spill: 0; ignite: false }
                    } }
                T { anchors.centerIn: parent; visible: !face.visible
                    text: (fly.displayName || "?").charAt(0).toUpperCase()
                    color: Theme.mxBleed ? Theme.mbW : Theme.rose ? Theme.roseWhite : Theme.swText
                    style: Theme.rose && !Theme.mxBleed ? Text.Raised : Text.Normal; styleColor: Theme.roseShadowInk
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
                T { id: whoName; width: parent.width; elide: Text.ElideRight; text: fly.displayName || "…"
                    font.pixelSize: Theme.tHead; font.weight: Font.DemiBold; lineHeight: 22 }
                T { id: whoHost; width: parent.width; elide: Text.ElideRight; text: fly.h("hostName", "")
                    color: Theme.mxBleed ? Theme.mbT3 : Theme.swBody; font.pixelSize: Theme.tCaption; lineHeight: 16 } }
            HoverHandler { id: whoHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: whoTap; onTapped: who.open() }
            // P1-A11y1: the account block opens Account; keyboard and Orca reach it like the power button beside it
            function open() { if (fly.host && fly.host.openQmlSettings) fly.host.openQmlSettings("account"); }
            FocusRing { anchors.fill: parent; anchors.margins: -Theme.s2; radius: Theme.r2; active: who.activeFocus }
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Account · %1").arg(fly.displayName || qsTr("this user"))
            Accessible.description: fly.h("hostName", "")
            Accessible.focusable: true
            Accessible.onPressAction: who.open()
            Keys.onSpacePressed: who.open()
            Keys.onReturnPressed: who.open()
            Keys.onEnterPressed: who.open()
        }
        SmoothRect { id: pw; x: parent.width - Theme.s8 - width; y: 18; width: 36; height: 36; radius: Theme.rose ? Theme.rPlate : Theme.r2
            MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: "soft"; radius: Theme.r2; hover: pwHov.hovered || pwTap.pressed; focused: pw.activeFocus; wear: false; feather: Theme.mbRow }
            color: Theme.mxBleed || Theme.rose ? "transparent" : Theme.soften(Theme.swText, Theme.aFaint); border.width: Theme.rose || Theme.mxBleed ? 0 : 1; border.color: Theme.soften(Theme.swText, Theme.aWash)
            transform: Translate { y: Theme.rose && pwTap.pressed ? 1 : 0 }
            Loader { active: Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
                sourceComponent: RimLight { mx: Theme.mx; radius: Theme.rPlate; heat: true; hot: pwHov.hovered; pressed: pwTap.pressed } }
            Loader { active: !Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
                sourceComponent: HoverWash { radius: pw.radius; hovered: pwHov.hovered; pressed: pwTap.pressed } }
            // the one accented control of the card (owner's polish: "only power accented"): its glyph in the
            // look's accent token, Theme.tealGlow (#ffa500 on Magma, #5cc6ea on Glacier); every other glyph textBase
            Glyph { anchors.centerIn: parent; name: "shutdown"; color: Theme.mxBleed ? Theme.mbW : Theme.rose && pwHov.hovered ? Theme.roseHeatHot : Theme.weaveGlow }
            HoverHandler { id: pwHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: pwTap; onTapped: { fly.collapse(); Bus.togglePower(); } }
            activeFocusOnTab: true
            Keys.onReturnPressed: { fly.collapse(); Bus.togglePower(); }
            Keys.onSpacePressed: { fly.collapse(); Bus.togglePower(); }
            Keys.onEnterPressed: { fly.collapse(); Bus.togglePower(); }
            // P1-A11y1: Orca met an unnamed shape here
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Power")
            Accessible.description: qsTr("Open the power menu")
            Accessible.focusable: true
            Accessible.onPressAction: { fly.collapse(); Bus.togglePower(); }
            Loader { active: pw.activeFocus && !Theme.mxBleed; visible: active; anchors.fill: parent; anchors.margins: Theme.rose ? -2 - Theme.focusW : 0
                sourceComponent: SmoothRect { radius: Theme.rose ? Theme.rPlate + 2 + Theme.focusW : Theme.r2
                    color: "transparent"
                    border.width: Theme.focusW; border.color: Theme.rose ? Theme.weaveGlow : Theme.soften(Theme.tokenAccentInteractive, Theme.focusA) } } }
        SmoothRect { id: batt; visible: Sys.hasBattery
            x: pw.x - Theme.s4 - width; y: 22; width: 66 + 8; height: 28; radius: 14
            MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: "soft"; plain: true; radius: 14; wear: false; feather: Theme.mbRow }
            color: Theme.mxBleed || Theme.rose ? "transparent" : Theme.soften(Theme.swText, Theme.aFaint); border.width: Theme.rose || Theme.mxBleed ? 0 : 1; border.color: Theme.soften(Theme.swText, Theme.aWash)
            Loader { active: Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
                sourceComponent: RimLight { mx: Theme.mx; radius: 14; still: true; spill: 0 } }
            Glyph { x: Theme.s4 + 2; y: 6; name: "battery"
                sign: LookIcons.batteryName(Sys.batteryPercent, Sys.batteryCharging)      // T-0133: its level, and the bolt while it charges
                color: Theme.mxBleed ? Theme.mbW : (Sys.batteryPercent <= 15 && !Sys.batteryCharging) ? Theme.dangerMi : Theme.okMi }
            T { x: 30; y: 6; width: 36; text: Sys.batteryPercent + "%"; font.pixelSize: Theme.tLabel; lineHeight: 16 } }
        Loader { active: !Theme.rose && !Theme.mxBleed; visible: active; x: Theme.s8; y: 71; width: parent.width - 2 * Theme.s8; height: 1
            sourceComponent: Rectangle { gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.soften(Theme.uiSeam, 0.5) }
                GradientStop { position: 0.6; color: Theme.soften(Theme.accent, 0.4) }
                GradientStop { position: 1; color: Theme.soften(Theme.weave, 0.75) } } } }
        // ROSE (PORT.md 3.6 + decision #99): the header rule, cobalt .85 -> violet .50 -> copper .85 (it always ended copper)
        Rectangle { visible: Theme.mxBleed; x: Theme.s8; y: 71; width: parent.width - 2 * Theme.s8; height: 1; gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Theme.mbA(0) }
            GradientStop { position: 0.5; color: Theme.mbA(0.07) }
            GradientStop { position: 1; color: Theme.mbA(0) } } }
        Loader { active: Theme.rose && !Theme.mxBleed; visible: active; x: Theme.s8; y: 71; width: parent.width - 2 * Theme.s8; height: 1
            sourceComponent: Rectangle { gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.soften(Theme.roseCobalt, 0.85) }
                GradientStop { position: 0.5; color: Theme.soften(Theme.roseViolet, 0.50) }
                GradientStop { position: 1; color: Theme.soften(Theme.weave, 0.85) } } } }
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
                            state: fly.tileState(qt.key)
                            stateFull: qt.key === "dnd" && Sys.modeHold ? qsTr("%1 is on").arg(Sys.modeLabel) : ""
                            badge: fly.tileBadge(qt.key)
                            on: fly.host ? fly.host.tileActive(qt.key) : false
                            onTapped: if (fly.host && fly.host.tileEnabled(qt.key)) fly.host.tileTap(qt.key)
                            onContextRequested: Menu.openAtPointer(fly.tileMenu(qt.key), null, qt.label, 0, 0)
                        }
                    }
                }
            }

            // 2 SOUND & LIGHT ─────────────────────────────────────────────────────────────
            Column { id: secSound; width: parent.width; spacing: Theme.s4
                // the label is only a label (Direction A); where the sound goes is the section's own
                // OUTPUT row below, which opens the outputs and what is playing in place
                Label { text: qsTr("Sound & Light") }
                Column { width: parent.width; spacing: Theme.s2
                    SliderLine { id: volLine; icon: fly.volIcon; value: Math.min(1, Sys.volume); iconTaps: true
                        readout: Math.round((volLine.dragging ? volLine.shown : Sys.volume) * 100) + "%"
                        onMoved: function (v) { Sys.setVolume(v); }
                        onIconTapped: Sys.toggleMute() }
                    SliderLine { visible: fly.h("hasBacklight", false); icon: "bright"; value: fly.h("brightness", 0)
                        onMoved: function (v) { if (fly.host) fly.host.setBrightness(v); } }
                    NowCard { visible: MediaSource.present }
                    // where the sound goes: the output in use; a tap opens every output (PLAY THROUGH,
                    // HEADPHONES) and what is playing, in place, as the Wi-Fi and Bluetooth rows open theirs
                    Row_ { id: outRow
                        icon: "speaker"; title: fly.h("outputName", "") || qsTr("Output"); sub: qsTr("Sound output")
                        trailing: fly.opened === "sound" ? qsTr("Close") : qsTr("Choose")
                        onTapped: fly.opened = (fly.opened === "sound" ? "" : "sound") }
                    // opened in place: where the sound goes, and what is playing
                    Column { visible: fly.opened === "sound"; width: parent.width; spacing: Theme.s2
                        SubLabel { visible: Sys.audioSinks.length > 0; text: qsTr("Play through") }
                        Repeater { model: fly.opened === "sound" ? Sys.audioSinks : []
                            delegate: Row_ { id: sk
                                required property var modelData
                                readonly property bool cur: fly.isActiveSink(sk.modelData)
                                icon: "speaker"; current: sk.cur; rowH: 44
                                title: Sys.sinkLabel(sk.modelData)
                                slotInset: fly.inSlot
                                onTapped: Sys.setSink(sk.modelData)
                                menuRows: function () { return [{ label: qsTr("Copy name"), action: function () { Run.copy(Sys.sinkLabel(sk.modelData)); } }]; }
                                // the output the sound goes to now: the house status chip, as the Network page's
                                // "Connected"
                                SetChip { visible: sk.cur; text: qsTr("Active"); tone: "ok" } } }
                        SubLabel { visible: Sys.btOn && Sys.btAudioDevices.length > 0; text: qsTr("Headphones") }
                        Repeater { model: (fly.opened === "sound" && Sys.btOn) ? Sys.btAudioDevices : []
                            delegate: Row_ { id: hp
                                required property var modelData
                                // connected AND the output the sound goes to now (its sink carries the device's name)
                                readonly property bool cur: !!hp.modelData.connected && !!Sys.sink
                                                            && Sys.sinkLabel(Sys.sink) === Sys.btLabel(hp.modelData)
                                icon: "headphones"; current: !!hp.modelData.connected
                                title: Sys.btLabel(hp.modelData); sub: Sys.btState(hp.modelData)
                                slotInset: fly.inSlot
                                onTapped: Sys.btActivate(hp.modelData)
                                SetChip { visible: hp.cur; text: qsTr("Active"); tone: "ok" } } }
                        SubLabel { visible: Sys.appStreams.length > 0; text: qsTr("Playing now") }
                        Repeater { model: fly.opened === "sound" ? Sys.appStreams : []
                            delegate: Column { id: ap
                                required property var modelData
                                width: col.width; spacing: 0
                                T { leftPadding: fly.inX; width: parent.width; elide: Text.ElideRight
                                    text: Sys.streamLabel(ap.modelData) + (Sys.streamDetail(ap.modelData) !== "" ? "  ·  " + Sys.streamDetail(ap.modelData) : "")
                                    color: Theme.swBody; font.pixelSize: Theme.tCaption; lineHeight: 16 }
                                SliderLine { iconTaps: true
                                    who: Sys.streamLabel(ap.modelData)
                                    icon: (ap.modelData.audio && ap.modelData.audio.muted) ? "vol-muted" : "vol-mid"
                                    value: ap.modelData.audio ? Math.min(1, ap.modelData.audio.volume) : 0
                                    onMoved: function (v) { Sys.setStreamVolume(ap.modelData, v); }
                                    onIconTapped: Sys.toggleStreamMute(ap.modelData) } } }
                        Item { width: parent.width; height: 28
                            Link { x: fly.inX; text: qsTr("Sound settings") + "  ›"
                                onTapped: if (fly.host) fly.host.openQmlSettings("sound") } }
                    }
                }
            }

            // 3 WI-FI ─────────────────────────────────────────────────────────────────────
            Column { id: secWifi; visible: Sys.hasWifi; width: parent.width; spacing: Theme.s4
                Label { text: "Wi-Fi" }
                Column { width: parent.width; spacing: Theme.s4
                    Row_ { icon: fly.wifiStateIcon
                        title: !Sys.wifiOn ? "Wi-Fi" : (Sys.wifiConnected ? Sys.wifiName : qsTr("Not connected"))
                        sub: !Sys.wifiOn ? qsTr("Off") : (Sys.wifiConnected ? qsTr("Connected") : qsTr("Choose a network"))
                        onTapped: fly.opened = (fly.opened === "network" ? "" : "network")
                        Toggle { on: Sys.wifiOn; onToggled: Sys.toggleWifi() } }
                    LinkCard { visible: Sys.wifiOn && Sys.wifiConnected && fly.opened !== "network" }
                    Column { visible: fly.opened === "network" && Sys.wifiOn; width: parent.width; spacing: Theme.s2
                        // what is happening right now, and the way out of it
                        Item { visible: Sys.wifiBusy || Sys.wifiNote.length > 0; width: parent.width; height: 28
                            T { x: fly.inX; width: parent.width - x - cancelLk.width - Theme.s6; elide: Text.ElideRight
                                color: Theme.swBody; font.pixelSize: Theme.tCaption; lineHeight: 28
                                text: Sys.wifiBusy
                                      ? (Sys.wifiBusyKind === "disconnect" ? qsTr("Disconnecting from %1…").arg(Sys.wifiBusyName)
                                         : (Sys.wifiBusyKind === "forget" ? qsTr("Forgetting %1…").arg(Sys.wifiBusyName)
                                            : qsTr("Connecting to %1…").arg(Sys.wifiBusyName)))
                                      : Sys.wifiNote }
                            Link { id: cancelLk; anchors.right: parent.right; anchors.rightMargin: fly.inX; y: 4
                                visible: Sys.wifiBusy && (Sys.wifiBusyKind === "switch" || Sys.wifiBusyKind === "join")
                                text: qsTr("Cancel"); onTapped: Sys.wifiCancel() } }
                        Item { visible: Sys.wifiErr.length > 0 && fly.h("wifiJoinSsid", "").length === 0; width: parent.width
                            height: errT.implicitHeight + Theme.s2
                            T { id: errT; x: fly.inX; width: parent.width - 2 * fly.inX; wrapMode: Text.WordWrap
                                text: Sys.wifiErr; color: Theme.dangerMi; font.pixelSize: Theme.tCaption; lineHeight: 16 }
                            TapHandler { onTapped: Sys.wifiClearError() } }
                        Item { visible: Sys.wifiAutoPaused; width: parent.width; height: 28
                            T { x: fly.inX; text: qsTr("Auto-connect is paused on this adapter"); color: Theme.swBody
                                font.pixelSize: Theme.tCaption; lineHeight: 28 }
                            Link { anchors.right: parent.right; anchors.rightMargin: fly.inX; y: 4
                                text: qsTr("Turn on"); onTapped: Sys.wifiResumeAuto() } }
                        // the password, when a network asks for one
                        Column { visible: fly.h("wifiJoinSsid", "").length > 0; width: parent.width; spacing: Theme.s2
                            T { leftPadding: fly.inX; text: qsTr("Password for %1").arg(fly.h("wifiJoinSsid", ""))
                                color: Theme.swBody; font.pixelSize: Theme.tCaption; lineHeight: 20 }
                            SmoothRect { width: parent.width; height: 36; radius: Theme.rose ? Theme.rPlate : Theme.r2
                                color: Theme.rose ? "transparent" : Theme.soften(Theme.void_, Theme.aFocus); border.width: Theme.rose ? 0 : 1
                                border.color: Theme.soften(Theme.swText, Theme.aWash)
                                // ROSE: a box you type in is a carved well; its rim wakes under the pointer
                                RimLight { mx: Theme.mx; visible: Theme.rose; anchors.fill: parent; radius: Theme.rPlate; well: true; small: true; spill: 0; litHover: 0
                                    rimFloor: 0.56; hot: passHov.hovered; mxEdge: passHov.hovered ? 0.24 : 0.13 }
                                HoverHandler { id: passHov; cursorShape: Qt.IBeamCursor }
                                FieldRim { visible: Theme.mxBleed && !passIn.activeFocus; radius: Theme.rose ? Theme.rPlate : Theme.r2; hot: passHov.hovered }   // field-rest-edge-1212: the password box shows at rest
                                // focused: the house lit focus ring (FocusRing, as the Start search), on focus,
                                // not on typing; it replaces the accent border the field drew itself
                                FocusRing { anchors.fill: parent; radius: Theme.rose ? Theme.rPlate : Theme.r2; active: passIn.activeFocus }
                                TextInput { renderType: Theme.textCrisp; id: passIn
                                    anchors { fill: parent; leftMargin: Theme.s5; rightMargin: Theme.s5 }
                                    verticalAlignment: TextInput.AlignVCenter; clip: true
                                    color: Theme.swText; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                                    selectionColor: Theme.rose ? Theme.soften(Theme.roseViolet, 0.60) : Theme.soften(Theme.accent, Theme.aBorder); selectedTextColor: Theme.swText
                                    echoMode: fly.h("wifiShowPass", false) ? TextInput.Normal : TextInput.Password
                                    text: fly.h("wifiJoinPass", "")
                                    onTextEdited: if (fly.host) fly.host.wifiJoinPass = text
                                    onVisibleChanged: if (visible) forceActiveFocus()
                                    onAccepted: if (fly.host) fly.host.wifiJoin()
                                    Keys.onEscapePressed: { Sys.wifiJoinReq = ""; if (fly.host) fly.host.wifiJoinPass = ""; Sys.wifiClearError(); } } }
                            T { visible: Sys.wifiErr.length > 0; leftPadding: fly.inX; width: parent.width; wrapMode: Text.WordWrap
                                text: Sys.wifiErr; color: Theme.dangerMi; font.pixelSize: Theme.tCaption; lineHeight: 16 }
                            Item { width: parent.width; height: 28
                                Row { x: fly.inX; spacing: Theme.s6
                                    Link { text: qsTr("Join"); color: Theme.swText; onTapped: if (fly.host) fly.host.wifiJoin() }
                                    Link { text: fly.h("wifiShowPass", false) ? qsTr("Hide") : qsTr("Show")
                                        onTapped: if (fly.host) fly.host.wifiShowPass = !fly.host.wifiShowPass }
                                    Link { text: qsTr("Cancel")
                                        onTapped: { Sys.wifiJoinReq = ""; if (fly.host) fly.host.wifiJoinPass = ""; Sys.wifiClearError(); } } } } }
                        Row_ { visible: Theme.rose && Sys.wifiNetworks.length === 0; taps: false; empty: true; icon: "wifi-0"; title: qsTr("Looking for networks…") }
                        T { visible: !Theme.rose && Sys.wifiNetworks.length === 0; leftPadding: fly.inX; text: qsTr("Looking for networks…")
                            color: Theme.swBody; font.pixelSize: Theme.tCaption; lineHeight: 28 }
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
                                                rows.push({ label: qsTr("Copy name"), action: function () { Run.copy(wn.ssid); } });
                                                return rows;
                                            } }
                                        Item { visible: wn.on && Sys.wifiExpanded === wn.ssid; width: parent.width; height: 28
                                            Row { x: Theme.rose ? 28 + Theme.s4 + Theme.s1 : Theme.s4 + 28 + Theme.s4; spacing: Theme.s6
                                                T { visible: wn.asking; text: qsTr("Forget %1?").arg(wn.ssid); color: Theme.swBody
                                                    font.pixelSize: Theme.tLabel; lineHeight: 20 }
                                                Link { visible: !wn.asking; text: qsTr("Disconnect"); onTapped: Sys.wifiDisconnect(wn.ssid) }
                                                Link { visible: !wn.asking; text: qsTr("Forget"); danger: true; onTapped: Sys.wifiForgetAsk = wn.ssid }
                                                Link { visible: wn.asking; text: qsTr("Yes, forget"); danger: true
                                                    onTapped: { Sys.wifiForgetAsk = ""; Sys.wifiForget(wn.ssid); } }
                                                Link { visible: wn.asking; text: qsTr("No"); onTapped: Sys.wifiForgetAsk = "" } } }
                                    } }
                            } }
                        Item { width: parent.width; height: 28
                            Row { x: fly.inX; spacing: Theme.s6
                                Link { text: qsTr("Rescan"); onTapped: Sys.wifiScan() }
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
                                                        : fly.btConnected === 1 ? (fly.btBatt() !== "" ? qsTr("Connected · battery %1").arg(fly.btBatt()) : qsTr("Connected")) : qsTr("On · nothing connected"))
                        onTapped: fly.opened = (fly.opened === "bluetooth" ? "" : "bluetooth")
                        Toggle { on: Sys.btOn; onToggled: Sys.toggleBt() } }
                    // bt-flyout-1204: the list is live BlueZ truth. My devices = paired ("Connected" only while
                    // BlueZ says Connected; "Not connected" when it is not here — it said "Paired", which read as
                    // still linked to the JBL at home). Nearby = what the radio hears during THIS scan, strongest
                    // first, with its signal; a device that goes quiet drops out. The scan runs while this list
                    // is open (bt-scan.py, retried when the adapter refuses), stops itself after 60 s.
                    Column { visible: fly.opened === "bluetooth" && Sys.btOn; width: parent.width; spacing: Theme.s2
                        SubLabel { visible: Sys.btMine.length > 0; text: qsTr("My devices") }
                        Repeater { model: fly.opened === "bluetooth" ? Sys.btMine : []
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
                                        { label: qsTr("Copy name"), action: function () { Run.copy(Sys.btLabel(bd.modelData)); } }
                                    ];
                                } } }
                        SubLabel { text: qsTr("Nearby") }
                        // what the scan is doing, in words (there was no sign of a scan at all)
                        Item { width: parent.width; height: 24
                            Rectangle { id: btPulse; x: fly.inX + (Theme.rose ? 0 : 2); anchors.verticalCenter: parent.verticalCenter
                                width: 6; height: 6; radius: 3; color: Theme.rose ? Theme.weaveGlow : Theme.accent; visible: Sys.btScanning
                                SequentialAnimation on opacity { running: btPulse.visible && !Theme.stillMotion; loops: Animation.Infinite
                                    NumberAnimation { to: 0.25; duration: 700 } NumberAnimation { to: 1.0; duration: 700 } } }
                            T { x: Sys.btScanning ? fly.inX + (Theme.rose ? 14 : 16) : fly.inX; anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - x - Theme.s4; elide: Text.ElideRight
                                color: Theme.swBody; font.pixelSize: Theme.tCaption; lineHeight: 20
                                text: Sys.btScanning
                                      ? (Sys.btNearby.length > 0 ? qsTr("Searching · %1 found").arg(Sys.btNearby.length) : qsTr("Searching for devices nearby…"))
                                      : BtScan.why === "paused" ? qsTr("Search paused while a device connects")
                                      : (Sys.btNearby.length > 0 ? qsTr("Scan finished · %1 found").arg(Sys.btNearby.length) : qsTr("No devices nearby")) } }
                        Repeater { model: fly.opened === "bluetooth" ? (fly.btShowDistant ? Sys.btNearby.concat(Sys.btDistant) : Sys.btNearby) : []
                            delegate: Row_ { id: nd
                                required property var modelData
                                icon: fly.btIcon(nd.modelData)
                                title: Sys.btLabel(nd.modelData)
                                sub: Sys.btState(nd.modelData)
                                onTapped: Sys.btActivate(nd.modelData)
                                menuRows: function () {
                                    return [
                                        { label: qsTr("Pair"), action: function () { Sys.btActivate(nd.modelData); } },
                                        { separator: true },
                                        { label: qsTr("Copy name"), action: function () { Run.copy(Sys.btLabel(nd.modelData)); } }
                                    ];
                                }
                                SignalBars { bars: Sys.btSignal(nd.modelData).bars } } }
                        // weaker than -85 dBm = a neighbour's device through the walls: not shown as if it were
                        // his (Lamp_L705_0006 at -94 dBm), one line offers them
                        Item { visible: Sys.btDistant.length > 0; width: parent.width; height: 28
                            Link { x: fly.inX; anchors.verticalCenter: parent.verticalCenter
                                text: fly.btShowDistant ? qsTr("Hide distant devices")
                                      : (Sys.btDistant.length === 1 ? qsTr("Show 1 distant device") : qsTr("Show %1 distant devices").arg(Sys.btDistant.length))
                                onTapped: fly.btShowDistant = !fly.btShowDistant } }
                        // paired devices that are not connected and not heard take NO row of their own (owner,
                        // 3 h from home: "JBL none of that"): one collapsed line, opened on request. A saved
                        // device that is heard or connects comes back up to My devices by itself.
                        Row_ { visible: Sys.btSaved.length > 0
                            icon: "bt-off"
                            title: Sys.btSaved.length === 1 ? qsTr("Saved devices · 1 not nearby") : qsTr("Saved devices · %1 not nearby").arg(Sys.btSaved.length)
                            trailing: fly.btSavedOpen ? qsTr("Hide") : qsTr("Show")
                            onTapped: fly.btSavedOpen = !fly.btSavedOpen }
                        Repeater { model: fly.opened === "bluetooth" && fly.btSavedOpen ? Sys.btSaved : []
                            delegate: Row_ { id: sd
                                required property var modelData
                                readonly property bool asking: fly.btForgetAsk !== "" && fly.btForgetAsk === String(sd.modelData.address || "")
                                icon: fly.btIcon(sd.modelData)
                                title: Sys.btLabel(sd.modelData)
                                sub: sd.asking ? qsTr("Remove the pairing?") : Sys.btStateShort(sd.modelData)
                                onTapped: { fly.btForgetAsk = ""; Sys.btActivate(sd.modelData); }
                                slotInset: fly.inSlot
                                menuRows: function () {
                                    return [
                                        { label: qsTr("Connect"), action: function () { Sys.btActivate(sd.modelData); } },
                                        { label: qsTr("Forget"), danger: true, action: function () { fly.btForgetAsk = String(sd.modelData.address || ""); } },
                                        { separator: true },
                                        { label: qsTr("Copy name"), action: function () { Run.copy(Sys.btLabel(sd.modelData)); } }
                                    ];
                                }
                                // Connect / Forget; Forget removes the pairing, so it asks first (as Wi-Fi's Forget)
                                Row { spacing: Theme.s6
                                    Link { visible: !sd.asking; text: qsTr("Connect"); onTapped: { fly.btForgetAsk = ""; Sys.btActivate(sd.modelData); } }
                                    Link { visible: !sd.asking; text: qsTr("Forget"); danger: true; onTapped: fly.btForgetAsk = String(sd.modelData.address || "") }
                                    Link { visible: sd.asking; text: qsTr("Yes, forget"); danger: true
                                        onTapped: { fly.btForgetAsk = ""; Sys.btForget(sd.modelData); } }
                                    Link { visible: sd.asking; text: qsTr("No"); onTapped: fly.btForgetAsk = "" } } } }
                        Item { width: parent.width; height: 28
                            Row { x: fly.inX; spacing: Theme.s6
                                Link { text: Sys.btScanning ? qsTr("Stop") : qsTr("Scan again")
                                    onTapped: if (Sys.btScanning) BtScan.stop(); else BtScan.rescan() }
                                Link { text: qsTr("Bluetooth settings") + "  ›"; onTapped: if (fly.host) fly.host.openQmlSettings("bluetooth") } } }
                    }
                }
            }

            // 5 NOTIFICATIONS ─────────────────────────────────────────────────────────────
            Column { id: secNotif; width: parent.width; spacing: Theme.s4
                Label { text: fly.notifCount > 0 ? qsTr("Notifications") + "  ·  " + fly.notifCount : qsTr("Notifications")   // plaintext-ok: a count (a number), and this card's Label draws through T, which is Text.PlainText
                    // clearing asks once more (same rule as the clipboard): the first click arms it, a separate
                    // second click clears; a double-click only re-arms; the question ends after 4 s
                    action: fly.notifCount > 0 ? (fly.armedPower === "notif-clear-all" ? qsTr("Clear all? Again") : qsTr("Clear all")) : ""
                    onActionTapped: { if (fly.confirmStep("notif-clear-all")) Sys.clearNotifications(); } }
                Column { width: parent.width; spacing: Theme.s4
                    Row_ { icon: "dnd"; title: qsTr("Do Not Disturb")
                        sub: Sys.dnd ? (Sys.modeHold ? qsTr("%1 is on · they wait here").arg(Sys.modeLabel) : (fly.notifCount > 0 ? qsTr("On · %1 waiting here").arg(fly.notifCount) : qsTr("On · they wait here"))) : qsTr("Off · %1 in the list").arg(fly.notifCount)
                        onTapped: Sys.dnd = !Sys.dnd
                        Toggle { on: Sys.dnd; onToggled: Sys.dnd = !Sys.dnd } }
                    // FOCUS TIMER: the Clock app's session (Bus.focusInfo / Bus.focusCommand). Tap starts, pauses or resumes;
                    // right-click skips, ends, or opens the Clock. Do Not Disturb follows it (Clock > Focus; Settings > Date & time).
                    Row_ { id: focusRow; icon: "bolt"
                        readonly property var fi: Bus.focusInfo
                        property double tick: Date.now()
                        readonly property real leftMs: fi.endsAt > 0 ? Math.max(0, fi.endsAt - tick) : fi.leftMs
                        function clockStr(ms) { var s = Math.round(ms / 1000), m = Math.floor(s / 60); return (m < 10 ? "0" : "") + m + ":" + (s % 60 < 10 ? "0" : "") + (s % 60); }
                        title: !fi.active ? qsTr("Focus timer")
                               : fi.phase === "work" ? qsTr("Focus · %1").arg(clockStr(leftMs))
                               : fi.phase === "ready" ? qsTr("Break over · ready")
                               : qsTr("Break · %1").arg(clockStr(leftMs))
                        sub: !fi.active ? (fi.today > 0 ? qsTr("%1 min today · tap to start %2 min").arg(fi.today).arg(fi.work) : qsTr("%1 min blocks · tap to start").arg(fi.work))
                             : (fi.paused ? qsTr("Paused · ") : "") + qsTr("Round %1 of %2 · %3 min today").arg(fi.round).arg(fi.rounds).arg(fi.today)
                        onTapped: Bus.focusCommand("toggle")
                        menuRows: function () {
                            var rows = [];
                            if (focusRow.fi.active) {
                                rows.push({ label: focusRow.fi.paused ? qsTr("Resume") : qsTr("Pause"), action: function () { Bus.focusCommand("toggle"); } });
                                rows.push({ label: qsTr("Skip to the next part"), action: function () { Bus.focusCommand("skip"); } });
                                rows.push({ label: qsTr("End focus"), action: function () { Bus.focusCommand("stop"); } });
                            } else rows.push({ label: qsTr("Start focus"), action: function () { Bus.focusCommand("start"); } });
                            rows.push({ separator: true });
                            rows.push({ label: qsTr("Open Clock"), action: function () { Bus.openClockApp(); } });
                            return rows;
                        }
                        Toggle { on: focusRow.fi.active && !focusRow.fi.paused; onToggled: Bus.focusCommand("toggle") } }
                    Timer { interval: 1000; repeat: true; running: focusRow.fi.active && !focusRow.fi.paused && fly.visible
                        onTriggered: focusRow.tick = Date.now() }
                    Row_ { visible: fly.notifCount === 0; taps: false; title: qsTr("No new notifications")
                        empty: Theme.rose; icon: Theme.rose ? "bell" : "" }
                    // ── P1-T11 (12-18): THE LIST HAS ITS OWN ROOM ────────────────────────────────────────────
                    // The owner, 12-18: with many notifications the list grew as tall as it liked and pushed Clipboard,
                    // Capture and Power a thousand pixels down the flyout. Now the groups live in a box that is as tall
                    // as they are up to fly.notifCap (about a third of the flyout), and scroll inside it. The header and
                    // its "Clear all", Do Not Disturb and the focus timer stay above it; everything after stays close.
                    //   wheel   over the list it scrolls the list (a wheel or two fingers on the touchpad); at the list's
                    //           end the scroll goes on to the flyout (Flickable leaves alone what it cannot move by).
                    //           A scroll of the FLYOUT that began somewhere else is not taken over by the list when the
                    //           list slides under the pointer (fly.flyoutLatch): it ends where it was going.
                    //   keys    fly.scrollBy walks through the list on the way (Up / Down / Page keys), so nothing in it
                    //           is out of reach without a pointer.
                    //   edges   an edge that hides something dissolves (the widgets' own shaders/edge_fade.frag, as
                    //           WidgetColumn does it); an edge that hides nothing is left alone. Nothing is painted over.
                    Item { id: notifView
                        visible: fly.notifCount > 0
                        width: col.width; height: Math.min(notifList.height, fly.notifCap)
                        Accessible.role: Accessible.List
                        Accessible.name: qsTr("Notifications")
                        Flickable { id: nfl
                            // as wide as the card, so the cards' pools and hover feathers are not cut at the column's sides
                            x: -col.x; width: fl.width; height: parent.height
                            clip: true; contentWidth: width; contentHeight: notifList.height
                            boundsBehavior: Flickable.StopAtBounds
                            flickDeceleration: fl.flickDeceleration
                            interactive: fly.notifOverflow && !fly.flyoutLatch
                            readonly property real moreAbove: Math.max(0, nfl.contentY)
                            readonly property real moreBelow: Math.max(0, nfl.contentHeight - nfl.contentY - nfl.height)
                            layer.enabled: nfl.height > 0 && (nfl.moreAbove > 0.5 || nfl.moreBelow > 0.5)
                            layer.smooth: false
                            layer.effect: ShaderEffect {
                                property real before: Math.min(fly.notifFade, nfl.moreAbove) / Math.max(1, nfl.height)
                                property real after: Math.min(fly.notifFade, nfl.moreBelow) / Math.max(1, nfl.height)
                                property real horiz: 0
                                fragmentShader: Qt.resolvedUrl("shaders/edge_fade.frag.qsb")
                            }
                            Column { id: notifList
                                x: col.x; width: col.width; spacing: Theme.s4
                                Repeater { model: fly.h("notifGroups", [])
                                    delegate: Column { id: ng
                                        required property var modelData
                                        readonly property string gid: "notif-clear:" + String(modelData.app)
                                        width: col.width; spacing: Theme.s2
                                        Item { width: parent.width; height: 20
                                            SubLabel { text: String(ng.modelData.app); width: Math.max(0, parent.width - ngClear.width - Theme.s4 * 2); elide: Text.ElideRight }
                                            Link { id: ngClear; anchors.right: parent.right; anchors.rightMargin: fly.inX; text: fly.armedPower === ng.gid ? qsTr("Clear? Again") : qsTr("Clear")
                                                font.pixelSize: Theme.tCaption
                                                onTapped: { if (fly.confirmStep(ng.gid) && fly.host) fly.host.notifClearGroup(ng.modelData.items); } } }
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
                                                MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: "tile"; radius: Theme.r2; hover: ncHov.hovered; wear: false; strength: ncTap.pressed ? 1 : 0.92 }
                                                Loader { active: !Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
                                                    sourceComponent: SmoothRect { radius: Theme.r2
                                                        color: Theme.soften(Theme.swText, Theme.aFaint); border.width: 1; border.color: Theme.soften(Theme.swText, Theme.aWash) } }
                                                Loader { active: !Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
                                                    sourceComponent: HoverWash { radius: Theme.r2; hovered: ncHov.hovered; pressed: ncTap.pressed } }
                                                // ROSE: a notification is a plate (the rim wakes on hover; press sinks it)
                                                Loader { active: Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
                                                    sourceComponent: RimLight { mx: Theme.mx; radius: Theme.rPlate; spill: 0; ignite: false
                                                        hot: ncHov.hovered; pressed: ncTap.pressed } }
                                                HoverHandler { id: ncHov }
                                                Loader { active: !Theme.mxBleed; visible: active; x: 0; y: Theme.s4; width: 3; height: Math.min(parent.height - 2 * Theme.s4, 56)
                                                    sourceComponent: SmoothRect { radius: 1.5
                                                        color: Theme.rose ? Theme.soften(Theme.roseViolet, Theme.aFocus) : Theme.soften(Theme.accent, Theme.aFocus) } }
                                                MbPool { visible: Theme.mxBleed; x: Theme.s5; y: Theme.s4; width: 28; height: 28; kind: "deep"; plain: true; radius: 14; wear: false; reading: false
                                                    MbT { anchors.centerIn: parent; text: String(nc.modelData.appName || ng.modelData.app || "?").charAt(0).toUpperCase(); px: 11; tone: 0; font.weight: Font.DemiBold } }
                                                Loader { active: !Theme.mxBleed; visible: active; x: Theme.s5; y: Theme.s4; width: 28; height: 28
                                                    sourceComponent: SmoothRect { id: ncDisc; radius: 14
                                                        color: Theme.rose ? Theme.swInkTop : Theme.soften(Theme.accent, Theme.aHover); border.width: 1
                                                        border.color: Theme.rose ? Theme.soften(Theme.roseViolet, Theme.aFocus) : Theme.soften(Theme.uiSeam, Theme.aFocus)
                                                        T { anchors.centerIn: parent; lineHeight: 16; font.weight: Font.DemiBold; font.pixelSize: Theme.tLabel
                                                            text: String(nc.modelData.appName || ng.modelData.app || "?").charAt(0).toUpperCase() } } }
                                                Column { id: ncCol; x: Theme.s5 + 28 + Theme.s4; y: Theme.s4; width: parent.width - x - Theme.s5; spacing: 2
                                                    Item { width: parent.width; height: 20
                                                        T { width: parent.width - whenT.width - ncX.width - Theme.s5; elide: Text.ElideRight; lineHeight: 20
                                                            font.weight: Font.Medium
                                                            text: nc.modelData.summary || nc.modelData.appName || qsTr("Notification") }
                                                        T { id: whenT; anchors.right: ncX.left; anchors.rightMargin: Theme.s3; lineHeight: 20
                                                            text: fly.host ? fly.host.notifWhen(nc.modelData) : ""
                                                            color: Theme.swLabel; mono: true; font.pixelSize: Theme.tCaption }
                                                        Item { id: ncX; anchors.right: parent.right; width: 20; height: 20
                                                            Glyph { anchors.centerIn: parent; name: "close"; size: 12
                                                                color: xHov.hovered ? Theme.swText : Theme.swLabel }
                                                            HoverHandler { id: xHov; cursorShape: Qt.PointingHandCursor }
                                                            TapHandler { onTapped: { nc.ctlStamp = Date.now(); nc.modelData.dismiss(); } } } }
                                                    T { visible: !!nc.modelData.body; width: parent.width; wrapMode: Text.Wrap   // breaks a body with no spaces (D1-g)
                                                        maximumLineCount: 4; elide: Text.ElideRight; textFormat: Text.PlainText
                                                        text: nc.modelData.body || ""; color: Theme.swBody; font.pixelSize: Theme.tCaption; lineHeight: 16 }
                                                    Row { visible: nc.acts.length > 0; spacing: Theme.s6; topPadding: 2
                                                        Repeater { model: nc.acts
                                                            delegate: Link { id: na
                                                                required property var modelData
                                                                text: String(na.modelData.text); color: Theme.swText
                                                                // Q-039f defect 2: a sender-supplied label never runs past the card
                                                                elide: Text.ElideRight; textFormat: Text.PlainText
                                                                width: Math.min(implicitWidth, Math.max(48, (ncCol.width - Theme.s6 * Math.max(0, nc.acts.length - 1)) / Math.max(1, nc.acts.length)))
                                                                onTapped: { nc.ctlStamp = Date.now(); try { na.modelData.invoke(); } catch (e) { } } } } }
                                                }
                                                // what the sender asks for on a click is its "default" action
                                                TapHandler { id: ncTap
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
                        // Sees every wheel step over the list BEFORE the list does, and takes none of them: it only tells the card
                        // that the wheel is on the list (fly.listWheel, which may hold the list back; see fly.flyoutLatch).
                        Item { x: nfl.x; width: nfl.width; height: nfl.height
                            WheelHandler { target: null; blocking: false
                                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                onWheel: fly.listWheel() } }
                        // where the list is, as a thin thumb in the gutter (the flyout's own thumb, one step in); only while it moves
                        Loader { active: fly.notifOverflow; visible: active
                            x: notifView.width + Theme.s1; width: 3
                            y: (notifView.height - height) * (nfl.contentY / Math.max(1, nfl.contentHeight - nfl.height))
                            height: Math.max(24, notifView.height * nfl.height / Math.max(1, nfl.contentHeight))
                            sourceComponent: SmoothRect {
                                opacity: nfl.moving ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
                                radius: 2
                                color: Theme.soften(Theme.swText, Theme.aHover)
                            } }
                    }
                }
            }

            // 6 CLIPBOARD ─────────────────────────────────────────────────────────────────
            Column { id: secClip; width: parent.width; spacing: Theme.s4
                // "Clear history" wipes the clipboard history, which cannot be undone, so it asks once
                // more: the first click arms it ("Clear all? Again"), a separate second click wipes. A
                // double-click only re-arms (confirmStep), so it never wipes on a double-click.
                Label { text: qsTr("Clipboard")
                    action: (fly.opened === "clipboard" && fly.clipEntries.length > 0)
                            ? (fly.armedPower === "clip-wipe" ? qsTr("Clear all? Again") : qsTr("Clear history")) : ""
                    onActionTapped: {
                        if (!fly.confirmStep("clip-wipe")) return;
                        fly.clipDo(["clear"], qsTr("The clipboard history was not cleared"));
                    } }
                Column { width: parent.width; spacing: Theme.s4
                    Row_ { icon: "paste"; title: qsTr("Clipboard history"); sub: qsTr("Recent copies")
                        trailing: fly.opened === "clipboard" ? qsTr("Close") : qsTr("Open")
                        onTapped: fly.opened = (fly.opened === "clipboard" ? "" : "clipboard") }
                    Row_ { visible: fly.opened === "clipboard" && fly.clipKnown; icon: fly.clipPaused ? "play" : "pause"
                        title: fly.clipPaused ? qsTr("Paused: new copies are not kept") : qsTr("Pause the history")
                        trailing: fly.clipPaused ? qsTr("Resume") : ""
                        onTapped: fly.clipDo(["recording", fly.clipPaused ? "on" : "off"], qsTr("The clipboard history was not changed")) }
                    Column { visible: fly.opened === "clipboard"; width: parent.width; spacing: Theme.s2
                        Row_ { visible: Theme.rose && fly.clipEntries.length === 0; taps: false; empty: true; icon: "paste"; title: qsTr("Nothing copied yet") }
                        T { visible: !Theme.rose && fly.clipEntries.length === 0; leftPadding: fly.inX; text: qsTr("Nothing copied yet")
                            color: Theme.swBody; font.pixelSize: Theme.tCaption; lineHeight: 28 }
                        Repeater { model: fly.opened === "clipboard" ? fly.clipEntries : []
                            delegate: Row_ { id: ce
                                required property var modelData
                                readonly property string shown: fly.host && fly.host.clipLabel ? fly.host.clipLabel(ce.modelData.text) : String(ce.modelData.text)
                                readonly property bool isPicture: /^\[\[\s*binary data/.test(String(ce.modelData.text))
                                icon: ce.isPicture ? "image" : "paste"; rowH: 44
                                title: ce.shown
                                // like Win+V: into the window you were in. "Copy only" is in the row's menu
                                onTapped: { fly.collapse(); fly.clipDo(["paste", String(ce.modelData.id)], qsTr("Not pasted")); }
                                menuRows: function () {
                                    return [
                                        { label: qsTr("Paste"), action: function () { fly.collapse(); fly.clipDo(["paste", String(ce.modelData.id)], qsTr("Not pasted")); } },
                                        { label: qsTr("Copy only"), action: function () {
                                            Run.cmd(["sh", "-c", "printf '%s' \"$1\" | cliphist decode | wl-copy", "sh", String(ce.modelData.id)], null,
                                                    function (why) { fly.clipFailed(qsTr("Not copied"), why); }); } },
                                        { label: qsTr("Delete from history"), danger: true, action: function () {
                                            // "prune" then takes a picture's preview with it, and reads the list again
                                            Run.cmd(["sh", "-c", "printf '%s' \"$1\" | cliphist delete", "sh", String(ce.modelData.id)],
                                                    function () { fly.clipDo(["prune"], qsTr("The preview was not removed")); },
                                                    function (why) { fly.clipFailed(qsTr("Not deleted"), why); }); } }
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
                            { label: qsTr("Region"),      icon: "screen", cmd: ["nyxus-screenshot", "region"] },
                            { label: qsTr("Window"),      icon: "window", cmd: ["nyxus-screenshot", "window"] },
                            { label: qsTr("Full screen"), icon: "display", cmd: ["nyxus-screenshot", "fullscreen"] },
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
                            { id: "lock",     label: qsTr("Lock"),      icon: "lock",     danger: false, cmd: ["nyxus-lock-guard", "--now"] },
                            { id: "sleep",    label: qsTr("Sleep"),     icon: "sleep",    danger: false, cmd: Sys.sleepCmd },
                            // the one session-end flow (SessionEnd.qml): its confirm card is the question
                            { id: "restart",  label: qsTr("Restart"),   icon: "restart",  danger: true, confirm: false, why: "asks-itself", cmd: ["systemctl", "reboot"] },
                            { id: "shutdown", label: qsTr("Shut down"), icon: "shutdown", danger: true, confirm: false, why: "asks-itself", cmd: ["systemctl", "poweroff"] } ]
                        delegate: Row_ { id: pa
                            required property var modelData
                            readonly property bool armed: fly.armedPower === pa.modelData.id
                            icon: pa.modelData.icon; rowH: 44
                            title: pa.armed ? qsTr("%1 now? Press again").arg(pa.modelData.label) : pa.modelData.label
                            danger: pa.armed
                            onTapped: fly.powerPress(pa.modelData)
                            // the question ends when the pointer and the keyboard both leave the armed row
                            onHotChanged: if (!pa.hot && pa.armed) fly.disarmPower()
                        } }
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
                            slotInset: fly.inSlot
                            onTapped: { fly.collapse(); Quickshell.execDetached(["xdg-open", dk.modelData.mount]); }
                            menuRows: function () {
                                return [
                                    { label: qsTr("Open"), action: function () { fly.collapse(); Quickshell.execDetached(["xdg-open", dk.modelData.mount]); } },
                                    { label: qsTr("Eject"), action: function () { if (fly.host) fly.host.ejectDisk(dk.modelData.dev); } }
                                ];
                            }
                            Link { text: qsTr("Eject"); onTapped: if (fly.host) fly.host.ejectDisk(dk.modelData.dev) } } }
                    Item { width: parent.width; height: 28
                        Link { x: fly.inX; text: qsTr("All settings") + "  ›"; onTapped: if (fly.host) fly.host.openQmlSettings("") } }
                }
            }
        }
    }
    // the scroll position, as a thin thumb on the right edge of the column
    Loader { active: fl.contentHeight > fl.height + 1 && !Theme.rose; visible: active; x: fly.width - Theme.s2 - 1; width: 3; y: fl.y + Theme.s2 + (fl.height - 2 * Theme.s2 - height) * (fl.contentY / Math.max(1, fl.contentHeight - fl.height)); height: Math.max(24, (fl.height - 2 * Theme.s2) * fl.height / Math.max(1, fl.contentHeight))
        sourceComponent: SmoothRect {
            opacity: (fl.moving || scrollAnim.running) ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
            radius: 2
            color: Theme.soften(Theme.swText, Theme.aHover)
        } }
    // ROSE (PORT.md 3.2): the scroll thumb is 4 px, r 2, lavender .32 on a .06 track while there is more to see; it
    // takes the ramp (cobalt at the foot, rose at the top) while hovered, dragged or scrolling. Drag it to scroll.
    Item {
        id: roseThumb
        visible: Theme.rose && fl.contentHeight > fl.height + 1
        x: fly.width - Theme.s3 - 4; y: fl.y + Theme.s4; width: 4; height: fl.height - 2 * Theme.s4
        readonly property bool live: fl.moving || scrollAnim.running || thHov.hovered || thDrag.active
        SmoothRect { anchors.fill: parent; radius: 2; color: Theme.mxBleed ? Theme.mbA(0.06) : Theme.soften(Theme.roseLavender, 0.06) }
        Item {
            id: thumbBox
            width: 4
            height: Math.round(Math.max(24, roseThumb.height * fl.height / Math.max(1, fl.contentHeight)))
            y: Math.round((roseThumb.height - height) * (fl.contentY / Math.max(1, fl.contentHeight - fl.height)))
            SmoothRect { anchors.fill: parent; radius: 2; color: Theme.mxBleed ? Theme.mbA(0.32) : Theme.soften(Theme.roseLilac, 0.32) }
            Rectangle { anchors.fill: parent; radius: 2; antialiasing: true
                opacity: roseThumb.live ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.durHover; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.mxBleed ? Theme.mbW : Theme.rosePink }
                    GradientStop { position: 0.5; color: Theme.mxBleed ? Theme.mbW : Theme.roseViolet }
                    GradientStop { position: 1.0; color: Theme.mxBleed ? Theme.mbT1 : Theme.roseCobalt } } }
        }
        // a kinder target than 4 px
        Item { x: -6; y: thumbBox.y - 4; width: 16; height: thumbBox.height + 8
            HoverHandler { id: thHov; cursorShape: Qt.PointingHandCursor }
            DragHandler { id: thDrag; target: null; xAxis.enabled: false
                property real y0: 0
                onActiveChanged: if (active) y0 = fl.contentY
                onTranslationChanged: if (active) fl.contentY = Math.max(0, Math.min(fl.contentHeight - fl.height,
                    y0 + translation.y * (fl.contentHeight - fl.height) / Math.max(1, roseThumb.height - thumbBox.height))) } }
    }

    // ── state the rows share ──
    // THE CONFIRM QUESTION. A destructive action (a power row with `danger: true` — Restart, Shut down;
    // or "Clear history", which wipes the clipboard) asks once more, keyed on a STRUCTURED id, never a
    // label: the first press arms it ("… now? Press again"), and only a SEPARATE second press acts. A
    // press inside the double-click interval (Application.styleHints, at least 400 ms) after the one that
    // armed it — a double-click's second click, or two quick clicks — only re-arms it, so a double-click
    // never acts; a held key's repeats never arrive (Row_ / the text link drop auto-repeat). One action is
    // armed at a time, held by its id; the question ends after 4 s, when the pointer and keyboard leave a
    // power row, and when the flyout closes (SidePanel calls disarmPower). Lock and Sleep keep the session
    // and act on one press. This is MenuModel.confirmStep's rule, written here because popups-safety's
    // MenuModel is not in this base yet; swap to MenuModel.confirmStep once it lands.
    property string armedPower: ""
    property real armedAt: 0
    readonly property int dblMs: Math.max(400, Number(Application.styleHints.mouseDoubleClickInterval) || 0)
    Timer { id: armTimer; interval: 4000; onTriggered: fly.disarmPower() }
    function disarmPower() { armTimer.stop(); fly.armedPower = ""; fly.armedAt = 0; }
    // true ONLY when this press should act now: a separate press after the arming one. Otherwise it arms
    // (or re-arms, refusing the second click of a double-click) and returns false.
    function confirmStep(id) {
        const now = Date.now();
        if (fly.armedPower !== String(id) || !(now - fly.armedAt >= fly.dblMs)) {
            fly.armedPower = String(id); fly.armedAt = now; armTimer.restart();
            return false;
        }
        fly.disarmPower();
        return true;
    }
    function powerPress(a) {
        if (!a) return;
        // Restart / Shut down: the session-end flow asks (confirm card, then apps close so they can save)
        if (a.id === "restart" || a.id === "shutdown") {
            fly.disarmPower();
            fly.collapse();
            Bus.requestSessionEnd(a.id);
            return;
        }
        if (a.danger === true && !fly.confirmStep(a.id)) return;
        fly.disarmPower();
        fly.collapse();
        Quickshell.execDetached(a.cmd);
    }
    readonly property var clipEntries: fly.h("clipEntries", [])
    readonly property int notifCount: fly.h("notifCount", 0)
    // P1-T11: how tall the notifications list may get before it scrolls in place: about a third of the flyout (36 %),
    // never under 280 px nor over 340, and never more than half of a very short flyout.
    readonly property int notifCap: Math.round(Math.max(Math.min(280, fl.height * 0.5), Math.min(340, fl.height * 0.36)))
    readonly property int notifFade: Theme.s9            // the longest an edge of the list dissolves over
    readonly property bool notifOverflow: nfl.contentHeight > nfl.height + 0.5
    // The flyout is on a scroll that did NOT begin over the list: until it comes to rest the list leaves the wheel alone.
    // Decided from the wheel itself, at the first step that lands on the list: was the flyout already moving, and had the
    // list not just been scrolled? (Not from "the flyout is moving" alone: a scroll that ends at the list's last card goes
    // on into the flyout, and the way back up must still be the list's. Not from hover either: it is not always known.)
    property bool flyoutLatch: false
    property double listWheelAt: 0
    function listWheel() {
        var now = Date.now();
        if (fl.moving && now - fly.listWheelAt > 300) fly.flyoutLatch = true;
        else fly.listWheelAt = now;
    }
    Connections { target: fl; function onMovingChanged() { if (!fl.moving) fly.flyoutLatch = false; } }
    readonly property int btConnected: {
        var d = Sys.btDevices || [], n = 0;
        for (var i = 0; i < d.length; i++) if (d[i] && Sys.btLinked(d[i])) n++;
        return n;
    }
    readonly property var btFirst: {
        var d = Sys.btDevices || [];
        for (var i = 0; i < d.length; i++) if (d[i] && Sys.btLinked(d[i])) return d[i];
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
            rows.push({ label: hst.tileActive(k) ? qsTr("Turn off") : qsTr("Turn on"), action: function () { hst.tileTap(k, true); } });
        if (k === "wifi" && NetWatch.portal)
            rows.unshift({ label: qsTr("Sign in to this network"), action: function () { NetWatch.portalOpen(); } });
        if (k === "nearby") {
            rows.push({ label: qsTr("Look for devices"), action: function () { NearbyShare.scan(); } });
            rows.push({ label: qsTr("Nearby Share settings…"), action: function () { Bus.openSettings("sharing"); } });
        }
        if (k === "hotspot")
            rows.push({ label: qsTr("Hotspot settings…"), action: function () { Bus.openSettings("network"); } });
        if (k === "wifi" || k === "bluetooth")
            rows.push({ label: qsTr("Show the list"), action: function () { fly.showSection(k === "wifi" ? "network" : "bluetooth"); } });
        rows.push({ separator: true, label: qsTr("Order") });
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
    readonly property alias notifFlick: nfl
    readonly property alias notifBox: notifView
}
