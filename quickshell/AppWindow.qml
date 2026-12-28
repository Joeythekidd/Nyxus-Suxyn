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
// `color` is transparent; the glass is StartSlab (the widget-card recipe, r2 + seam), see
// "THE GLASS" below. No opaque floor and no SkyBehind: same as the widget cards.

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
import "appkit/CornerArtPlaces.js" as CornerArtPlaces

FloatingWindow {
    id: win

    // Consumers override. Empty title is still a window people can close.
    property string titleText: qsTr("App")
    property string subtitleText: ""
    property string iconName: ""
    property string accentKey: win.iconName      // its row in Theme.appHueIndex, where that is not its icon's name
    property bool open: false

    // ── APP IDENTITY (polish-1207 D) ────────────────────────────────
    // The window's own accent, from its icon key. Everything that means "this one is active / chosen / now"
    // inside the window takes this; everything that is MATERIAL (glass, wells, tiles, shadows, hairlines, type)
    // stays identical to every other window, so the app is recognisably itself and recognisably this system.
    // An app that is not in the table falls back to ice, so nothing can look broken.
    readonly property color accent:    Theme.mxBleed ? Theme.swaW : Theme.rose ? Theme.appAccent(win.accentKey) : FaceKit.instAcc
    readonly property color accentDim: Theme.mxBleed ? Theme.swaLow : Theme.rose ? Theme.appAccentDim(win.accentKey) : FaceKit.instAcc
    // how a child finds its window's accent without every call site having to pass it down
    readonly property bool isAppWindow: true

    // ── apps step 5 ─────────────────────────────────────────────────
    property string helpSlug: win.helpSlugFor(win.iconName)
    // Esc closes a window only for viewers and utility windows. In a WORKING / DOCUMENT app an Esc that nothing
    // used (cancel a field, deselect, close a sheet) must never throw away the window, as on Windows and macOS
    // (audit M2): Notes, Files, Calendar and Reader keep their windows on Esc. Ctrl+W / Alt+F4 / the close button close them.
    readonly property var escKeeps: ["nyxus-notes", "nyxus-files", "nyxus-calendar", "nyxus-reader"]
    property bool escCloses: win.escKeeps.indexOf(win.iconName) < 0
    property string sizeKey: win.iconName.length ? win.iconName : win.titleText
    readonly property bool helpVisible: win.helpSlug.length > 0
    readonly property var markOf: ({ "nyxus-files": "folder", "nyxus-store": "bag", "nyxus-notes": "note", "nyxus-weather": "cloud", "nyxus-clock": "clock",
        "nyxus-calculator": "calc", "nyxus-viewer": "img", "nyxus-calendar": "cal", "nyxus-media": "music", "nyxus-mail": "mail", "nyxus-reader": "book",
        "nyxus-editor": "pen", "nyxus-archive": "box", "nyxus-control": "chip", "nyxus-sysmon-gtk": "task", "nyxus-help": "help", "nyxus-condition": "shield",
        "nyxus-brain": "brain", "nyxus-clipboard": "clip", "nyxus-screenshot": "cam" })
    function helpSlugFor(icon) {
        if (!icon || icon === "nyxus-help") return "";
        var m = {
            "nyxus-files": "files-app",
            "nyxus-media": "media-app",
            "nyxus-store": "installing-apps",
            "nyxus-weather": "weather-app",
            "nyxus-viewer": "photos-app",
            "nyxus-archive": "archive-app",
            "nyxus-condition": "condition-app",
            "nyxus-screenshot": "screenshots",
            "nyxus-clock": "clock-alarms",
            "nyxus-calendar": "calendar-app",
            "nyxus-calculator": "calculator-app",
            "nyxus-notes": "notes-app",
            "nyxus-reader": "reader-app",
            "nyxus-editor": "text-editor-app",
            "nyxus-mail": "mail-app",
            "nyxus-clipboard": "clipboard-app",
            "nyxus-control": "hardware-app",
            "nyxus-sysmon-gtk": "monitor-app"
        };
        return m[icon] || "apps-tour";
    }
    function openHelp() { if (win.helpVisible) Bus.openHelpAt(win.helpSlug); }

    // ── the title-bar buttons for the keyboard and the screen reader (P1-A11y1) ──
    // Help / Minimise / Maximise / Close were bare Items with a TapHandler: Orca met four unnamed, role-less
    // shapes in every app built on AppWindow, and Tab never reached them. Each is now a named Button on the
    // Tab chain that Space / Enter / Orca's "press" act on, and draws the shell's FocusRing when it has focus.
    // Focus on a button must not swallow the window keys the content area handles (Esc, Ctrl+W/Q, F1):
    // chromeKey() gives those the same meaning here.
    function chromeKey(ev, act) {
        if (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
            act();
            ev.accepted = true;
        } else if ((ev.modifiers & Qt.ControlModifier) && (ev.key === Qt.Key_W || ev.key === Qt.Key_Q)) {
            win.dismiss();
            ev.accepted = true;
        } else if (ev.key === Qt.Key_Escape && win.escCloses) {
            win.dismiss();
            ev.accepted = true;
        } else if (ev.key === Qt.Key_F1 && win.helpVisible) {
            win.openHelp();
            ev.accepted = true;
        }
    }
    function maxToggle() { layoutsHover.stop(); WinCtl.layoutsClose(); win.winDo("max"); }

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
        for (var i = 1; i <= 10; i++) {   // B-F13: the same ten desktops Task View has
            (function (n) {
                rows.push({ label: qsTr("Move to desktop %1").arg(n), check: win.onDesktop === n,
                            action: function () { win.winDo("ws", String(n)); } });
            })(i);
        }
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

    // ══ FITS THE SCREEN IT OPENS ON (P1-T2, 2026-12-18) ═════════════════════
    // An app names the size it wants (Hardware 1180 x 900, Mail 1280 x 800, Calculator 400 x 720 ...). On a
    // 1366 x 768 or 1280 x 800 laptop the room above the taskbar is 684 or 716 px, so those windows opened with
    // their foot under the bar and off the screen, and a window whose own minimum was taller than that could not
    // be pulled back onto it at all. This is the ONE place that is settled, for every app, so no app file
    // carries a screen size of its own:
    //   · the room is the WORK AREA of the monitor a new window opens on, which is the focused one (the
    //     compositor's own rule for a floating window). WinCtl already has it from the compositor (the monitor
    //     less what the bar reserves: no bar on a TV, so no bar is taken off there). With no Hyprland (the test
    //     session) it is the window's screen less the bar's zone (Theme.chromeH).
    //   · a window opens no bigger than that room less one gutter (Theme.s8) on each side, so it still reads as
    //     a window with the desktop around it. It is never made smaller than the app's own minimum: the app
    //     drew that layout, and at 1366 x 768 every app's minimum already fits the room.
    //   · only when the room itself is smaller than an app's minimum is the minimum lowered to the room, so the
    //     window can always be brought wholly onto the screen.
    //   · the fit never WRITES the app's size or minimum. It lays its own value over them through the three
    //     Bindings below (_fitW / _fitH / _fitMin), and a Binding that is switched off gives the app's own
    //     value back, its BINDING included (Media sizes itself from `tv`). So a laptop never shrinks an app for
    //     good, and an app moved to a bigger screen sizes itself for that screen again. (Cycle 2, 12-18: the
    //     first cut assigned implicitWidth / implicitHeight, which replaced the app's binding with a number;
    //     Media clamped on a 768p panel then kept that height on a TV.) 0 / off = nothing laid over.
    // WHEN: Quickshell gives a FloatingWindow a new size only while it is hidden (ProxyFloatingWindow::trySetWidth,
    // 0.3.2), and a shown-again window keeps the size it last had. So the fit runs when the window is built
    // (the surface does not exist yet, also for a window built already open: measured), each time it goes
    // hidden, and whenever the room changes while it is hidden. It never resizes a window somebody is looking at.
    property int _fitW: 0
    property int _fitH: 0
    property size _fitMin: Qt.size(0, 0)
    property bool _fitMinOn: false
    Binding { target: win; property: "implicitWidth";  value: win._fitW;   when: win._fitW > 0;  restoreMode: Binding.RestoreBindingOrValue }
    Binding { target: win; property: "implicitHeight"; value: win._fitH;   when: win._fitH > 0;  restoreMode: Binding.RestoreBindingOrValue }
    Binding { target: win; property: "minimumSize";    value: win._fitMin; when: win._fitMinOn;  restoreMode: Binding.RestoreBindingOrValue }
    function workArea() {
        const m = WinCtl.focusedMon();
        if (m && m.ww > 0 && m.wh > 0) {
            // The compositor takes the bar's zone off a monitor only once the bar's layer is on it, and WinCtl
            // asks for monitors on window events, not when a layer opens. So at a cold start (the first app,
            // opened from the keyboard before any window event) the work area can still be the whole monitor,
            // and the window opened with its foot under the bar. The bar is on every monitor but the TV,
            // and not in arcade mode (Bar.qml `visible`, the same Prefs.isTvScreen), and it always reserves Theme.chromeH: where it must be
            // there and nothing has been taken off the height yet, take it off here. Once the compositor has
            // taken it off (or a top panel has) its own figure is the one used.
            const barHere = !Prefs.isTvScreen(m);
            return { w: m.ww, h: (barHere && m.wh >= m.h && m.h > Theme.chromeH) ? m.h - Theme.chromeH : m.wh };
        }
        const s = win._scr;
        // (no compositor figures at all: the screen's own size, less the bar where the bar is)
        if (s && s.width > 0 && s.height > Theme.chromeH) return { w: s.width, h: Prefs.isTvScreen(s) ? s.height : s.height - Theme.chromeH };
        return null;
    }
    readonly property var _scr: win.screen
    // the room as one value: a change of it while the window is hidden is the only thing that re-runs the fit
    readonly property string _room: { const a = win.workArea(); return a ? (a.w + "x" + a.h) : ""; }
    property bool _fitArmed: false     // not before the remembered size has been read (Component.onCompleted)
    on_RoomChanged: if (win._fitArmed && !win.visible) win.fitToScreen()
    function fitToScreen() {
        const a = win.workArea();
        if (!a) return;
        // Step back first: with the three Bindings off, the app's own size and minimum are in force again, its
        // bindings worked out afresh for where it is now. Read those, then lay over only what this room needs.
        // (Only ever while hidden or not yet shown, see WHEN above, so nobody sees the step.)
        win._fitW = 0; win._fitH = 0; win._fitMinOn = false;
        const om = win.minimumSize;
        const mw = Math.min(om.width, a.w), mh = Math.min(om.height, a.h);
        if (mw !== om.width || mh !== om.height) { win._fitMin = Qt.size(mw, mh); win._fitMinOn = true; }
        const aw = Math.max(mw, a.w - 2 * Theme.s8), ah = Math.max(mh, a.h - 2 * Theme.s8);
        const ow = win.implicitWidth, oh = win.implicitHeight;
        // never under the minimum either: a size remembered on a screen that lowered it must not stay below it here
        const w = Math.max(mw, Math.min(ow, aw)), h = Math.max(mh, Math.min(oh, ah));
        // A hidden window that was left bigger than this whole room (dragged that big on a larger screen, or
        // full screen) while its wanted size already fits: nothing above changes, so nothing would be sent to
        // it. One pixel off and back makes the wanted size take, and leaves the app's own value in force.
        // A size somebody chose that fits the room is left alone.
        if (w !== ow) win._fitW = w;
        else if (!win.visible && win.width > a.w) { win._fitW = w - 1; win._fitW = 0; }
        if (h !== oh) win._fitH = h;
        else if (!win.visible && win.height > a.h) { win._fitH = h - 1; win._fitH = 0; }
    }

    Component.onCompleted: {
        try {
            const j = JSON.parse(sizeFile.text());
            // Opens no bigger than 1200 x 800 (what the compositor's max_size
            // rule used to enforce for every Nyxus window, which also stopped
            // snap and maximise at that size). The window can still be dragged,
            // snapped or maximised to the full screen once it is open.
            // An app whose own default is bigger than that (e.g. 1280x820) keeps its default as the
            // ceiling, or a reopen would shrink it below its first-open size.
            const w = Math.min(Math.round(j.w), Math.max(1200, win.implicitWidth));
            const h = Math.min(Math.round(j.h), Math.max(800, win.implicitHeight));
            // Held against the minimum as it will be on THIS screen: on a screen smaller than the app's own
            // minimum the fit lowers it to the room, and a size remembered there is a real one.
            const ra = win.workArea(), mn = win.minimumSize;
            const mnW = ra ? Math.min(mn.width, ra.w) : mn.width, mnH = ra ? Math.min(mn.height, ra.h) : mn.height;
            if (w >= mnW && h >= mnH
                    && w <= 7680 && h <= 4320) {
                win.implicitWidth = w;
                win.implicitHeight = h;
            }
        } catch (e) { }
        win._fitArmed = true;
        win.fitToScreen();      // after the remembered size: that is fitted to this screen too
        if (win.visible) WinCtl.claim(win);
        // Built already open (AppSlot builds an app when it is wanted): the app's own onOpenChanged / onVisibleChanged never
        // saw a change, and that is where apps load their data, take the keys and arm the size memory. Replay them.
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
    readonly property color ice: Theme.swaLookPale
    readonly property color iceHair: Theme.swaUiSeam

    // Safe: the alias target declares no children of its own.
    default property alias content: contentSlot.data

    // ── THE SKY BEHIND THE CORNER (T-0317) ──────────────────────────
    // A still ASCII picture of the night sky behind the top of the window (AppCornerArt.qml): the owner's "art in the
    // corner that sits behind the rest". Some windows have one and each has its OWN, in its own place and size; the
    // working windows (the editor, mail, pictures, video, screenshots, the clipboard) have none. Settings is not an
    // AppWindow: its rooms and pages have their own, and the constellation stands at the foot of its index (Settings.qml).
    //   sky        the picture of this window, by its icon: a row of appkit/CornerArtPlaces.js WINDOWS (T-0319: in the
    //              window's upper right corner, as large as the moon in Files, down to skyDown). What the app draws in front of
    //              it is found by the picture itself, so an app has nothing to say. An app sets `sky: null` for none.
    //   Files      is the measure the others are held to, and keeps its own numbers: { piece, side, w (how wide the picture's
    //              ground is), x, y, r (the middle of the piece on that ground and its radius), seed, stars }, and says itself
    //   skyFloor   how far down the window the picture may show (Files: down to its cards),
    //   skyCovers  what stands in front of it there, and
    //   skyKey     something that changes when one of `skyCovers` has moved.
    // Settings > Appearance has no switch for it yet; `sky_art` in settings.json (SettingsStore) turns all of them off.
    readonly property var skyOf: ({
        "nyxus-files":      { piece: "crescent",  side: "right", w: 630, x: 452, y: 146, r: 144, seed: 3, stars: 0.968 }
    })
    property var sky: win.skyOf[win.iconName] || CornerArtPlaces.WINDOWS[win.iconName] || null
    readonly property int skyDown: 192               // a window's picture ends here, above most of what the app shows
    property real skyFloor: 0
    property var skyCovers: []
    property string skyKey: ""
    readonly property bool skyOn: !!win.sky && SettingsStore.value("sky_art", true) !== false && !Theme.highContrast      // (an app may leave it room: none where none is drawn)
    readonly property Item skyItem: skyArt          // for tests: what was painted, and that it takes no pointer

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
        else { win.sizeReady = false; sizeArm.stop(); sizeSettle.stop(); layoutsHover.stop(); WinCtl.release(win); win.maxFlag = false; Qt.callLater(win.fitToScreen); }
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

    // ── THE GLASS · one recipe (decision #93, 12-06) ─────────────────
    // Exactly the widget card's glass: WidgetColumn.qml `component Glass: StartSlab
    // { cornerRadius: Theme.r2; seam: true }`, used as-is (Pane + swell + GlassEdge +
    // MirrorEdge + seam all live inside StartSlab). Replaces the hand-built ShaderEffect
    // pane, plain-Rectangle seam, opaque Theme.swaSurface floor and edging 1.0.
    StartSlab {
        anchors.fill: parent
        cornerRadius: Theme.r2
        seam: true
        floorOn: true      // recipe rule: floating surfaces true (StartSlab.qml:154); blur is off, so without it windows behind read through
        richGain: Theme.rdGlassGain      // readable-dark-1212: a window is a big panel: the glass's own plum reaches further in (same peak)
    }
    // polish-1207 D — the app's own light, on top of the untouched glass.
    // The StartSlab above is the ONE glass recipe and is not modified (rule 45): this is a sibling laid OVER
    // it, exactly as the app-icon tile lays its bloom over its own ground. Each window therefore carries a
    // whisper of its app's hue at the top — Files azure, Notes violet, Media magenta — while the glass, the
    // wells, the tiles, the shadows, the type and the spacing stay identical in every window.
    // No `edge` here: the glass already has its own edge and a second rim would fight it.
    HueWash {
        anchors.fill: parent
        radius: Theme.r2
        hue: win.accent
        edge: false
        // 12-09 (the owner, head): OFF. The per-app hue wash ('Media magenta' etc., teal under rose) is the
        // 'whole app is teal' / 'teal in everything else' he wants gone. Apps keep the neutral StartSlab glass,
        // no colour tint — uniform dark like the OSD / the widget cards.
        visible: false
    }

    // ── chrome ───────────────────────────────────────────────────────
    ColumnLayout {
        id: chrome
        z: 1                         // over the sky (declared after this, so no child of the window changes its place)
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

                // [iconchip-1206] the title-bar app icon is the flat IconChip (decision #95)
                // sw-apps-1211: under "black from the glass" the app's own mark is its white line glyph, no coloured plate
                // T-0171: the mark of a window is its app's own icon, the same picture as on the bar and in Start. The white
                // line glyph stays for Magma, for "White app icons" and for an app the theme does not draw. Same 26 px slot.
                Item {
                    id: markBox
                    visible: Theme.mxBleed && win.iconName.length > 0
                    Layout.preferredWidth: 22; Layout.preferredHeight: 22
                    Layout.leftMargin: 2; Layout.rightMargin: 2
                    Layout.alignment: Qt.AlignVCenter
                    LookIcons.Art { id: titleArt; visible: titleArt.drawn; anchors.centerIn: parent; size: 22; name: LookIcons.colour ? win.iconName : "" }
                    NyxIcon {
                        visible: !titleArt.drawn
                        anchors.centerIn: parent
                        name: win.markOf[win.iconName] || "apps"
                        size: 18
                        color: Theme.swaW
                    }
                }
                Loader { id: markPlate; active: win.iconName.length > 0 && !Theme.mxBleed; visible: active; Layout.preferredWidth: 28; Layout.preferredHeight: 28; Layout.alignment: Qt.AlignVCenter
                    sourceComponent: SetAppIcon {
                        icon: win.iconName
                        name: win.titleText
                        size: 28
                    } }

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
                        textFormat: Text.PlainText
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
                        id: subTtl
                        visible: win.subtitleText.length > 0
                        anchors.baseline: ttl.baseline
                        width: Math.max(0, Math.min(implicitWidth, parent.width - ttl.width - Theme.s3))
                        textFormat: Text.PlainText
                        text: win.subtitleText
                        color: Theme.swaTextSoft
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
                    id: helpBtn
                    visible: win.helpVisible
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    Layout.alignment: Qt.AlignVCenter
                    SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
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
                    KitTip { mx: Theme.mx; hovered: helpHov.hovered || helpBtn.activeFocus; text: qsTr("Help"); kbd: "F1"; alignEnd: true }
                    TapHandler { id: helpTap; onTapped: win.openHelp() }
                    FocusRing { anchors.fill: parent; radius: Theme.r1; active: helpBtn.activeFocus }
                    activeFocusOnTab: helpBtn.visible
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Help")
                    Accessible.description: qsTr("Open the help for this app (F1)")
                    Accessible.focusable: true
                    Accessible.onPressAction: win.openHelp()
                    Keys.onPressed: function (ev) { win.chromeKey(ev, win.openHelp); }
                }

                // minimise / maximise: same 32 x 32 etched button as help and close
                Item {
                    id: minBtn
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    Layout.alignment: Qt.AlignVCenter
                    SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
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
                    KitTip { mx: Theme.mx; hovered: minHov.hovered || minBtn.activeFocus; text: qsTr("Minimise"); kbd: ""; alignEnd: true }
                    TapHandler { id: minTap; onTapped: win.winDo("min") }
                    FocusRing { anchors.fill: parent; radius: Theme.r1; active: minBtn.activeFocus }
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Minimise")
                    Accessible.focusable: true
                    Accessible.onPressAction: win.winDo("min")
                    Keys.onPressed: function (ev) { win.chromeKey(ev, function () { win.winDo("min"); }); }
                }

                Item {
                    id: maxBtn
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    Layout.alignment: Qt.AlignVCenter
                    SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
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
                            border.width: 1; border.color: Theme.mxBleed ? Theme.swaRing(parent.ink) : parent.ink
                        }
                        Rectangle {
                            visible: win.maximised
                            x: 3; y: 0; width: 9; height: 9
                            color: "transparent"
                            border.width: 1; border.color: Theme.mxBleed ? Theme.swaRing(parent.ink) : parent.ink
                        }
                        Rectangle {
                            visible: win.maximised
                            x: 0; y: 3; width: 9; height: 9
                            color: Theme.swaSurface
                            border.width: 1; border.color: Theme.mxBleed ? "transparent" : parent.ink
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
                    KitTip { mx: Theme.mx; hovered: maxHov.hovered || maxBtn.activeFocus; text: win.maximised ? qsTr("Restore") : qsTr("Maximise"); kbd: ""; alignEnd: true }
                    TapHandler { id: maxTap; onTapped: win.maxToggle() }
                    FocusRing { anchors.fill: parent; radius: Theme.r1; active: maxBtn.activeFocus }
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: win.maximised ? qsTr("Restore") : qsTr("Maximise")
                    Accessible.focusable: true
                    Accessible.onPressAction: win.maxToggle()
                    Keys.onPressed: function (ev) { win.chromeKey(ev, win.maxToggle); }
                }

                Item {
                    id: closeBtn
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    Layout.alignment: Qt.AlignVCenter
                    SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
                        anchors.fill: parent
                        cut: Theme.instChamferSm
                        edge: closeHov.hovered ? Theme.soften(Theme.swaDangerMi, 0.56) : FaceKit.instLineSoft
                        fill: closeHov.hovered ? Theme.soften(Theme.swaDangerMi, 0.18) : "transparent"
                    }
                    NyxIcon {
                        anchors.centerIn: parent
                        name: "x"; size: 16
                        color: closeHov.hovered ? FaceKit.text : FaceKit.instMuted
                    }
                    HoverHandler { id: closeHov; cursorShape: Qt.PointingHandCursor }
                    KitTip { mx: Theme.mx; hovered: closeHov.hovered || closeBtn.activeFocus; text: qsTr("Close"); kbd: "Ctrl+W"; alignEnd: true }
                    TapHandler { id: closeTap; onTapped: win.dismiss() }
                    FocusRing { anchors.fill: parent; radius: Theme.r1; active: closeBtn.activeFocus }
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Close")
                    Accessible.description: qsTr("Close this window (Ctrl+W)")
                    Accessible.focusable: true
                    Accessible.onPressAction: win.dismiss()
                    Keys.onPressed: function (ev) { win.chromeKey(ev, win.dismiss); }
                }
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Theme.hair
                color: Theme.mxBleed ? "transparent" : FaceKit.instLineSoft
            }
            // the first time the window opens, its content goes in over the first frames (not in contentSlot: one more child
            // there would move the wear seeds of everything after it)
            FirstFrame { slot: contentSlot; open: win.open }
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
            readonly property var markOf: win.markOf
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

    // ── the sky behind the corner (T-0317): under the chrome and the content, over the glass ─────────────────────────
    // Declared LAST on purpose: the wear of the pools is seeded from a thing's place among its parent's children
    // (MbPool._plant), and a new child before the chrome would have moved the chrome and with it every seed in every app.
    AppCornerArt {
        id: skyArt
        readonly property var s: win.skyOn ? win.sky : null
        readonly property bool own: !!skyArt.s && skyArt.s.r !== undefined      // a row with numbers of its own (Files)
        place: skyArt.s && !skyArt.own ? skyArt.s : null
        over: skyArt.place ? chrome : null                 // the title bar and all that the app shows
        piece: skyArt.own ? skyArt.s.piece : ""
        pieceX: skyArt.own ? skyArt.s.x : 0
        pieceY: skyArt.own ? skyArt.s.y : 0
        pieceR: skyArt.own ? skyArt.s.r : 0
        seed: skyArt.own && skyArt.s.seed ? skyArt.s.seed : 0
        stars: skyArt.own && skyArt.s.stars ? skyArt.s.stars : 0.975
        width: skyArt.s ? Math.min(skyArt.own ? skyArt.s.w : 520, win.width - Theme.s2) : 0
        height: skyArt.own ? Math.max(0, Math.max(win.headerH + win.edge, win.skyFloor) - Theme.s1) : Math.min(win.skyDown - Theme.s1, win.height - Theme.s2)
        y: Theme.s1
        x: win.width - skyArt.width - Theme.s1
        covers: skyArt.own ? [markBox, markPlate, ttl, subTtl, helpBtn, minBtn, maxBtn, closeBtn].concat(win.skyCovers) : []
        // the title bar's own things move with the window's width and with what the title says
        coverKey: !skyArt.own ? "" : [win.width, ttl.width, subTtl.width, subTtl.visible, helpBtn.visible, win.skyKey].join("/")
    }
}
