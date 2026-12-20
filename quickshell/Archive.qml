pragma ComponentBehavior: Bound
// Nyxus Suxyn — ARCHIVE. A full archive manager in the app family (File Roller / Ark / 7-Zip /
// Keka class), apps-1130 lane rebuild.
//
//   OPEN      zip 7z rar tar tar.gz tar.bz2 tar.xz tar.zst gz bz2 xz zst iso, split sets (.001),
//             password-locked archives (also 7z with hidden names), archives inside archives.
//   LOOK      folder tree on the rail, breadcrumbs, folders / all-files views, search the whole
//             archive, sortable Name / Size / Packed / Modified columns, a stat strip (files,
//             folders, unpacked, packed, saved %, format + method), an in-place preview pane
//             (text, pictures, folders, nested archives) with the member's facts.
//   UNPACK    Extract here (smart: one item lands as itself, many land in a folder named after the
//             archive), Extract to… (places, Browse, new-folder / auto / merge, conflict policy,
//             show when done), all or only the chosen, drag members OUT to Files / the desktop,
//             Copy (files on the clipboard), open a member with its app. NEVER overwrites unless
//             you say so: clashes ask Keep both / Replace older / Replace / Skip.
//   CHANGE    drop files IN (or Paste, or Add files…) to add them to the folder you are in, New
//             folder, inline Rename (F2), Delete from archive — for zip, 7z and every tar kind.
//   MAKE      New archive (Ctrl+N, or drop files on an empty window): zip / 7z / tar / tar.gz /
//             tar.xz / tar.zst / tar.bz2, level Store … Ultra, password (AES-256), hidden names
//             (7z), split into volumes, destination; Convert to another format.
//   CHECK     Test (Ctrl+T) reads every member back against its checksum.
//   ALWAYS    progress with the file being worked on and Cancel (cleans up after itself), plain-
//             sentence errors, keyboard for everything, right-click menus, recent archives.
// The work is done by archive-io.py (see its header for the verbs Files and scripts can call).
import Quickshell
import Quickshell.Io
import "NyxOpen.js" as NyxOpen
import QtQuick
import "./appkit"
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Archive")
    iconName: "nyxus-archive"
    escCloses: false                      // a working app: Esc cancels menus, sheets, filter and selection, never the window
    subtitleText: win.hasArch ? win.stackNames() : qsTr("Open, look inside, unpack and make archives")
    open: Bus.archiveOpen
    onDismissed: Bus.archiveOpen = false
    implicitWidth: 880
    implicitHeight: 620
    minimumSize: Qt.size(640, 440)

    // ── what is open ─────────────────────────────────────────────────────────────────────────
    property var arch: ({})                 // the list answer, without its entries
    property var all: []                    // every member (wire format: p d s c t e m k l)
    property var byDir: ({ "": [] })        // folder -> its direct members
    property var agg: ({})                  // folder -> { s: unpacked, c: packed, f: files }
    property string cwd: ""
    property bool flat: false               // "All files" view
    property string filter: ""
    property string sortKey: "name"
    property bool sortDesc: false
    property var picked: []                 // chosen members ([] = nothing chosen)
    property int cur: -1                    // the keyboard row
    property int anchor: -1
    property string pw: ""                  // the password, in memory only
    property string pendingOpen: ""
    property var retry: null                // what to run again once the password is in
    property var expanded: ({ "": true })
    property var back: []
    property var fwd: []
    property var stack: []                  // archives opened from inside an archive
    property bool previewOn: false
    property var peek: ({})
    property bool peeking: false
    property string renaming: ""
    property var recent: []
    property var places: []
    property string notice: ""
    property string noticeReveal: ""        // "Show in Files" target of the last unpack
    property bool noticeBad: false
    property string typeBuf: ""
    property var afterLoad: null
    property string sheet: ""               // "" | "make" | "extract" | "props" | "mkdir"
    // the long job (one at a time)
    property string busy: ""
    readonly property bool unsavedWork: win.sheet !== "" || win.renaming !== ""      // AppSlot: a sheet half filled, a name being typed
    property real prog: -1
    property string progFile: ""
    property var _opCb: null
    property bool cancelling: false
    // drag out: the chosen members, unpacked to the cache ahead of the drag
    property string stagedKey: ""
    property var stagedUris: []
    property bool ownDrag: false
    property string dropHint: ""
    property bool dropOver: false

    property alias askSheet: ask            // scripting / harness: answer a question sheet
    readonly property bool loading: listProc.running
    readonly property bool hasArch: !!win.arch.path
    readonly property bool idle: win.busy.length === 0
    readonly property bool nested: win.stack.length > 0
    readonly property bool canEdit: win.hasArch && win.arch.editable === true && !win.nested
    readonly property string readOnlyWhy: win.nested ? qsTr("This archive is inside another one. Unpack it to change it.")
                                                     : String(win.arch.readOnlyWhy || "")
    readonly property bool hasPacked: win.hasArch && ["tar", "tar.gz", "tar.bz2", "tar.xz", "tar.zst"].indexOf(win.arch.kind) < 0
    readonly property real peekMax: 24 * 1024 * 1024
    readonly property color warm: Theme.swaWeave !== undefined ? Theme.swaWeave : Theme.swaGold
    readonly property bool wide: win.width >= 760
    readonly property bool roomy: win.width >= 900 || (!win.previewOn && win.width >= 760)

    // ── formatting ───────────────────────────────────────────────────────────────────────────
    // a helper's answer is its LAST line (long jobs print progress lines first)
    function lastJson(t) { var ls = String(t).trim().split("\n"); return JSON.parse(ls[ls.length - 1]); }
    function leaf(p) { var s = String(p || ""); var i = s.lastIndexOf("/"); return i < 0 ? s : s.substring(i + 1); }
    function parentOf(p) { var i = String(p).lastIndexOf("/"); return i < 0 ? "" : String(p).substring(0, i); }
    function sizeText(n) {
        if (n === undefined || n === null || n < 0) return "—";
        if (n < 1024) return n + " B";
        var u = ["KB", "MB", "GB", "TB"], v = n / 1024, i = 0;
        while (v >= 1024 && i < u.length - 1) { v /= 1024; i++; }
        return (v >= 100 ? v.toFixed(0) : v >= 10 ? v.toFixed(1) : v.toFixed(2)) + " " + u[i];
    }
    function sizeNum(n) { var t = win.sizeText(n); return t === "—" ? "" : t.split(" ")[0]; }
    function sizeUnit(n) { var t = win.sizeText(n); return t === "—" ? "" : t.split(" ")[1]; }
    function whenText(t) {
        if (!t) return "—";
        var d = new Date(t * 1000), now = new Date();
        if (d.getFullYear() === now.getFullYear() && d.getMonth() === now.getMonth() && d.getDate() === now.getDate())
            return qsTr("Today") + " " + Qt.formatTime(d, Prefs.timeFmt);
        if (d.getFullYear() === now.getFullYear()) return Qt.formatDateTime(d, ("d MMM " + Prefs.timeFmt));
        return Qt.formatDate(d, "d MMM yyyy");
    }
    function extOf(p) { var n = win.leaf(p).toLowerCase(); var i = n.lastIndexOf("."); return i <= 0 ? "" : n.substring(i + 1); }
    function isArchiveName(p) {
        return /\.(zip|7z|rar|tar|tgz|tbz2?|txz|tzst|gz|bz2|xz|zst|jar|iso|cab|001)$/i.test(String(p));
    }
    function iconFor(e) {
        if (e.d) return "folder";
        if (e.l) return "share";
        var x = win.extOf(e.p);
        if (["png", "jpg", "jpeg", "gif", "webp", "bmp", "svg", "ico", "avif", "tif", "tiff", "heic"].indexOf(x) >= 0) return "img";
        if (["mp3", "flac", "ogg", "opus", "wav", "m4a", "aac"].indexOf(x) >= 0) return "music";
        if (["mp4", "mkv", "webm", "mov", "avi", "m4v"].indexOf(x) >= 0) return "cam";
        if (win.isArchiveName(e.p)) return "box";
        if (["pdf", "epub", "djvu"].indexOf(x) >= 0) return "book";
        if (["py", "js", "ts", "qml", "c", "h", "cpp", "rs", "go", "java", "sh", "json", "xml", "html", "css", "toml", "yaml", "yml", "lua"].indexOf(x) >= 0) return "code";
        if (["exe", "bin", "so", "dll", "o", "elf", "appimage", "deb", "rpm"].indexOf(x) >= 0) return "chip";
        return "note";
    }
    function typeOf(e) {
        if (e.d) return qsTr("Folder");
        if (e.l) return qsTr("Link to %1").arg(e.l);
        var x = win.extOf(e.p);
        return x.length ? qsTr("%1 file").arg(x.toUpperCase()) : qsTr("File");
    }
    function sizeOf(e) { return e.d ? ((win.agg[e.p] || {}).s || 0) : e.s; }
    function packedOf(e) { return e.d ? ((win.agg[e.p] || {}).c || 0) : e.c; }
    function savedOf(e) {
        var s = win.sizeOf(e), c = win.packedOf(e);
        if (!win.hasPacked || s <= 0 || c < 0) return "";
        return Math.max(0, Math.round((1 - c / s) * 100)) + "%";
    }
    function folderLine(e) {
        var g = win.agg[e.p] || { f: 0, s: 0 };
        var kids = (win.byDir[e.p] || []).length;
        return qsTr("%1 items here, %2 files in all, %3 unpacked.").arg(kids).arg(g.f || 0).arg(win.sizeText(g.s || 0));
    }
    function factsOf(e) {
        var out = [];
        out.push({ label: qsTr("Size"), value: win.sizeText(win.sizeOf(e)) });
        if (win.hasPacked && win.packedOf(e) >= 0)
            out.push({ label: qsTr("Packed"), value: win.sizeText(win.packedOf(e)) + (win.savedOf(e).length ? "  ·  " + qsTr("%1 saved").arg(win.savedOf(e)) : "") });
        if (e.t) out.push({ label: qsTr("Modified"), value: Qt.formatDateTime(new Date(e.t * 1000), ("d MMM yyyy " + Prefs.timeFmt)) });
        if (e.d) out.push({ label: qsTr("Files inside"), value: String((win.agg[e.p] || {}).f || 0) });
        if (e.m) out.push({ label: qsTr("Method"), value: e.m });
        if (e.k) out.push({ label: qsTr("CRC"), value: e.k });
        if (e.e) out.push({ label: qsTr("Locked"), value: qsTr("Password"), warm: true });
        return out;
    }
    function stackNames() {
        var n = [];
        for (var i = 0; i < win.stack.length; i++) n.push(win.leaf(win.stack[i].path));
        n.push(String(win.arch.name || ""));
        return n.join("  ›  ");
    }

    // ── the table of contents ────────────────────────────────────────────────────────────────
    function index(entries) {
        var by = { "": [] }, ag = { "": { s: 0, c: 0, f: 0 } };
        for (var i = 0; i < entries.length; i++) {
            var e = entries[i];
            var par = win.parentOf(e.p);
            if (!by[par]) by[par] = [];
            by[par].push(e);
            if (e.d && !by[e.p]) by[e.p] = [];
            if (!e.d) {
                var a = par;
                while (true) {
                    var g = ag[a] || (ag[a] = { s: 0, c: 0, f: 0 });
                    g.s += Math.max(0, e.s); g.c += Math.max(0, e.c); g.f += 1;
                    if (!a.length) break;
                    a = win.parentOf(a);
                }
            }
        }
        win.byDir = by;
        win.agg = ag;
        win.all = entries;
    }
    readonly property var rows: {
        var src, q = win.filter.toLowerCase();
        if (win.flat || q.length) {
            src = [];
            for (var i = 0; i < win.all.length; i++) {
                var e = win.all[i];
                if (win.flat && e.d) continue;
                if (q.length && win.leaf(e.p).toLowerCase().indexOf(q) < 0) continue;
                src.push(e);
            }
        } else
            src = win.byDir[win.cwd] || [];
        var key = win.sortKey, desc = win.sortDesc, out = src.slice();
        out.sort(function (a, b) {
            if (a.d !== b.d) return a.d ? -1 : 1;
            var r = 0;
            if (key === "size") r = win.sizeOf(a) - win.sizeOf(b);
            else if (key === "packed") r = win.packedOf(a) - win.packedOf(b);
            else if (key === "when") r = (a.t || 0) - (b.t || 0);
            if (r === 0) r = win.leaf(a.p).toLowerCase().localeCompare(win.leaf(b.p).toLowerCase());
            return desc ? -r : r;
        });
        return out;
    }
    function dirKids(dir) {
        return (win.byDir[dir] || []).filter(function (e) { return e.d === 1; })
            .sort(function (a, b) { return win.leaf(a.p).toLowerCase().localeCompare(win.leaf(b.p).toLowerCase()); });
    }
    readonly property var treeRows: {
        var out = [];
        if (!win.hasArch) return out;
        var exp = win.expanded;
        out.push({ p: "", name: String(win.arch.name || ""), depth: 0, kids: win.dirKids("").length > 0, open: true });
        function walk(dir, depth) {
            var kids = win.dirKids(dir);
            for (var i = 0; i < kids.length && out.length < 500; i++) {
                var k = kids[i], has = win.dirKids(k.p).length > 0, op = exp[k.p] === true;
                out.push({ p: k.p, name: win.leaf(k.p), depth: depth, kids: has, open: op });
                if (op && has) walk(k.p, depth + 1);
            }
        }
        walk("", 1);
        return out;
    }
    function expandTo(dir) {
        var e = Object.assign({}, win.expanded), a = dir;
        while (a.length) { e[a] = true; a = win.parentOf(a); }
        win.expanded = e;
    }
    function toggleNode(p) {
        var e = Object.assign({}, win.expanded);
        e[p] = !(e[p] === true);
        win.expanded = e;
    }
    readonly property var crumbs: {
        var out = [{ p: "", name: String(win.arch.name || "") }];
        if (!win.cwd.length) return out;
        var parts = win.cwd.split("/"), acc = "";
        for (var i = 0; i < parts.length; i++) {
            acc = acc.length ? acc + "/" + parts[i] : parts[i];
            out.push({ p: acc, name: parts[i] });
        }
        return out;
    }
    readonly property var stats: !win.hasArch ? [] : [
        { label: qsTr("Files"), value: String(win.arch.files || 0) },
        { label: qsTr("Folders"), value: String(win.arch.folders || 0) },
        { label: qsTr("Unpacked"), value: win.sizeNum(win.arch.unpacked), unit: win.sizeUnit(win.arch.unpacked) },
        { label: win.arch.volumes > 1 ? qsTr("Packed · %1 parts").arg(win.arch.volumes) : qsTr("Packed"),
          value: win.sizeNum(win.arch.bytes), unit: win.sizeUnit(win.arch.bytes) },
        { label: qsTr("Saved"), value: win.arch.unpacked > 0 ? String(Math.max(0, Math.round((1 - win.arch.bytes / win.arch.unpacked) * 100))) : "",
          unit: "%", meter: win.arch.unpacked > 0 ? Math.max(0, Math.min(1, 1 - win.arch.bytes / win.arch.unpacked)) : -1 },
        { label: win.arch.locked ? (win.arch.namesHidden ? qsTr("Locked · names hidden") : qsTr("Locked")) : qsTr("Format"),
          value: String(win.arch.kind || "").split(".")[0].toUpperCase(),
          unit: String(win.arch.kind || "").indexOf("tar.") === 0 ? String(win.arch.kind).substring(4) : "",
          level: win.arch.locked ? 1 : 0, lit: win.arch.locked === true }
    ]

    // ── choosing ─────────────────────────────────────────────────────────────────────────────
    function isPicked(member) { return win.picked.indexOf(member) >= 0; }
    function pickRow(i, add) {
        if (i < 0 || i >= win.rows.length) return;
        win.cur = i;
        if (!add) win.anchor = i;
        var m = win.rows[i].p;
        if (add) {
            var a = win.picked.slice(), at = a.indexOf(m);
            if (at >= 0) a.splice(at, 1); else a.push(m);
            win.picked = a;
        } else
            win.picked = [m];
        win.ensureVisible(i);
    }
    function pickOnly(member) {
        for (var i = 0; i < win.rows.length; i++) if (win.rows[i].p === member) { win.pickRow(i, false); return; }
        win.picked = [member];
    }
    function pickRange(i) {
        if (i < 0 || i >= win.rows.length) return;
        var a = win.anchor >= 0 && win.anchor < win.rows.length ? win.anchor : (win.cur >= 0 ? win.cur : i);
        var lo = Math.min(a, i), hi = Math.max(a, i), out = [];
        for (var k = lo; k <= hi; k++) out.push(win.rows[k].p);
        win.anchor = a;
        win.cur = i;
        win.picked = out;
        win.ensureVisible(i);
    }
    function clickRow(i, mods) {
        if (mods & Qt.ShiftModifier) win.pickRange(i);
        else if (mods & Qt.ControlModifier) { win.pickRow(i, true); win.anchor = i; }
        else win.pickRow(i, false);
    }
    function pickAll() {
        var a = [];
        for (var i = 0; i < win.rows.length; i++) a.push(win.rows[i].p);
        win.picked = a;
        if (win.cur < 0 && a.length) win.cur = 0;
    }
    function bandSelect(y1, y2, base) {
        var out = base.slice(), first = -1;
        for (var i = 0; i < win.rows.length; i++) {
            var top = i * win.rowH;
            if (y2 < top || y1 > top + win.rowH) continue;
            if (out.indexOf(win.rows[i].p) < 0) out.push(win.rows[i].p);
            if (first < 0) first = i;
            win.cur = i;
        }
        win.picked = out;
        if (first >= 0) win.anchor = first;
    }
    function chosen() {
        var out = [];
        for (var i = 0; i < win.rows.length; i++) if (win.isPicked(win.rows[i].p)) out.push(win.rows[i].p);
        if (!out.length) out = win.picked.slice();
        return out;
    }
    function chosenBytes() {
        var n = 0, c = win.chosen();
        for (var i = 0; i < win.all.length; i++) {
            var e = win.all[i];
            if (e.d) continue;
            for (var j = 0; j < c.length; j++) if (e.p === c[j] || e.p.indexOf(c[j] + "/") === 0) { n += Math.max(0, e.s); break; }
        }
        return n;
    }
    readonly property int rowH: 32
    function ensureVisible(i) {
        var y = i * win.rowH;
        if (y < fl.contentY) fl.contentY = y;
        else if (y + win.rowH > fl.contentY + fl.height) fl.contentY = y + win.rowH - fl.height;
    }
    function moveRow(d, extend) {
        if (!win.rows.length) return;
        var n = Math.max(0, Math.min(win.rows.length - 1, (win.cur < 0 ? (d > 0 ? 0 : win.rows.length - 1) : win.cur + d)));
        if (extend) win.pickRange(n); else win.pickRow(n, false);
    }
    function typeAhead(t) {
        win.typeBuf += t.toLowerCase();
        typeT.restart();
        var start = win.cur >= 0 && win.typeBuf.length === 1 ? win.cur + 1 : Math.max(0, win.cur);
        for (var k = 0; k < win.rows.length; k++) {
            var i = (start + k) % win.rows.length;
            if (win.leaf(win.rows[i].p).toLowerCase().indexOf(win.typeBuf) === 0) { win.pickRow(i, false); return; }
        }
    }
    Timer { id: typeT; interval: 900; onTriggered: win.typeBuf = "" }

    // ── moving around ────────────────────────────────────────────────────────────────────────
    function go(dir, noHist) {
        if (!win.hasArch) return;
        if (win.renaming.length) {
            // leaving the folder ends the rename; let the field let go of the keys before its row goes
            win.renaming = "";
            win.takeKeys();
            Qt.callLater(function () { win.go(dir, noHist); });
            return;
        }
        if (win.filter.length || win.flat) { win.filter = ""; filt.text = ""; win.flat = false; }
        if (dir === win.cwd) return;
        if (!noHist) { win.back = win.back.concat([win.cwd]); win.fwd = []; }
        win.cwd = dir;
        win.expandTo(dir);
        win.picked = [];
        win.cur = -1;
        win.anchor = -1;
        fl.contentY = 0;
    }
    function goUp() { if (win.cwd.length) { var from = win.cwd; win.go(win.parentOf(win.cwd)); win.pickOnly(from); } else if (win.nested) win.leaveInner(); }
    function goBack() {
        if (win.back.length) { var b = win.back.slice(); var d = b.pop(); win.fwd = win.fwd.concat([win.cwd]); win.back = b; win.go(d, true); }
        else if (win.nested) win.leaveInner();
    }
    function goFwd() { if (win.fwd.length) { var f = win.fwd.slice(); var d = f.pop(); win.back = win.back.concat([win.cwd]); win.fwd = f; win.go(d, true); } }
    // double-click / Enter: a folder opens, an archive inside opens here, a file opens with its app
    function activate(e, viaApp) {
        if (!e) return;
        if (e.d) { win.go(e.p); return; }
        if (!viaApp && win.isArchiveName(e.p)) { win.openInner(e); return; }
        win.useMembers("open", [e.p], win.parentOf(e.p));
    }

    // ── opening archives ─────────────────────────────────────────────────────────────────────
    function io() { return Quickshell.shellPath("archive-io.py"); }
    function takeKeys() { keyHost.forceActiveFocus(); }
    function openPath(p) {
        if (!p || !String(p).length) return;
        win.stack = [];
        win.pw = "";
        win.resetView();
        win.load(String(p), "");
    }
    function resetView() {
        win.cwd = ""; win.back = []; win.fwd = []; win.picked = []; win.cur = -1; win.anchor = -1;
        win.filter = ""; filt.text = ""; win.flat = false; win.expanded = ({ "": true }); win.peek = ({});
        win.renaming = ""; win.stagedKey = ""; win.stagedUris = [];
    }
    function load(p, keepCwd) {
        win.pendingOpen = p;
        win._keepCwd = keepCwd || "";
        listProc.command = ["python3", win.io(), "list", "--full", p];
        listProc.running = false;
        listProc.running = true;
    }
    property string _keepCwd: ""
    function reload() { if (win.hasArch) win.load(win.arch.path, win.cwd); }
    function closeArchive() {
        win.arch = ({}); win.all = []; win.byDir = ({ "": [] }); win.agg = ({}); win.stack = []; win.pw = "";
        win.resetView();
        win.notice = "";
        recentProc.running = false; recentProc.running = true;
    }
    function took(j) {
        var keep = win._keepCwd;
        var a = Object.assign({}, j);
        delete a.entries;
        delete a.all;
        win.index(j.all || []);
        win.arch = a;
        if (keep.length && win.byDir[keep]) { win.cwd = keep; win.expandTo(keep); }
        else {
            // an archive that is one folder opens inside it (Up still goes to the top)
            var top = win.byDir[""] || [];
            win.cwd = top.length === 1 && top[0].d === 1 && !keep.length ? top[0].p : "";
            win.expandTo(win.cwd);
        }
        // keep only choices that still exist
        var have = {};
        for (var i = 0; i < win.all.length; i++) have[win.all[i].p] = true;
        win.picked = win.picked.filter(function (m) { return have[m] === true; });
        if (win.cur >= win.rows.length) win.cur = win.rows.length - 1;
        if (!win.nested) {
            Quickshell.execDetached(NyxOpen.note(j.path));
            recentProc.command = ["python3", win.io(), "recent", "add", j.path];
            recentProc.running = false; recentProc.running = true;
        }
        if (j.warning) win.say(j.warning, true, "");
        if (win.afterLoad) { var f = win.afterLoad; win.afterLoad = null; f(); }
        if (win.previewOn) win.refreshPreview();
    }
    function pick() { win.runPick("open", ["pick"]); }
    function openInner(e) { win.useMembers("inner", [e.p], ""); }
    function leaveInner() {
        if (!win.nested) return;
        var s = win.stack.slice(), top = s.pop();
        win.stack = s;
        win.pw = top.pw;
        win.resetView();
        win.load(top.path, top.cwd);
    }

    // ── passwords ────────────────────────────────────────────────────────────────────────────
    function askPassword(wrong, again) {
        win.retry = again || null;
        pwSheet.wrong = !!wrong;
        pwSheet.passwordBox.text = "";
        win.sheet = "pw";
    }
    function answerPassword() {
        win.pw = pwSheet.value;
        win.sheet = "";
        var f = win.retry;
        win.retry = null;
        if (f) f(); else win.load(win.pendingOpen, win.cwd);
    }

    // ── the long job ─────────────────────────────────────────────────────────────────────────
    function runOp(label, args, cb) {
        if (!win.idle) return false;
        win.busy = label;
        win.prog = -1;
        win.progFile = "";
        win.cancelling = false;
        win._opCb = cb;
        win.notice = "";
        opProc.settled = false;
        opProc.command = ["python3", win.io()].concat(args);
        opProc.running = false;
        opProc.running = true;
        return true;
    }
    function cancelOp() {
        if (win.idle || win.cancelling) return;
        win.cancelling = true;
        opProc.signal(15);
    }
    function opFinished(j) {
        var cb = win._opCb;
        win._opCb = null;
        win.busy = "";
        win.prog = -1;
        win.cancelling = false;
        if (j.cancelled) { win.say(qsTr("Stopped. Nothing was left half-done."), false, ""); return; }
        if (cb) cb(j);
    }
    function say(msg, bad, reveal) {
        win.notice = String(msg || "");
        win.noticeBad = !!bad;
        win.noticeReveal = reveal || "";
    }
    function needPw(j, again) {
        if (j.password) { win.askPassword(!!j.wrong, again); return true; }
        return false;
    }

    // ── unpacking ────────────────────────────────────────────────────────────────────────────
    // Extract here: the archive's own folder (a nested archive has none, so it asks where).
    function extractQuick() {
        if (!win.hasArch || !win.idle) return;
        if (win.nested) { win.openExtract(); return; }
        var m = win.chosen();
        win.runExtract({ mode: "smart", dest: String(win.arch.dir || ""), policy: "ask", members: m,
                         base: m.length ? win.commonBase(m) : "", reveal: false });
    }
    function commonBase(ms) {
        if (!ms.length) return "";
        var b = win.parentOf(ms[0]);
        for (var i = 1; i < ms.length; i++) while (b.length && ms[i].indexOf(b + "/") !== 0) b = win.parentOf(b);
        return b;
    }
    function runExtract(o) {
        var args = ["extract", "--mode", o.mode, "--dest", o.dest, "--policy", o.policy];
        if (o.members.length) args = args.concat(["--base", o.base || ""]);
        args = args.concat(["--", win.arch.path]).concat(o.members);
        var n = o.members.length;
        win.runOp(n ? qsTr("Extracting %1 of the items").arg(n) : qsTr("Extracting everything"), args, function (j) {
            if (win.needPw(j, function () { win.runExtract(o); })) return;
            if (j.clash) {
                var nm = (j.detail || []).map(function (x) { return "  " + x.name + "    " + win.sizeText(x.oldSize) + " → " + win.sizeText(x.newSize); });
                ask.show({ title: j.count === 1 ? qsTr("“%1” is already there").arg((j.names || [""])[0])
                                                : qsTr("%1 files are already there").arg(j.count),
                           body: qsTr("They are in “%1”. Nothing has been unpacked yet. What should happen to the files that are already there? Replaced files go to the Trash.").arg(win.leaf(j.dest)),
                           detail: nm.join("\n") + (j.count > nm.length ? "\n  " + qsTr("and %1 more").arg(j.count - nm.length) : ""),
                           choices: [{ id: "both", label: qsTr("Keep both") }, { id: "newer", label: qsTr("Replace older") },
                                     { id: "replace", label: qsTr("Replace all"), danger: true }, { id: "skip", label: qsTr("Skip them") }],
                           defaultId: "both" }, function (id) {
                    if (!id.length) { win.say(qsTr("Nothing was unpacked."), false, ""); return; }
                    var o2 = Object.assign({}, o); o2.policy = id; win.runExtract(o2);
                });
                return;
            }
            if (!j.ok) { win.say(j.error || qsTr("This archive could not be unpacked."), true, ""); return; }
            var bits = [];
            if (j.skipped) bits.push(qsTr("%1 skipped").arg(j.skipped));
            if (j.renamed) bits.push(qsTr("%1 kept as a copy").arg(j.renamed));
            if (j.replaced) bits.push(qsTr("%1 replaced (old ones in the Trash)").arg(j.replaced));
            win.say(qsTr("Unpacked into “%1”").arg(win.leaf(j.dest)) + (bits.length ? "  ·  " + bits.join(", ") : ""), false, j.reveal || j.dest);
            if (o.reveal) win.reveal(j.reveal || j.dest);
        });
    }
    function reveal(path) {
        if (!path || !String(path).length) return;
        Quickshell.execDetached(["qs", "ipc", "call", "files", "at", String(path)]);
    }
    // stage members into the cache, then open them / copy them / open an inner archive
    function useMembers(why, members, base) {
        if (!win.hasArch || !members.length) return;
        if (useProc.running) return;
        useProc.why = why;
        useProc.members = members;
        useProc.base = base;
        useProc.command = ["python3", win.io(), "stage", "--base", base || "", "--", win.arch.path].concat(members);
        useProc.running = true;
        if (why === "open") win.say(qsTr("Opening “%1”…").arg(win.leaf(members[0])), false, "");
    }
    function usedMembers(j) {
        var why = useProc.why, ms = useProc.members, base = useProc.base;
        if (!j.ok) {
            if (j.password) { win.askPassword(!!j.wrong, function () { win.useMembers(why, ms, base); }); return; }
            win.say(j.error || qsTr("That could not be unpacked."), true, "");
            return;
        }
        if (why === "open") {
            Quickshell.execDetached(NyxOpen.open(j.paths[0]));
            win.say(qsTr("Opened a copy of “%1”. Changes to it are not saved back into the archive.").arg(win.leaf(ms[0])), false, "");
        } else if (why === "copy") {
            win.putOnClipboard(j.uris, ms.length);
        } else if (why === "inner") {
            win.stack = win.stack.concat([{ path: win.arch.path, cwd: win.cwd, pw: win.pw }]);
            win.pw = "";
            win.resetView();
            win.load(j.paths[0], "");
        }
    }
    function copyChosen() {
        var ms = win.chosen();
        if (!ms.length) return;
        if (win.stagedKey === win.stageKeyNow() && win.stagedUris.length) { win.putOnClipboard(win.stagedUris, ms.length); return; }
        win.useMembers("copy", ms, win.commonBase(ms));
    }
    function putOnClipboard(uris, n) {
        Run.cmd(["wl-copy", "--type", "text/uri-list", "--", uris.join("\r\n") + "\r\n"], function () {
            win.say(n === 1 ? qsTr("Copied 1 item. Paste it in Files or on the desktop.")
                            : qsTr("Copied %1 items. Paste them in Files or on the desktop.").arg(n), false, "");
        }, function (why) { win.say(qsTr("Couldn't copy — %1").arg(why), true, ""); });
    }
    function copyNames() {
        var n = win.chosen();
        if (!n.length) return;
        Run.cmd(["wl-copy", "--", n.map(function (m) { return win.leaf(m); }).join("\n")], function () {
            win.say(n.length === 1 ? qsTr("Copied the name") : qsTr("Copied %1 names").arg(n.length), false, "");
        }, function (why) { win.say(qsTr("Couldn't copy — %1").arg(why), true, ""); });
    }
    function stageKeyNow() { return String(win.arch.path || "") + "|" + win.picked.join("\n"); }
    function prestage() {
        var ms = win.chosen();
        if (!win.hasArch || !ms.length || stageProc.running) return;
        if (win.arch.locked && !win.pw.length) return;
        if (win.chosenBytes() > 512 * 1024 * 1024) return;
        var key = win.stageKeyNow();
        if (key === win.stagedKey) return;
        stageProc.key = key;
        stageProc.command = ["python3", win.io(), "stage", "--base", win.commonBase(ms), "--", win.arch.path].concat(ms);
        stageProc.running = true;
    }
    onPickedChanged: {
        if (win.stageKeyNow() !== win.stagedKey) { win.stagedUris = []; win.stagedKey = ""; stageT.restart(); }
        if (win.previewOn) peekT.restart();
    }
    Timer { id: stageT; interval: 220; onTriggered: win.prestage() }

    // ── preview ──────────────────────────────────────────────────────────────────────────────
    readonly property var curEntry: (win.cur >= 0 && win.cur < win.rows.length) ? win.rows[win.cur] : null
    onCurEntryChanged: if (win.previewOn) peekT.restart()
    onPreviewOnChanged: if (win.previewOn) win.refreshPreview()
    Timer { id: peekT; interval: 160; onTriggered: win.refreshPreview() }
    function refreshPreview() {
        var e = win.curEntry;
        if (!e || e.d || !win.hasArch) { win.peeking = false; return; }
        if (win.peek.member === e.p && win.peek.ok) return;
        if (e.e && !win.pw.length) { win.peeking = false; return; }
        if (e.s > win.peekMax) { win.peek = ({ member: e.p, ok: true, kind: "other" }); return; }
        win.peeking = true;
        peekProc.member = e.p;
        peekProc.command = ["python3", win.io(), "peek", win.arch.path, e.p];
        peekProc.running = false;
        peekProc.running = true;
    }

    // ── changing the archive ─────────────────────────────────────────────────────────────────
    function addFiles(paths, policy) {
        if (!win.canEdit) { win.say(win.readOnlyWhy, true, ""); return; }
        if (!paths.length) return;
        var args = ["add", "--into", win.cwd, "--policy", policy || "ask", "--", win.arch.path].concat(paths);
        win.runOp(paths.length === 1 ? qsTr("Adding “%1”").arg(win.leaf(paths[0])) : qsTr("Adding %1 items").arg(paths.length), args, function (j) {
            if (win.needPw(j, function () { win.addFiles(paths, policy); })) return;
            if (j.clash) {
                ask.show({ title: j.count === 1 ? qsTr("“%1” is already in this folder").arg(j.names[0]) : qsTr("%1 items are already in this folder").arg(j.count),
                           body: qsTr("Nothing has been added yet. What should happen?"),
                           detail: j.names.map(function (x) { return "  " + x; }).join("\n"),
                           choices: [{ id: "both", label: qsTr("Keep both") }, { id: "replace", label: qsTr("Replace"), danger: true },
                                     { id: "skip", label: qsTr("Skip them") }], defaultId: "both" }, function (id) {
                    if (id.length) win.addFiles(paths, id);
                });
                return;
            }
            if (!j.ok) { win.say(j.error, true, ""); return; }
            win.say(j.added === 1 ? qsTr("Added 1 item to “%1”").arg(win.cwd.length ? win.leaf(win.cwd) : win.arch.name)
                                  : qsTr("Added %1 items to “%2”").arg(j.added).arg(win.cwd.length ? win.leaf(win.cwd) : win.arch.name), false, "");
            win.reload();
        });
    }
    function pickAndAdd() { if (win.canEdit) win.runPick("add", ["pickfiles", String(win.arch.dir || "")]); }
    function pasteIn() { if (win.canEdit) { pasteProc.running = false; pasteProc.running = true; } }
    function askDelete() {
        var ms = win.chosen();
        if (!ms.length || !win.canEdit) return;
        ask.show({ title: ms.length === 1 ? qsTr("Remove “%1” from the archive?").arg(win.leaf(ms[0]))
                                          : qsTr("Remove %1 items from the archive?").arg(ms.length),
                   body: qsTr("They are taken out of “%1”. Files on your drive are not touched.").arg(win.arch.name),
                   warn: qsTr("This cannot be undone."),
                   choices: [{ id: "rm", label: qsTr("Remove from archive"), danger: true }], defaultId: "" }, function (id) {
            if (id !== "rm") return;
            win.runOp(qsTr("Removing %1 items").arg(ms.length), ["delete", "--", win.arch.path].concat(ms), function (j) {
                if (win.needPw(j, null)) return;
                if (!j.ok) { win.say(j.error, true, ""); return; }
                win.picked = [];
                win.say(ms.length === 1 ? qsTr("Removed “%1”").arg(win.leaf(ms[0])) : qsTr("Removed %1 items").arg(ms.length), false, "");
                win.reload();
            });
        });
    }
    function startRename() {
        var ms = win.chosen();
        if (ms.length !== 1 || !win.canEdit) return;
        win.renaming = ms[0];
    }
    function commitRename(oldP, name) {
        win.renaming = "";
        win.takeKeys();
        name = String(name || "").trim();
        if (!name.length || name === win.leaf(oldP)) return;
        if (name.indexOf("/") >= 0) { win.say(qsTr("A name cannot have “/” in it."), true, ""); return; }
        var np = (win.parentOf(oldP).length ? win.parentOf(oldP) + "/" : "") + name;
        win.runOp(qsTr("Renaming"), ["rename", "--", win.arch.path, oldP, np], function (j) {
            if (win.needPw(j, function () { win.commitRename(oldP, name); })) return;
            if (!j.ok) { win.say(j.error, true, ""); return; }
            win.picked = [np];
            win.say(qsTr("Renamed to “%1”").arg(name), false, "");
            win.reload();
        });
    }
    function makeFolder(name) {
        name = String(name || "").trim();
        if (!name.length) return;
        var np = (win.cwd.length ? win.cwd + "/" : "") + name;
        win.sheet = "";
        win.runOp(qsTr("Making a folder"), ["mkdir", "--", win.arch.path, np], function (j) {
            if (win.needPw(j, function () { win.makeFolder(name); })) return;
            if (!j.ok) { win.say(j.error, true, ""); return; }
            win.picked = [np];
            win.say(qsTr("Made the folder “%1”").arg(name), false, "");
            win.reload();
        });
    }
    function runTest() {
        if (!win.hasArch) return;
        win.runOp(qsTr("Checking every file"), ["test", win.arch.path], function (j) {
            if (win.needPw(j, function () { win.runTest(); })) return;
            if (!j.ok) { win.say(j.error, true, ""); return; }
            if (j.intact)
                ask.show({ title: qsTr("Everything checks out"),
                           body: qsTr("All %1 files in “%2” were read back and match their checksums.").arg(j.tested).arg(win.arch.name),
                           choices: [], defaultId: "ok", cancelLabel: qsTr("Done") }, function () {});
            else
                ask.show({ title: qsTr("This archive has problems"),
                           body: qsTr("Some of “%1” could not be read back correctly. Unpack what you can and get a fresh copy if you have one.").arg(win.arch.name),
                           detail: j.bad.map(function (b) { return (b.name ? b.name + "  —  " : "") + b.why; }).join("\n"),
                           choices: [], defaultId: "ok", cancelLabel: qsTr("Done") }, function () {});
            win.say(j.intact ? qsTr("Tested: all %1 files are intact").arg(j.tested) : qsTr("Tested: problems found"), !j.intact, "");
        });
    }

    // ── making archives ──────────────────────────────────────────────────────────────────────
    property var mkSources: []
    property var mkStat: ({})
    property string mkFrom: ""              // convert: the archive the new one is made from
    function openMake(paths, from) {
        win.mkFrom = from || "";
        win.mkSources = paths || [];
        if (win.mkFrom.length) win.mkFormat = win.arch.kind === "zip" ? "7z" : "zip";
        var first = win.mkFrom.length ? win.mkFrom : (win.mkSources.length ? win.mkSources[0] : "");
        mkName.text = win.mkFrom.length ? win.stemOf(win.leaf(win.mkFrom))
                      : win.mkSources.length === 1 ? win.leaf(win.mkSources[0]).replace(/\.[^.\/]+$/, "")
                      : win.mkSources.length > 1 ? win.leaf(win.parentOf(win.mkSources[0])).replace(/^\.+/, "") || qsTr("Archive") : qsTr("Archive");
        win.mkDest = first.length ? win.parentOf(first) : (Quickshell.env("HOME") || "");
        mkPw.text = "";
        win.sheet = "make";
        win.statSources();
        Qt.callLater(function () { mkName.focusField(); mkName.inputItem.selectAll(); });
    }
    function stemOf(n) { return String(n).replace(/\.(tar\.(gz|bz2|xz|zst)|tgz|tbz2?|txz|tzst|zip|7z|rar|tar|gz|bz2|xz|zst|iso|001)$/i, ""); }
    property string mkDest: ""
    property string mkFormat: "zip"
    property int mkLevel: 5
    property bool mkNames: true
    property real mkSplit: 0
    readonly property bool mkCanLock: win.mkFormat === "zip" || win.mkFormat === "7z"
    readonly property string mkSuffix: "." + win.mkFormat
    function statSources() {
        if (!win.mkSources.length) { win.mkStat = ({}); return; }
        statProc.command = ["python3", win.io(), "stat", "--"].concat(win.mkSources);
        statProc.running = false;
        statProc.running = true;
    }
    function removeSource(p) { win.mkSources = win.mkSources.filter(function (x) { return x !== p; }); win.statSources(); }
    function runMake() {
        var name = mkName.text.trim();
        if (!name.length) { mkName.focusField(); return; }
        if (!win.mkSources.length && !win.mkFrom.length) return;
        var pass = win.mkCanLock ? mkPw.text : "";
        var args = ["create", "--out", win.mkDest + "/" + name, "--format", win.mkFormat, "--level", String(win.mkLevel)];
        if (pass.length && win.mkFormat === "7z" && win.mkNames) args.push("--names");
        if (win.mkSplit > 0) args = args.concat(["--split", String(Math.round(win.mkSplit))]);
        if (win.mkFrom.length) args = args.concat(["--from-archive", win.mkFrom]);
        args.push("--");
        if (!win.mkFrom.length) args = args.concat(win.mkSources);
        win.sheet = "";
        mkEnv.pass = pass;
        var conv = win.mkFrom.length > 0;
        win.runOp(conv ? qsTr("Converting to %1").arg(win.mkFormat.toUpperCase()) : qsTr("Packing %1").arg(name + win.mkSuffix), args, function (j) {
            mkEnv.pass = "";
            if (!j.ok) { win.say(j.error || qsTr("The archive could not be made."), true, ""); return; }
            var made = j.parts && j.parts.length > 1 ? qsTr("Made “%1” in %2 parts").arg(win.leaf(j.path)).arg(j.parts.length)
                                                     : qsTr("Made “%1”").arg(win.leaf(j.path));
            var ratio = j.source > 0 ? "  ·  " + qsTr("%1 → %2").arg(win.sizeText(j.source)).arg(win.sizeText(j.bytes)) : "";
            if (pass.length) win.pw = pass;
            win.openPath(j.path);
            win.afterLoad = function () { win.say(made + ratio, false, j.path); };
            if (pass.length) win.pw = pass;
        });
    }
    QtObject { id: mkEnv; property string pass: "" }

    // ── choosers ─────────────────────────────────────────────────────────────────────────────
    function runPick(why, args) {
        if (pickProc.running) return;
        pickProc.why = why;
        pickProc.command = ["python3", win.io()].concat(args);
        pickProc.running = true;
    }
    function picked_(j) {
        var why = pickProc.why;
        if (why === "open") {
            if (j.ok) { win.stack = []; win.pw = ""; win.resetView(); win._keepCwd = ""; win.took(j); }
            else if (j.password) { win.pendingOpen = j.path || ""; win.askPassword(!!j.wrong, null); }
            else if (j.error) win.say(j.error, true, "");
            return;
        }
        if (!j.ok) return;
        if (why === "add") win.addFiles(j.paths || [], "ask");
        else if (why === "make") { win.mkSources = win.mkSources.concat((j.paths || []).filter(function (p) { return win.mkSources.indexOf(p) < 0; })); win.statSources(); }
        else if (why === "mkdest") win.mkDest = j.path;
        else if (why === "exdest") { win.exDest = j.path; }
    }

    // ── extract-to sheet ─────────────────────────────────────────────────────────────────────
    property string exDest: ""
    property string exMode: "smart"
    property string exPolicy: "ask"
    property bool exReveal: true
    property bool exChosenOnly: false
    property var exRecent: []
    function openExtract() {
        if (!win.hasArch) return;
        win.exDest = win.nested ? (win.exRecent[0] || (Quickshell.env("HOME") || "")) : String(win.arch.dir || "");
        win.exChosenOnly = win.chosen().length > 0;
        win.sheet = "extract";
        placesProc.running = false; placesProc.running = true;
    }
    function runExtractSheet() {
        if (!win.exDest.length) return;
        win.sheet = "";
        var m = win.exChosenOnly ? win.chosen() : [];
        if (win.exRecent.indexOf(win.exDest) < 0) win.exRecent = [win.exDest].concat(win.exRecent).slice(0, 3);
        win.runExtract({ mode: win.exMode, dest: win.exDest, policy: win.exPolicy, members: m,
                         base: m.length ? win.commonBase(m) : "", reveal: win.exReveal });
    }

    // ── menus ────────────────────────────────────────────────────────────────────────────────
    function rowMenu(i) {
        var out = [];
        if (i >= 0 && i < win.rows.length && !win.isPicked(win.rows[i].p)) win.pickRow(i, false);
        var ms = win.chosen(), n = ms.length;
        var ent = (i >= 0 && i < win.rows.length) ? win.rows[i] : null;
        if (!win.hasArch) return out;
        if (ent && n === 1) {
            if (ent.d) out.push({ label: qsTr("Open"), icon: "folder", hint: "Enter", action: function () { win.activate(ent); } });
            else {
                out.push({ label: qsTr("Open with app"), icon: "eye", hint: "Enter", action: function () { win.activate(ent, true); } });
                if (win.isArchiveName(ent.p))
                    out.push({ label: qsTr("Open inside Archive"), icon: "box", action: function () { win.openInner(ent); } });
                out.push({ label: win.previewOn ? qsTr("Hide preview") : qsTr("Preview"), icon: "eye", hint: "Space",
                           action: function () { win.previewOn = !win.previewOn; } });
            }
            out.push({ separator: true });
        }
        if (win.idle) {
            out.push({ label: n === 0 ? qsTr("Extract everything here") : n === 1 ? qsTr("Extract here") : qsTr("Extract %1 items here").arg(n),
                       icon: "dl", hint: "Ctrl+E", action: function () { win.extractQuick(); } });
            out.push({ label: qsTr("Extract to…"), icon: "folder", hint: "Ctrl+Shift+E", action: function () { win.openExtract(); } });
        }
        if (n > 0) {
            out.push({ separator: true });
            out.push({ label: n === 1 ? qsTr("Copy") : qsTr("Copy %1 items").arg(n), icon: "clip", hint: "Ctrl+C", action: function () { win.copyChosen(); } });
            out.push({ label: n === 1 ? qsTr("Copy name") : qsTr("Copy names"), icon: "type", hint: "Ctrl+Shift+C", action: function () { win.copyNames(); } });
        }
        if (win.canEdit && win.idle) {
            out.push({ separator: true });
            if (n === 0) {
                out.push({ label: qsTr("Add files…"), icon: "plus", action: function () { win.pickAndAdd(); } });
                out.push({ label: qsTr("Paste into archive"), icon: "clip", hint: "Ctrl+V", action: function () { win.pasteIn(); } });
                out.push({ label: qsTr("New folder…"), icon: "folder", hint: "Ctrl+Shift+N", action: function () { win.openMkdir(); } });
            }
            if (n === 1) out.push({ label: qsTr("Rename…"), icon: "pen", hint: "F2", action: function () { win.startRename(); } });
            if (n > 0) out.push({ label: n === 1 ? qsTr("Delete from archive") : qsTr("Delete %1 items from archive").arg(n), icon: "trash",
                                  danger: true, hint: "Del", action: function () { win.askDelete(); } });
        }
        out.push({ separator: true });
        if (n === 0 && win.rows.length) out.push({ label: qsTr("Select all"), icon: "check", hint: "Ctrl+A", action: function () { win.pickAll(); } });
        out.push({ label: win.flat ? qsTr("Show folders") : qsTr("Show all files"), icon: "list", action: function () { win.flat = !win.flat; win.picked = []; win.cur = -1; } });
        out.push({ label: qsTr("Properties"), icon: "info", hint: "Ctrl+I", action: function () { win.sheet = "props"; } });
        return out;
    }
    function openRowMenu(i) {
        var r = win.rowMenu(i);
        if (r.length) Menu.openAtPointer(r, null, i >= 0 && i < win.rows.length ? win.leaf(win.rows[i].p) : String(win.arch.name || qsTr("Archive")), 0, 0);
    }
    function moreMenu() {
        var out = [
            { label: qsTr("Open archive…"), icon: "folder", hint: "Ctrl+O", action: function () { win.pick(); } },
            { label: qsTr("New archive…"), icon: "plus", hint: "Ctrl+N", action: function () { win.openMake([], ""); } }
        ];
        if (win.hasArch) {
            out.push({ separator: true });
            out.push({ label: qsTr("Test archive"), icon: "shieldok", hint: "Ctrl+T", action: function () { win.runTest(); } });
            out.push({ label: qsTr("Convert to another format…"), icon: "refresh", action: function () { win.openMake([], win.arch.path); } });
            out.push({ label: qsTr("Properties"), icon: "info", hint: "Ctrl+I", action: function () { win.sheet = "props"; } });
            if (!win.nested) {
                out.push({ label: qsTr("Show in Files"), icon: "folder", action: function () { win.reveal(win.arch.dir); } });
                out.push({ label: qsTr("Copy the archive's path"), icon: "code", action: function () {
                    Run.cmd(["wl-copy", "--", win.arch.path], function () { win.say(qsTr("Copied the path"), false, ""); },
                            function (why) { win.say(qsTr("Couldn't copy the path — %1").arg(why), true, ""); }); } });
            }
            out.push({ label: qsTr("Reload"), icon: "refresh", hint: "F5", action: function () { win.reload(); } });
            out.push({ separator: true });
            out.push({ label: qsTr("Close archive"), icon: "x", action: function () { win.closeArchive(); } });
        }
        Menu.openAtPointer(out, null, qsTr("Archive"), 0, 0);
    }
    function openMkdir() { if (win.canEdit) { mkdirName.text = qsTr("New folder"); win.sheet = "mkdir"; Qt.callLater(function () { mkdirName.focusField(); mkdirName.inputItem.selectAll(); }); } }

    // ── keys ─────────────────────────────────────────────────────────────────────────────────
    function onKey(key, mods, text) {
        var ctrl = (mods & Qt.ControlModifier) !== 0, shift = (mods & Qt.ShiftModifier) !== 0, alt = (mods & Qt.AltModifier) !== 0;
        if (!win.idle && key === Qt.Key_Escape) { win.cancelOp(); return true; }
        // a key a text box did not use must not move the list (Backspace at the start of the search, …)
        if (filt.editing || win.renaming.length) return false;
        if (alt) {
            if (key === Qt.Key_Up) { win.goUp(); return true; }
            if (key === Qt.Key_Left) { win.goBack(); return true; }
            if (key === Qt.Key_Right) { win.goFwd(); return true; }
            if (key === Qt.Key_Return || key === Qt.Key_Enter) { win.sheet = "props"; return true; }
            return false;
        }
        if (ctrl) {
            switch (key) {
            case Qt.Key_O: win.pick(); return true;
            case Qt.Key_N: if (shift) win.openMkdir(); else win.openMake([], ""); return true;
            case Qt.Key_W: if (win.hasArch) { win.closeArchive(); return true; } return false;
            }
            if (!win.hasArch) return false;
            switch (key) {
            case Qt.Key_A: win.pickAll(); return true;
            case Qt.Key_C: if (shift) win.copyNames(); else win.copyChosen(); return true;
            case Qt.Key_V: win.pasteIn(); return true;
            case Qt.Key_F: filt.focusField(); return true;
            case Qt.Key_E: if (shift) win.openExtract(); else win.extractQuick(); return true;
            case Qt.Key_T: win.runTest(); return true;
            case Qt.Key_I: win.sheet = "props"; return true;
            case Qt.Key_R: win.reload(); return true;
            case Qt.Key_L: win.flat = !win.flat; win.picked = []; win.cur = -1; return true;
            }
            return false;
        }
        if (!win.hasArch) {
            if (key === Qt.Key_Return || key === Qt.Key_Enter) { win.pick(); return true; }
            return false;
        }
        switch (key) {
        case Qt.Key_Down: win.moveRow(1, shift); return true;
        case Qt.Key_Up: win.moveRow(-1, shift); return true;
        case Qt.Key_PageDown: win.moveRow(Math.max(1, Math.floor(fl.height / win.rowH) - 1), shift); return true;
        case Qt.Key_PageUp: win.moveRow(-Math.max(1, Math.floor(fl.height / win.rowH) - 1), shift); return true;
        case Qt.Key_Home: if (shift) win.pickRange(0); else win.pickRow(0, false); return true;
        case Qt.Key_End: if (shift) win.pickRange(win.rows.length - 1); else win.pickRow(win.rows.length - 1, false); return true;
        case Qt.Key_Right: if (win.curEntry && win.curEntry.d) { win.activate(win.curEntry); return true; } return false;
        case Qt.Key_Left: case Qt.Key_Backspace: win.goUp(); return true;
        case Qt.Key_Return: case Qt.Key_Enter:
            if (win.curEntry) { win.activate(win.curEntry); return true; }
            win.extractQuick(); return true;
        case Qt.Key_Space: win.previewOn = !win.previewOn; return true;
        case Qt.Key_Menu: win.openRowMenu(win.cur); return true;
        case Qt.Key_F10: if (shift) { win.openRowMenu(win.cur); return true; } return false;
        case Qt.Key_F2: win.startRename(); return true;
        case Qt.Key_F5: win.reload(); return true;
        case Qt.Key_Delete: win.askDelete(); return true;
        case Qt.Key_Escape:
            if (win.previewOn) { win.previewOn = false; return true; }
            if (win.filter.length) { win.filter = ""; filt.text = ""; return true; }
            if (win.picked.length) { win.picked = []; return true; }
            return false;
        }
        if (text && text.length === 1 && text >= " " && text !== "\u007f") { win.typeAhead(text); return true; }
        return false;
    }

    onOpenChanged: if (open) { Qt.callLater(win.takeKeys); recentProc.running = false; recentProc.running = true; }
    onVisibleChanged: if (visible) Qt.callLater(win.takeKeys)

    // ── doors: Files, the desktop, scripts ───────────────────────────────────────────────────
    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
        target: "archive"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.archiveOpen = true; return "archive"; }
        // open an archive in the window
        function at(path: string): string {
            Bus.archiveOpen = true;
            win.openPath(path);
            Qt.callLater(win.takeKeys);
            return path;
        }
        function dismiss(): string { Bus.archiveOpen = false; return "hidden"; }
        // Files "Compress…": the New-archive sheet with these items (one path per line)
        function compress(paths: string): string {
            Bus.archiveOpen = true;
            var ps = String(paths).split("\n").filter(function (x) { return x.length > 0; });
            win.openMake(ps, "");
            return "compress " + ps.length;
        }
        // Files "Extract here" (mode here) / "Extract to…" (mode to): opens the archive and does it
        // in the window, so the progress, the password and any clash question are seen
        function extract(path: string, mode: string): string {
            Bus.archiveOpen = true;
            win.openPath(path);
            win.afterLoad = function () { if (mode === "to") win.openExtract(); else win.extractQuick(); };
            return "extract " + (mode === "to" ? "to" : "here");
        }
        function state(): string {
            return JSON.stringify({ open: Bus.archiveOpen, archive: String(win.arch.path || ""), kind: String(win.arch.kind || ""),
                                    cwd: win.cwd, rows: win.rows.length, cur: win.cur, anchor: win.anchor, picked: win.picked,
                                    flat: win.flat, filter: win.filter, sort: win.sortKey + (win.sortDesc ? " desc" : ""),
                                    preview: win.previewOn, peek: String(win.peek.kind || ""), sheet: win.sheet, busy: win.busy,
                                    prog: win.prog, notice: win.notice, editable: win.canEdit, nested: win.stack.length,
                                    staged: win.stagedUris.length, tree: win.treeRows.length });
        }
        function click(i: int, mods: string): string {
            var m = 0;
            if (mods.indexOf("ctrl") >= 0) m |= Qt.ControlModifier;
            if (mods.indexOf("shift") >= 0) m |= Qt.ShiftModifier;
            win.clickRow(i, m); return "clicked";
        }
        function key(name: string, mods: string): string {
            var map = { "Down": Qt.Key_Down, "Up": Qt.Key_Up, "Home": Qt.Key_Home, "End": Qt.Key_End, "A": Qt.Key_A, "C": Qt.Key_C,
                        "Space": Qt.Key_Space, "Backspace": Qt.Key_Backspace, "Return": Qt.Key_Return, "Escape": Qt.Key_Escape,
                        "F2": Qt.Key_F2, "Delete": Qt.Key_Delete, "E": Qt.Key_E, "T": Qt.Key_T, "I": Qt.Key_I, "L": Qt.Key_L,
                        "Left": Qt.Key_Left, "Right": Qt.Key_Right, "N": Qt.Key_N };
            if (map[name] === undefined) return "unknown key";
            var m = 0;
            if (mods.indexOf("ctrl") >= 0) m |= Qt.ControlModifier;
            if (mods.indexOf("shift") >= 0) m |= Qt.ShiftModifier;
            if (mods.indexOf("alt") >= 0) m |= Qt.AltModifier;
            return win.onKey(map[name], m, "") ? "handled" : "not handled";
        }
        function type(text: string): string { for (var i = 0; i < text.length; i++) win.typeAhead(text[i]); return String(win.cur); }
        function menu(i: int): string {
            var r = win.rowMenu(i), out = [];
            for (var k = 0; k < r.length; k++) out.push(r[k].separator ? "|" : String(r[k].label));
            return out.join(" / ");
        }
        function band(y1: real, y2: real): string { win.bandSelect(y1, y2, []); return "banded"; }
        function open(i: int): string {
            if (i < 0 || i >= win.rows.length) return "no row";
            win.activate(win.rows[i]); return win.rows[i].d ? "opened" : "activated";
        }
        function go(dir: string): string { win.go(dir); return win.cwd; }
        function sort(key: string): string { if (win.sortKey === key) win.sortDesc = !win.sortDesc; else { win.sortKey = key; win.sortDesc = false; } return win.sortKey; }
        function sheetOpen(name: string): string {
            if (name === "make") win.openMake([], ""); else if (name === "extract") win.openExtract();
            else if (name === "mkdir") win.openMkdir(); else win.sheet = name;
            return win.sheet;
        }
        function cancel(): string { win.cancelOp(); return win.busy; }
    }

    // ── processes ────────────────────────────────────────────────────────────────────────────
    Process {
        id: listProc
        running: false
        stderr: StdioCollector { onStreamFinished: if (String(this.text).trim().length) console.warn("archive-io (listProc): " + String(this.text).trim().slice(-600)) }
        environment: ({ "NYXUS_ARCH_PW": win.pw })
        stdout: StdioCollector {
            onStreamFinished: {
                var j;
                try { j = win.lastJson(this.text); } catch (e) { win.say(qsTr("This archive could not be read."), true, ""); return; }
                if (!j.ok) {
                    if (j.password) { win.askPassword(!!j.wrong, null); return; }
                    if (!win.hasArch) win.notice = "";
                    win.say(j.error || qsTr("This file is damaged, or it is not an archive Archive can open."), true, "");
                    return;
                }
                win.took(j);
            }
        }
    }
    Process {
        id: opProc
        running: false
        environment: ({ "NYXUS_ARCH_PW": win.pw, "NYXUS_ARCH_NEWPW": mkEnv.pass })
        property bool settled: false
        stdout: SplitParser {
            onRead: function (line) {
                var j;
                try { j = JSON.parse(String(line)); } catch (e) { return; }
                if (j.done) { if (!opProc.settled) { opProc.settled = true; win.opFinished(j); } return; }
                if (j.p !== undefined) { win.prog = j.p; if (j.f) win.progFile = j.f; }
            }
        }
        stderr: StdioCollector { onStreamFinished: if (String(this.text).trim().length) console.warn("archive-io: " + String(this.text).trim().slice(-600)) }
        // the answer line normally settles the job; this is for a helper that died without one
        onExited: function (code) { if (!opProc.settled) exitT.restart(); }
    }
    Timer {
        id: exitT
        interval: 400
        onTriggered: {
            if (opProc.settled) return;
            opProc.settled = true;
            win.opFinished(win.cancelling ? { cancelled: true } : { ok: false, error: qsTr("That stopped unexpectedly.") });
        }
    }
    Process {
        id: peekProc
        running: false
        stderr: StdioCollector { onStreamFinished: if (String(this.text).trim().length) console.warn("archive-io (peekProc): " + String(this.text).trim().slice(-600)) }
        property string member: ""
        environment: ({ "NYXUS_ARCH_PW": win.pw })
        stdout: StdioCollector {
            onStreamFinished: {
                win.peeking = false;
                try { var j = win.lastJson(this.text); j.member = j.member || peekProc.member; win.peek = j; } catch (e) { win.peek = ({ member: peekProc.member, error: qsTr("This file could not be read.") }); }
            }
        }
    }
    Process {
        id: stageProc
        running: false
        stderr: StdioCollector { onStreamFinished: if (String(this.text).trim().length) console.warn("archive-io (stageProc): " + String(this.text).trim().slice(-600)) }
        property string key: ""
        environment: ({ "NYXUS_ARCH_PW": win.pw })
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = win.lastJson(this.text);
                    if (j.ok && stageProc.key === win.stageKeyNow()) { win.stagedUris = j.uris; win.stagedKey = stageProc.key; }
                } catch (e) { }
            }
        }
    }
    Process {
        id: useProc
        running: false
        stderr: StdioCollector { onStreamFinished: if (String(this.text).trim().length) console.warn("archive-io (useProc): " + String(this.text).trim().slice(-600)) }
        property string why: ""
        property var members: []
        property string base: ""
        environment: ({ "NYXUS_ARCH_PW": win.pw })
        stdout: StdioCollector {
            onStreamFinished: {
                try { win.usedMembers(win.lastJson(this.text)); } catch (e) { win.say(qsTr("That could not be unpacked."), true, ""); }
            }
        }
    }
    Process {
        id: pickProc
        running: false
        stderr: StdioCollector { onStreamFinished: if (String(this.text).trim().length) console.warn("archive-io (pickProc): " + String(this.text).trim().slice(-600)) }
        property string why: ""
        environment: ({ "NYXUS_ARCH_PW": "" })
        stdout: StdioCollector {
            onStreamFinished: { try { win.picked_(win.lastJson(this.text)); } catch (e) { } }
        }
    }
    Process {
        id: recentProc
        running: false
        command: ["python3", win.io(), "recent"]
        stdout: StdioCollector {
            onStreamFinished: { try { win.recent = win.lastJson(this.text).recent || []; } catch (e) { } }
        }
    }
    Process {
        id: placesProc
        running: false
        command: ["python3", win.io(), "places"]
        stdout: StdioCollector {
            onStreamFinished: { try { win.places = win.lastJson(this.text).places || []; } catch (e) { } }
        }
    }
    Process {
        id: statProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: { try { win.mkStat = win.lastJson(this.text); } catch (e) { win.mkStat = ({}); } }
        }
    }
    Process {
        id: pasteProc
        running: false
        command: ["sh", "-c", "exec wl-paste --no-newline --type text/uri-list"]
        stdout: StdioCollector {
            onStreamFinished: {
                var ps = String(this.text).split(/\r?\n/).filter(function (u) { return u.indexOf("file://") === 0; })
                    .map(function (u) { return decodeURIComponent(u.substring(7).replace(/^[^\/]*\//, "/")); });
                if (ps.length) win.addFiles(ps, "ask");
                else win.say(qsTr("There are no files on the clipboard to add."), false, "");
            }
        }
    }

    // ══ THE WINDOW ══════════════════════════════════════════════════════════════════════════
    RowLayout {
        id: keyHost
        anchors.fill: parent
        spacing: Theme.s5
        focus: true
        Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev.key, ev.modifiers, ev.text); }

        // ── rail: the folder tree + recent archives ──
        AppRail {
            id: rail
            visible: win.hasArch && win.wide
            narrow: true
            Layout.fillHeight: true

            AppNav { cap: win.nested ? qsTr("Inside") : qsTr("This archive") }
            AppNav {
                visible: win.nested
                icon: "up"; label: qsTr("Back to %1").arg(win.nested ? win.leaf(win.stack[win.stack.length - 1].path) : "")
                onTapped: win.leaveInner()
            }
            Repeater {
                model: win.treeRows
                delegate: Item {
                    id: node
                    required property var modelData
                    readonly property bool here: !win.flat && !win.filter.length && win.cwd === node.modelData.p
                    Layout.fillWidth: true
                    Layout.rightMargin: Theme.s4
                    implicitHeight: 28
                    RoseFace {
                        plain: true; asRow: true; on: node.here; pressed: rfTap1.pressed; hot: nodeHov.hovered
                        anchors.fill: parent
                        radius: Theme.r1
                        color: node.here ? FaceKit.instWashHot : nodeHov.hovered ? FaceKit.instWash : "transparent"
                    }
                    Rectangle {
                        visible: !Theme.rose && (node.here)
                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                        width: 2; height: parent.height - 10; radius: 1
                        color: Theme.swaAccInk
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s3 + node.modelData.depth * 12
                        anchors.rightMargin: Theme.s2
                        spacing: Theme.s2
                        Item {
                            Layout.preferredWidth: 14; Layout.preferredHeight: 14
                            NyxIcon {
                                anchors.centerIn: parent
                                visible: node.modelData.kids && node.modelData.depth > 0
                                name: node.modelData.open ? "chevd" : "chev"
                                size: 10
                                color: FaceKit.instMuted
                            }
                            TapHandler { enabled: node.modelData.kids && node.modelData.depth > 0; onTapped: win.toggleNode(node.modelData.p) }
                        }
                        NyxIcon {
                            name: node.modelData.depth === 0 ? "box" : "folder"
                            size: 14
                            color: node.here ? FaceKit.instLit : FaceKit.instMuted
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: node.modelData.name
                            color: node.here ? FaceKit.text : FaceKit.instDim
                            font.family: Theme.fUi; font.pixelSize: Theme.instTCap
                            font.weight: node.here ? Font.DemiBold : Font.Normal
                            elide: Text.ElideMiddle
                        }
                    }
                    HoverHandler { id: nodeHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: rfTap1; onTapped: { win.go(node.modelData.p); win.takeKeys(); } onDoubleTapped: win.toggleNode(node.modelData.p) }
                    // a file dragged onto a folder of the tree is added there
                    DropArea {
                        anchors.fill: parent
                        keys: ["text/uri-list"]
                        enabled: win.canEdit && !win.ownDrag
                        onEntered: function (d) { win.dropHint = qsTr("Add to “%1”").arg(node.modelData.name); win.dropOver = true; }
                        onExited: { win.dropOver = false; }
                        onDropped: function (drop) {
                            win.dropOver = false;
                            var ps = win.dropPaths(drop);
                            if (!ps.length) return;
                            win.go(node.modelData.p);
                            win.addFiles(ps, "ask");
                            drop.accept(Qt.CopyAction);
                        }
                    }
                }
            }
            AppNav { cap: qsTr("Recent"); visible: win.recent.length > 1 }
            Repeater {
                model: win.recent.filter(function (r) { return r.path !== win.arch.path; }).slice(0, 5)
                delegate: AppNav {
                    required property var modelData
                    icon: "box"
                    label: modelData.name
                    onTapped: win.openPath(modelData.path)
                }
            }
        }

        // ── the bench ──
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s4

            AppStats {
                Layout.fillWidth: true
                visible: win.hasArch
                model: win.stats
                minTileW: 92
            }

            AppBar {
                Layout.fillWidth: true
                visible: win.hasArch
                AppGhost { compact: true; icon: "up"; enabled: win.cwd.length > 0 || win.nested; onTapped: win.goUp() }
                // breadcrumbs: every part goes there; the last is where you are
                Flickable {
                    id: crumbFl
                    Layout.fillWidth: true
                    Layout.minimumWidth: 48
                    Layout.preferredHeight: 28
                    implicitWidth: crumbRow.implicitWidth
                    contentWidth: crumbRow.implicitWidth
                    contentHeight: height
                    clip: true
                    interactive: contentWidth > width
                    boundsBehavior: Flickable.StopAtBounds
                    onContentWidthChanged: contentX = Math.max(0, contentWidth - width)
                    onWidthChanged: contentX = Math.max(0, contentWidth - width)
                    Row {
                        id: crumbRow
                        height: parent.height
                        spacing: Theme.s1
                        Repeater {
                            model: win.flat ? [{ p: "", name: qsTr("All files") }] : win.filter.length ? [{ p: "", name: qsTr("Search: “%1”").arg(win.filter) }] : win.crumbs
                            delegate: Row {
                                id: crumb
                                required property var modelData
                                required property int index
                                height: parent.height
                                spacing: Theme.s1
                                NyxIcon { visible: crumb.index > 0; anchors.verticalCenter: parent.verticalCenter; name: "chev"; size: 10; color: FaceKit.instMuted }
                                RoseFace {
                                    plain: true; asRow: true; pressed: rfTap2.pressed; hot: crumbHov.hovered && !last
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: 24
                                    width: (crumbText.visible ? crumbText.implicitWidth : 14) + 2 * Theme.s3
                                    radius: Theme.r1
                                    readonly property bool last: crumb.index === (win.flat || win.filter.length ? 0 : win.crumbs.length - 1)
                                    color: crumbHov.hovered && !last ? FaceKit.instWash : "transparent"
                                    // the top of the archive is its box glyph (the title bar already names it)
                                    NyxIcon {
                                        anchors.centerIn: parent
                                        visible: crumb.index === 0 && !win.flat && !win.filter.length && win.crumbs.length > 1
                                        name: "box"; size: 14
                                        color: crumbHov.hovered ? FaceKit.instLit : FaceKit.instMuted
                                    }
                                    Text {
                                        id: crumbText
                                        renderType: Theme.textCrisp
                                        anchors.centerIn: parent
                                        visible: !(crumb.index === 0 && !win.flat && !win.filter.length && win.crumbs.length > 1)
                                        textFormat: Text.PlainText
                                        text: crumb.modelData.name
                                        color: parent.last ? FaceKit.text : FaceKit.instDim
                                        font.family: Theme.fUi; font.pixelSize: Theme.instTCap
                                        font.weight: parent.last ? Font.DemiBold : Font.Normal
                                    }
                                    HoverHandler { id: crumbHov; cursorShape: Qt.PointingHandCursor }
                                    TapHandler { id: rfTap2; onTapped: { win.go(crumb.modelData.p); win.takeKeys(); } }
                                }
                            }
                        }
                    }
                }
                trailing: [
                    SetField {
                        id: filt
                        Layout.preferredWidth: win.roomy ? 150 : 118
                        placeholder: qsTr("Search the archive")
                        onEdited: function (t) { win.filter = t; win.picked = []; win.cur = -1; fl.contentY = 0; }
                        onAccepted: { win.takeKeys(); if (win.rows.length) win.pickRow(0, false); }
                        inputItem.Keys.onDownPressed: function (e) { win.takeKeys(); win.moveRow(1, false); e.accepted = true; }
                        inputItem.Keys.onEscapePressed: function (e) { filt.text = ""; win.filter = ""; win.takeKeys(); e.accepted = true; }
                    },
                    AppGhost { compact: true; icon: "list"; on: win.flat; onTapped: { win.flat = !win.flat; win.picked = []; win.cur = -1; fl.contentY = 0; } },
                    AppDiv {},
                    AppGhost { compact: true; icon: "plus"; visible: win.canEdit; onTapped: win.pickAndAdd() },
                    AppGhost { compact: true; icon: "shieldok"; enabled: win.idle; onTapped: win.runTest() },
                    AppGhost { compact: true; icon: "eye"; on: win.previewOn; onTapped: win.previewOn = !win.previewOn },
                    AppGhost { compact: true; icon: "more"; onTapped: win.moreMenu() }
                ]
            }

            // ── list + preview ──
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.s4

                Item {
                    id: listBox
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    RoseFace {
                        asWell: true; roseRadius: Theme.rPlate
                        anchors.fill: parent
                        visible: win.hasArch
                        radius: Theme.r2
                        color: Theme.soften(Theme.swaVoid, 0.34)
                        border.width: Theme.hair
                        border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
                    }

                    // column heads: tap to sort, tap again to reverse
                    Item {
                        id: head
                        visible: win.hasArch
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        anchors.margins: Theme.hair
                        height: 30
                        Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; height: Theme.hair; color: FaceKit.instLineSoft }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.s4 + 22
                            anchors.rightMargin: Theme.s5 + Theme.s4
                            spacing: Theme.s4
                            HeadCell { Layout.fillWidth: true; key: "name"; label: qsTr("Name"); alignRight: false }
                            HeadCell { Layout.preferredWidth: win.colSize; key: "size"; label: qsTr("Size") }
                            HeadCell { Layout.preferredWidth: win.colPacked; visible: win.showPacked; key: "packed"; label: qsTr("Packed") }
                            HeadCell { Layout.preferredWidth: win.colWhen; visible: win.showWhen; key: "when"; label: qsTr("Modified") }
                        }
                    }

                    Flickable {
                        id: fl
                        visible: win.hasArch
                        anchors.fill: parent
                        anchors.topMargin: head.height + Theme.hair
                        anchors.leftMargin: Theme.hair
                        anchors.rightMargin: Theme.s4
                        anchors.bottomMargin: Theme.hair
                        clip: true
                        contentWidth: width
                        contentHeight: Math.max(height, win.rows.length * win.rowH + Theme.s6)
                        boundsBehavior: Flickable.StopAtBounds
                        interactive: false
                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: function (ev) {
                                var dy = ev.pixelDelta.y !== 0 ? ev.pixelDelta.y : ev.angleDelta.y / 120 * win.rowH * 3;
                                fl.contentY = Math.max(0, Math.min(Math.max(0, fl.contentHeight - fl.height), fl.contentY - dy));
                            }
                        }
                        // the empty part: a click clears, a drag draws a band, right-click is the menu
                        MouseArea {
                            id: listBg
                            width: fl.width
                            height: fl.contentHeight
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.BackButton | Qt.ForwardButton
                            property real ay: 0
                            property real by: 0
                            property real ax: 0
                            property real bx: 0
                            property bool banding: false
                            property var base: []
                            onPressed: function (mouse) {
                                win.takeKeys();
                                if (mouse.button === Qt.BackButton) { win.goBack(); return; }
                                if (mouse.button === Qt.ForwardButton) { win.goFwd(); return; }
                                if (mouse.button === Qt.RightButton) { win.picked = []; win.openRowMenu(-1); return; }
                                var held = (mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) !== 0;
                                if (!held) { win.picked = []; win.cur = -1; }
                                listBg.base = held ? win.picked.slice() : [];
                                listBg.ax = listBg.bx = mouse.x; listBg.ay = listBg.by = mouse.y;
                                listBg.banding = false;
                            }
                            onPositionChanged: function (mouse) {
                                if (!(mouse.buttons & Qt.LeftButton)) return;
                                listBg.bx = Math.max(0, Math.min(fl.width, mouse.x));
                                listBg.by = Math.max(0, Math.min(listBg.height, mouse.y));
                                if (!listBg.banding && (Math.abs(listBg.bx - listBg.ax) > 4 || Math.abs(listBg.by - listBg.ay) > 4)) listBg.banding = true;
                                if (listBg.banding) win.bandSelect(Math.min(listBg.ay, listBg.by), Math.max(listBg.ay, listBg.by), listBg.base);
                            }
                            onReleased: listBg.banding = false
                            onCanceled: listBg.banding = false
                        }
                        Rectangle { property color swaInk: Theme.swaFill(Theme.swaAccFill, 0.14); SwaPool {}
                            z: 20
                            visible: listBg.banding
                            x: Math.min(listBg.ax, listBg.bx); y: Math.min(listBg.ay, listBg.by)
                            width: Math.abs(listBg.bx - listBg.ax); height: Math.abs(listBg.by - listBg.ay)
                            radius: Theme.r1
                            color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.14)
                            border.width: 1; border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.7)
                        }
                        Column {
                            width: fl.width
                            Repeater {
                                id: rowsRep
                                model: win.rows
                                delegate: Item {
                                    id: row
                                    required property var modelData
                                    required property int index
                                    readonly property bool chosen: win.isPicked(row.modelData.p)
                                    readonly property bool isCur: win.cur === row.index
                                    width: fl.width
                                    height: win.rowH
                                    RoseFace {
                                        plain: true; asRow: true; on: row.chosen; pressed: rowMouse.pressed; hot: rowMouse.containsMouse
                                        anchors.fill: parent
                                        color: row.chosen ? FaceKit.instWashHot : rowMouse.containsMouse ? FaceKit.instWash : "transparent"
                                    }
                                    Rectangle {
                                        visible: !Theme.rose && (row.chosen || row.isCur)
                                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                        width: 2; height: parent.height - 8; radius: 1
                                        color: row.chosen ? Theme.swaAccInk : Theme.soften(Theme.swaAccFill, 0.45)
                                    }
                                    Rectangle {
                                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                        anchors.leftMargin: Theme.s4
                                        height: Theme.hair
                                        color: FaceKit.instLineSoft
                                        visible: row.index < win.rows.length - 1
                                    }
                                    // drag out: carries the chosen members (already unpacked to the cache)
                                    Item {
                                        id: dragProxy
                                        width: 1; height: 1
                                        Drag.dragType: Drag.Automatic
                                        Drag.supportedActions: Qt.CopyAction
                                        Drag.proposedAction: Qt.CopyAction
                                        // the drag starts once the chosen members are in the cache (a press
                                        // starts that; small files are there before the pointer moves)
                                        Drag.active: rowMouse.drag.active && win.stagedUris.length > 0 && win.stagedKey === win.stageKeyNow()
                                        Drag.imageSource: Quickshell.iconPath(row.modelData.d ? "folder" : "text-x-generic", true)
                                        Drag.mimeData: ({ "text/uri-list": win.stagedUris.join("\r\n") + "\r\n" })
                                        Drag.onDragStarted: win.ownDrag = true
                                        Drag.onDragFinished: function (act) {
                                            win.ownDrag = false; dragProxy.x = 0; dragProxy.y = 0;
                                            if (act !== Qt.IgnoreAction) win.say(qsTr("Copied out of the archive"), false, "");
                                        }
                                    }
                                    MouseArea {
                                        id: rowMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.BackButton | Qt.ForwardButton
                                        drag.target: win.renaming !== row.modelData.p ? dragProxy : null
                                        drag.threshold: 10
                                        cursorShape: Qt.PointingHandCursor
                                        onPressed: function (mouse) {
                                            win.takeKeys();
                                            if (mouse.button === Qt.BackButton) { win.goBack(); return; }
                                            if (mouse.button === Qt.ForwardButton) { win.goFwd(); return; }
                                            if (mouse.button === Qt.LeftButton && !row.chosen && !(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))
                                                win.pickRow(row.index, false);
                                            if (mouse.button === Qt.LeftButton) win.prestage();
                                        }
                                        onClicked: function (mouse) {
                                            if (mouse.button === Qt.RightButton) { win.openRowMenu(row.index); return; }
                                            if (mouse.button !== Qt.LeftButton) return;
                                            if (mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) win.clickRow(row.index, mouse.modifiers);
                                            else win.pickRow(row.index, false);
                                        }
                                        onDoubleClicked: function (mouse) { if (mouse.button === Qt.LeftButton) win.activate(row.modelData); }
                                    }
                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: Theme.s4
                                        anchors.rightMargin: Theme.s5
                                        spacing: Theme.s4
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: Theme.s3
                                            NyxIcon {
                                                name: win.iconFor(row.modelData)
                                                size: 16
                                                color: row.modelData.d ? (row.chosen ? FaceKit.instLit : Theme.soften(Theme.swaAccFill, 0.85)) : (row.chosen ? FaceKit.instLit : FaceKit.instMuted)
                                            }
                                            Text {
                                                id: nameText
                                                visible: win.renaming !== row.modelData.p
                                                renderType: Theme.textCrisp
                                                Layout.fillWidth: !pathText.visible
                                                Layout.preferredWidth: pathText.visible ? Math.min(implicitWidth + 2, row.width * 0.4) : -1
                                                text: win.leaf(row.modelData.p)
                                                color: FaceKit.text
                                                font.family: Theme.fUi; font.pixelSize: Theme.instTBody
                                                font.weight: row.modelData.d ? Font.Medium : Font.Normal
                                                elide: Text.ElideMiddle
                                            }
                                            Text {
                                                id: pathText
                                                visible: (win.flat || win.filter.length > 0) && win.parentOf(row.modelData.p).length > 0 && win.renaming !== row.modelData.p
                                                renderType: Theme.textCrisp
                                                Layout.fillWidth: true
                                                text: "/" + win.parentOf(row.modelData.p)
                                                color: FaceKit.instDim
                                                font.family: Theme.fUi; font.pixelSize: Theme.instTCap
                                                elide: Text.ElideLeft
                                            }
                                            SetField {
                                                id: renameBox
                                                visible: win.renaming === row.modelData.p
                                                Layout.fillWidth: true
                                                onVisibleChanged: if (visible) { text = win.leaf(row.modelData.p); Qt.callLater(function () {
                                                    renameBox.focusField();
                                                    var dot = renameBox.text.lastIndexOf(".");
                                                    renameBox.inputItem.select(0, row.modelData.d || dot <= 0 ? renameBox.text.length : dot); }); }
                                                onAccepted: win.commitRename(row.modelData.p, renameBox.text)
                                                inputItem.Keys.onEscapePressed: function (e) { win.renaming = ""; win.takeKeys(); e.accepted = true; }
                                            }
                                            // clicking away commits, like Files
                                            Connections {
                                                target: renameBox.inputItem
                                                function onActiveFocusChanged() {
                                                    if (!renameBox.inputItem.activeFocus && win.renaming === row.modelData.p) win.commitRename(row.modelData.p, renameBox.text);
                                                }
                                            }
                                            NyxIcon { visible: row.modelData.e === 1; name: "lock"; size: 12; color: win.warm }
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            Layout.preferredWidth: win.colSize
                                            horizontalAlignment: Text.AlignRight
                                            text: row.modelData.d ? ((win.byDir[row.modelData.p] || []).length === 1 ? qsTr("1 item") : qsTr("%1 items").arg((win.byDir[row.modelData.p] || []).length)) : win.sizeText(row.modelData.s)
                                            color: FaceKit.instDim
                                            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.instTCap
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            visible: win.showPacked
                                            Layout.preferredWidth: win.colPacked
                                            horizontalAlignment: Text.AlignRight
                                            text: win.packedOf(row.modelData) >= 0 ? win.sizeText(win.packedOf(row.modelData)) : "—"
                                            color: FaceKit.instDim
                                            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.instTCap
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            visible: win.showWhen
                                            Layout.preferredWidth: win.colWhen
                                            horizontalAlignment: Text.AlignRight
                                            text: row.modelData.t ? win.whenText(row.modelData.t) : ""
                                            color: FaceKit.instDim
                                            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.instTCap
                                            elide: Text.ElideRight
                                        }
                                    }
                                }
                            }
                        }
                        // nothing to show in this folder / for this search
                        Column {
                            visible: win.hasArch && win.rows.length === 0
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: Theme.s9
                            spacing: Theme.s3
                            NyxIcon { anchors.horizontalCenter: parent.horizontalCenter; name: win.filter.length ? "search" : "folder"; size: 22; color: FaceKit.instMuted }
                            Text {
                                renderType: Theme.textCrisp
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: win.filter.length ? qsTr("Nothing in this archive is called “%1”.").arg(win.filter)
                                                        : win.canEdit ? qsTr("This folder is empty. Drop files here to add them.") : qsTr("This folder is empty.")
                                color: FaceKit.instDim
                                font.family: Theme.fUi; font.pixelSize: Theme.instTCap
                            }
                        }
                    }
                    ScrollRail {
                        flick: fl
                        visible: win.hasArch
                        anchors.right: parent.right
                        anchors.top: fl.top; anchors.bottom: parent.bottom
                    }

                    // ── nothing open: the bench ──
                    RowLayout {
                        anchors.fill: parent
                        visible: !win.hasArch
                        spacing: Theme.s6
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.preferredWidth: 3
                            RoseFace {
                                asWell: true; roseRadius: Theme.rPlate; edgeInk: win.dropOver ? Theme.swaRingInk : "transparent"
                                anchors.fill: parent
                                radius: Theme.r3
                                color: Theme.soften(Theme.swaVoid, 0.30)
                                border.width: 1
                                border.color: win.dropOver ? Theme.swaAccInk : Theme.soften(Theme.swaAccFill, 0.28)
                            }
                            ColumnLayout {
                                anchors.centerIn: parent
                                width: Math.min(parent.width - 2 * Theme.s8, 420)
                                spacing: Theme.s5
                                EmptyArt { visible: Theme.mxBleed; Layout.alignment: Qt.AlignHCenter; name: "archive" }       // 12-12 the empty-state picture family
                                Item {
                                    visible: !Theme.mxBleed
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.preferredWidth: 64; Layout.preferredHeight: 64
                                    SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLine; fill: FaceKit.instWashHot }
                                    NyxIcon { anchors.centerIn: parent; name: "box"; size: 30; color: FaceKit.instLit }
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: qsTr("Drop an archive to open it")
                                    color: FaceKit.text
                                    font.family: Theme.fUi; font.pixelSize: Theme.tHead; font.weight: Font.DemiBold
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.Wrap
                                    text: qsTr("…or drop files and folders to pack them into a new one.")
                                    color: FaceKit.instDim
                                    font.family: Theme.fUi; font.pixelSize: Theme.instTBody
                                }
                                RowLayout {
                                    Layout.alignment: Qt.AlignHCenter
                                    spacing: Theme.s4
                                    SetButton { text: qsTr("Open archive…"); primary: true; icon: "folder"; onClicked: win.pick() }
                                    SetButton { text: qsTr("New archive…"); icon: "plus"; onClicked: win.openMake([], "") }
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    Layout.topMargin: Theme.s4
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.Wrap
                                    text: qsTr("Opens ZIP · 7z · RAR · TAR (.gz .bz2 .xz .zst) · ISO · split .001 sets\nMakes ZIP · 7z · TAR — with a password, hidden names and split volumes")
                                    color: FaceKit.instMuted
                                    font.family: Theme.fUi; font.pixelSize: Theme.instTCap
                                    lineHeight: 1.25
                                }
                            }
                        }
                        ColumnLayout {
                            Layout.fillHeight: true
                            Layout.fillWidth: true
                            Layout.preferredWidth: 2
                            spacing: Theme.s3
                            AppCap { label: qsTr("Recent archives") }
                            AppPlate {
                                Layout.fillWidth: true
                                visible: win.recent.length > 0
                                Repeater {
                                    model: win.recent.slice(0, 7)
                                    delegate: AppRow {
                                        required property var modelData
                                        required property int index
                                        icon: "box"
                                        title: modelData.name
                                        sub: modelData.dir.replace(Quickshell.env("HOME") || "\u0000", "~")
                                        value: win.sizeText(modelData.bytes)
                                        last: index === Math.min(7, win.recent.length) - 1
                                        elideMiddle: true
                                        onTapped: win.openPath(modelData.path)
                                    }
                                }
                            }
                            Text {
                                visible: win.recent.length === 0
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                text: qsTr("Archives you open show up here.")
                                color: FaceKit.instDim
                                font.family: Theme.fUi; font.pixelSize: Theme.instTCap
                            }
                            Item { Layout.fillHeight: true }
                            AppCap { label: qsTr("Keys") }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                text: qsTr("Ctrl+O  open    Ctrl+N  new archive\nCtrl+E  extract here    Ctrl+T  test\nSpace  preview    F2  rename    Del  remove")
                                color: FaceKit.instMuted
                                font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.instTCap
                                lineHeight: 1.3
                            }
                        }
                    }

                    // ── drops: open, pack, or add ──
                    DropArea {
                        anchors.fill: parent
                        keys: ["text/uri-list"]
                        onEntered: function (d) {
                            if (win.ownDrag) { d.accepted = false; return; }
                            var ps = win.dropPaths(d);
                            win.dropHint = !win.hasArch ? (ps.length === 1 && win.isArchiveName(ps[0]) ? qsTr("Open this archive") : qsTr("Pack into a new archive"))
                                         : win.canEdit ? qsTr("Add to “%1”").arg(win.cwd.length ? win.leaf(win.cwd) : win.arch.name)
                                         : (ps.length === 1 && win.isArchiveName(ps[0]) ? qsTr("Open this archive") : win.readOnlyWhy);
                            win.dropOver = true;
                        }
                        onExited: win.dropOver = false
                        onDropped: function (drop) {
                            win.dropOver = false;
                            if (win.ownDrag) return;
                            var ps = win.dropPaths(drop);
                            if (!ps.length) return;
                            if (win.hasArch && win.canEdit) win.addFiles(ps, "ask");
                            else if (ps.length === 1 && win.isArchiveName(ps[0])) win.openPath(ps[0]);
                            else if (!win.hasArch) win.openMake(ps, "");
                            else { win.say(win.readOnlyWhy, true, ""); return; }
                            drop.accept(Qt.CopyAction);
                            Qt.callLater(win.takeKeys);
                        }
                    }
                    Rectangle { property color swaInk: Theme.swaFill(Theme.swaAccFill, 0.08); SwaPool {}
                        anchors.fill: parent
                        visible: win.dropOver && win.hasArch
                        radius: Theme.r2
                        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.08)
                        border.width: 1
                        border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.8)
                        Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.92); SwaPool {}
                            anchors.centerIn: parent
                            width: dropRow.implicitWidth + 2 * Theme.s6
                            height: dropRow.implicitHeight + 2 * Theme.s4
                            radius: height / 2
                            color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.92)
                            border.width: 1
                            border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.8)
                        }
                        Row {
                            id: dropRow
                            anchors.centerIn: parent
                            spacing: Theme.s3
                            NyxIcon { anchors.verticalCenter: parent.verticalCenter; name: win.canEdit ? "plus" : "box"; size: 18; color: FaceKit.instLit }
                            Text {
                                renderType: Theme.textCrisp
                                anchors.verticalCenter: parent.verticalCenter
                                text: win.dropHint
                                color: FaceKit.text
                                font.family: Theme.fUi; font.pixelSize: Theme.instTBody; font.weight: Font.DemiBold
                            }
                        }
                    }
                }

                ArchivePreview {
                    visible: win.previewOn && win.hasArch
                    Layout.preferredWidth: win.width >= 860 ? 280 : 236
                    Layout.fillHeight: true
                    host: win
                    entry: win.curEntry
                    peek: win.peek
                    loading: win.peeking
                }
            }

            // ── foot: progress + status + the main actions ──
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4

                // working: what, how far, which file, Cancel
                ColumnLayout {
                    visible: !win.idle
                    Layout.fillWidth: true
                    spacing: Theme.s1
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s3
                        Text {
                            renderType: Theme.textCrisp
                            text: win.cancelling ? qsTr("Stopping…") : win.busy
                            color: FaceKit.text
                            font.family: Theme.fUi; font.pixelSize: Theme.instTCap; font.weight: Font.DemiBold
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: win.progFile
                            color: FaceKit.instDim
                            font.family: Theme.fUi; font.pixelSize: Theme.instTCap
                            elide: Text.ElideMiddle
                        }
                        Text {
                            renderType: Theme.textCrisp
                            text: win.prog >= 0 ? Math.round(win.prog * 100) + "%" : ""
                            color: win.warm
                            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.instTCap; font.weight: Font.DemiBold
                        }
                    }
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: 4
                        Rectangle { anchors.fill: parent; radius: 2; color: Theme.soften(Theme.swaWashInk, 0.08) }
                        Rectangle {
                            id: bar
                            height: parent.height; radius: 2
                            width: win.prog >= 0 ? parent.width * win.prog : parent.width * 0.28
                            x: win.prog >= 0 ? 0 : sweep.pos * (parent.width - width)
                            color: win.warm
                            Behavior on width { enabled: win.prog >= 0; NumberAnimation { duration: Theme.durHover } }
                        }
                        QtObject { id: sweep; property real pos: 0 }
                        SequentialAnimation {
                            running: !Prefs.reducedMotion && !win.idle && win.prog < 0
                            loops: Animation.Infinite
                            NumberAnimation { target: sweep; property: "pos"; from: 0; to: 1; duration: 900; easing.type: Easing.InOutQuad }
                            NumberAnimation { target: sweep; property: "pos"; from: 1; to: 0; duration: 900; easing.type: Easing.InOutQuad }
                        }
                    }
                }
                SetButton { visible: !win.idle; text: qsTr("Cancel"); small: true; ghost: true; icon: "x"; enabled: !win.cancelling; onClicked: win.cancelOp() }

                // idle: what happened last, or what is chosen
                RowLayout {
                    visible: win.idle
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    NyxIcon {
                        visible: win.notice.length > 0
                        name: win.noticeBad ? "warn" : "check"
                        size: 14
                        color: win.noticeBad ? Theme.swaDangerMi : FaceKit.instLit
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: win.notice.length ? win.notice
                              : !win.hasArch ? ""
                              : win.picked.length ? qsTr("%1 chosen · %2").arg(win.picked.length).arg(win.sizeText(win.chosenBytes()))
                              : !win.canEdit && win.readOnlyWhy.length ? win.readOnlyWhy
                              : win.rows.length === 1 ? qsTr("1 item here") : qsTr("%1 items here").arg(win.rows.length)
                        color: win.noticeBad ? Theme.swaDangerMi : FaceKit.instDim
                        font.family: Theme.fUi; font.pixelSize: Theme.instTCap
                        elide: Text.ElideMiddle
                    }
                    SetButton {
                        visible: win.noticeReveal.length > 0
                        text: qsTr("Show in Files"); small: true; ghost: true; icon: "folder"
                        onClicked: win.reveal(win.noticeReveal)
                    }
                }
                SetButton {
                    visible: win.idle && win.hasArch
                    text: qsTr("Extract to…"); small: true; ghost: true; icon: "folder"
                    onClicked: win.openExtract()
                }
                SetButton {
                    visible: win.idle && win.hasArch
                    text: win.picked.length ? qsTr("Extract %1").arg(win.picked.length) : qsTr("Extract all")
                    small: true; primary: true; icon: "dl"
                    onClicked: win.extractQuick()
                }
            }
        }
    }

    // column widths: they give way as the window narrows
    readonly property int colSize: 76
    readonly property int colPacked: 72
    readonly property int colWhen: 104
    readonly property bool showPacked: win.hasPacked && win.roomy
    readonly property bool showWhen: listBox.width >= 520

    function dropPaths(d) {
        var out = [], us = d.urls || [];
        for (var i = 0; i < us.length; i++) {
            var u = String(us[i]);
            if (u.indexOf("file://") === 0) out.push(decodeURIComponent(u.substring(7).replace(/^[^\/]*\//, "/")));
        }
        return out;
    }

    component HeadCell: Item {
        id: hc
        property string key: ""
        property string label: ""
        property bool alignRight: true
        readonly property bool on: win.sortKey === hc.key
        implicitHeight: 28
        Row {
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: hc.alignRight ? parent.right : undefined
            anchors.left: hc.alignRight ? undefined : parent.left
            spacing: Theme.s1
            Text {
                renderType: Theme.textCrisp
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: hc.label
                color: hc.on ? FaceKit.text : FaceKit.instDim
                font.family: Theme.fUi; font.pixelSize: Theme.instTCap
                font.weight: hc.on ? Font.DemiBold : Font.Medium
            }
            NyxIcon {
                anchors.verticalCenter: parent.verticalCenter
                visible: hc.on
                name: win.sortDesc ? "down" : "up"
                size: 10
                color: FaceKit.instLit
            }
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        TapHandler {
            onTapped: {
                if (win.sortKey === hc.key) win.sortDesc = !win.sortDesc;
                else { win.sortKey = hc.key; win.sortDesc = hc.key !== "name"; }
            }
        }
    }

    // opening a big compressed tar means reading all of it: say so while it happens
    Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, win.hasArch ? 0.55 : 0.2); SwaPool {}
        anchors.fill: parent
        z: 70
        visible: win.loading && win.sheet === ""
        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, win.hasArch ? 0.55 : 0.2)
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
        Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.92); SwaPool {}
            anchors.centerIn: parent
            width: loadRow.implicitWidth + 2 * Theme.s6
            height: loadRow.implicitHeight + 2 * Theme.s4
            radius: height / 2
            color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.92)
            border.width: 1
            border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.6)
            Row {
                id: loadRow
                anchors.centerIn: parent
                spacing: Theme.s3
                NyxIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "refresh"; size: 16; color: win.warm
                    RotationAnimator on rotation { running: win.loading; from: 0; to: 360; duration: 1100; loops: Animation.Infinite }
                }
                Text {
                    renderType: Theme.textCrisp
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Reading “%1”…").arg(win.leaf(win.pendingOpen))
                    color: FaceKit.text
                    font.family: Theme.fUi; font.pixelSize: Theme.instTBody; font.weight: Font.DemiBold
                }
            }
        }
    }

    // ══ SHEETS ══════════════════════════════════════════════════════════════════════════════
    AskSheet { id: ask; anchors.fill: parent; z: 90 }

    AppSheet {
        id: pwSheet
        property bool wrong: false
        shown: win.sheet === "pw"
        password: true
        title: qsTr("This archive needs a password")
        body: pwSheet.wrong ? qsTr("That password did not work. Try again.")
                            : qsTr("Type the password for “%1”. It is kept only while the archive is open.").arg(win.leaf(win.pendingOpen) || String(win.arch.name || ""))
        primaryText: qsTr("Unlock")
        onPrimary: win.answerPassword()
        onCancelled: { win.sheet = ""; win.retry = null; win.say(qsTr("Left locked."), false, ""); }
        onClosed: win.takeKeys()
    }

    // New archive / Convert
    ArchiveCard {
        anchors.fill: parent
        cardW: 600
        shown: win.sheet === "make"
        title: win.mkFrom.length ? qsTr("Convert “%1”").arg(win.leaf(win.mkFrom)) : qsTr("New archive")
        subtitle: win.mkFrom.length ? qsTr("Unpacks it and packs everything again in the format you choose. The original is kept.")
                  : win.mkSources.length === 0 ? qsTr("Add the files and folders to pack.")
                  : qsTr("%1 items · %2 · %3 files").arg(win.mkSources.length).arg(win.sizeText(win.mkStat.bytes || 0)).arg(win.mkStat.files || 0)
        onCancelled: { win.sheet = ""; win.takeKeys(); }
        onAccepted: win.runMake()

        // what goes in
        ColumnLayout {
            Layout.fillWidth: true
            visible: !win.mkFrom.length
            spacing: Theme.s2
            Repeater {
                model: win.mkSources.slice(0, 4)
                delegate: RowLayout {
                    id: srcRow
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    NyxIcon { name: (win.mkStat.items && win.mkStat.items[srcRow.modelData] && win.mkStat.items[srcRow.modelData].dir) ? "folder" : "note"; size: 14; color: FaceKit.instMuted }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: win.leaf(srcRow.modelData)
                        color: FaceKit.text
                        font.family: Theme.fUi; font.pixelSize: Theme.instTCap
                        elide: Text.ElideMiddle
                    }
                    Text {
                        renderType: Theme.textCrisp
                        text: win.mkStat.items && win.mkStat.items[srcRow.modelData] ? win.sizeText(win.mkStat.items[srcRow.modelData].bytes) : ""
                        color: FaceKit.instDim
                        font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.instTCap
                    }
                    AppGhost { compact: true; icon: "x"; onTapped: win.removeSource(srcRow.modelData) }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: win.mkSources.length > 4
                    text: qsTr("and %1 more").arg(win.mkSources.length - 4)
                    color: FaceKit.instDim
                    font.family: Theme.fUi; font.pixelSize: Theme.instTCap
                }
                Item { Layout.fillWidth: true; visible: win.mkSources.length <= 4 }
                SetButton { text: qsTr("Add files…"); small: true; ghost: true; icon: "plus"
                    onClicked: win.runPick("make", ["pickfiles", win.mkDest]) }
            }
        }
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: Theme.s5
            rowSpacing: Theme.s4
            AppCap { label: qsTr("Name") }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                SetField { id: mkName; Layout.fillWidth: true; placeholder: qsTr("Archive name"); onAccepted: win.runMake() }
                Text { renderType: Theme.textCrisp; text: win.mkSuffix; color: FaceKit.instDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.instTCap }
            }
            AppCap { label: qsTr("Format") }
            AppSeg {
                small: true
                options: [{ value: "zip", label: "ZIP" }, { value: "7z", label: "7z" }, { value: "tar.gz", label: "TAR.GZ" },
                          { value: "tar.xz", label: "TAR.XZ" }, { value: "tar.zst", label: "TAR.ZST" }, { value: "tar.bz2", label: "BZ2" },
                          { value: "tar", label: "TAR" }]
                value: win.mkFormat
                onSelected: function (v) { win.mkFormat = v; }
            }
            AppCap { label: qsTr("Level") }
            AppSeg {
                small: true
                options: [{ value: 0, label: qsTr("Store") }, { value: 1, label: qsTr("Fastest") }, { value: 3, label: qsTr("Fast") },
                          { value: 5, label: qsTr("Normal") }, { value: 7, label: qsTr("Maximum") }, { value: 9, label: qsTr("Ultra") }]
                value: win.mkLevel
                onSelected: function (v) { win.mkLevel = v; }
            }
            AppCap { label: qsTr("Password") }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                SetField {
                    id: mkPw
                    Layout.fillWidth: true
                    enabled: win.mkCanLock
                    placeholder: win.mkCanLock ? qsTr("None (optional)") : qsTr("Only ZIP and 7z can be locked")
                    inputItem.echoMode: showPw.on ? TextInput.Normal : TextInput.Password
                    onAccepted: win.runMake()
                }
                AppGhost { id: showPw; compact: true; icon: "eye"; enabled: win.mkCanLock; onTapped: on = !on }
                RowLayout {
                    visible: win.mkFormat === "7z"
                    spacing: Theme.s2
                    SetSwitch { checked: win.mkNames; enabled: mkPw.text.length > 0; onToggled: function (v) { win.mkNames = v; } }
                    Text { renderType: Theme.textCrisp; text: qsTr("Hide names"); color: mkPw.text.length ? FaceKit.text : FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.instTCap }
                }
            }
            AppCap { label: qsTr("Split") }
            AppSeg {
                small: true
                options: [{ value: 0, label: qsTr("Off") }, { value: 100 * 1048576, label: "100 MB" }, { value: 700 * 1048576, label: "700 MB" },
                          { value: 2048 * 1048576, label: "2 GB" }, { value: 4095 * 1048576, label: "4 GB" }]
                value: win.mkSplit
                onSelected: function (v) { win.mkSplit = v; }
            }
            AppCap { label: qsTr("Save in") }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: win.mkDest.replace(Quickshell.env("HOME") || "\u0000", "~")
                    color: FaceKit.text
                    font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.instTCap
                    elide: Text.ElideLeft
                }
                SetButton { text: qsTr("Change…"); small: true; ghost: true; onClicked: win.runPick("mkdest", ["pickdir", win.mkDest]) }
            }
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            visible: mkPw.text.length > 0 && win.mkCanLock
            text: win.mkFormat === "zip" ? qsTr("Locked with AES-256. File names stay readable in ZIP; use 7z to hide them too.")
                  : win.mkNames ? qsTr("Locked with AES-256. Without the password no one can even see the file names.")
                  : qsTr("Locked with AES-256. File names stay readable.")
            color: win.warm
            font.family: Theme.fUi; font.pixelSize: Theme.instTCap
        }
        buttons: [
            SetButton { text: win.mkFrom.length ? qsTr("Convert") : qsTr("Create"); small: true; primary: true; icon: "box"
                enabled: (win.mkSources.length > 0 || win.mkFrom.length > 0) && mkName.text.trim().length > 0 && win.idle
                onClicked: win.runMake() }
        ]
    }

    // Extract to…
    ArchiveCard {
        anchors.fill: parent
        cardW: 600
        shown: win.sheet === "extract"
        title: qsTr("Extract “%1”").arg(String(win.arch.name || ""))
        subtitle: win.exChosenOnly ? qsTr("%1 chosen items · %2").arg(win.chosen().length).arg(win.sizeText(win.chosenBytes()))
                                   : qsTr("Everything · %1 files · %2").arg(win.arch.files || 0).arg(win.sizeText(win.arch.unpacked || 0))
        onCancelled: { win.sheet = ""; win.takeKeys(); }
        onAccepted: win.runExtractSheet()

        AppCap { label: qsTr("Where") }
        Flow {
            Layout.fillWidth: true
            spacing: Theme.s2
            Repeater {
                model: {
                    var out = [];
                    if (!win.nested && win.arch.dir) out.push({ label: qsTr("Next to the archive"), icon: "box", path: String(win.arch.dir) });
                    for (var i = 0; i < win.exRecent.length; i++) if (!out.some(function (o) { return o.path === win.exRecent[i]; }))
                        out.push({ label: win.leaf(win.exRecent[i]), icon: "clock", path: win.exRecent[i] });
                    for (var k = 0; k < win.places.length; k++) if (!out.some(function (o) { return o.path === win.places[k].path; }))
                        out.push(win.places[k]);
                    return out;
                }
                delegate: SetButton {
                    required property var modelData
                    small: true
                    ghost: win.exDest !== modelData.path
                    checked: win.exDest === modelData.path
                    icon: modelData.icon
                    text: modelData.label
                    onClicked: win.exDest = modelData.path
                }
            }
            SetButton { small: true; ghost: true; icon: "search"; text: qsTr("Browse…"); onClicked: win.runPick("exdest", ["pickdir", win.exDest]) }
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            text: win.exDest.replace(Quickshell.env("HOME") || "\u0000", "~")
            color: FaceKit.instDim
            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.instTCap
            elide: Text.ElideLeft
        }
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: Theme.s5
            rowSpacing: Theme.s4
            AppCap { label: qsTr("What") }
            AppSeg {
                small: true
                options: win.chosen().length ? [{ value: false, label: qsTr("Everything") }, { value: true, label: qsTr("Chosen (%1)").arg(win.chosen().length) }]
                                             : [{ value: false, label: qsTr("Everything") }]
                value: win.exChosenOnly
                onSelected: function (v) { win.exChosenOnly = v; }
            }
            AppCap { label: qsTr("Folder") }
            AppSeg {
                small: true
                options: [{ value: "smart", label: qsTr("Auto") }, { value: "folder", label: qsTr("New folder") }, { value: "into", label: qsTr("Straight in") }]
                value: win.exMode
                onSelected: function (v) { win.exMode = v; }
            }
            AppCap { label: qsTr("If a file is there") }
            AppSeg {
                small: true
                enabled: win.exMode === "into"
                opacity: enabled ? 1 : 0.5
                options: [{ value: "ask", label: qsTr("Ask") }, { value: "both", label: qsTr("Keep both") }, { value: "newer", label: qsTr("Replace older") },
                          { value: "replace", label: qsTr("Replace") }, { value: "skip", label: qsTr("Skip") }]
                value: win.exPolicy
                onSelected: function (v) { win.exPolicy = v; }
            }
            AppCap { label: qsTr("When done") }
            RowLayout {
                spacing: Theme.s3
                SetSwitch { checked: win.exReveal; onToggled: function (v) { win.exReveal = v; } }
                Text { renderType: Theme.textCrisp; text: qsTr("Show the files in Files"); color: FaceKit.text; font.family: Theme.fUi; font.pixelSize: Theme.instTCap }
            }
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: win.exMode === "smart" ? qsTr("One item lands as itself; several land in a new folder named “%1”. Nothing is ever overwritten.").arg(win.stemOf(String(win.arch.name || "")))
                  : win.exMode === "folder" ? qsTr("Everything lands in a new folder named “%1”. Nothing is ever overwritten.").arg(win.stemOf(String(win.arch.name || "")))
                  : win.exPolicy === "replace" ? qsTr("Files that are already there are replaced; the old ones go to the Trash.")
                  : qsTr("Merged into the folder. Files that are already there are never lost unless you choose Replace.")
            color: win.exMode === "into" && win.exPolicy === "replace" ? Theme.swaDangerMi : FaceKit.instDim
            font.family: Theme.fUi; font.pixelSize: Theme.instTCap
        }
        buttons: [
            SetButton { text: qsTr("Extract"); small: true; primary: true; icon: "dl"; enabled: win.exDest.length > 0 && win.idle; onClicked: win.runExtractSheet() }
        ]
    }

    // Properties
    ArchiveCard {
        anchors.fill: parent
        cardW: 520
        shown: win.sheet === "props"
        title: String(win.arch.name || "")
        subtitle: String(win.arch.dir || "").replace(Quickshell.env("HOME") || "\u0000", "~")
        cancelText: qsTr("Close")
        onCancelled: { win.sheet = ""; win.takeKeys(); }
        onAccepted: { win.sheet = ""; win.takeKeys(); }
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: Theme.s6
            rowSpacing: Theme.s2
            Repeater {
                model: {
                    if (!win.hasArch) return [];
                    var a = win.arch, out = [
                        [qsTr("Format"), a.label + (a.method ? "  ·  " + a.method : "")],
                        [qsTr("Size on drive"), win.sizeText(a.bytes) + (a.volumes > 1 ? "  ·  " + qsTr("%1 parts").arg(a.volumes) : "")],
                        [qsTr("Unpacked"), win.sizeText(a.unpacked)],
                        [qsTr("Saved"), a.unpacked > 0 ? Math.max(0, Math.round((1 - a.bytes / a.unpacked) * 100)) + "%" : "—"],
                        [qsTr("Contents"), qsTr("%1 files in %2 folders").arg(a.files).arg(a.folders)],
                        [qsTr("Locked"), a.locked ? (a.namesHidden ? qsTr("Yes, names hidden too") : qsTr("Yes")) : qsTr("No")],
                        [qsTr("Changeable"), win.canEdit ? qsTr("Yes") : win.readOnlyWhy],
                        [qsTr("Modified"), a.mtime ? Qt.formatDateTime(new Date(a.mtime * 1000), ("d MMM yyyy " + Prefs.timeFmt)) : "—"]
                    ];
                    if (a.kind === "7z") out.push([qsTr("Solid"), a.solid ? qsTr("Yes") : qsTr("No")]);
                    if (a.comment) out.push([qsTr("Comment"), a.comment]);
                    var ms = win.chosen();
                    if (ms.length === 1) {
                        for (var i = 0; i < win.all.length; i++) if (win.all[i].p === ms[0]) {
                            out.push(["", ""]);
                            var f = win.factsOf(win.all[i]);
                            for (var k = 0; k < f.length; k++) out.push([f[k].label, f[k].value]);
                            out.push([qsTr("Path"), "/" + ms[0]]);
                            break;
                        }
                    }
                    return out;
                }
                delegate: Item {
                    id: prow
                    required property var modelData
                    Layout.columnSpan: 2
                    Layout.fillWidth: true
                    implicitHeight: prow.modelData[0].length ? 22 : 10
                    Rectangle { visible: !prow.modelData[0].length; anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: Theme.hair; color: FaceKit.instLineSoft }
                    Text {
                        renderType: Theme.textCrisp
                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                        width: 140
                        text: prow.modelData[0]
                        color: FaceKit.instDim
                        font.family: Theme.fUi; font.pixelSize: Theme.instTCap
                    }
                    Text {
                        renderType: Theme.textCrisp
                        anchors.left: parent.left; anchors.leftMargin: 150; anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: prow.modelData[1]
                        color: FaceKit.text
                        font.family: Theme.fUi; font.pixelSize: Theme.instTCap
                        elide: Text.ElideMiddle
                    }
                }
            }
        }
        buttons: [
            SetButton { text: qsTr("Test"); small: true; icon: "shieldok"; visible: win.hasArch; onClicked: { win.sheet = ""; win.runTest(); } }
        ]
    }

    // New folder
    ArchiveCard {
        anchors.fill: parent
        cardW: 400
        shown: win.sheet === "mkdir"
        title: qsTr("New folder")
        subtitle: qsTr("Inside “%1”").arg(win.cwd.length ? win.leaf(win.cwd) : String(win.arch.name || ""))
        onCancelled: { win.sheet = ""; win.takeKeys(); }
        onAccepted: win.makeFolder(mkdirName.text)
        SetField { id: mkdirName; Layout.fillWidth: true; placeholder: qsTr("Folder name"); onAccepted: win.makeFolder(mkdirName.text) }
        buttons: [
            SetButton { text: qsTr("Create"); small: true; primary: true; enabled: mkdirName.text.trim().length > 0; onClicked: win.makeFolder(mkdirName.text) }
        ]
    }
}
