// Nyxus Suxyn — PULL-GLANCE: the live top drop-down. The edge, the sheet, and
// the one live host that feeds DropGlance.qml the day at a glance.
//
// This is the GLANCE surface of the owner's §ruling (2026-11-29): pull down to
// SEE your day — agenda, weather, now playing, a couple of peeks, the machine.
// It holds NO toggles and launches NO apps; the side flyout keeps every control
// and the Start menu keeps every launch. The two never repeat each other.
//
// It REPLACES the control-centre PullDown.qml (six switches + two sliders),
// which duplicated the flyout. The open/close machinery here is PullDown's,
// proven in the fog-bar work: a 2 px edge strip across the middle third with a
// lit grip, a hold-to-open, a move-away-to-close, Escape, a focus grab, and the
// full-screen guard. The CONTENT is the new glance (DropGlance), and the data is
// read from the singletons the rest of the shell already has, so the glance can
// never disagree with the widgets or the flyout.
//
// OPENS:  pointer held on the top edge · a click on the grip · `qs ipc call
//         nyxus pulldown` (Super+N). CLOSES: Escape · a click outside · pointer
//         away 0.6 s · flyout/Start/Task View/power opening · a window going
//         full screen. COST AT REST: one 2 px strip, no timers, no polls (the
//         body is not built until the first pull; the clock and the vitals probe
//         run only while the sheet is open).
//
// ⚠ LIVE-WIRING NOTES FOR THE LEAD (mock not merged):
//   · Vitals read Sys.cpuPercent / memPercent / gpuPercent / cpuTempC /
//     uptimeText directly — Sys already keeps the 2 s CPU/RAM sampler, so the
//     glance adds no second sampler and opens no Monitor window.
//   · Agenda uses Reminders.upcoming(); if the owner wants true calendar EVENTS
//     (calendar-io.py) rather than reminders/alarms, swap the source in
//     `_buildAgenda()` — the host contract is unchanged.
//   · Clipboard uses `cliphist list` head; confirm cliphist is the owner's
//     clip store (the Settings clipboard page already assumes it).
//
// © 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick

Scope {
    id: pd

    readonly property var screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    readonly property bool open: Bus.pullDownOpen

    function _fullscreenNow() {
        var mon = pd.screen ? Hyprland.monitorFor(pd.screen) : null;
        var ws = mon ? mon.activeWorkspace : null;
        return !!(ws && ws.hasFullscreen === true);
    }
    readonly property bool fullscreen: pd._fullscreenNow()
    onFullscreenChanged: if (pd.fullscreen) Bus.pullDownOpen = false

    readonly property bool edgeWanted: SettingsStore.boolValue("pulldown_edge", true)
    readonly property bool onTv: pd.screen && String(pd.screen.name || "").indexOf("HDMI") === 0
    readonly property bool armed: pd.edgeWanted && !pd.fullscreen && !pd.onTv && !Prefs.arcadeMode

    readonly property int holdMs: 200
    readonly property int awayMs: 600
    readonly property int gripW: 64

    property bool _built: false
    onOpenChanged: {
        if (pd.open) { pd._built = true; glanceHost.refresh(); }
        pd._entered = false;
    }
    property bool _entered: false

    property real t: pd.open ? 1 : 0
    Behavior on t {
        enabled: !Prefs.reducedMotion
        NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic }
    }

    Connections {
        target: Bus
        function onFlyoutOpenChanged()   { if (Bus.flyoutOpen)   Bus.pullDownOpen = false; }
        function onLauncherOpenChanged() { if (Bus.launcherOpen) Bus.pullDownOpen = false; }
        function onTaskViewOpenChanged() { if (Bus.taskViewOpen) Bus.pullDownOpen = false; }
        function onPowerOpenChanged()    { if (Bus.powerOpen)    Bus.pullDownOpen = false; }
    }

    // ══ the live host: everything DropGlance draws, read from the shell's
    //    own singletons, built/refreshed only while the sheet is open ══════
    SystemClock { id: clock; precision: SystemClock.Minutes; enabled: pd.open }

    QtObject {
        id: glanceHost

        // ── clock ──
        readonly property string clockTime: Qt.formatDateTime(clock.date, Prefs.timeFmt)
        readonly property string clockDate: Qt.formatDateTime(clock.date, "dddd, d MMMM")

        // ── agenda (Reminders.upcoming → the glance shape) ──
        property var agenda: []
        property int noticeCount: Sys.notifications && Sys.notifications.values ? Sys.notifications.values.length : 0
        function _rel(ts) {
            var now = Date.now(), d = new Date(ts), mins = Math.round((ts - now) / 60000);
            if (mins <= 0) return qsTr("now");
            if (mins < 60) return qsTr("in %1m").arg(mins);
            var sameDay = (new Date()).toDateString() === d.toDateString();
            if (sameDay) { var h = Math.round(mins / 60); return qsTr("in %1h").arg(h); }
            var tmr = new Date(); tmr.setDate(tmr.getDate() + 1);
            if (tmr.toDateString() === d.toDateString()) return qsTr("tomorrow");
            return Qt.formatDate(d, "ddd");
        }
        function _when(ts) {
            var d = new Date(ts), sameDay = (new Date()).toDateString() === d.toDateString();
            return sameDay ? Qt.formatTime(d, Prefs.timeFmt)
                           : Qt.formatDate(d, "ddd") + " " + Qt.formatTime(d, Prefs.timeFmt);
        }
        function _buildAgenda() {
            var src = (typeof Reminders !== "undefined" && Reminders.upcoming) ? Reminders.upcoming(5) : [];
            var out = [], now = Date.now();
            for (var i = 0; i < src.length; i++) {
                var it = src[i];
                out.push({
                    when: glanceHost._when(it.ts),
                    rel: glanceHost._rel(it.ts),
                    text: String(it.text || ""),
                    kind: it.kind || "reminder",
                    hot: (it.ts - now) <= 3600000      // within the hour
                });
            }
            glanceHost.agenda = out;
        }
        readonly property var noticeTop: {
            var v = Sys.notifications && Sys.notifications.values ? Sys.notifications.values : [], out = [];
            for (var i = v.length - 1; i >= 0 && out.length < 2; i--)
                out.push({ app: String(v[i].appName || qsTr("Notice")), text: String(v[i].summary || v[i].body || "") });
            return out;
        }

        // ── weather (forecast-io.py cache, flattened) ──
        property var fx: null
        readonly property bool wxHas: !!fx && fx.ok === true
        readonly property var _now: wxHas ? fx.now : ({})
        readonly property string wxPlace: wxHas && fx.place ? fx.place : ""
        readonly property string wxTemp: wxHas ? (_now.temp + "°") : "—"
        readonly property string wxCond: wxHas ? ((_now.text || "") + " · " + _now.temp + "°" + ((fx.units && fx.units.temp) || "")) : ""
        readonly property string wxFeels: wxHas ? qsTr("Feels %1°").arg(_now.feels) : ""
        readonly property string wxKind: wxHas ? (_now.kind || "clouds") : "clouds"
        readonly property bool wxDay: wxHas ? (_now.day !== false) : true
        readonly property string wxHiLo: (wxHas && fx.days && fx.days.length) ? (fx.days[0].hi + "° / " + fx.days[0].lo + "°") : ""
        function _hhmm(mins) {
            if (mins < 0) return "—";
            var d = new Date(); d.setHours(Math.floor(mins / 60), mins % 60, 0, 0);
            return Qt.formatTime(d, Prefs.timeFmt);
        }
        readonly property string wxSun: {
            if (!wxHas || !fx.days || !fx.days.length) return "";
            var nowMin = (new Date()).getHours() * 60 + (new Date()).getMinutes(), d0 = fx.days[0];
            if (d0.sunrise >= 0 && nowMin < d0.sunrise) return qsTr("Sunrise %1").arg(_hhmm(d0.sunrise));
            if (d0.sunset >= 0 && nowMin < d0.sunset) return qsTr("Sunset %1").arg(_hhmm(d0.sunset));
            if (fx.days.length > 1 && fx.days[1].sunrise >= 0) return qsTr("Sunrise %1").arg(_hhmm(fx.days[1].sunrise));
            return "";
        }
        readonly property var wxDays: {
            if (!wxHas || !fx.days) return [];
            var out = [], names = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"];
            for (var i = 0; i < fx.days.length && out.length < 4; i++) {
                var d = fx.days[i], dt = d.date ? new Date(d.date) : new Date(Date.now() + i * 86400000);
                out.push({ label: names[dt.getDay()], kind: d.kind || "clouds", day: true, hi: d.hi + "°", lo: d.lo + "°" });
            }
            return out;
        }
        // the live sky in the hero: the first screen's own sky, cropped
        readonly property bool skyLive: true
        readonly property real skyX: 0
        readonly property real skyY: 0
        readonly property int skyW: pd.screen ? pd.screen.width : 1920
        readonly property int skyH: pd.screen ? pd.screen.height : 1080

        // ── now playing (MediaSource) ──
        property int _mpTick: 0
        readonly property bool mpHas: MediaSource.present
        readonly property string mpTitle: MediaSource.displayTitle || ""
        readonly property string mpSub: MediaSource.displaySubtitle || ""
        readonly property string mpSource: MediaSource.sourceLabel || ""
        readonly property string mpArt: MediaSource.artUrl || ""
        readonly property string mpSeed: MediaSource.displayTitle || ""
        readonly property bool mpPlaying: MediaSource.playing
        readonly property real _mpPos: { glanceHost._mpTick; return MediaSource.positionSec(); }
        readonly property real mpFrac: MediaSource.lengthSec > 0 ? Math.max(0, Math.min(1, _mpPos / MediaSource.lengthSec)) : -1
        function _fmt(sec) {
            if (!(sec >= 0)) return "";
            var s = Math.floor(sec), m = Math.floor(s / 60), h = Math.floor(m / 60);
            function p(n) { return (n < 10 ? "0" : "") + n; }
            return h > 0 ? h + ":" + p(m % 60) + ":" + p(s % 60) : m + ":" + p(s % 60);
        }
        readonly property string mpTimes: MediaSource.lengthSec > 0 ? (_fmt(_mpPos) + " / " + _fmt(MediaSource.lengthSec)) : ""

        // ── peeks ──
        property string clipText: ""
        property string noteLine: ""

        // ── machine (read straight from Sys, which already keeps a 2 s CPU/RAM
        //    sampler — no second sampler, no Monitor window, no extra process) ──
        readonly property string uptime: Sys.uptimeText || ""
        readonly property var vitals: {
            var out = [];
            out.push({ label: "CPU", val: Sys.cpuPercent + "%" + (Sys.cpuTempC > 0 ? "  " + Sys.cpuTempC + "°C" : ""),
                       v: Sys.cpuPercent / 100, tone: Sys.cpuPercent > 85 ? "hot" : "" });
            if (Sys.hasGpu)
                out.push({ label: "GPU", val: Sys.gpuPercent + "%", v: Sys.gpuPercent / 100, tone: "" });
            out.push({ label: "RAM", val: Sys.memText.length > 0 ? Sys.memText : (Sys.memPercent + "%"),
                       v: Sys.memPercent / 100, tone: Sys.memPercent > 90 ? "hot" : "" });
            return out;
        }

        // refresh the pull-time snapshots (agenda, clipboard, weather, note)
        function refresh() {
            glanceHost._buildAgenda();
            wxFile.reload();
            clipProc.running = true;
            noteFile.reload();
        }
    }

    // weather cache (read-only view; the widgets own the fetcher)
    FileView {
        id: wxFile
        path: Quickshell.env("HOME") + "/.cache/nyxus/forecast.json"
        blockLoading: false
        watchChanges: true
        printErrors: false
        onFileChanged: wxFile.reload()
        onLoaded: { try { glanceHost.fx = JSON.parse(wxFile.text()); } catch (e) {} }
    }
    // scratch note first line (the widget's own note file)
    FileView {
        id: noteFile
        path: Quickshell.env("HOME") + "/.local/share/nyxus/note.txt"
        blockLoading: false
        printErrors: false
        onLoaded: {
            var lines = String(noteFile.text()).split("\n");
            for (var i = 0; i < lines.length; i++) { var s = lines[i].trim(); if (s) { glanceHost.noteLine = s; return; } }
            glanceHost.noteLine = "";
        }
    }
    // the last thing copied
    Process {
        id: clipProc
        command: ["sh", "-c", "cliphist list 2>/dev/null | head -1 | cut -f2-"]
        stdout: StdioCollector { onStreamFinished: glanceHost.clipText = String(text).trim(); }
    }
    // keep the song's progress moving while the sheet is open
    Timer {
        running: pd.open && MediaSource.playing
        interval: 1000; repeat: true
        onTriggered: glanceHost._mpTick++
    }

    // ══ the edge: a 2 px strip across the middle third, and the grip ══════
    PanelWindow {
        id: edge
        screen: pd.screen
        anchors { top: true }
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "nyxus-pulldown-edge"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        mask: Region { item: strip }
        visible: pd.armed && !pd.open && pd.t < 0.001
        implicitWidth: pd.screen ? Math.round(pd.screen.width / 3) : 640
        implicitHeight: 8

        Item {
            id: strip
            width: parent.width
            height: 2
            HoverHandler { id: edgeHover }
            TapHandler { id: edgeTap; onTapped: Bus.togglePullDown() }
        }
        readonly property bool hot: pd.armed && edgeHover.hovered && !pd.open
        onHotChanged: edge.hot ? holdTimer.restart() : holdTimer.stop()
        Timer { id: holdTimer; interval: pd.holdMs; onTriggered: if (edge.hot) Bus.togglePullDown() }
        Rectangle {
            x: Math.round((parent.width - pd.gripW) / 2)
            y: 3
            width: pd.gripW; height: 2; radius: 1
            color: edgeTap.pressed ? Theme.text : Theme.soften(Theme.lookSeam, edgeHover.hovered ? 1.0 : 0.72)
            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
        }
    }

    // ══ the sheet ════════════════════════════════════════════════════════
    PanelWindow {
        id: win
        screen: pd.screen
        anchors { top: true }
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "nyxus-pulldown"
        WlrLayershell.keyboardFocus: pd.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        mask: Region { item: catcher }
        HyprlandFocusGrab { windows: [win]; active: pd.open; onCleared: Bus.pullDownOpen = false }
        visible: pd.open || pd.t > 0.001
        implicitWidth: (body.item ? body.item.sheetW : 1258) + Theme.bloomPad * 2
        implicitHeight: (body.item ? body.item.sheetH : 320) + Theme.bloomPad

        Shortcut { sequence: "Escape"; enabled: pd.open; onActivated: Bus.pullDownOpen = false }

        readonly property bool away: pd.open && pd._entered && !sheetHover.hovered && !holding.active
        onAwayChanged: win.away ? awayTimer.restart() : awayTimer.stop()
        Timer { id: awayTimer; interval: pd.awayMs; onTriggered: if (win.away) Bus.pullDownOpen = false }

        Item {
            id: catcher
            x: Theme.bloomPad
            y: 0
            width: body.item ? body.item.sheetW : 0
            height: body.item ? Math.max(0, body.item.y + body.item.sheetH) : 0
            HoverHandler { id: sheetHover; onHoveredChanged: if (hovered) pd._entered = true }
            PointHandler { id: holding; acceptedButtons: Qt.LeftButton }
            Loader {
                id: body
                active: pd._built
                sourceComponent: sheetComp
            }
        }
    }

    Component {
        id: sheetComp
        DropGlance {
            id: sheet
            host: glanceHost
            // 0 shut, 1 down — slides the whole sheet down from behind the edge
            y: -Math.round((1 - pd.t) * (sheet.sheetH + Theme.s8))
            opacity: Math.min(1, pd.t * 3)
        }
    }
}
