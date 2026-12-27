pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings > Personalization > Wallpaper.
//
// The one place to change and look at wallpapers, the way a real OS does it
// (2026-11-30, replaces the retired "Wallpaper Studio" app and the old
// SetPageBackground picker):
//
//   NOW / PREVIEW   a big picture of what is on the desktop, or of the tile you
//                   just clicked, with Set / Cancel / Back-to-previous
//   DESKTOP SKY     Starlight, your picture, or the picture in layers (sky_mode; the only picker, T-0125)
//   SCREENSAVER     on/off, how long to wait (power.saver_on / power.saver_secs, T-0125), and below them
//                   the style (saver_style) with its preview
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
//              Bottom-layer surface and wins the pixel over a still). Desktop sky ▸
//              Starlight puts the stars back.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    ownStage: true      // page-hero (T-0109): this page opens on its own spotlight stage (wallSpot)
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
    // T-0252: a reader that dies is said, never dressed as an empty library or a quiet slideshow
    property bool listFailed: false
    property bool curFailed: false
    property bool stateFailed: false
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
        // T-0207: "Banded Giant" was called Alien World; a copy an account already has keeps that file name
        var s = String(slug).replace(/^nyxus-alien-world/, "banded-giant").replace(/^suxyn-/, "").replace(/^nyxus-/, "").replace(/[-_]+/g, " ");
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
                page.listFailed = false;
                page.probed = true;
            }
        }
        onExited: function (code) {
            if (code !== 0) { page.listFailed = true; page.probed = true; }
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
                page.curFailed = false;
            }
        }
        onExited: function (code) { if (code !== 0) page.curFailed = true; }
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
                page.stateFailed = false;
            }
        }
        onExited: function (code) { if (code !== 0) page.stateFailed = true; }
    }

    // ── Starlight (the second machine's stars) ──────────────────────────────────────
    readonly property bool starlightOn: page.skyMode === "headliner" && !SettingsStore.boolValue("living_wallpaper", false)
    function applyStarlight() {
        SettingsStore.setValues({ sky_mode: "headliner", living_wallpaper: false });
        SettingsStore.flush();
    }
    // ── the desktop sky ───────────────────────────────────────────────────
    // Layers needs a picture that comes in two halves (`<base>-bg.png` and `-fg.png`), and it has to be the picture
    // that is on the desktop, or the page would name one picture while the shell draws another. With no such pair the
    // shell draws no layers at all, so the choice is turned down in words instead of being stored.
    property string skyNote: ""
    onCurrentPathChanged: page.skyNote = ""
    readonly property string layersBase: page.layeredBaseFor(page.currentPath)
    readonly property bool layersDrawn: page.skyMode === "layered" && SettingsStore.stringValue("layered_wall_base", "") !== ""
    function chooseSky(v) {
        page.skyNote = "";
        if (v === "headliner") {
            page.applyStarlight();
        } else if (v === "layered") {
            if (page.layersBase === "") {
                page.skyNote = page.probed ? qsTr("The picture on your desktop has no layers. Set one that does, and Layers comes on by itself.")
                                           : qsTr("Reading…");
                return;
            }
            page.applySkyFor(page.layersBase);
        } else {
            page.applySkyFor("");
        }
    }

    // ── the screensaver ───────────────────────────────────────────────────
    // `power` is ONE stored object with three numbers in it: saver_on and saver_secs are set here, lock_secs on Keep
    // awake. A write from here starts from what is stored and changes only its own number, so the lock timer (and
    // anything else in the object) comes through as it was. For the same reason `power` is not in this page's Reset.
    // Defaults MUST match Prefs.qml's adapter (1, 300, 600).
    readonly property var power: {
        var p = SettingsStore.value("power", null);
        return p && typeof p === "object" ? p : ({});
    }
    function powerNumber(k, fallback) {
        var v = page.power[k];
        return v === undefined || v === null || isNaN(Number(v)) ? fallback : Number(v);
    }
    readonly property bool saverOn: page.powerNumber("saver_on", 1) !== 0
    readonly property int saverSecs: page.powerNumber("saver_secs", 300)
    readonly property int lockSecs: page.powerNumber("lock_secs", 600)
    readonly property bool lockFirst: page.lockSecs > 0 && page.lockSecs <= page.saverSecs
    readonly property bool saverChanged: !page.saverOn || page.saverSecs !== 300
    function setSaver(change) {
        var next = { saver_on: 1, saver_secs: 300, lock_secs: 600 };
        for (var k in page.power) next[k] = page.power[k];
        for (var c in change) next[c] = change[c];
        SettingsStore.setValue("power", next);
    }
    // TRK-3435: shipped-first PATH via `env`, never a shell. Ruling: SetPageBackup.qml.
    readonly property string execPath: "PATH=" + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin") + ":" + Quickshell.env("PATH")

    // ── THE SCREENSAVER'S STYLE (T-0095) ─────────────────────────────────
    // Two styles, one key: `saver_style`. The ids and their order are the
    // ones in Screensaver.qml (which draws them) and in `nyxus-screensaver
    // --list`; `tests/test_screensaver_gallery.py` holds the three together.
    // ⚠ The fallback is the same one Screensaver.qml uses: a missing or
    // unknown value IS `headliner-stars`, so the row this page lights is the
    // style the screensaver really draws.
    readonly property var saverIds: ["headliner-stars", "obsidian-clock"]
    readonly property string saverFallback: "headliner-stars"
    readonly property string saverStyle: {
        const v = SettingsStore.stringValue("saver_style", page.saverFallback);
        return page.saverIds.indexOf(v) >= 0 ? v : page.saverFallback;
    }
    readonly property string saverLabel: page.saverStyle === "obsidian-clock" ? qsTr("OLED Obsidian Clock")
                                       : qsTr("Classic Headliner Sky")
    function useSaver(id: string): void {
        page.saverNote = "";
        SettingsStore.setValue("saver_style", id);
    }

    // ── the preview ──────────────────────────────────────────────────────
    // The button runs `nyxus-screensaver --preview --style <the chosen one>`,
    // which asks this shell to show that style once, now. Nothing is saved by
    // it, and the first key, click or move of the mouse ends it, exactly as
    // for the real thing.
    //
    // ⚠ ONE GUARD, and it is about an OLDER helper, not this one. Before the
    // gallery, `nyxus-screensaver` took no options at all: whatever it was
    // given, it started the old idle screen. A machine can run this page with
    // that older helper still installed (the shell and the helpers are not
    // always updated in the same step), and there the Preview button would
    // open the wrong screensaver. So the helper that would run is read first,
    // and only one that knows `--preview` is run. Otherwise the same question
    // is put to the shell directly (`qs ipc call screensaver preview <id>`),
    // which is all the helper does with it anyway.
    //
    // Neither is silent: a refusal, or a shell that did not answer, shows in
    // the Preview row.
    property string saverNote: ""
    readonly property string helperDir: Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin"
    property bool helperKnowsPreview: false
    FileView {
        path: page.helperDir + "/nyxus-screensaver"
        printErrors: false          // not installed there is a state, not an error
        onLoaded: page.helperKnowsPreview = String(text()).indexOf("--preview") >= 0
        onLoadFailed: page.helperKnowsPreview = false
    }
    function previewSaver(): void {
        if (saverPreview.running || saverAsk.running)
            return;
        page.saverNote = "";
        if (page.helperKnowsPreview) saverPreview.running = true;
        else saverAsk.running = true;
    }
    Process {
        id: saverPreview
        running: false
        command: ["env", page.execPath, "nyxus-screensaver", "--preview", "--style", page.saverStyle]   // TRK-3435
        stderr: StdioCollector {
            onStreamFinished: {
                var why = String(this.text).trim().split("\n")[0].replace(/^nyxus-screensaver:\s*/, "");
                if (why !== "")
                    page.saverNote = qsTr("No preview: %1").arg(why);
            }
        }
        onExited: function (code) {
            if (code !== 0 && page.saverNote === "")
                page.saverNote = qsTr("No preview: the screensaver helper failed (exit %1).").arg(code);
        }
    }
    Process {
        id: saverAsk
        running: false
        command: ["env", page.execPath, "qs", "ipc", "call", "screensaver", "preview", page.saverStyle]
        // `qs ipc call` exits 0 even when nothing answered, so the answer is
        // what is read: "preview:<id>" and nothing else is a preview on screen.
        stdout: StdioCollector {
            onStreamFinished: {
                var said = String(this.text).trim().split("\n")[0];
                if (said === "blocked")
                    page.saverNote = qsTr("No preview: the screen is locked.");
                else if (said.indexOf("preview:") !== 0)
                    page.saverNote = qsTr("No preview: the shell did not answer.");
            }
        }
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
                addProc.added = n;
            }
        }
        property int added: -1
        onExited: function (code) {
            if (code !== 0 || addProc.added === 0)
                page.lastError = qsTr("Those pictures could not be added.");
            addProc.added = -1;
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

    // ══ THE SPOTLIGHT STAGE (T-0109): the picture itself, large ═════════════════════════════════
    // What the page opens on: the wallpaper that is on the desktop (or the one being tried out) across the whole
    // column, with a museum label on it (where it comes from, its name), what state it is in, where it stands in the
    // list, and a short row of the pictures that come next. It adds NO second way to do anything: stepping and the
    // picks set page.previewPath exactly as a tile of the grid does, and setting goes through page.applyPath(), the
    // one door every button, the double-click and `qs ipc call wallpaper apply` already use.
    // which picture of the list is in the light (-1: none of the listed ones, as when a filter hides it)
    readonly property int spotAt: {
        for (var i = 0; i < page.shown.length; ++i)
            if (page.shown[i].path === page.shownPath)
                return i;
        return -1;
    }
    // the picks: the pictures that follow the one ON THE DESKTOP in the list's own order, round the end. They are
    // counted from the desktop's picture, not from the one in the light, so the row stands still while a picture is
    // tried out (a second click lands on the same pick, and a double-click sets it).
    readonly property var spotPicks: {
        // T-0252 (the owner, 25 Dec: "says 17 images but only 4 are showing"): the row holds
        // every picture, the one on the desktop first and marked; the count beside Pictures
        // and the tiles agree. Still anchored on currentPath, never previewPath, so the row
        // stands still while a picture is tried out.
        var n = page.shown.length, out = [], home = -1;
        for (var i = 0; i < n && home < 0; ++i)
            if (page.shown[i].path === page.currentPath)
                home = i;
        for (var k = 0; k < n; ++k)
            out.push(page.shown[(Math.max(home, 0) + k) % n]);
        return out;
    }
    // one step along the list: a preview, as a click on that tile would be
    function spotStep(d) {
        var n = page.shown.length;
        if (n === 0)
            return;
        page.previewPath = page.shown[page.spotAt < 0 ? (d > 0 ? 0 : n - 1) : (page.spotAt + d + n) % n].path;
    }
    readonly property color spotFocusInk: Theme.mxBleed ? Theme.mbW : Theme.rose ? Theme.ringInk : Theme.iceInk
    Item {
        id: wallSpot
        Layout.fillWidth: true
        // T-0229: on the black glass the spotlight wears the Board's frame, like the hero's ledger under it and every section
        // of the page (T-0218 framed the ledger and left the picture bare); the picture hangs below the frame's line
        readonly property int brow: Theme.mxBleed ? Theme.s7 : 0
        implicitHeight: wallSpot.brow + spotFrame.height + (spotStrip.visible ? Theme.s4 + spotStrip.height : 0)
        readonly property bool lit: spotHov.hovered || wallSpot.activeFocus
        BoardFrame { anchors.fill: parent; capH: 20; title: qsTranslate("SetHero", "Overview"); lit: wallSpot.lit }
        readonly property string name: page.labelFor(page.shownPath)

        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: (wallSpot.name !== "" ? wallSpot.name : qsTr("No wallpaper")) + ", "
                         + (page.previewing ? qsTr("Not set yet") : qsTr("On your desktop"))
        Accessible.focusable: true
        Accessible.onPressAction: { if (page.previewing) page.applyPath(page.previewPath); }
        Keys.onLeftPressed: page.spotStep(-1)
        Keys.onRightPressed: page.spotStep(1)
        Keys.onPressed: function (ev) {
            if (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                if (page.previewing)
                    page.applyPath(page.previewPath);
                ev.accepted = true;
            } else if (ev.key === Qt.Key_Escape && page.previewing) {
                page.previewPath = "";
                ev.accepted = true;
            }
        }

        // the frame: square to every edge (a picture is cut by its own frame, never by a rounded clip)
        Item {
            id: spotFrame
            y: wallSpot.brow
            width: parent.width
            height: Math.round(Math.max(180, Math.min(340, width * 0.42)))
            clip: true
            scale: spotTap.pressed ? 0.985 : 1
            Behavior on scale { NumberAnimation { duration: Theme.durInstant; easing.type: Easing.OutQuad } }

            // where the two arrows stand: a quick second tap there is a second step, never "set this one"
            function overArrow(p) {
                return page.shown.length > 1 && Math.abs(p.y - (spotFrame.height / 2 - Theme.s6)) <= 24
                       && (p.x <= Theme.s4 + 42 || p.x >= spotFrame.width - Theme.s4 - 42);
            }
            HoverHandler { id: spotHov }
            TapHandler {
                id: spotTap
                onTapped: wallSpot.forceActiveFocus()
                onDoubleTapped: function (pt) {
                    if (page.previewing && !spotFrame.overArrow(pt.position))
                        page.applyPath(page.previewPath);
                }
            }

            Rectangle { anchors.fill: parent; color: Theme.void_ }
            Image {
                id: spotImg
                anchors.fill: parent
                source: page.shownPath !== "" ? "file://" + page.shownPath : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                sourceSize.width: 1920
                sourceSize.height: 1080
                // under the live sky the still is what lies beneath it: shown, but held back
                opacity: status === Image.Ready ? (page.liveOn && !page.previewing ? 0.5 : 1) : 0
                Behavior on opacity { NumberAnimation { duration: Theme.durSettle; easing.type: Easing.OutCubic } }
            }
            // T-0252 (the owner, 25 Dec): with the live sky on, the big area shows the sky itself,
            // never a black room saying "No picture set" under a Starlight caption
            Item {
                id: spotSky
                anchors.fill: parent
                visible: page.liveOn && !page.previewing
                clip: true
                Repeater {
                    model: spotSky.visible ? 90 : 0
                    delegate: Rectangle {
                        required property int index
                        readonly property real r1: ((index * 73) % 97) / 97
                        readonly property real r2: ((index * 31) % 89) / 89
                        readonly property real r3: ((index * 57) % 83) / 83
                        x: r1 * (spotSky.width - 3); y: r2 * (spotSky.height - 3)
                        width: r3 > 0.9 ? 2 : 1; height: width; radius: width / 2
                        color: Theme.mbA(0.3 + r3 * 0.7)
                    }
                }
            }
            Text {
                anchors.centerIn: parent
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                visible: !(page.liveOn && !page.previewing) && (page.shownPath === "" || spotImg.status === Image.Error)
                text: page.curFailed && page.shownPath === "" ? qsTr("The set picture could not be read") : page.shownPath === "" ? qsTr("No picture set") : qsTr("This picture cannot be opened")
                color: Theme.swLabel
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
            }
            // the foot of the picture goes down into the dark, so the label reads on any picture
            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: Math.round(parent.height * 0.6)
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.soften(Theme.void_, 0) }
                    GradientStop { position: 1.0; color: Theme.soften(Theme.void_, 0.86) }
                }
            }
            // the museum label: a short rule of the look's plum, where the picture comes from, its name
            Column {
                id: spotLabel
                anchors { left: parent.left; bottom: parent.bottom; margins: Theme.s6 }
                width: Math.max(0, parent.width - 2 * Theme.s6 - spotState.width - Theme.s5)
                spacing: Theme.s2
                Rectangle {
                    width: wallSpot.lit ? 56 : 32
                    height: 2
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        // T-0191: the short rule under the chosen picture is the wine line (it was the orchid plumGlow, 160,55,199)
                        GradientStop { position: 0.0; color: Theme.mxBleed ? Theme.wineLine : Theme.plum }
                        GradientStop { position: 1.0; color: Theme.soften(Theme.mxBleed ? Theme.wineLine : Theme.plumGlow, 0.35) }
                    }
                    Behavior on width { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
                }
                Text {
                    width: parent.width
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: page.liveOn && !page.previewing ? (wallSpot.name !== "" ? qsTr("Starlight") : qsTr("The live sky")) : page.shownPath !== "" ? page.sourceLabel(page.shownPath) : ""
                    visible: text !== ""
                    color: Theme.swLabel
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.weight: Theme.wStrong
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: Theme.trackMicro
                    elide: Text.ElideRight
                }
                Text {
                    id: spotName
                    width: parent.width
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText              // a picture's name comes from its file
                    text: wallSpot.name !== "" ? wallSpot.name
                          : page.liveOn && !page.previewing ? qsTr("Starlight") : qsTr("No wallpaper")
                    color: Theme.swText
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tDisplay
                    font.weight: Theme.wStrong
                    elide: Text.ElideRight
                }
            }
            // its state, its place in the list, and the slideshow when that is what changes it
            Row {
                id: spotState
                anchors { right: parent.right; bottom: parent.bottom; margins: Theme.s6 }
                spacing: Theme.s3
                SetChip {
                    visible: page.cycleOn
                    text: qsTr("Slideshow") + " · " + page.intervalText(page.cycleSecs)
                }
                SetChip {
                    visible: page.spotAt >= 0 && page.shown.length > 1
                    text: qsTr("%1 of %2").arg(page.spotAt + 1).arg(page.shown.length)
                }
                SetChip {
                    visible: page.shownPath !== ""
                    text: page.previewing ? qsTr("Not set yet") : qsTr("On your desktop")
                    tone: page.previewing ? "warn" : "ok"
                }
            }
            // back and on through the list: under the hand or the keys only
            Repeater {
                model: [-1, 1]
                delegate: Item {
                    id: spotArrow
                    required property int modelData
                    width: 36; height: 36
                    x: spotArrow.modelData < 0 ? Theme.s4 : parent.width - width - Theme.s4
                    y: Math.round((parent.height - height) / 2) - Theme.s6
                    visible: page.shown.length > 1
                    opacity: wallSpot.lit ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                    scale: arrowTap.pressed ? 0.92 : 1
                    Behavior on scale { NumberAnimation { duration: Theme.durInstant; easing.type: Easing.OutQuad } }
                    Accessible.ignored: true                // the stage itself steps with Left / Right
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: Theme.soften(Theme.void_, arrowHov.hovered ? 0.82 : 0.56)
                        border.width: Theme.hair
                        border.color: Theme.mbA(arrowHov.hovered ? 0.5 : 0.22)
                        Behavior on color { ColorAnimation { duration: Theme.durHover } }
                    }
                    NyxIcon {
                        anchors.centerIn: parent
                        name: "chev"; size: 16
                        rotation: spotArrow.modelData < 0 ? 180 : 0
                        color: Theme.swText
                    }
                    HoverHandler { id: arrowHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        id: arrowTap
                        gesturePolicy: TapHandler.ReleaseWithinBounds      // the arrow takes the press for itself
                        onTapped: { wallSpot.forceActiveFocus(); page.spotStep(spotArrow.modelData); }
                    }
                }
            }
            // the frame's own line: quiet at rest, lit under the hand, the "only a preview" mark while one is tried out
            Rectangle {
                anchors.fill: parent
                color: "transparent"
                border.width: page.previewing ? 2 : Theme.hair
                border.color: page.previewing ? page.copper : Theme.mbA(wallSpot.lit ? 0.3 : 0.12)
                Behavior on border.color { ColorAnimation { duration: Theme.durHover } }
            }
            FocusRing { anchors.fill: parent; anchors.margins: -3; radius: 0; active: wallSpot.activeFocus }      // T-0187: the one outline
        }

        // what comes next in the list, and (while a picture is only being tried out) the two things to do about it
        RowLayout {
            id: spotStrip
            anchors { left: parent.left; right: parent.right; top: spotFrame.bottom; topMargin: Theme.s4 }
            height: 48
            spacing: Theme.s3
            visible: page.spotPicks.length > 0 || page.previewing
            ListView {
                id: pickRow
                Layout.fillWidth: true
                Layout.preferredHeight: 48
                orientation: ListView.Horizontal
                spacing: Theme.s3
                clip: true
                model: page.spotPicks
                // every tile the same width: an even fill when they all fit, 85 and a sideways
                // scroll when they don't (the cut tile at the edge shows there are more)
                readonly property real tileW: count > 0 && (count * 85 + (count - 1) * spacing) <= width
                                              ? (width - (count - 1) * spacing) / count : 85
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                activeFocusOnTab: true
                Keys.onLeftPressed: pickRow.flick(600, 0)
                Keys.onRightPressed: pickRow.flick(-600, 0)
                WheelHandler {
                    onWheel: function (ev) {
                        var d = (ev.angleDelta.y !== 0 ? ev.angleDelta.y : ev.angleDelta.x);
                        pickRow.contentX = Math.max(0, Math.min(pickRow.contentWidth - pickRow.width, pickRow.contentX - d));
                    }
                }
                delegate: Item {
                    id: pick
                    required property var modelData
                    readonly property bool lit: pickHov.hovered || pick.activeFocus
                    readonly property bool isPreview: page.previewing && page.previewPath === pick.modelData.path
                    readonly property bool isSet: pick.modelData.path === page.currentPath
                    width: pickRow.tileW
                    height: 48
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: pick.modelData.label
                    Accessible.focusable: true
                    Accessible.onPressAction: page.previewPath = pick.modelData.path
                    Keys.onPressed: function (ev) {
                        if (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                            page.previewPath = pick.modelData.path;
                            ev.accepted = true;
                        }
                    }
                    scale: pickTap.pressed ? 0.96 : 1
                    Behavior on scale { NumberAnimation { duration: Theme.durInstant; easing.type: Easing.OutQuad } }
                    Rectangle { anchors.fill: parent; color: Theme.void_ }
                    Image {
                        anchors.fill: parent
                        source: "file://" + pick.modelData.path
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize.width: 320
                        sourceSize.height: 180
                        opacity: status === Image.Ready ? (pick.lit || pick.isPreview ? 1 : 0.72) : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                    }
                    Rectangle {
                        anchors.fill: parent
                        color: "transparent"
                        // keyboard focus = the page's focus ink · being tried out = its "only a preview" mark
                        border.width: pick.activeFocus || pick.isPreview || pick.isSet ? 2 : Theme.hair
                        border.color: pick.activeFocus ? page.spotFocusInk : pick.isPreview ? page.copper : pick.isSet ? Theme.mbA(0.85) : Theme.mbA(pick.lit ? 0.5 : 0.14)
                        Behavior on border.color { ColorAnimation { duration: Theme.durHover } }
                    }
                    HoverHandler { id: pickHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        id: pickTap
                        onTapped: page.previewPath = pick.modelData.path
                        onDoubleTapped: page.applyPath(pick.modelData.path)
                    }
                }
            }
            SetButton {
                visible: page.previewing
                text: qsTr("Cancel preview")
                ghost: true
                tone: page.tone
                onClicked: page.previewPath = ""
            }
            SetButton {
                visible: page.previewing
                text: qsTr("Set wallpaper")
                primary: true
                tone: page.tone
                busy: applyProc.running
                onClicked: page.applyPath(page.previewPath)
            }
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
                    MbT { visible: !hSky.visible && (page.shownPath === "" || hImg.status === Image.Error); anchors.centerIn: parent; px: 12; tone: 2; text: page.curFailed && page.shownPath === "" ? qsTr("The set picture could not be read") : page.shownPath === "" ? qsTr("No picture set") : qsTr("This picture cannot be opened") }
                    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 13; color: Theme.mbK0; opacity: 0.86
                        Row { x: 6; anchors.verticalCenter: parent.verticalCenter; spacing: 4; Repeater { model: 4; delegate: Rectangle { width: 5; height: 5; radius: 1.5; color: Theme.mbA(0.4) } } }
                        MbT { anchors.centerIn: parent; px: 6.5; tone: 0; text: Qt.formatTime(new Date(), SettingsStore.boolValue("clock_24h", false) ? "HH:mm" : "h:mm AP") } }
                }
            } }
            title: page.previewing ? page.labelFor(page.shownPath) : page.liveOn ? qsTr("Starlight") : page.labelFor(page.shownPath) !== "" ? page.labelFor(page.shownPath) : qsTr("No wallpaper")
            status: page.previewing ? qsTr("Not set yet") : qsTr("On your desktop")
            statusTone: page.previewing ? "dim" : "ok"
            sub: page.previewing ? qsTr("Only a preview: your desktop has not changed") : page.liveOn ? (page.labelFor(page.shownPath) !== "" ? qsTr("The live sky, in place of %1").arg(page.labelFor(page.shownPath)) : qsTr("The live sky is your wallpaper")) : page.sourceLabel(page.shownPath)
            problem: page.lastError
            note: page.lastError === "" ? page.lastNote : ""
            reads: [
                { label: qsTr("Pictures"), value: page.probed && !page.listFailed ? String(page.all.length) : "", note: !page.probed ? qsTr("Reading…") : page.listFailed ? qsTr("could not be read") : qsTr("%1 of them yours").arg(page.mineCount) },
                { label: qsTr("Slideshow"), value: page.stateFailed ? "" : page.cycleOn ? page.intervalText(page.cycleSecs) : qsTr("Off"), words: true, note: page.stateFailed ? qsTr("could not be read") : page.cycleOn ? qsTr("then the next one") : qsTr("one picture stays") } ]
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
                        text: page.labelFor(page.shownPath) !== "" ? page.labelFor(page.shownPath)
                              : page.liveOn ? qsTr("Starlight") : qsTr("No wallpaper")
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
                        text: qsTr("The live Starlight sky is covering the picture. Setting a picture switches the sky to Picture so you can see it; choose Starlight again any time.")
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

    // ══ DESKTOP SKY ═══════════════════════════════════════════════════════
    // T-0125: the one picker for what is behind the windows. It was a Starlight switch here and a second, fuller picker
    // on Appearance, two controls on two pages for one setting.
    SetCard {
        heading: qsTr("Desktop sky")
        tone: page.tone
        note: qsTr("Starlight is a living sky of fine stars, drawn in place of your picture. Picture is the picture on its own. Layers cuts the picture in depth, so your widgets sit inside it.")

        SetRow {
            icon: "img"
            title: qsTr("Sky")
            sub: page.skyNote !== "" ? page.skyNote
                 : page.liveOn ? qsTr("Starlight · a sky of fine stars")
                 : page.layersDrawn ? qsTr("Layers · the picture, cut so widgets sit in it")
                 : page.skyMode === "layered" ? qsTr("Layers · waiting for a picture that has layers")
                                              : qsTr("Picture · the still picture, on its own")
            // Not key-bound: Starlight and Layers each store a second setting with sky_mode (applyStarlight, applySkyFor).
            SetChoice {
                id: skyChoice
                tone: page.tone
                value: page.skyMode
                options: [
                    { value: "headliner", label: qsTr("Starlight") },
                    { value: "wallpaper", label: qsTr("Picture") },
                    { value: "layered", label: qsTr("Layers") }
                ]
                onChosen: function (v) {
                    skyChoice.value = Qt.binding(function () { return page.skyMode; });
                    page.chooseSky(String(v));
                }
            }
        }
    }

    // ══ SCREENSAVER ═══════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Screensaver")
        tone: page.tone
        summary: page.saverOn ? page.intervalText(page.saverSecs) : qsTr("Off")
        summaryTone: page.saverOn ? "ok" : "dim"
        note: qsTr("What the screen shows once the computer has sat idle. Any key, click or move of the mouse brings the desktop back.")

        SetRow {
            disc: "preferences-desktop-screensaver"
            title: qsTr("Screensaver")
            sub: !page.saverOn ? qsTr("Off · the screen stays as it is")
                 : page.lockFirst ? qsTr("The lock comes first, so you will not see the screensaver")
                                  : qsTr("On · appears after %1 idle").arg(page.intervalText(page.saverSecs))
            SetSwitch {
                tone: page.tone
                checked: page.saverOn
                onToggled: function (v) { page.setSaver({ saver_on: v ? 1 : 0 }); }
            }
        }
        SetRow {
            icon: "clock"
            title: qsTr("Start after")
            sub: qsTr("How long the computer sits idle first")
            available: page.saverOn
            unavailableReason: qsTr("Turn on the screensaver first")
            SetSlider {
                width: 220
                from: 60; to: 1800; snap: 60
                live: false
                format: function (v) { return qsTr("%1 min").arg(Math.round(v / 60)); }
                value: page.saverSecs
                tone: page.tone
                onReleased: function (v) { page.setSaver({ saver_secs: Math.round(v) }); }
            }
        }
        SetRow {
            icon: "lock"
            title: qsTr("When it locks")
            sub: page.lockSecs > 0 ? qsTr("Locks after %1 · set on Keep awake").arg(page.intervalText(page.lockSecs))
                                   : qsTr("Never locks by itself · set on Keep awake")
            navigates: true
            onActivated: Bus.openSettings("idle")
        }
        SetRow {
            icon: "refresh"
            title: qsTr("Reset %1").arg(qsTr("Screensaver"))
            sub: qsTr("On, after 5 minutes · the lock timer is not touched")
            available: page.saverChanged
            SetButton {
                text: qsTr("Reset")
                tone: page.tone
                onClicked: page.setSaver({ saver_on: 1, saver_secs: 300 })
            }
        }
    }

    // ══ SCREENSAVER STYLE (T-0095) ═════════════════════════════════════
    // One section, kit rows only: a Preview row, then one row per style with
    // what it is in a line. The style in use is the lit button ("In use");
    // the others say "Use". Nothing in this card draws a style: it has
    // no shader and no timer of its own, so reading it costs nothing. Seeing
    // a style is what Preview is for, and that is the real one, full screen.
    SetCard {
        heading: qsTr("Screensaver style")
        tone: page.tone
        summary: page.saverOn ? page.saverLabel : qsTr("Screensaver off")
        summaryTone: page.saverOn ? "ok" : "dim"
        note: qsTr("The OLED clock lights nothing but its own letters and moves a little every minute, so nothing is worn into the panel.")

        SetRow {
            icon: "screen"
            title: qsTr("Preview")
            sub: page.saverNote !== "" ? page.saverNote
                 : qsTr("Show %1 now · any key or a move of the mouse ends it").arg(page.saverLabel)

            SetButton {
                text: qsTr("Preview")
                icon: "eye"
                tone: page.tone
                busy: saverPreview.running || saverAsk.running
                enabled: !saverPreview.running && !saverAsk.running
                onClicked: page.previewSaver()
            }
        }

        SetRow {
            icon: "moon"
            title: qsTr("Classic Headliner Sky")
            sub: qsTr("The starlight ceiling with its constellations, as it has always been")

            SetButton {
                text: page.saverStyle === "headliner-stars" ? qsTr("In use") : qsTr("Use")
                checked: page.saverStyle === "headliner-stars"
                tone: page.tone
                onClicked: page.useSaver("headliner-stars")
            }
        }

        SetRow {
            icon: "time"
            title: qsTr("OLED Obsidian Clock")
            sub: qsTr("Only the time and the date on pure black · the least power, and kind to OLED")

            SetButton {
                text: page.saverStyle === "obsidian-clock" ? qsTr("In use") : qsTr("Use")
                checked: page.saverStyle === "obsidian-clock"
                tone: page.tone
                onClicked: page.useSaver("obsidian-clock")
            }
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
                    FocusRing { anchors.fill: parent; z: 5; radius: Theme.r2; active: starTile.activeFocus }      // T-0187: the one outline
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
                        FocusRing { anchors.fill: parent; z: 5; radius: Theme.r2; active: tile.activeFocus }      // T-0187: the one outline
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
                text: page.listFailed ? qsTr("The pictures could not be read — the wallpaper helper did not answer")
                      : page.all.length === 0 ? qsTr("No pictures found") : qsTr("No picture matches")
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
            sub: page.cycleOn && page.liveOn ? qsTr("Running, but Starlight is drawn in place of the pictures")
                 : page.cycleOn ? qsTr("Running — next change in at most %1").arg(page.intervalText(page.cycleSecs))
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
            sub: page.wsDaemonOn && page.liveOn ? qsTr("On, but Starlight is drawn in place of the pictures")
                 : page.wsDaemonOn ? qsTr("On — the picture follows the workspace you switch to")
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

    // `power` is not here: it also holds the lock timer (see THE SCREENSAVER above). The Screensaver card resets its own two.
    SetResetRow {
        what: qsTr("Wallpaper")
        keys: ["sky_mode", "layered_wall_base", "living_wallpaper", "saver_style"]
    }
}
