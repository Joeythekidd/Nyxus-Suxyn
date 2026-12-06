pragma ComponentBehavior: Bound
// Nyxus Suxyn — THE APP WINDOW. One FloatingWindow chrome for every
// migrated app (Notes, Calculator, Media, Files).
//
// This is the Next Cut template. GTK /opt/nyxus apps do not live here.
// Each app is a QML file in this directory that instantiates AppWindow
// and fills `content`. The live shell owns the instance; `qs ipc` opens it.
//
// ══ WINDOW ═══════════════════════════════════════════════════════════════
// `FloatingWindow`, not PanelWindow: an app you leave open, move, and
// resize — same contract as Settings.qml. Hyprland already floats
// `org.quickshell`. Client-side close because Hyprland draws a border
// and no buttons on a Wayland toplevel.
//
// `color` is transparent so the compositor does not paint a second
// rectangle behind the glass. The FIRST child is an opaque CutRect floor
// (`Theme.surface`) — without it, terminal text reads through the pane
// (owner 2026-08-28, measured in SetSlab.qml: 10.6% transmittance).
// The glass itself is shaders/pane.frag.qsb (the file on disk; there is
// no pane.qsb). Bloom is 0: a floating pane must not spill a 20 px ramp
// onto the desktop (TRK-3651, Pane.qml).
//
// ══ DRAG, AND THE TITLE BAR LIKE A NORMAL WINDOW ════════════════════════
// Dragging the header calls startSystemMove() once the pointer has actually
// MOVED (a DragHandler), not on press: a press that starts the compositor's
// move grab swallows the second click, and a double-click could never be seen.
// The controls sit outside the drag area so a click on one cannot pick the
// window up.
//   minimise      Super+M's own command (nyxus-minimize: special:minimized)
//   maximise      the Super+Shift+F dispatcher (`fullscreen 1`, a toggle)
//   double-click  the header = maximise / restore
//   right-click   the header = window menu: Minimise, Maximise/Restore,
//                 Move to desktop 1-4, Always on top, Close
// Every compositor action targets THIS window by its Hyprland address (WinCtl), so it
// never lands on whatever happened to be active or on a window that shares the title.
//   hover the maximise button = snap layouts (Windows 11); drag the header to a screen
//   edge = snap there; the window reopens where (and as big as) it was last, per monitor.
//
// ══ 2026-11-21 · APPS STEP 5 — three habits for every app ═══════════════
// 1. A "?" in the header (next to the close button) opens Help at that app's
//    page; F1 does the same. The page comes from `helpSlug`, which defaults
//    from `iconName` (helpSlugFor below), so no app file needed touching.
//    Set `helpSlug: ""` in an app to hide the button.
// 2. Esc closes the window — but only when the app did not use the key
//    itself: the handler sits on the content FocusScope, so it only sees an
//    Esc that nothing inside accepted (a sheet, a preview, a search box).
//    `escCloses: false` opts an app out; Notes, Files, Calendar and Reader are out by default (audit M2: a working app's
//    Esc is for cancelling and deselecting, never for losing the window).
// 3. The window remembers its size per app in
//    ~/.config/nyxus/winsize-<key>.json (written after a resize settles,
//    read once at start). No polling: one debounced write per resize.
//
// ══ STRINGS ═════════════════════════════════════════════════════════════
// Title, subtitle, and any default-slot text the consumer does not wrap
// must set an explicit width and `elide: Text.ElideRight`. The header
// title already does. Content is clipped.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

FloatingWindow {
    id: win

    // Consumers override. Empty title is still a window people can close.
    property string titleText: qsTr("App")
    property string subtitleText: ""
    property string iconName: ""
    property bool open: false

    // ── apps step 5 ─────────────────────────────────────────────────
    property string helpSlug: win.helpSlugFor(win.iconName)
    // Esc closes a window only for viewers and utility windows. In a WORKING / DOCUMENT app an Esc that nothing
    // used (cancel a field, deselect, close a sheet) must never throw away the window, as on Windows and macOS
    // (audit M2): Notes, Files, Calendar and Reader keep their windows on Esc. Ctrl+W / Alt+F4 / the close button close them.
    readonly property var escKeeps: ["nyxus-notes", "nyxus-files", "nyxus-calendar", "nyxus-reader"]
    property bool escCloses: win.escKeeps.indexOf(win.iconName) < 0
    property string sizeKey: win.iconName.length ? win.iconName : win.titleText
    readonly property bool helpVisible: win.helpSlug.length > 0
    function helpSlugFor(icon) {
        if (!icon || icon === "nyxus-help") return "";
        var m = {
            "nyxus-files": "files-app",
            "nyxus-media": "media-app",
            "nyxus-store": "installing-apps",
            "nyxus-weather": "apps-small",
            "nyxus-viewer": "apps-small",
            "nyxus-archive": "apps-small",
            "nyxus-brain": "brain-app",
            "nyxus-screenshot": "screenshots",
            "nyxus-clock": "clock-alarms",
            "nyxus-calendar": "calendar-app",
            "nyxus-calculator": "calculator-app",
            "nyxus-notes": "notes-app",
            "nyxus-reader": "reader-app",
            "nyxus-cards": "cards-app",
            "nyxus-clipboard": "clipboard-app",
            "computer": "hardware-app",
            "nyxus-sysmon-gtk": "monitor-app"
        };
        return m[icon] || "apps-tour";
    }
    function openHelp() { if (win.helpVisible) Bus.openHelpAt(win.helpSlug); }

    // ── title-bar actions (minimise / maximise / window menu) ────────────
    // B-F5 (2026-12-02): every action targets THIS window by its Hyprland ADDRESS (WinCtl hands it over when the
    // toplevel maps), never by the title — titles are translated, change at runtime (Notes) and repeat (two Files
    // windows). Maximised and Always-on-top are read from the compositor, so the button, the menu tick and
    // Super+Shift+F / Super+Up can never disagree.
    property string hyprAddress: ""
    readonly property var hyprWin: (win.hyprAddress !== "" && WinCtl.byAddr[win.hyprAddress]) ? WinCtl.byAddr[win.hyprAddress] : null
    readonly property var hyprTop: win.hyprAddress !== "" ? WinCtl.topFor(win.hyprAddress) : null
    property bool maxFlag: false           // only used until the compositor has told us (and without Hyprland)
    readonly property bool maximised: win.hyprWin ? win.hyprWin.fs === 1
        : (win.maxFlag || (win.screen && win.screen.width > 0 && win.width >= win.screen.width - 4))
    readonly property bool alwaysOnTop: win.hyprWin ? win.hyprWin.pinned === true : false
    readonly property int onDesktop: win.hyprWin ? win.hyprWin.wsId : 0
    readonly property string snapZone: { void WinCtl.snapRev; return win.hyprAddress !== "" ? WinCtl.zoneOf(win.hyprAddress) : ""; }
    function _titleRegex() {
        return String(win.titleText).replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    }
    Process { id: winAct }
    // kind: min | max | top | ws | snap ; arg: workspace for ws, zone for snap
    function winDo(kind, arg) {
        const a = win.hyprAddress;
        if (a !== "") {
            if (kind === "min") WinCtl.minimise(a);
            else if (kind === "max") WinCtl.toggleMax(a);
            else if (kind === "top") WinCtl.togglePinned(a);
            else if (kind === "ws") WinCtl.toDesktop(a, String(arg));
            else if (kind === "snap") WinCtl.sync(function () { if (arg === "") WinCtl.unsnap(a); else WinCtl.snap(a, String(arg)); });
            return;
        }
        // The address is not known yet (the first moments after opening): the old title route, as a fallback.
        if (kind === "max") win.maxFlag = !win.maximised;
        // Through HyprCompat, so it works on Hyprland 0.56 and on 0.57 (Lua) alike.
        const sel = "title:^" + win._titleRegex() + "$";
        HyprCompat.dispatch("focuswindow " + sel);
        if (kind === "min") {
            winAct.running = false; winAct.command = ["nyxus-minimize"]; winAct.running = true;
        } else if (kind === "max") {
            HyprCompat.dispatch("fullscreen 1");
        } else if (kind === "top") {
            HyprCompat.dispatch("pin");
        } else if (kind === "ws") {
            HyprCompat.dispatch("movetoworkspacesilent " + String(arg) + "," + sel);
        }
    }
    function windowMenuEntries() {
        var rows = [
            { label: qsTr("Minimise"), action: function () { win.winDo("min"); } },
            { label: win.maximised ? qsTr("Restore") : qsTr("Maximise"),
              action: function () { win.winDo("max"); } },
            { separator: true },
            { label: qsTr("Snap to the left half"), check: win.snapZone === "left", action: function () { win.winDo("snap", "left"); } },
            { label: qsTr("Snap to the right half"), check: win.snapZone === "right", action: function () { win.winDo("snap", "right"); } },
            { separator: true }
        ];
        for (var i = 0; i < Desktops.shown.length; i++) {   // the desktops that exist (Desktops.qml)
            (function (n) {
                rows.push({ label: Desktops.label(n) === String(n) ? qsTr("Move to desktop %1").arg(n)
                                                                    : qsTr("Move to %1 (desktop %2)").arg(Desktops.label(n)).arg(n),
                            check: win.onDesktop === n,
                            action: function () { win.winDo("ws", String(n)); } });
            })(Desktops.shown[i]);
        }
        if (Desktops.canAdd)
            rows.push({ label: qsTr("Move to a new desktop"),
                        action: function () {
                            var n = Desktops.add();
                            if (n > 0) win.winDo("ws", String(n));
                        } });
        rows.push({ separator: true },
                  { label: qsTr("Always on top"), check: win.alwaysOnTop, action: function () { win.winDo("top"); } },
                  { separator: true },
                  { label: qsTr("Close"), danger: true, confirm: false, why: "closes-window", action: function () { win.dismiss(); } });
        return rows;
    }
    function openWindowMenu() {
        Menu.openAtPointer(win.windowMenuEntries(), null, win.titleText, 0, 0);
    }

    property bool sizeReady: false
    readonly property string sizePath: (Quickshell.env("HOME") || "")
        + "/.config/nyxus/winsize-" + win.sizeKey.replace(/[^A-Za-z0-9_-]/g, "_") + ".json"
    FileView {
        id: sizeFile
        path: win.sizePath
        blockLoading: true
        printErrors: false
        atomicWrites: true
    }
    Timer {
        id: sizeSettle
        interval: 800
        // Not while maximised: that size is the screen's, not the window's own,
        // and would be what the app opens at next time.
        onTriggered: if (win.sizeReady && win.visible && win.width > 0 && win.height > 0
                         && !win.maximised && win.snapZone === "")      // nor while snapped: a half is not its size
            sizeFile.setText(JSON.stringify({ w: win.width, h: win.height }))
    }
    Timer {
        id: sizeArm            // ignore the resizes of the window first appearing
        interval: 1500
        onTriggered: win.sizeReady = true
    }
    onWidthChanged: if (win.sizeReady) sizeSettle.restart()
    onHeightChanged: if (win.sizeReady) sizeSettle.restart()
    Component.onCompleted: {
        try {
            const j = JSON.parse(sizeFile.text());
            // Opens no bigger than 1200 x 800 (what the compositor's max_size
            // rule used to enforce for every Nyxus window, which also stopped
            // snap and maximise at that size). The window can still be dragged,
            // snapped or maximised to the full screen once it is open.
            // An app whose own default is bigger than that (Cards 1280x820) keeps its default as the
            // ceiling, or a reopen would shrink it below its first-open size.
            const w = Math.min(Math.round(j.w), Math.max(1200, win.implicitWidth));
            const h = Math.min(Math.round(j.h), Math.max(800, win.implicitHeight));
            if (w >= win.minimumSize.width && h >= win.minimumSize.height
                    && w <= 7680 && h <= 4320) {
                win.implicitWidth = w;
                win.implicitHeight = h;
            }
        } catch (e) { }
        if (win.visible) WinCtl.claim(win);
        // Built already open (an AppSlot builds an app only when it is wanted): the app's own
        // onOpenChanged / onVisibleChanged never saw the change, so replay them once everything is
        // complete. That is where apps load their data, take keys and arm the size memory.
        if (win.open) Qt.callLater(win.replayOpen);
    }
    function replayOpen() {
        if (!win.open) return;
        win.openChanged();
        if (win.visible) win.visibleChanged();
    }
    Component.onDestruction: WinCtl.release(win)

    // Snap layouts: resting the pointer on the maximise button offers the layouts, the way Windows 11 does.
    Timer {
        id: layoutsHover
        interval: 450
        onTriggered: {
            if (!maxHov.hovered || win.hyprAddress === "" || !win.hyprWin) return;
            var p = maxBtn.mapToItem(null, maxBtn.width, maxBtn.height);
            WinCtl.layoutsWanted(win.hyprAddress, win.hyprWin.x + p.x, win.hyprWin.y + p.y + 4);
        }
    }

    // Rim light. Hover on the chrome raises it (HORIZON §4.4 — light, never
    // a second outline colour).
    property real focusLevel: headerHov.hovered ? 1 : 0

    title: win.titleText
    visible: win.open
    color: "transparent"
    // Quickshell 0.3.1 FloatingWindow has no `flags` property (verified
    // load). Hyprland already floats `org.quickshell` and draws no buttons;
    // the close control below is the client-side chrome.

    implicitWidth: 720
    implicitHeight: 480
    minimumSize: Qt.size(420, 280)

    readonly property int headerH: Theme.instTitleH
    readonly property int edge: Theme.s6
    readonly property color ice: Theme.lookPale
    readonly property color iceHair: Theme.lookSeam

    // Safe: the alias target declares no children of its own.
    default property alias content: contentSlot.data

    // Do not assign `open` here — that would break a binding to Bus.
    signal dismissed()
    function dismiss() { win.dismissed() }

    // 2026-11-18: a window closed by the COMPOSITOR (Super+Q / killactive)
    // goes invisible without anyone clearing its Bus.*Open flag, so `open`
    // stayed true and its pollers (Hardware/Sysmon/HardwareCaps) kept
    // spawning helpers behind a window nobody could see. Treat that like the
    // close button.
    // Q-001f (2026-12-05): the visibility binding is ALWAYS put back afterwards, whatever the consumer did.
    // The compositor's close assigned `visible` and so broke `visible: win.open`; it used to be restored only
    // when the consumer cleared `open`, so a consumer that left `open` true (Files during a Save dialog put
    // Bus.filesOpen back to "was open") left a window that could never show again — and the browser that
    // asked for the dialog waited for ever. Now:
    //   · the consumer cleared `open` (every app's close)  -> the window stays closed and opens again normally;
    //   · the consumer kept `open` on purpose (an unsaved-changes question, Viewer / ShotEditor) -> the window
    //     comes straight back with its question, as a close with unsaved work does on Windows and macOS.
    // `open` itself is never assigned here: that would cut the consumer's binding to its Bus flag.
    // Q-001g (2026-12-05): the kept-open re-show waits for the compositor to FINISH the close. Re-showing
    // from Qt.callLater ran while the old surface was still being torn down, so the request was lost and the
    // window stayed open-but-invisible for good (Gate 2 run vq001f-G: Viewer with an unsaved edit). Now a
    // timer re-shows it once the old surface is gone, from a clean hidden state (visible=false, then the
    // binding), and a check after that tries again (at most 3 times) if the window still is not up.
    property bool _rebinding: false
    property int _reshowTries: 0
    function _rebindVisible() {
        win._rebinding = false;
        win.visible = Qt.binding(function () { return win.open; });
    }
    function _reshow() {
        if (!win.open) { win._reshowTries = 0; win._rebindVisible(); return; }   // closed meanwhile: plain rebind
        win.visible = false;            // from a clean hidden state, so the binding below really maps a new surface
        win._rebindVisible();
        reshowCheck.restart();
    }
    Timer { id: reshowTimer; interval: 220; onTriggered: win._reshow() }
    Timer {
        id: reshowCheck
        interval: 450
        onTriggered: {
            if (win.open && !win.visible && win._reshowTries < 3) {
                win._reshowTries += 1;
                console.warn("AppWindow: '" + win.titleText + "' did not come back; trying again (" + win._reshowTries + ")");
                win._rebinding = true;
                reshowTimer.restart();
            } else win._reshowTries = 0;
        }
    }
    onVisibleChanged: {
        if (win.visible) { win.sizeReady = false; sizeArm.restart(); WinCtl.claim(win); }
        else { sizeSettle.stop(); layoutsHover.stop(); WinCtl.release(win); win.maxFlag = false; }
        if (!win.visible && win.open && !win._rebinding) {
            win.dismissed();
            if (!win.open) win._rebindVisible();
            else {
                // kept open: show it again once this close has finished (not from inside the change handler)
                console.info("AppWindow: '" + win.titleText + "' kept open after a compositor close; showing it again");
                win._rebinding = true;
                reshowTimer.restart();
            }
        }
    }

    // ── 0 · opaque floor ──────────────────────────────────────────────
    CutRect {
        anchors.fill: parent
        radius: Theme.r3
        color: Theme.surface
    }

    // ── 1 · pane.frag.qsb — the glass ────────────────────────────────
    ShaderEffect {
        id: pane
        anchors.fill: parent
        fragmentShader: Qt.resolvedUrl("shaders/pane.frag.qsb")
        blending: true

        property vector4d geom: Qt.vector4d(width, height, 0, 0)
        property vector4d radii: Qt.vector4d(Theme.r3, Theme.r3, Theme.r3, Theme.r3)
        property vector4d body: Qt.vector4d(Theme.panelMid.r, Theme.panelMid.g,
                                            Theme.panelMid.b, Theme.panelMid.a)
        property vector4d look: Qt.vector4d(Theme.e2Rim, 0.42, 0.55, win.focusLevel)
        property vector4d state: Qt.vector4d(Math.max(0.02, Theme.rimDisp0
            + Theme.rimDispGain * Math.max(0, Math.min(1, win.focusLevel))),
            Theme.lookMagma ? 0.90 : 0, 0, 0)
        property vector4d sweep0: Theme.lookStop(0)
        property vector4d sweep1: Theme.lookStop(1)
        property vector4d sweep2: Theme.lookStop(2)
        property vector4d sweep3: Theme.lookStop(3)
        property vector4d sweep4: Theme.lookStop(4)

        Behavior on look {
            PropertyAnimation {
                duration: Theme.durQuick
                easing.type: Easing.Bezier
                easing.bezierCurve: Theme.curveMove
            }
        }
    }

    // ── 2 · swell (widget stack, same stops as Settings) ─────────────
    CutRect {
        anchors.fill: parent
        radius: Theme.r3
        gradTop: Theme.swellGroundTop
        gradMid: Theme.swellGroundMid
        gradFoot: Theme.swellGroundFoot
    }

    GlassEdge {
        anchors.fill: parent
        radiusTL: Theme.r3; radiusTR: Theme.r3
        radiusBR: Theme.r3; radiusBL: Theme.r3
        body: 0
        wash: 0
        glaze: 1.0
        edging: 1.0
        bleed: 1.0
    }

    Rectangle {
        anchors.fill: parent
        radius: Theme.r3
        color: "transparent"
        antialiasing: true
        border.width: 1
        border.color: Theme.soften(win.iceHair, 0.45)
    }

    // ── chrome ───────────────────────────────────────────────────────
    ColumnLayout {
        // B7: the window's own title is the QWindow title; the content pane says what app it is
        Accessible.role: Accessible.Pane
        Accessible.name: win.titleText
        Accessible.description: win.subtitleText
        anchors.fill: parent
        anchors.margins: 1
        spacing: 0

        Item {
            id: header
            Layout.fillWidth: true
            Layout.preferredHeight: win.headerH
            Layout.maximumHeight: win.headerH
            z: 10                    // above the content, so the chrome buttons' tooltips (KitTip) are not clipped or hidden

            HoverHandler { id: headerHov }

            Item {
                Accessible.ignored: true
                id: drag
                anchors.fill: parent
                anchors.rightMargin: (win.helpVisible ? 84 : 44) + 2 * (32 + Theme.s3)
                HoverHandler { cursorShape: Qt.SizeAllCursor }
                DragHandler {
                    target: null
                    acceptedButtons: Qt.LeftButton
                    onActiveChanged: if (active) win.startSystemMove()
                }
                // Two taps within 400 ms. Timed here rather than read from
                // tapCount, which restarts on a compositor-synthesised pointer.
                property double lastTap: 0
                TapHandler {
                    acceptedButtons: Qt.LeftButton
                    onTapped: {
                        var now = Date.now();
                        if (now - drag.lastTap < 400) {
                            drag.lastTap = 0;
                            win.winDo("max");
                        } else {
                            drag.lastTap = now;
                        }
                    }
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: win.openWindowMenu()
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: win.edge
                anchors.rightMargin: Theme.s3
                spacing: Theme.s3

                CrystalGem {
                    visible: win.iconName.length > 0
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 28
                    Layout.alignment: Qt.AlignVCenter
                    iconName: win.iconName
                    hot: headerHov.hovered
                    on: win.open
                }

                // ── APP KIT · the window's own type ─────────────────────
                // Was: the title in FaceKit.fTech (ORBITRON, the chunky techno
                // face the theme reserves for "the BIG readouts only - a
                // lock-screen clock, a gauge centre", Theme.qml:3136) with the
                // subtitle in the MONO face beside it. That is the wide-display
                // + mono mix the app windows are called out for, and it was on
                // the chrome, so EVERY app wore it while the Settings window
                // beside it set its own title in Inter Display at tTitle.
                // Now the shell's one title pair: Theme.fUiTitle at Theme.tTitle
                // for the name, Theme.fUi at Theme.tCaption + 1 for the
                // subtitle - exactly what the Settings breadcrumb's last crumb
                // and its page caption use (Settings.qml:948-959).
                // NOTE FOR THE OWNER: this is the ONLY change to AppWindow
                // chrome in this mock. The frame, edge, rim, icon and window
                // buttons are untouched. Two font families; trivially reverted.
                Row {
                    Layout.fillWidth: true
                    Layout.maximumWidth: header.width - 4 * 32 - 4 * Theme.s3 - win.edge - Theme.s3
                                       - (win.iconName.length > 0 ? 28 + Theme.s3 : 0)
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s3
                    clip: true

                    Text {
                        id: ttl
                        width: Math.min(implicitWidth, parent.width)
                        text: win.titleText
                        color: FaceKit.text
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tTitle
                        font.weight: Font.DemiBold
                        font.hintingPreference: Theme.textHint
                        renderType: Theme.textRender
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        wrapMode: Text.NoWrap
                    }

                    Text {
                        visible: win.subtitleText.length > 0
                        anchors.baseline: ttl.baseline
                        width: Math.max(0, Math.min(implicitWidth, parent.width - ttl.width - Theme.s3))
                        text: win.subtitleText
                        color: Theme.textMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption + 1
                        font.hintingPreference: Theme.textHint
                        renderType: Theme.textRender
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        wrapMode: Text.NoWrap
                    }
                }

                // icon buttons: 32 x 32, cut TL/BR 4 (same bevel as SetButton small)
                Item {
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Help")
                    Accessible.focusable: true
                    Accessible.onPressAction: win.openHelp()
                    Keys.onReturnPressed: function (e) { win.openHelp(); e.accepted = true; }
                    Keys.onSpacePressed: function (e) { win.openHelp(); e.accepted = true; }
                    FocusRing { anchors.fill: parent; radius: Theme.r2; active: parent.activeFocus }
                    id: helpBtn
                    visible: win.helpVisible
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    Layout.alignment: Qt.AlignVCenter
                    SetEtch {
                        anchors.fill: parent
                        cut: Theme.instChamferSm
                        edge: helpHov.hovered ? FaceKit.instLine : FaceKit.instLineSoft
                        fill: helpTap.pressed ? FaceKit.instWashHot : helpHov.hovered ? FaceKit.instWash : "transparent"
                    }
                    NyxIcon {
                        anchors.centerIn: parent
                        name: "help"; size: 16
                        color: helpHov.hovered ? FaceKit.text : FaceKit.instMuted
                    }
                    HoverHandler { id: helpHov; cursorShape: Qt.PointingHandCursor }
                    KitTip { hovered: helpHov.hovered; text: qsTr("Help"); kbd: "F1"; alignEnd: true }
                    TapHandler { id: helpTap; onTapped: win.openHelp() }
                }

                // minimise / maximise: same 32 x 32 etched button as help and close
                Item {
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Minimise")
                    Accessible.focusable: true
                    Accessible.onPressAction: win.winDo("min")
                    Keys.onReturnPressed: function (e) { win.winDo("min"); e.accepted = true; }
                    Keys.onSpacePressed: function (e) { win.winDo("min"); e.accepted = true; }
                    FocusRing { anchors.fill: parent; radius: Theme.r2; active: parent.activeFocus }
                    id: minBtn
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    Layout.alignment: Qt.AlignVCenter
                    SetEtch {
                        anchors.fill: parent
                        cut: Theme.instChamferSm
                        edge: minHov.hovered ? FaceKit.instLine : FaceKit.instLineSoft
                        fill: minTap.pressed ? FaceKit.instWashHot : minHov.hovered ? FaceKit.instWash : "transparent"
                    }
                    NyxIcon {
                        anchors.centerIn: parent
                        name: "minus"; size: 16
                        color: minHov.hovered ? FaceKit.text : FaceKit.instMuted
                    }
                    HoverHandler { id: minHov; cursorShape: Qt.PointingHandCursor }
                    KitTip { hovered: minHov.hovered; text: qsTr("Minimise"); kbd: ""; alignEnd: true }
                    TapHandler { id: minTap; onTapped: win.winDo("min") }
                }

                Item {
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Maximise")
                    Accessible.focusable: true
                    Accessible.onPressAction: { layoutsHover.stop(); WinCtl.layoutsClose(); win.winDo("max"); }
                    Keys.onReturnPressed: function (e) { { layoutsHover.stop(); WinCtl.layoutsClose(); win.winDo("max"); }; e.accepted = true; }
                    Keys.onSpacePressed: function (e) { { layoutsHover.stop(); WinCtl.layoutsClose(); win.winDo("max"); }; e.accepted = true; }
                    FocusRing { anchors.fill: parent; radius: Theme.r2; active: parent.activeFocus }
                    id: maxBtn
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    Layout.alignment: Qt.AlignVCenter
                    SetEtch {
                        anchors.fill: parent
                        cut: Theme.instChamferSm
                        edge: maxHov.hovered ? FaceKit.instLine : FaceKit.instLineSoft
                        fill: maxTap.pressed ? FaceKit.instWashHot : maxHov.hovered ? FaceKit.instWash : "transparent"
                    }
                    // square = maximise; two offset squares = restore
                    Item {
                        anchors.centerIn: parent
                        width: 12; height: 12
                        readonly property color ink: maxHov.hovered ? FaceKit.text : FaceKit.instMuted
                        Rectangle {
                            visible: !win.maximised
                            anchors.fill: parent
                            color: "transparent"
                            border.width: 1; border.color: parent.ink
                        }
                        Rectangle {
                            visible: win.maximised
                            x: 3; y: 0; width: 9; height: 9
                            color: "transparent"
                            border.width: 1; border.color: parent.ink
                        }
                        Rectangle {
                            visible: win.maximised
                            x: 0; y: 3; width: 9; height: 9
                            color: Theme.surface
                            border.width: 1; border.color: parent.ink
                        }
                    }
                    HoverHandler {
                        id: maxHov
                        cursorShape: Qt.PointingHandCursor
                        onHoveredChanged: {
                            if (hovered) { if (WinCtl.snapLayoutsOn) layoutsHover.restart(); }
                            else { layoutsHover.stop(); WinCtl.layoutsLeft(); }
                        }
                    }
                    KitTip { hovered: maxHov.hovered; text: win.maximised ? qsTr("Restore") : qsTr("Maximise"); kbd: ""; alignEnd: true }
                    TapHandler { id: maxTap; onTapped: { layoutsHover.stop(); WinCtl.layoutsClose(); win.winDo("max"); } }
                }

                Item {
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Close")
                    Accessible.focusable: true
                    Accessible.onPressAction: win.dismiss()
                    Keys.onReturnPressed: function (e) { win.dismiss(); e.accepted = true; }
                    Keys.onSpacePressed: function (e) { win.dismiss(); e.accepted = true; }
                    FocusRing { anchors.fill: parent; radius: Theme.r2; active: parent.activeFocus }
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    Layout.alignment: Qt.AlignVCenter
                    SetEtch {
                        anchors.fill: parent
                        cut: Theme.instChamferSm
                        edge: closeHov.hovered ? Theme.soften(Theme.danger, 0.56) : FaceKit.instLineSoft
                        fill: closeHov.hovered ? Theme.soften(Theme.danger, 0.18) : "transparent"
                    }
                    NyxIcon {
                        anchors.centerIn: parent
                        name: "x"; size: 16
                        color: closeHov.hovered ? FaceKit.text : FaceKit.instMuted
                    }
                    HoverHandler { id: closeHov; cursorShape: Qt.PointingHandCursor }
                    KitTip { hovered: closeHov.hovered; text: qsTr("Close"); kbd: "Ctrl+W"; alignEnd: true }
                    TapHandler { id: closeTap; onTapped: win.dismiss() }
                }
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Theme.hair
                color: FaceKit.instLineSoft
            }
        }

        // A FocusScope so the window's keys land inside the app, and Esc / F1
        // that no app item accepted bubble up to the handlers here.
        FocusScope {
            id: contentSlot
            // APP KIT: the window's mark, published onto an ITEM so the content
            // inside can find it by walking `parent`. `iconName` lives on the
            // FloatingWindow, which is a QObject and NOT in any item's parent
            // chain, so a walk can never reach it — AppSummary's first attempt
            // at this silently found nothing and drew a blank gutter.
            property string appIconName: win.iconName
            property string appTitleText: win.titleText
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: win.edge
            clip: true
            focus: true
            Keys.onEscapePressed: function (ev) {
                if (win.escCloses) { win.dismiss(); ev.accepted = true; }
                else ev.accepted = false;
            }
            Keys.onPressed: function (ev) {
                // Ctrl+W / Ctrl+Q close the window in every app built on AppWindow (fix-apps).
                // Apps that handle these keys themselves accept the event first.
                if ((ev.modifiers & Qt.ControlModifier) && (ev.key === Qt.Key_W || ev.key === Qt.Key_Q)) {
                    win.dismiss();
                    ev.accepted = true;
                    return;
                }
                if (ev.key === Qt.Key_F1 && win.helpVisible) {
                    win.openHelp();
                    ev.accepted = true;
                }
            }
        }
    }
}
