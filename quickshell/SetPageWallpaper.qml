pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings > Personalization > Wallpaper.
//
// The one place to change and look at wallpapers, the way a real OS does it
// (2026-11-30, replaces the retired "Wallpaper Studio" app and the old
// SetPageBackground picker):
//
//   NOW / PREVIEW   a big picture of what is on the desktop, or of the tile you
//                   just clicked, with Set / Cancel / Back-to-previous
//   LIVE            the living Starlight sky on/off (sky_mode, one switch)
//   PICTURES        a searchable thumbnail grid of every wallpaper on the machine
//                   (system pack + user pack + the ones you add), filter chips,
//                   click = preview, double-click or Set = apply
//   ADD YOUR OWN    Choose pictures… (file dialog) or drop files on the grid
//   SLIDESHOW       rotate on a timer (nyxus-wall-cycle) + "Next now"
//   PER WORKSPACE   a different picture on each workspace (nyxus-workspace-wallpaperd)
//
// Backend, none of it reinvented:
//   apply      nyxus-set-wallpaper FULLPATH   (grow-from-cursor ripple, accent follow,
//                                              wallpaper.conf persistence)
//   helper     nyxus-wallpaper-ctl            (list / add / cycle / ws; wraps the
//                                              existing bins, deletes nothing)
//   reach      sky_mode=wallpaper when you pick a still, so you SEE it (a sky is a
//              Bottom-layer surface and wins the pixel over a still). The Live switch
//              puts Starlight back.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Wallpaper")
    blurb: qsTr("Pick a picture, see it, set it.")

    // ── state ─────────────────────────────────────────────────────────────
    property var all: []                 // [{slug,label,path,source,layeredBase}]
    property string currentSlug: ""
    property string currentPath: ""
    property string previousPath: ""     // what was on the desktop before the last Set
    property string previewPath: ""      // the clicked tile ("" = showing current)
    property string filter: "all"        // all | mine | included
    property string query: ""
    property string lastError: ""
    property string lastNote: ""
    property bool probed: false
    property bool cycleOn: false
    property int cycleSecs: 900
    property bool wsDaemonOn: false
    property var wsMap: ({})             // id(string) -> path
    property bool wsAll: false
    property bool dropHot: false

    readonly property color iceFocus: Theme.mxBleed ? Theme.mbW : Theme.litState[0]
    readonly property color copper: Theme.mxBleed ? Theme.mbT2 : Theme.instHotRung   // burnt copper, the "this is only a preview" mark

    readonly property string skyMode: SettingsStore.stringValue("sky_mode", "headliner")
    readonly property bool liveOn: page.skyMode === "headliner"

    readonly property string shownPath: page.previewPath !== "" ? page.previewPath : page.currentPath
    readonly property bool previewing: page.previewPath !== "" && page.previewPath !== page.currentPath

    function prettyLabel(slug) {
        var s = String(slug).replace(/^suxyn-/, "").replace(/^nyxus-/, "").replace(/[-_]+/g, " ");
        return s.replace(/\b\w/g, function (c) { return c.toUpperCase(); });
    }
    function baseName(p) {
        var b = String(p).split("/").pop();
        return b.replace(/\.[^.]+$/, "");
    }
    function recFor(path) {
        for (var i = 0; i < page.all.length; ++i)
            if (page.all[i].path === path) return page.all[i];
        return null;
    }
    function labelFor(path) {
        if (!path) return "";
        var r = page.recFor(path);
        return r ? r.label : page.prettyLabel(page.baseName(path));
    }
    function sourceLabel(path) {
        var r = page.recFor(path);
        if (!r) return qsTr("Picture");
        return r.source === "user" ? qsTr("Yours") : (r.source === "pack" ? qsTr("Included") : qsTr("System"));
    }

    readonly property var shown: {
        var q = page.query.trim().toLowerCase();
        var out = [];
        for (var i = 0; i < page.all.length; ++i) {
            var r = page.all[i];
            if (page.filter === "mine" && r.source !== "user") continue;
            if (page.filter === "included" && r.source === "user") continue;
            if (q !== "" && r.label.toLowerCase().indexOf(q) < 0 && r.slug.toLowerCase().indexOf(q) < 0) continue;
            out.push(r);
        }
        return out;
    }
    readonly property int mineCount: {
        var n = 0;
        for (var i = 0; i < page.all.length; ++i) if (page.all[i].source === "user") n++;
        return n;
    }

    LiveMark { id: applyMark; visible: false; actual: page.currentSlug !== "" ? page.currentSlug : page.currentPath }

    onReshown: page.refresh()
    Component.onCompleted: page.refresh()

    function refresh() {
        if (!listProc.running) listProc.running = true;
        if (!curProc.running) curProc.running = true;
        if (!stateProc.running) stateProc.running = true;
    }

    // `nyxus-wallpaper-ctl` lives in ~/.local/bin (and /usr/local/bin once installed); a
    // Process started from the shell does not always have ~/.local/bin on its PATH.
    readonly property string ctlPre: 'PATH="$HOME/.local/bin:/usr/local/bin:$PATH"; '

    // ── reads ─────────────────────────────────────────────────────────────
    Process {
        id: listProc
        command: ["sh", "-c", page.ctlPre + "nyxus-wallpaper-ctl list"]
        stdout: StdioCollector {
            onStreamFinished: {
                var out = [];
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var f = lines[i].split("\t");
                    if (f.length < 3 || f[0] === "") continue;
                    out.push({ slug: f[0], label: page.prettyLabel(f[0]), path: f[1],
                               source: f[2], layeredBase: f.length > 3 ? f[3] : "" });
                }
                page.all = out;
                page.probed = true;
            }
        }
    }

    Process {
        id: curProc
        command: ["sh", "-c", page.ctlPre + "nyxus-wallpaper-ctl current"]
        stdout: StdioCollector {
            onStreamFinished: {
                var line = String(this.text).replace(/\n$/, "");
                var tab = line.indexOf("\t");
                if (tab < 0) return;
                page.currentSlug = line.slice(0, tab);
                page.currentPath = line.slice(tab + 1);
            }
        }
    }

    // slideshow + workspace state in one pass: three key=value lines and the ws json
    Process {
        id: stateProc
        command: ["sh", "-c", page.ctlPre
            + 'echo "cycle=$(nyxus-wallpaper-ctl cycle status)"; '
            + 'echo "secs=$(nyxus-wallpaper-ctl cycle interval)"; '
            + 'echo "wsd=$(nyxus-wallpaper-ctl ws daemon status)"; '
            + 'echo "ws=$(nyxus-wallpaper-ctl ws list)"']
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var ln = lines[i];
                    if (ln.indexOf("cycle=") === 0) page.cycleOn = ln.slice(6) === "on";
                    else if (ln.indexOf("secs=") === 0) page.cycleSecs = parseInt(ln.slice(5)) || 900;
                    else if (ln.indexOf("wsd=") === 0) page.wsDaemonOn = ln.slice(4) === "on";
                    else if (ln.indexOf("ws=") === 0) {
                        var m = {};
                        try {
                            var arr = JSON.parse(ln.slice(3));
                            for (var k = 0; k < arr.length; ++k) m[String(arr[k].id)] = arr[k].wallpaper;
                        } catch (e) { m = {}; }
                        page.wsMap = m;
                    }
                }
            }
        }
    }

    // ── Starlight (the second machine's stars) ──────────────────────────────────────
    readonly property bool starlightOn: page.skyMode === "headliner" && !SettingsStore.boolValue("living_wallpaper", false)
    function applyStarlight() {
        SettingsStore.setValues({ sky_mode: "headliner", living_wallpaper: false });
        SettingsStore.flush();
    }

    // ── delete (to the Trash, never rm) ───────────────────────────────────
    property var delTarget: null         // record awaiting the in-app confirm
    property var trashedFiles: []        // original paths of the last trash, for Undo
    property string trashedLabel: ""
    // A system picture lives under /usr/share and can't be trashed by the user.
    function deleteBlock(rec) {
        if (!rec) return "";
        if (rec.path === page.currentPath) return qsTr("In use right now. Pick another picture first.");
        if (rec.source === "system") return qsTr("Part of the system. It can't be removed here.");
        return "";
    }
    function askDelete(rec) {
        if (page.deleteBlock(rec) !== "" || trashProc.running) return;
        page.delTarget = rec;
    }
    function confirmDelete() {
        var rec = page.delTarget;
        if (!rec || trashProc.running || page.deleteBlock(rec) !== "") { page.delTarget = null; return; }
        page.delTarget = null;
        var stem = String(rec.path).replace(/\.[^.\/]+$/, "");
        var files = [rec.path, stem + "-bg.png", stem + "-fg.png"];
        page._pendingTrash = files;
        page.trashedLabel = rec.label;
        trashProc.command = ["sh", "-c",
            'for f in "$@"; do [ -e "$f" ] && gio trash -- "$f" && echo "trashed	$f"; done; true', "sh"].concat(files);
        trashProc.running = true;
    }
    property var _pendingTrash: []
    Process {
        id: trashProc
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).split("\n"), got = [];
                for (var i = 0; i < lines.length; ++i)
                    if (lines[i].indexOf("trashed\t") === 0) got.push(lines[i].slice(8));
                page.trashedFiles = got;
                if (got.length > 0) { page.lastNote = qsTr("Moved to Trash."); page.lastError = ""; }
                else page.lastError = qsTr("Couldn't move that picture to the Trash.");
                if (page.previewPath !== "" && got.indexOf(page.previewPath) >= 0) page.previewPath = "";
            }
        }
        onExited: page.refresh()
    }
    // Undo: put each file back from ~/.local/share/Trash/files (only if nothing took its place).
    Process {
        id: undoProc
        onExited: { page.trashedFiles = []; page.lastNote = qsTr("Restored."); page.refresh(); }
    }
    function undoDelete() {
        if (page.trashedFiles.length === 0 || undoProc.running) return;
        undoProc.command = ["sh", "-c",
            'T="${XDG_DATA_HOME:-$HOME/.local/share}/Trash/files"; for f in "$@"; do b="${f##*/}"; [ -e "$T/$b" ] && [ ! -e "$f" ] && mv -n -- "$T/$b" "$f" && rm -f -- "$T/../info/$b.trashinfo"; done; true', "sh"].concat(page.trashedFiles);
        undoProc.running = true;
    }

    // ── apply ─────────────────────────────────────────────────────────────
    function layeredBaseFor(path) {
        var r = page.recFor(path);
        return r ? r.layeredBase : "";
    }
    // A picture with a layer pair becomes sky_mode=layered; any other still is sky_mode=wallpaper.
    function applySkyFor(layeredBase) {
        if (layeredBase)
            SettingsStore.setValues({ sky_mode: "layered", layered_wall_base: layeredBase });
        else
            SettingsStore.setValue("sky_mode", "wallpaper");
        SettingsStore.flush();
    }

    Process {
        id: applyProc
        stdout: StdioCollector {
            onStreamFinished: {
                if (String(this.text).indexOf("applied:") >= 0) {
                    page.lastError = "";
                    page.previewPath = "";
                    page.refresh();
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "") {
                    console.warn("Wallpaper: " + m);
                    page.lastError = qsTr("Could not set the wallpaper.");
                    applyMark.fail();
                }
            }
        }
        onExited: function (code) {
            if (code !== 0 && !applyMark.failed) {
                page.lastError = qsTr("Could not set the wallpaper.");
                applyMark.fail();
            }
            page.refresh();
        }
    }

    function applyPath(path) {
        if (applyProc.running || !path) return;
        var rec = page.recFor(path);
        page.previousPath = page.currentPath !== path ? page.currentPath : page.previousPath;
        applyMark.request(rec ? rec.slug : page.baseName(path));
        page.applySkyFor(rec ? rec.layeredBase : "");
        applyProc.command = ["sh", "-c",
            page.ctlPre
          + '[ -f "$1" ] && [ -r "$1" ] || { echo "cannot read $1" >&2; exit 1; }; '
          + 'exec nyxus-set-wallpaper "$1"',
            "sh", path];
        applyProc.running = true;
    }

    // ── generic helper call (cycle / ws / add) ────────────────────────────
    property var _after: null
    Process {
        id: actProc
        stdout: StdioCollector {
            onStreamFinished: { page.lastNote = String(this.text).trim().split("\n").pop(); }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "") { console.warn("Wallpaper: " + m); page.lastError = m.split("\n").pop(); }
            }
        }
        onExited: function () {
            page.refresh();
            if (page._after) { var f = page._after; page._after = null; f(); }
        }
    }
    function ctl(args, after) {
        if (actProc.running) return;
        page._after = after || null;
        actProc.command = ["sh", "-c", page.ctlPre + 'exec nyxus-wallpaper-ctl "$@"', "sh"].concat(args);
        actProc.running = true;
    }

    // ── add your own ──────────────────────────────────────────────────────
    SetPickFile {
        id: pickWalls
        title: qsTr("Add wallpapers")
        accept: qsTr("Add")
        multiple: true
        filters: [{ name: qsTr("Pictures"), globs: ["*.png", "*.jpg", "*.jpeg", "*.webp"] }]
        onPicked: function (paths) {
            addProc.command = ["sh", "-c", page.ctlPre + 'for f in "$@"; do nyxus-wallpaper-ctl add "$f"; done', "sh"].concat(paths);
            addProc.running = true;
        }
        onFailed: function (why) { page.lastError = why; }
    }
    Process {
        id: addProc
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).split("\n"), n = 0, last = "";
                for (var i = 0; i < lines.length; ++i)
                    if (lines[i].indexOf("added\t") === 0) { n++; last = lines[i].slice(6); }
                if (n > 0) {
                    page.lastNote = qsTr("%1 added to your pictures.").arg(n);
                    page.filter = "mine";
                    page._pendingPreview = last;
                }
            }
        }
        onExited: {
            page.refresh();
        }
    }
    property string _pendingPreview: ""
    onAllChanged: {
        if (page._pendingPreview !== "") { page.previewPath = page._pendingPreview; page._pendingPreview = ""; }
    }

    Process {
        id: dropProc
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).split("\n"), n = 0, last = "";
                for (var i = 0; i < lines.length; ++i)
                    if (lines[i].indexOf("added\t") === 0) { n++; last = lines[i].slice(6); }
                if (n > 0) {
                    page.lastNote = qsTr("%1 added to your pictures.").arg(n);
                    page.filter = "mine";
                    page._pendingPreview = last;
                } else {
                    page.lastError = qsTr("Those weren't pictures (png, jpg or webp).");
                }
            }
        }
        onExited: page.refresh()
    }
    function addDropped(urls) {
        if (dropProc.running || !urls || urls.length === 0) return;
        var files = [];
        for (var i = 0; i < urls.length; ++i) {
            var u = String(urls[i]);
            if (u.indexOf("file://") === 0) u = decodeURIComponent(u.slice(7));
            files.push(u);
        }
        dropProc.command = ["sh", "-c", page.ctlPre + 'exec nyxus-wallpaper-ctl add "$@"', "sh"].concat(files);
        dropProc.running = true;
    }

    // Scriptable door (`qs ipc call wallpaper preview|apply|state`): the page's own
    // preview/apply path without a pointer, so it can be driven and proven from a shell.
    IpcHandler {
        target: "wallpaper"
        function preview(path: string): string { page.previewPath = path; return "preview " + page.previewPath; }
        function apply(path: string): string { page.applyPath(path); return "apply " + path; }
        function state(): string {
            return JSON.stringify({ current: page.currentPath, preview: page.previewPath, live: page.liveOn,
                                    sky: page.skyMode, count: page.all.length, shown: page.shown.length, err: page.lastError });
        }
    }

    // ══ NOW / PREVIEW ═════════════════════════════════════════════════════
    // settings-hub-1211 · THE HERO (black from the glass): the picture on your desktop, or the one you are trying out
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            plinthW: 228
            artItem: Component { Item {
                // the desktop in small: the picture, and the bar at its foot
                Item { anchors.centerIn: parent; width: parent.width; height: Math.round(width * 0.625)
                    Image { id: hImg; anchors.fill: parent; source: page.shownPath !== "" ? "file://" + page.shownPath : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize.width: 460; sourceSize.height: 288
                        opacity: status === Image.Ready ? (page.liveOn && !page.previewing ? 0.18 : 1) : 0; Behavior on opacity { NumberAnimation { duration: Theme.mbHoverMs } } }
                    // the live sky in small (its own stars), when it is what you see
                    Item { id: hSky; anchors.fill: parent; visible: page.liveOn && !page.previewing; clip: true
                        Repeater { model: hSky.visible ? 60 : 0; delegate: Rectangle { required property int index
                            readonly property real r1: Math.abs(Math.sin(index * 12.9898) * 43758.5453) % 1
                            readonly property real r2: Math.abs(Math.sin(index * 78.233) * 24634.6345) % 1
                            readonly property real r3: Math.abs(Math.sin(index * 39.425) * 17321.1234) % 1
                            x: r1 * (hSky.width - 3); y: r2 * (hSky.height - 16); width: r3 > 0.9 ? 2 : 1; height: width; radius: width / 2; color: Theme.mbA(0.3 + r3 * 0.7) } } }
                    MbT { visible: !hSky.visible && (page.shownPath === "" || hImg.status === Image.Error); anchors.centerIn: parent; px: 12; tone: 2; text: page.shownPath === "" ? qsTr("No picture set") : qsTr("This picture cannot be opened") }
                    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 13; color: Theme.mbK0; opacity: 0.86
                        Row { x: 6; anchors.verticalCenter: parent.verticalCenter; spacing: 4; Repeater { model: 4; delegate: Rectangle { width: 5; height: 5; radius: 1.5; color: Theme.mbA(0.4) } } }
                        MbT { anchors.centerIn: parent; px: 6.5; tone: 0; text: Qt.formatTime(new Date(), SettingsStore.boolValue("clock_24h", false) ? "HH:mm" : "h:mm AP") } }
                }
            } }
            title: page.previewing ? page.labelFor(page.shownPath) : page.liveOn ? qsTr("Starlight") : page.labelFor(page.shownPath) !== "" ? page.labelFor(page.shownPath) : qsTr("No wallpaper")
            status: page.previewing ? qsTr("Not set yet") : qsTr("On your desktop")
            statusTone: page.previewing ? "dim" : "ok"
            sub: page.previewing ? qsTr("Only a preview: your desktop has not changed") : page.liveOn ? qsTr("The live sky, over %1").arg(page.labelFor(page.shownPath) !== "" ? page.labelFor(page.shownPath) : qsTr("no picture")) : page.sourceLabel(page.shownPath)
            problem: page.lastError
            note: page.lastError === "" ? page.lastNote : ""
            reads: [
                { label: qsTr("Pictures"), value: page.probed ? String(page.all.length) : "", note: page.probed ? qsTr("%1 of them yours").arg(page.mineCount) : qsTr("Reading…") },
                { label: qsTr("Slideshow"), value: page.cycleOn ? page.intervalText(page.cycleSecs) : qsTr("Off"), words: true, note: page.cycleOn ? qsTr("then the next one") : qsTr("one picture stays") } ]
            SetButton { visible: page.previewing; primary: true; text: qsTr("Set wallpaper"); icon: "check"; busy: applyProc.running; onClicked: page.applyPath(page.previewPath) }
            SetButton { visible: page.previewing; text: qsTr("Cancel preview"); onClicked: page.previewPath = "" }
            SetButton { visible: !page.previewing && page.previousPath !== "" && page.previousPath !== page.currentPath; text: qsTr("Back to previous"); icon: "refresh"; onClicked: page.applyPath(page.previousPath) }
            SetButton { visible: !page.previewing && page.all.length > 1; text: qsTr("Surprise me"); icon: "star"; onClicked: { var pool = page.all.filter(function (r) { return r.path !== page.currentPath; }); if (pool.length > 0) page.applyPath(pool[Math.floor(Math.random() * pool.length)].path); } }
        }
    }
    Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
        sourceComponent: SetCard {
            heading: page.previewing ? qsTr("Preview") : qsTr("On your desktop")
            tone: page.tone
            summary: page.previewing ? qsTr("Not set yet") : (page.currentPath !== "" ? qsTr("Current") : "")
            summaryTone: page.previewing ? "warn" : "ok"
            note: page.lastError !== "" ? page.lastError
                  : qsTr("Click a picture below to preview it here; Set wallpaper puts it on the desktop.")

            RowLayout {
                Layout.fillWidth: true
                Layout.margins: Theme.s4
                spacing: Theme.s6

                Rectangle {
                    Layout.preferredWidth: 300
                    Layout.preferredHeight: 169
                    Layout.alignment: Qt.AlignTop
                    radius: Theme.r2
                    color: Theme.void_
                    border.width: Theme.mxBleed ? (page.previewing ? 1.5 : 0) : page.previewing ? 2 : Theme.hair
                    border.color: page.previewing ? page.copper : Theme.seamInk
                    clip: true

                    Image {
                        id: heroImg
                        anchors.fill: parent
                        anchors.margins: 2
                        source: page.shownPath !== "" ? "file://" + page.shownPath : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        sourceSize.width: 640
                        sourceSize.height: 360
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: page.shownPath === ""
                        text: qsTr("Nothing set yet")
                        color: Theme.swLabel
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        renderType: Theme.textCrisp
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    spacing: Theme.s3

                    Text {
                        Layout.fillWidth: true
                        text: page.labelFor(page.shownPath) !== "" ? page.labelFor(page.shownPath) : qsTr("No wallpaper")
                        color: Theme.swText
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody + 3
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        renderType: Theme.textCrisp
                    }
                    RowLayout {
                        spacing: Theme.s3
                        SetChip { text: page.sourceLabel(page.shownPath); visible: page.shownPath !== "" }
                        SetChip {
                            text: page.previewing ? qsTr("Preview") : qsTr("In use")
                            tone: page.previewing ? "warn" : "ok"
                            visible: page.shownPath !== ""
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: page.shownPath
                        color: Theme.swLabel
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideMiddle
                        renderType: Theme.textCrisp
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: page.liveOn
                        text: qsTr("The live Starlight sky is covering the picture. Setting a picture switches the sky to Picture so you can see it; turn Live wallpaper back on any time.")
                        color: Theme.swLabel
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        wrapMode: Text.WordWrap
                        renderType: Theme.textCrisp
                    }
                    Item { Layout.fillHeight: true; Layout.preferredHeight: Theme.s2 }
                    RowLayout {
                        spacing: Theme.s4
                        SetButton {
                            text: qsTr("Set wallpaper")
                            primary: true
                            tone: page.tone
                            visible: page.previewing
                            busy: applyProc.running
                            onClicked: page.applyPath(page.previewPath)
                        }
                        SetButton {
                            text: qsTr("Cancel preview")
                            ghost: true
                            tone: page.tone
                            visible: page.previewing
                            onClicked: page.previewPath = ""
                        }
                        SetButton {
                            text: qsTr("Back to previous")
                            ghost: true
                            tone: page.tone
                            visible: !page.previewing && page.previousPath !== "" && page.previousPath !== page.currentPath
                            onClicked: page.applyPath(page.previousPath)
                        }
                        SetButton {
                            text: qsTr("Surprise me")
                            ghost: true
                            tone: page.tone
                            visible: !page.previewing
                            onClicked: {
                                var pool = page.all.filter(function (r) { return r.path !== page.currentPath; });
                                if (pool.length > 0)
                                    page.applyPath(pool[Math.floor(Math.random() * pool.length)].path);
                            }
                        }
                    }
                }
            }
        } }

    // ══ LIVE ══════════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Live wallpaper")
        tone: page.tone
        note: qsTr("Starlight is the living sky: drifting fibre stars over the picture. Switch it off to see the still picture on its own.")

        SetRow {
            title: qsTr("Live wallpaper")
            sub: page.liveOn
                 ? qsTr("Starlight is moving on the desktop")
                 : (page.skyMode === "layered" ? qsTr("Off — your picture, split into layers behind the widgets")
                                               : qsTr("Off — the still picture, on its own"))
            SetSwitch {
                tone: page.tone
                checked: page.liveOn
                onToggled: function (v) {
                    if (v) {
                        SettingsStore.setValues({ sky_mode: "headliner", living_wallpaper: false });
                    } else {
                        page.applySkyFor(page.layeredBaseFor(page.currentPath));
                        return;
                    }
                    SettingsStore.flush();
                }
            }
        }
        SetRow {
            title: qsTr("More desktop sky options")
            sub: qsTr("Layers, Voyage and the lava planet live in Appearance")
            navigates: true
            onActivated: Bus.openSettings("appearance")
        }
    }

    // ══ PICTURES ══════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Pictures")
        tone: page.tone
        summary: page.probed ? qsTr("%1 of %2").arg(page.shown.length).arg(page.all.length) : ""
        note: page.lastNote !== "" ? page.lastNote
              : qsTr("Click to preview, double-click to set. Drop pictures here to add them.")

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            Layout.topMargin: Theme.s4
            spacing: Theme.s4

            SetField {
                Layout.fillWidth: true
                placeholder: qsTr("Search pictures")
                text: page.query
                onEdited: function (t) { page.query = t; }
            }
            SetChoice {
                tone: page.tone
                defaultValue: page.filter
                options: [
                    { value: "all", label: qsTr("All") },
                    { value: "included", label: qsTr("Included") },
                    { value: "mine", label: qsTr("Yours (%1)").arg(page.mineCount) }
                ]
                onChosen: function (v) { page.filter = String(v); }
            }
            SetButton {
                text: qsTr("Add pictures…")
                tone: page.tone
                busy: pickWalls.running || addProc.running
                busyText: qsTr("Choosing…")
                onClicked: { if (!addProc.running) pickWalls.go(); }
            }
        }

        SetBanner {
            visible: page.delTarget !== null
            kind: "warn"
            icon: "warn"
            text: page.delTarget ? qsTr("Move %1 to Trash?").arg(page.delTarget.label) : ""
            Row {
                spacing: Theme.s3
                SetButton { text: qsTr("Cancel"); tone: page.tone; onClicked: page.delTarget = null }
                SetButton { text: qsTr("Move to Trash"); danger: true; tone: page.tone; onClicked: page.confirmDelete() }
            }
        }
        SetBanner {
            visible: page.trashedFiles.length > 0 && page.delTarget === null
            kind: "warn"
            icon: "info"
            text: qsTr("Moved %1 to Trash.").arg(page.trashedLabel)
            Row {
                spacing: Theme.s3
                SetButton { text: qsTr("Undo"); tone: page.tone; onClicked: page.undoDelete() }
                SetButton { text: qsTr("Dismiss"); ghost: true; tone: page.tone; onClicked: page.trashedFiles = [] }
            }
        }

        Item {
            id: gridHost
            Layout.fillWidth: true
            Layout.margins: Theme.s4
            implicitHeight: grid.implicitHeight

            DropArea {
                id: drop
                anchors.fill: parent
                keys: ["text/uri-list"]
                onEntered: page.dropHot = true
                onExited: page.dropHot = false
                onDropped: function (ev) {
                    page.dropHot = false;
                    if (ev.hasUrls) page.addDropped(ev.urls);
                }
            }

            GridLayout {
                id: grid
                width: parent.width
                columns: Theme.mxBleed ? Math.max(4, Math.floor((width + Theme.s4) / 200)) : 4       // settings-hub-1211: more pictures across a wider page
                columnSpacing: Theme.s4
                rowSpacing: Theme.s4

                Item {
                    id: starTile
                    visible: page.filter !== "mine" && (page.query.trim() === "" || "starlight".indexOf(page.query.trim().toLowerCase()) >= 0)
                    Layout.fillWidth: true
                    Layout.preferredHeight: visible ? 104 : 0
                    activeFocusOnTab: true
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: qsTr("Starlight, live stars")
                    Accessible.checked: page.starlightOn
                    Keys.onReturnPressed: page.applyStarlight()
                    Keys.onEnterPressed: page.applyStarlight()
                    Keys.onSpacePressed: page.applyStarlight()

                    Rectangle { anchors.fill: parent; radius: Theme.r2; color: starHov.hovered && !page.starlightOn ? Theme.surface : Theme.void_ }
                    // a small Headliner-style sky: fibre stars on black
                    Item {
                        id: skyThumb
                        anchors.fill: parent
                        anchors.margins: Theme.s1
                        anchors.bottomMargin: Theme.s8
                        clip: true
                        Rectangle { anchors.fill: parent; color: Theme.void_ }
                        Repeater {
                            model: 46
                            delegate: Rectangle {
                                required property int index
                                readonly property real r1: Math.abs(Math.sin(index * 12.9898) * 43758.5453) % 1
                                readonly property real r2: Math.abs(Math.sin(index * 78.233) * 24634.6345) % 1
                                readonly property real r3: Math.abs(Math.sin(index * 39.425) * 17321.1234) % 1
                                x: r1 * (skyThumb.width - width)
                                y: r2 * (skyThumb.height - height)
                                width: r3 > 0.85 ? 3 : 2
                                height: width
                                radius: width / 2
                                color: Theme.swText
                                opacity: 0.35 + r3 * 0.65
                            }
                        }
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.r2
                        color: "transparent"
                        border.width: Theme.mxBleed ? 1.5 : Theme.hair
                        border.color: page.iceFocus
                        visible: page.starlightOn
                    }
                    Rectangle {
                        anchors.fill: parent
                        z: 5
                        radius: Theme.r2
                        color: "transparent"
                        border.width: 2
                        border.color: Theme.mxBleed ? Theme.mbW : Theme.rose ? Theme.ringInk : Theme.iceInk
                        visible: starTile.activeFocus
                    }
                    Rectangle {
                        visible: page.starlightOn
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.margins: Theme.s2
                        width: starLab.implicitWidth + 12
                        height: 18
                        radius: 4
                        color: Theme.void_
                        Text {
                            id: starLab
                            anchors.centerIn: parent
                            text: qsTr("In use")
                            color: page.iceFocus
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            renderType: Theme.textCrisp
                        }
                    }
                    Text {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: Theme.s3
                        textFormat: Text.PlainText
                        text: qsTr("Starlight (live stars)")
                        color: page.starlightOn ? page.iceFocus : Theme.swText
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        renderType: Theme.textCrisp
                    }
                    HoverHandler { id: starHov }
                    TapHandler { onTapped: { starTile.forceActiveFocus(); page.applyStarlight(); } }
                }

                BuildPace { id: tilePace; on: tilePace.want > 0 }      // the tiles fill in a few ms per frame (settings-freeze-1212)
                Repeater {
                    model: page.shown

                    delegate: Item {
                        id: tile
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        Layout.preferredHeight: 104

                        readonly property bool isCurrent: page.currentPath === tile.modelData.path
                        readonly property bool isPreview: page.previewPath === tile.modelData.path
                        readonly property bool waiting: (applyMark.pending || applyMark.failed)
                                                        && applyMark.want === tile.modelData.slug

                        activeFocusOnTab: true
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: tile.modelData.label
                        Accessible.checked: tile.isCurrent
                        Keys.onReturnPressed: page.previewPath = tile.modelData.path
                        Keys.onEnterPressed: page.previewPath = tile.modelData.path
                        Keys.onSpacePressed: page.previewPath = tile.modelData.path
                        Keys.onDeletePressed: page.askDelete(tile.modelData)

                        CardLoader { anchors.fill: parent; pace: tilePace; sourceComponent: Item {
                        // the well the picture sits in: sunk, lifts a rung on hover
                        Rectangle {
                            anchors.fill: parent
                            radius: Theme.r2
                            color: hov.hovered && !tile.isCurrent ? Theme.surface : Theme.void_
                            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                        }
                        Image {
                            anchors.fill: parent
                            anchors.margins: Theme.s1
                            anchors.bottomMargin: Theme.s8
                            source: "file://" + tile.modelData.path
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize.width: 320
                            sourceSize.height: 180
                        }
                        // current = ice ring · previewing = copper ring · keyboard focus = interactive accent
                        Rectangle {
                            anchors.fill: parent
                            radius: Theme.r2
                            color: "transparent"
                            border.width: Theme.mxBleed ? 1.5 : tile.isPreview ? 2 : Theme.hair
                            border.color: tile.isPreview ? page.copper : page.iceFocus
                            visible: tile.isCurrent || tile.isPreview
                        }
                        Rectangle {
                            anchors.fill: parent
                            z: 5
                            radius: Theme.r2
                            color: "transparent"
                            border.width: 2
                            border.color: Theme.mxBleed ? Theme.mbW : Theme.rose ? Theme.ringInk : Theme.iceInk
                            visible: tile.activeFocus
                        }
                        Rectangle {
                            visible: tile.isCurrent
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.margins: Theme.s2
                            width: curLab.implicitWidth + 12
                            height: 18
                            radius: 4
                            color: Theme.void_
                            Text {
                                id: curLab
                                anchors.centerIn: parent
                                text: qsTr("In use")
                                color: page.iceFocus
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                renderType: Theme.textCrisp
                            }
                        }
                        Text {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: Theme.s3
                            textFormat: Text.PlainText
                            text: tile.modelData.label
                            color: tile.isCurrent ? page.iceFocus : (tile.isPreview ? page.copper : Theme.swText)
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            elide: Text.ElideRight
                            renderType: Theme.textCrisp
                        }
                        StatusPip { mx: Theme.mx
                            tip: true
                            color: Theme.pipInk(kind)
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: Theme.s3
                            kind: tile.waiting ? (applyMark.failed ? "amber" : "ice") : "off"
                            pulse: tile.waiting
                        }

                        SetButton {
                            id: delBtn
                            z: 6
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: Theme.s2
                            icon: "trash"
                            small: true
                            ghost: true
                            tone: page.tone
                            opacity: (hov.hovered || delBtn._lit || tile.activeFocus) ? 1 : 0
                            enabled: page.deleteBlock(tile.modelData) === ""
                            tip: page.deleteBlock(tile.modelData) !== "" ? page.deleteBlock(tile.modelData) : qsTr("Move to Trash")
                            Accessible.name: qsTr("Move %1 to Trash").arg(tile.modelData.label)
                            onClicked: page.askDelete(tile.modelData)
                        }

                        HoverHandler { id: hov }
                        TapHandler {
                            onTapped: { tile.forceActiveFocus(); page.previewPath = tile.modelData.path; }
                            onDoubleTapped: page.applyPath(tile.modelData.path)
                        }
                        } }
                    }
                }
            }

            // the drop target announces itself while a file is over the grid
            Rectangle {
                anchors.fill: parent
                visible: page.dropHot
                z: 10
                radius: Theme.r2
                color: Theme.soften(Theme.void_, 0.78)
                border.width: 2
                border.color: page.iceFocus
                Text {
                    anchors.centerIn: parent
                    text: qsTr("Drop to add to your pictures")
                    color: Theme.swText
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    renderType: Theme.textCrisp
                }
            }

            Text {
                anchors.centerIn: parent
                visible: page.probed && page.shown.length === 0
                text: page.all.length === 0 ? qsTr("No pictures found") : qsTr("No picture matches")
                color: Theme.swLabel
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                renderType: Theme.textCrisp
            }
        }
    }

    // ══ SLIDESHOW ═════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Slideshow")
        tone: page.tone
        note: qsTr("Swaps the desktop picture on a timer, with a different ripple each time. Uses every picture on this page.")

        SetRow {
            title: qsTr("Change picture automatically")
            sub: page.cycleOn ? qsTr("Running — next change in at most %1").arg(page.intervalText(page.cycleSecs))
                              : qsTr("Off")
            SetSwitch {
                tone: page.tone
                checked: page.cycleOn
                onToggled: function (v) { page.ctl(["cycle", v ? "on" : "off"]); }
            }
        }
        SetRow {
            title: qsTr("Change every")
            sub: qsTr("How long each picture stays")
            SetChoice {
                tone: page.tone
                defaultValue: String(page.cycleSecs)
                options: [
                    { value: "300", label: qsTr("5 min") },
                    { value: "900", label: qsTr("15 min") },
                    { value: "1800", label: qsTr("30 min") },
                    { value: "3600", label: qsTr("1 hour") },
                    { value: "21600", label: qsTr("6 hours") }
                ]
                onChosen: function (v) { page.ctl(["cycle", "interval", String(v)]); }
            }
        }
        SetRow {
            title: qsTr("Next picture now")
            sub: qsTr("Pick another one at random")
            SetButton {
                text: qsTr("Next")
                tone: page.tone
                busy: actProc.running
                onClicked: page.ctl(["cycle", "once"])
            }
        }
    }

    function intervalText(s) {
        if (s >= 3600) return qsTr("%1 h").arg(Math.round(s / 360) / 10);
        return qsTr("%1 min").arg(Math.round(s / 60));
    }

    // ══ PER WORKSPACE ═════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Per workspace")
        tone: page.tone
        note: qsTr("Give a workspace its own picture. Preview a picture above, then press Use on a workspace.")

        SetRow {
            title: qsTr("Different picture per workspace")
            sub: page.wsDaemonOn ? qsTr("On — the picture follows the workspace you switch to")
                                 : qsTr("Off — one picture everywhere")
            SetSwitch {
                tone: page.tone
                checked: page.wsDaemonOn
                onToggled: function (v) { page.ctl(["ws", "daemon", v ? "on" : "off"]); }
            }
        }

        Repeater {
            model: page.wsAll ? 9 : 5
            delegate: SetRow {
                id: wsRow
                required property int index
                readonly property int wsId: wsRow.index + 1
                readonly property string wsPath: page.wsMap[String(wsRow.wsId)] || ""
                title: qsTr("Workspace %1").arg(wsRow.wsId)
                sub: wsRow.wsPath !== "" ? page.labelFor(wsRow.wsPath) : qsTr("Uses the main picture")
                RowLayout {
                    spacing: Theme.s3
                    SetButton {
                        text: qsTr("Use")
                        small: true
                        tone: page.tone
                        enabled: page.shownPath !== ""
                        onClicked: page.ctl(["ws", "set", String(wsRow.wsId), page.shownPath])
                    }
                    SetButton {
                        text: qsTr("Clear")
                        small: true
                        ghost: true
                        tone: page.tone
                        visible: wsRow.wsPath !== ""
                        onClicked: page.ctl(["ws", "clear", String(wsRow.wsId)])
                    }
                }
            }
        }
        SetRow {
            title: page.wsAll ? qsTr("Show fewer workspaces") : qsTr("Show all 9 workspaces")
            sub: ""
            navigates: true
            onActivated: page.wsAll = !page.wsAll
        }
    }

    SetResetRow {
        what: qsTr("Wallpaper")
        keys: ["sky_mode", "layered_wall_base", "living_wallpaper"]
    }
}
