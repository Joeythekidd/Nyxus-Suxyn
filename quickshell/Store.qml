pragma ComponentBehavior: Bound
// Nyxus Suxyn — STORE (software centre). Rebuilt 2026-11-30 (lane app/store).
//
// What a real software centre has (GNOME Software, KDE Discover, Microsoft
// Store, Mac App Store), on Arch:
//   Home        featured carousel with real AppStream screenshots, this
//               computer at a glance (updates, last check, the daily
//               auto-update), collections, recommended picks, categories,
//               Arch news
//   Browse      categories / sources (repos, AUR, Flatpak) / collections,
//               filter + sort, grid with keyboard focus
//   Search      the catalog AND every package backend (pacman -Ss, the AUR
//               helper, flatpak search) with source / installed filters
//   Details     screenshots + lightbox, description, release notes
//               (AppStream + the package changelog + the [nyxus] channel),
//               the install plan BEFORE installing (extra packages, download,
//               disk), dependencies, optional extras, source picker
//   Installed   every app and package with size and date, filter, sort,
//               multi-select, Open, Uninstall
//   Updates     update all (through nyxus-update: snapshot + self-check),
//               per-package where Arch allows it (AUR / Flatpak), sizes,
//               restart-needed, release notes, last checked + Check now, the
//               nyxus-autoupdate.timer schedule and its last runs
//   History     everything installed / updated / uninstalled (pacman.log +
//               flatpak history), by day, filter, undo the last update
//   Sources     repositories, AUR helper, Flatpak remotes, preferences,
//               cache clean-up, orphans
// Transactions run one at a time from a queue, with the backend's own progress
// (never a made-up percentage), a live log, Cancel, and Open when done.
// APP-store finish (2026-12-05):
//   Trust       every details page says who made and signed it and how it is
//               checked; a Flatpak's sandbox rights one by one (outside the
//               sandbox first); an AUR recipe's review + local signing
//   Honest      a failure in plain words + the backend's own line + its ONE fix
//               (update first, clean up, review again, download again) AND
//               Try again; a Cancel stops the whole job and the result is
//               CHECKED afterwards (never "nothing changed" by assumption);
//               when the job already runs as root, Cancel says it cannot stop
//   Offline     read from the routing table (no socket), a banner with Try
//               again, and no "checked just now" while offline
//   Keys        the keyboard stays in the Store (Tab starts in the app);
//               Alt+←/→, Backspace and the mouse's Back/Forward buttons walk
//               the history (details pages included); arrows move between
//               Home cards; the details page scrolls with arrows / Page /
//               Home / End / Space; screenshots open with Enter
//
// TEST MODES (store-io.py): STORE_MODE=dry|mock or ~/.config/nyxus/store-mock.
// In either mode NOTHING is installed, updated or removed — the backend only
// simulates the transaction — and a banner says so across the top.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "./appkit"
import "./storekit"

AppWindow {
    id: win

    titleText: qsTr("Store")
    iconName: "nyxus-store"
    subtitleText: qsTr("Install apps")
    open: Bus.storeOpen
    onDismissed: Bus.storeOpen = false
    implicitWidth: 1180
    implicitHeight: 760
    minimumSize: Qt.size(940, 600)

    // ── navigation ────────────────────────────────────────────────────────
    property string page: "home"         // home browse search installed updates history sources
    property string browseKind: ""       // category | source | collection
    property string browseId: ""
    property string browseLabel: ""
    property var navStack: []
    property var fwdStack: []            // Alt+→ / Forward: where Back came from (cleared by any new step)
    property string query: ""
    property var detailApp: null         // the app whose details page is open
    property var pendingApp: null        // { id, fallback, hasFallback }: queued at("app:...") waiting for first catalog load
    property int lightboxAt: -1          // screenshot open full size, -1 = none

    // ── preferences (Settings ▸ Apps ▸ Store, and Sources here) ─────────
    readonly property bool includeAur: SettingsStore.boolValue("app_store_include_aur", false)
    // S-3 expert switch: build AUR packages without the review step, and include them in "Update all"
    readonly property bool aurUnattended: SettingsStore.boolValue("app_store_aur_unattended", false)
    readonly property bool includeFlatpak: SettingsStore.boolValue("app_store_include_flatpak", true)
    readonly property bool confirmInstall: SettingsStore.boolValue("app_store_confirm_install", true)
    readonly property string landingRaw: SettingsStore.stringValue("app_store_landing", "Featured")
    readonly property string landingId: {
        var s = String(win.landingRaw || "").trim().toLowerCase();
        if (s === "installed" || s === "updates" || s === "history") return s;
        return "home";
    }

    // ── catalog ───────────────────────────────────────────────────────────
    property var categories: []
    property var featured: []
    property var recommended: []
    property var collections: []
    property bool hasAurHelper: false
    property string aurHelperName: ""
    property bool hasFlatpak: false
    property string mode: ""             // "", "dry", "mock"
    property bool catalogLoaded: false
    property bool catalogLoading: false
    readonly property var appIndex: {
        var m = {};
        function put(a) { if (a && a.id && !m[a.id]) m[a.id] = a; }
        for (var c = 0; c < win.categories.length; c++)
            for (var i = 0; i < win.categories[c].apps.length; i++) put(win.categories[c].apps[i]);
        for (var f = 0; f < win.featured.length; f++) put(win.featured[f]);
        for (var r = 0; r < win.recommended.length; r++) put(win.recommended[r]);
        return m;
    }
    readonly property var catalogList: {
        var out = [], k = Object.keys(win.appIndex);
        for (var i = 0; i < k.length; i++) out.push(win.appIndex[k[i]]);
        out.sort(function (a, b) { return String(a.name).localeCompare(String(b.name)); });
        return out;
    }

    // ── updates ───────────────────────────────────────────────────────────
    property var updates: []
    property real updChecked: 0
    property bool updChecking: false
    property bool updLoaded: false
    property string updError: ""          // why the last update check failed ("" = it worked)
    property string instError: ""         // why the installed-apps list could not be read
    readonly property var shownUpdates: {
        var out = [];
        for (var i = 0; i < win.updates.length; i++)
            if (win.sourceOk(win.updates[i])) out.push(win.updates[i]);
        return out;
    }
    readonly property real updDownload: {
        var t = 0;
        for (var i = 0; i < win.shownUpdates.length; i++) t += Number(win.shownUpdates[i].dlSize || 0);
        return t;
    }
    readonly property int updRestart: {
        var n = 0;
        for (var i = 0; i < win.shownUpdates.length; i++) if (win.shownUpdates[i].restart) n++;
        return n;
    }
    readonly property var updateIndex: {
        var m = {};
        for (var i = 0; i < win.shownUpdates.length; i++) m[win.shownUpdates[i].id] = win.shownUpdates[i];
        return m;
    }

    // ── installed / history / sources / news (loaded when first needed) ──
    property var installed: []
    property var orphans: []
    property bool instLoaded: false
    property bool instLoading: false
    // why a page could not be read (the helper gave no answer, or said so): the page shows it with Try again, never an endless "Reading..."
    property string instLoadError: ""
    property string histLoadError: ""
    property string srcLoadError: ""
    property string instOrphError: ""         // why the unneeded-packages list could not be read ("" = it was)
    // the status line each failed load wrote: a later good load clears it only while it is still the one on show
    property var loadNotes: ({})
    function noteFail(key, msg) { var n = Object.assign({}, win.loadNotes); n[key] = msg; win.loadNotes = n; win.status = msg; }
    function noteClear(key) {
        var m = win.loadNotes[key];
        if (m && win.status === m) win.status = "";
        if (m !== undefined) { var n = Object.assign({}, win.loadNotes); delete n[key]; win.loadNotes = n; }
    }
    readonly property var installedIndex: {
        var m = {};
        for (var i = 0; i < win.installed.length; i++) m[win.installed[i].id] = win.installed[i];
        return m;
    }
    readonly property int installedApps: {
        var n = 0;
        for (var i = 0; i < win.installed.length; i++) if (win.installed[i].isApp) n++;
        return n;
    }
    property var history: []
    property real lastFullUpgrade: 0
    property bool histLoaded: false
    property bool histLoading: false
    property var sources: ({})
    property bool srcLoaded: false
    property bool srcLoading: false
    property var autoupdate: ({})
    property var news: []
    property bool newsStale: false
    property bool newsLoaded: false

    // ── search ────────────────────────────────────────────────────────────
    property var srch: ({})
    property bool searching: false
    property string srchFor: ""
    readonly property var catalogHits: {
        var q = win.query.trim().toLowerCase();
        if (!q.length) return [];
        var words = q.split(/\s+/), out = [];
        for (var i = 0; i < win.catalogList.length; i++) {
            var a = win.catalogList[i];
            if (!win.sourceOk(a)) continue;
            var hay = [a.name, a.summary, a.id, a.keywords || "", a.category || "", (a.pkgs || []).join(" ")].join(" ").toLowerCase();
            var ok = true;
            for (var w = 0; w < words.length; w++) if (hay.indexOf(words[w]) < 0) { ok = false; break; }
            if (ok) out.push(a);
        }
        return out;
    }

    // ── details ───────────────────────────────────────────────────────────
    property int detailToken: 0
    property var detailInfo: ({})
    property bool detailInfoLoading: false
    property var detailShots: []
    property bool detailShotsLoading: false
    property var detailPreview: ({})
    property bool detailPreviewLoading: false
    property var detailChangelog: ({})
    property bool detailChangelogLoading: false
    property string detailSource: ""     // which source the details page installs from
    property var detailPkgs: []

    // ── transactions: a queue, one at a time ─────────────────────────────
    property var txQueue: []
    property var txCur: null             // { id, name, action, source, pkgs, icon, verb }
    property string txState: ""          // "", running, done, failed, cancelled
    property string txMsg: ""
    // Q-021: a failure in plain words — the backend's own line under it, and
    // the ONE fix the window can offer ("upgrade", "retry", "cache" or "")
    property string txDetail: ""
    property string txFix: ""
    property var txFailedJob: null
    // the last system update (pacman.log): what "Undo last update" reverts
    property var lastUpdate: ({})
    // Q-021c D8: the snapshot pair the undo tool just refused (exit 23 "not
    // the last update"). When the history shows that same pair again, Undo is
    // not offered again (that would loop): it says plainly why, with Recovery.
    property string rollbackRefused: ""
    property int rollbackRefusedRc: 0       // 23 (a different update is last) or 14 (an unfinished update is in the way), D9
    property var txProgress: ({})
    property var txOpen: null            // { desktop, source, id, name } after a successful install
    property bool txCancelAsked: false
    property bool txCantStop: false      // the job already runs as root: Cancel was refused, honestly
    // online or not: read from the routing table (store-io net), on open, on Reload and after a failure;
    // never polled, so a closed Store costs nothing
    property bool online: true
    property string offlineWhy: ""
    function loadNet() { win.runJson(["net"], function (j) { if (j && j.ok) { win.online = j.online !== false; win.offlineWhy = String(j.why || ""); } }); }
    property bool txDockOpen: false
    property bool txExpanded: false
    property int txDone: 0
    ListModel { id: txLines }
    property alias txLog: txLines
    property bool previewBusy: false
    property string previewFor: ""
    property string status: ""

    readonly property bool testMode: win.mode === "dry" || win.mode === "mock" || win.mode === "stub"
    readonly property bool busy: win.txCur !== null

    // ══ helpers ═══════════════════════════════════════════════════════════
    function io() { return decodeURIComponent(String(Qt.resolvedUrl("store-io.py")).replace(/^file:\/\//, "")); }
    function flags() { var f = [win.includeAur ? "--aur" : "--no-aur", win.includeFlatpak ? "--flatpak" : "--no-flatpak"]; if (win.includeAur && win.aurUnattended) f.push("--aur-unattended"); return f; }
    // Helper jobs run through a small queue (2 at a time). Opening Store used to start a dozen python
    // helpers at once (catalog, updates, installed, news, autoupdate and one "shots" per featured app);
    // each pulls pacman/flatpak in, and together they pushed the shell past 2 GB. The first screen's
    // catalog goes to the front of the line; everything else follows in order.
    property var jobQueue: []
    property int jobsRunning: 0
    readonly property int jobsMax: 2
    function runJson(args, cb) {
        var j = { args: args, cb: cb };
        if (args[0] === "catalog" || args[0] === "search") win.jobQueue.unshift(j); else win.jobQueue.push(j);
        win.pumpJobs();
    }
    function pumpJobs() {
        while (win.jobsRunning < win.jobsMax && win.jobQueue.length) {
            var j = win.jobQueue.shift();
            win.jobsRunning++;
            var p = jobComp.createObject(win, { command: ["python3", win.io()].concat(j.args).concat(win.flags()), cb: j.cb });
            p.running = true;
        }
    }
    function sourceOk(a) {
        if (!a) return false;
        var s = String(a.source || "").toLowerCase();
        if (s === "aur" && (!win.includeAur || !win.hasAurHelper)) return false;
        if ((s === "flatpak" || s === "flathub") && (!win.includeFlatpak || !win.hasFlatpak)) return false;
        return true;
    }
    function srcKind(a) {
        var s = String((a && a.source) || "pacman").toLowerCase();
        if (s === "flathub") s = "flatpak";
        if (s === "pacman" && a && String(a.repo || "") === "nyxus") return "nyxus";
        return s;
    }
    function srcLabel(a) {
        var k = win.srcKind(a);
        if (k === "aur") return qsTr("AUR");
        if (k === "flatpak") return qsTr("Flathub");
        if (k === "nyxus") return qsTr("Nyxus");
        if (k === "local") return qsTr("Local file");
        var r = String((a && a.repo) || "");
        return (r.length && r !== "pacman" && r !== "local") ? qsTr("Arch · %1").arg(r) : qsTr("Arch");
    }
    function srcColor(a) {
        var k = win.srcKind(a);
        if (k === "aur") return Theme.swaWarnMi;
        if (k === "flatpak") return Qt.color(Theme.swaLitIce[5]);
        if (k === "nyxus") return Theme.swaPlumFill;
        return Theme.swaAccInk;
    }
    // who vouches for a package, for the badge beside its source: two words, and the sentence behind them. It never says more
    // than is really checked (the same facts the details page spells out):
    //   Official Repo  the Arch repositories: signed by its packager, and pacman checks that before anything is installed
    //   Verified       the Nyxus channel (signed with the Nyxus key), or an app whose developer Flathub has verified
    //   Sandboxed      any other Flathub app: a signed download in a sandbox, but nobody has vouched for who made it
    //   Local Signed   AUR: a community recipe, built here and signed with this computer's own key; Arch has not checked it
    // A package file from disk has nobody behind it: no badge.
    function trustOf(a) {
        var k = a ? win.srcKind(a) : "";
        if (k === "pacman") return { id: "official", label: qsTr("Official Repo"), icon: "shieldok", tone: Theme.swaOkMi, note: qsTr("Signed by its packager. pacman checks the signature before anything is installed.") };
        if (k === "nyxus") return { id: "verified", label: qsTr("Verified"), icon: "shieldok", tone: Theme.swaOkMi, note: qsTr("From the Nyxus channel, signed with the Nyxus key.") };
        if (k === "flatpak" && a.verified === true) return { id: "verified", label: qsTr("Verified"), icon: "shieldok", tone: Theme.swaOkMi, note: qsTr("Flathub has verified who makes this app.") };
        if (k === "flatpak") return { id: "sandboxed", label: qsTr("Sandboxed"), icon: "layers", tone: Theme.swaAccInk, note: qsTr("Flathub signs every download; flatpak checks it before installing.") };
        if (k === "aur") return { id: "local", label: qsTr("Local Signed"), icon: "key", tone: Theme.swaAccInk, note: qsTr("A community recipe: built here and signed with this computer's own key. Arch has not checked it.") };
        return { id: "", label: "", icon: "", tone: Theme.swaTextMuted, note: "" };
    }
    // every kind of trust in a list of packages, once each, in the order they come (a group's heading)
    function trustIn(rows) {
        var out = [], seen = {};
        for (var i = 0; i < (rows || []).length; i++) {
            var t = win.trustOf(rows[i]);
            if (t.id.length && !seen[t.id]) { seen[t.id] = true; out.push(t); }
        }
        return out;
    }
    function sizeOf(rows) {
        var t = 0;
        for (var i = 0; i < (rows || []).length; i++) t += Number(rows[i].dlSize || 0);
        return t;
    }
    function fmtBytes(n) {
        n = Number(n || 0);
        if (n <= 0) return "";
        var u = ["B", "KB", "MB", "GB", "TB"], i = 0;
        while (n >= 1024 && i < u.length - 1) { n /= 1024; i++; }
        return (i === 0 ? String(Math.round(n)) : (n < 10 ? n.toFixed(1) : String(Math.round(n)))) + " " + u[i];
    }
    function fmtAgo(ts) {
        ts = Number(ts || 0);
        if (ts <= 0) return qsTr("never");
        var d = Date.now() / 1000 - ts;
        if (d < 0) return win.fmtIn(ts);
        if (d < 60) return qsTr("just now");
        if (d < 3600) return qsTr("%1 min ago").arg(Math.floor(d / 60));
        if (d < 86400) return qsTr("%1 h ago").arg(Math.floor(d / 3600));
        if (d < 172800) return qsTr("yesterday");
        if (d < 86400 * 14) return qsTr("%1 days ago").arg(Math.floor(d / 86400));
        return win.fmtDate(ts);
    }
    function fmtIn(ts) {
        var d = Number(ts || 0) - Date.now() / 1000;
        if (d < -60) return qsTr("catching up (was due %1)").arg(win.fmtTime(ts));
        if (d <= 60) return qsTr("in a minute");
        if (d < 3600) return qsTr("in %1 min").arg(Math.round(d / 60));
        var h = Math.floor(d / 3600), m = Math.round((d - h * 3600) / 60);
        return m > 0 ? qsTr("in %1 h %2 min").arg(h).arg(m) : qsTr("in %1 h").arg(h);
    }
    // the timer's own time of day (OnCalendar), not the randomised next elapse
    function calTime(au) {
        var m = /(\d{1,2}):(\d{2})/.exec(String((au && au.calendar) || ""));
        if (m) return (m[1].length < 2 ? "0" : "") + m[1] + ":" + m[2];
        return au && au.next ? win.fmtTime(au.next) : "";
    }
    function fmtDate(ts) { return ts > 0 ? Qt.formatDate(new Date(ts * 1000), "d MMM yyyy") : ""; }
    function fmtTime(ts) { return ts > 0 ? Qt.formatTime(new Date(ts * 1000), Prefs.timeFmt) : ""; }
    function fmtWhen(ts) { return ts > 0 ? Qt.formatDateTime(new Date(ts * 1000), ("ddd d MMM, " + Prefs.timeFmt)) : ""; }
    function fmtCount(n, one, many) { return n === 1 ? one : many.arg(n); }
    function artUrl(p) {
        var s = String(p || "");
        if (!s.length) return "";
        if (s.indexOf("file:") === 0 || s.indexOf("http") === 0) return s;
        return "file://" + s;
    }
    function iconOf(a) {
        if (!a) return "";
        var i = String(a.icon || "");
        if (i.length) return i;
        var inst = win.installedIndex[a.id];
        if (inst && inst.icon) return inst.icon;
        var cat = win.appIndex[a.id];
        return cat ? String(cat.icon || "") : "";
    }
    function glyphFor(a) {
        var c = a ? String(a.categoryId || "") : "";
        for (var i = 0; i < win.categories.length; i++)
            if (win.categories[i].id === c && win.categories[i].icon) return win.categories[i].icon;
        var k = win.srcKind(a);
        return k === "flatpak" ? "layers" : (k === "aur" ? "heart" : "box");
    }
    // is this catalog app / package installed (from any of its sources)?
    function isInstalled(a) {
        if (!a) return false;
        if (a.installed || a.installedVia) return true;
        var p = (a.pkgs && a.pkgs.length) ? a.pkgs[0] : a.id;
        return !!win.installedIndex[p];
    }
    function updateFor(a) {
        if (!a) return null;
        var p = (a.pkgs && a.pkgs.length) ? a.pkgs[0] : a.id;
        return win.updateIndex[p] || null;
    }
    // queued / working / "" for a card or row
    function jobState(a) {
        if (!a) return "";
        var id = a.id;
        if (win.txCur && (win.txCur.id === id || (win.txCur.pkgs || []).indexOf(id) >= 0)) return "working";
        for (var i = 0; i < win.txQueue.length; i++)
            if (win.txQueue[i].id === id) return "queued";
        if (win.previewBusy && win.previewFor === id) return "checking";
        return "";
    }
    function desktopOf(a) {
        if (!a) return "";
        var p = (a.pkgs && a.pkgs.length) ? a.pkgs[0] : a.id;
        var r = win.installedIndex[p] || win.installedIndex[a.id];
        if (r && r.desktop) return r.desktop;
        if (win.txOpen && (win.txOpen.id === a.id)) return win.txOpen.desktop;
        if (win.srcKind(a) === "flatpak" && win.isInstalled(a)) return p + ".desktop";
        return "";
    }

    // ══ navigation ════════════════════════════════════════════════════════
    function snapshot() {
        return { page: win.page, kind: win.browseKind, id: win.browseId, label: win.browseLabel, query: win.query,
                 detail: win.detailApp, dsrc: win.detailSource, dpkgs: win.detailPkgs };
    }
    // put a remembered place back on screen (Back / Forward), the details page included
    function restoreNav(t) {
        win.pendingApp = null;
        win.lightboxAt = -1;
        win.browseKind = t.kind; win.browseId = t.id; win.browseLabel = t.label;
        win.setQuery(t.query || "", true);
        win.page = t.page;
        if (t.detail) {
            win.detailApp = t.detail;
            win.detailSource = t.dsrc || win.srcKind(t.detail);
            win.detailPkgs = t.dpkgs || t.detail.pkgs || [t.detail.id];
            win.loadDetail();
        } else if (win.detailApp) {
            win.detailToken++;
            win.detailApp = null;
        }
        win.ensure(win.page);
    }
    function go(p) {
        win.pendingApp = null;
        if (win.page === p && !win.detailApp && p !== "browse") return;
        win.pushNav();
        win.detailApp = null;
        win.lightboxAt = -1;
        if (p !== "search") win.setQuery("", true);
        win.page = p;
        win.ensure(p);
    }
    function browse(kind, id, label) {
        win.pendingApp = null;
        win.pushNav();
        win.detailApp = null;
        win.setQuery("", true);
        win.browseKind = kind;
        win.browseId = id;
        win.browseLabel = label || id;
        win.page = "browse";
    }
    function pushNav(keepForward) {
        var s = win.navStack.slice();
        s.push(win.snapshot());
        if (s.length > 30) s.shift();
        win.navStack = s;
        if (!keepForward && win.fwdStack.length) win.fwdStack = [];     // a new step forgets the old "forward"
    }
    function back() {
        if (win.lightboxAt >= 0) { win.lightboxAt = -1; return true; }
        if (!win.navStack.length) {
            if (!win.detailApp) return false;
            var f0 = win.fwdStack.slice(); f0.push(win.snapshot()); win.fwdStack = f0;
            win.detailToken++; win.detailApp = null;
            return true;
        }
        var cur = win.snapshot();
        var s = win.navStack.slice(), t = s.pop();
        win.navStack = s;
        var f = win.fwdStack.slice(); f.push(cur); if (f.length > 30) f.shift(); win.fwdStack = f;
        win.restoreNav(t);
        return true;
    }
    function forward() {
        if (!win.fwdStack.length) return false;
        var f = win.fwdStack.slice(), t = f.pop();
        win.fwdStack = f;
        win.pushNav(true);
        win.restoreNav(t);
        return true;
    }
    function ensure(p) {
        if (p === "installed" && !win.instLoaded) win.loadInstalled();
        if (p === "history" && !win.histLoaded) win.loadHistory();
        if (p === "sources" && !win.srcLoaded) win.loadSources();
        if ((p === "updates" || p === "home" || p === "sources") && !win.srcLoaded) win.loadAutoupdate();
        if (p === "home" && !win.newsLoaded) win.loadNews();
        if (p === "updates" && !win.newsLoaded) win.loadNews();
        if (p === "updates" && !win.histLoaded) win.loadHistory();
    }
    function setQuery(q, quiet) {
        q = String(q || "");
        if (!quiet) win.pendingApp = null;
        if (win.query === q && (quiet || !q.trim().length || (win.page === "search" && !win.detailApp))) return;
        var wasSearch = win.page === "search";
        // the back stack remembers where you were BEFORE the search, so it is
        // saved before the query changes
        if (q.trim().length && !wasSearch && !quiet) win.pushNav();
        win.query = q;
        if (header.field && header.field.text !== q) header.field.text = q;
        if (q.trim().length) {
            if (!wasSearch) win.page = "search";
            win.detailApp = null;
            srchDebounce.restart();
        } else if (wasSearch && !quiet) {
            win.back();
        }
    }
    // Down from the search field: into the results (search page), else the next control
    signal resultsFocusRequested()
    function focusResults() { if (win.page === "search" && !win.detailApp) { win.resultsFocusRequested(); return true; } return false; }
    function searchHasFocus() { return !!(header.field && header.field.inputItem.activeFocus); }
    // ARROW KEYS ON A PAGE OF CARDS (Home): move to the nearest focusable card in that direction,
    // within `root` only, and scroll it into view. Returns false for any other key (so Enter etc. still work).
    function spatialMove(from, key, root, mods) {
        if ((mods || 0) & (Qt.AltModifier | Qt.ControlModifier)) return false;     // Alt+← is Back, not "left"
        var dir = key === Qt.Key_Left ? [-1, 0] : key === Qt.Key_Right ? [1, 0] : key === Qt.Key_Up ? [0, -1] : key === Qt.Key_Down ? [0, 1] : null;
        if (!dir || !from) return false;
        var c0 = from.mapToItem(null, from.width / 2, from.height / 2), best = null, bestScore = 1e9, n = from;
        for (var i = 0; i < 400; i++) {
            n = n.nextItemInFocusChain(true);
            if (!n || n === from) break;
            if (!n.visible || n.width <= 0 || !win.inside(n, root)) continue;
            var c = n.mapToItem(null, n.width / 2, n.height / 2);
            var dx = c.x - c0.x, dy = c.y - c0.y;
            var along = dx * dir[0] + dy * dir[1], across = Math.abs(dx * dir[1]) + Math.abs(dy * dir[0]);
            if (along <= 4) continue;
            var score = along + 2.2 * across;
            if (score < bestScore) { bestScore = score; best = n; }
        }
        if (!best) return true;          // at the edge: the key is still ours (nothing else should move)
        best.forceActiveFocus();
        win.ensureVisible(best);
        return true;
    }
    function inside(it, root) { for (var p = it; p; p = p.parent) if (p === root) return true; return false; }
    // scroll the nearest Flickable so `it` is on screen (Tab and arrows on long pages)
    function ensureVisible(it) {
        var f = it ? it.parent : null;
        while (f && !(f.contentItem !== undefined && f.contentY !== undefined && f.flicking !== undefined)) f = f.parent;
        if (!f) return;
        var p = it.mapToItem(f.contentItem, 0, 0), m = Theme.s5;
        if (p.y < f.contentY) f.contentY = Math.max(0, p.y - m);
        else if (p.y + it.height > f.contentY + f.height) f.contentY = Math.min(Math.max(0, f.contentHeight - f.height), p.y + it.height - f.height + m);
    }
    // right-click on a screenshot
    function shotMenu(i) {
        var it = win.detailShots[i];
        if (!it) return;
        var rows = [];
        if (it.path) rows.push({ label: qsTr("View full size"), icon: "zoom", hint: "Enter", action: function () { win.lightboxAt = i; } });
        if (it.url) rows.push({ label: qsTr("Copy picture address"), icon: "clip", action: function () { win.copyText(it.url); } });
        if (it.url) rows.push({ label: qsTr("Open in the browser"), icon: "globe", action: function () { win.openUrl(it.url); } });
        if (it.caption) rows.push({ label: qsTr("Copy caption"), icon: "clip", action: function () { win.copyText(it.caption); } });
        if (rows.length) Menu.openAtPointer(rows, null, qsTr("Screenshot %1").arg(i + 1), 0, 0);
    }
    function focusSearch() { if (header.field) { header.field.inputItem.forceActiveFocus(); header.field.inputItem.selectAll(); } }

    // ══ loading ═══════════════════════════════════════════════════════════
    function refresh() {
        win.loadNet();
        win.loadCatalog();
        win.loadUpdates(false);
        if (win.instLoaded) win.loadInstalled();
        if (win.histLoaded) win.loadHistory();
        if (win.srcLoaded) win.loadSources(); else win.loadAutoupdate();
    }
    // settings-freeze-1212: every open reads the catalog again; a list that came back the same is left alone, so its cards stay
    // instead of being thrown away and built again.
    function keep(name, v) { if (JSON.stringify(win[name]) !== JSON.stringify(v)) win[name] = v; }
    function loadCatalog() {
        win.catalogLoading = true;
        win.runJson(["catalog"], function (j) {
            win.catalogLoading = false;
            if (!j) {
                win.status = qsTr("The catalog could not be read.");
                win.finishPendingApp();
                return;
            }
            win.keep("categories", j.categories || []);
            win.keep("featured", j.featured || []);
            win.keep("recommended", j.recommended || []);
            win.keep("collections", j.collections || []);
            win.instError = j.installedError || "";
            if (win.instError) win.status = qsTr("Couldn't read which apps are installed — %1. Install buttons may be wrong until this works.").arg(win.instError);
            win.hasAurHelper = j.hasAurHelper === true;
            win.aurHelperName = j.aurHelperName || "";
            win.hasFlatpak = j.hasFlatpak === true;
            win.mode = j.mode || "";
            if (j.lastChecked && !win.updChecked) win.updChecked = j.lastChecked;
            win.catalogLoaded = true;
            win.finishPendingApp();
        });
    }
    function openAppTarget(spec) {
        var bar = spec.indexOf("|");
        var id = (bar >= 0 ? spec.substring(0, bar) : spec).trim();
        var hasFallback = bar >= 0;
        var fallback = hasFallback ? spec.substring(bar + 1).trim() : "";
        if (!id.length) {
            if (hasFallback && fallback.length) { win.setQuery(fallback); return "search"; }
            return "unknown app";
        }
        var a = win.appIndex[id];
        if (a) { win.openDetail(a); return "app"; }
        if (!win.catalogLoaded) {
            win.pendingApp = { id: id, fallback: fallback, hasFallback: hasFallback };
            if (!win.catalogLoading) win.loadCatalog();
            return "loading";
        }
        if (hasFallback && fallback.length) { win.setQuery(fallback); return "search"; }
        return "unknown app";
    }
    function finishPendingApp() {
        var p = win.pendingApp;
        if (!p) return;
        win.pendingApp = null;
        if (!win.open) return;
        var a = p.id.length ? win.appIndex[p.id] : null;
        if (a) win.openDetail(a);
        else if (p.hasFallback && p.fallback.length) win.setQuery(p.fallback);
    }
    function loadUpdates(manual) {
        if (win.updChecking) return;
        win.updChecking = true;
        if (manual) win.status = qsTr("Checking for updates…");
        win.runJson(["updates"], function (j) {
            win.updChecking = false;
            win.updLoaded = true;
            if (!j) { win.updError = qsTr("the update helper did not answer"); win.status = qsTr("Couldn't check for updates — %1.").arg(win.updError); return; }
            if (j.ok === false && (j.errors || []).length) {
                // a failed check is never shown as "up to date": the last good list stays, under the error
                win.updError = j.errors.join("; ");
                win.status = qsTr("Couldn't check for updates — %1.").arg(win.updError);
                return;
            }
            win.updates = j.updates || [];
            win.updError = "";
            if (win.status.indexOf(qsTr("Couldn't check for updates")) === 0) win.status = "";     // the old error is over
            win.updChecked = j.checked || Date.now() / 1000;
            win.publishUpdates();
            if (manual)
                win.status = win.shownUpdates.length ? win.fmtCount(win.shownUpdates.length, qsTr("1 update is ready."), qsTr("%1 updates are ready."))
                                                     : qsTr("Everything is up to date.");
        });
    }
    // hand the count to the shared reader (Settings, Start, the daily toast), but only once it is the
    // whole count: before the catalog says whether Flathub is on, a source-filtered figure is too low
    function publishUpdates() {
        if (win.updLoaded && win.catalogLoaded && win.updError === "") UpdateWatch.publish(win.shownUpdates.length);
    }
    onCatalogLoadedChanged: win.publishUpdates()
    onShownUpdatesChanged: win.publishUpdates()
    function loadFailure(j, fallback) {
        var why = j ? String(j.error || (j.errors || []).join("; ") || "") : "";
        return why.length ? why : fallback;
    }
    function loadInstalled() {
        win.instLoading = true;
        win.runJson(["installed"], function (j) {
            win.instLoading = false;
            if (!j || j.ok === false) {
                win.instLoadError = win.loadFailure(j, qsTr("the package helper did not answer"));
                if (win.instLoaded) win.noteFail("inst", qsTr("Couldn't refresh the installed list — %1. The list shown may be out of date.").arg(win.instLoadError));
                return;
            }
            win.instLoadError = "";
            win.noteClear("inst");
            win.instOrphError = j.orphansError || "";
            if (j.orphansError) win.noteFail("instOrph", qsTr("Couldn't read the unneeded packages — %1.").arg(j.orphansError)); else win.noteClear("instOrph");
            if (j.flatpakError) win.noteFail("instFp", qsTr("Couldn't read the Flathub apps — %1.").arg(j.flatpakError)); else win.noteClear("instFp");
            win.installed = j.installed || [];
            if (!j.orphansError) win.orphans = j.orphans || [];
            win.instLoaded = true;
        });
    }
    function loadHistory() {
        win.histLoading = true;
        win.runJson(["history", "600"], function (j) {
            win.histLoading = false;
            if (!j || j.ok === false) {
                win.histLoadError = win.loadFailure(j, qsTr("the package helper did not answer"));
                if (win.histLoaded) win.noteFail("hist", qsTr("Couldn't refresh the history — %1. The list shown may be out of date.").arg(win.histLoadError));
                return;
            }
            win.histLoadError = "";
            win.noteClear("hist");
            if (j.flatpakError) win.noteFail("histFp", qsTr("Couldn't read the Flathub history — %1.").arg(j.flatpakError)); else win.noteClear("histFp");
            win.history = j.events || [];
            win.lastFullUpgrade = j.lastFullUpgrade || 0;
            win.histLoaded = true;
        });
    }
    function loadSources() {
        win.srcLoading = true;
        win.runJson(["sources"], function (j) {
            win.srcLoading = false;
            if (!j || j.ok === false) {
                win.srcLoadError = win.loadFailure(j, qsTr("the package helper did not answer"));
                win.noteFail("src", win.srcLoaded ? qsTr("Couldn't refresh the sources — %1. The page shown may be out of date.").arg(win.srcLoadError)
                                                  : qsTr("Couldn't read the sources — %1.").arg(win.srcLoadError));
                return;
            }
            win.srcLoadError = "";
            win.noteClear("src");
            if (j.flatpakError) win.noteFail("srcFp", qsTr("Couldn't read the Flathub sources — %1.").arg(j.flatpakError)); else win.noteClear("srcFp");
            if (j.orphansError) win.noteFail("srcOrph", qsTr("Couldn't read the unneeded packages — %1.").arg(j.orphansError)); else win.noteClear("srcOrph");
            win.sources = j;
            win.autoupdate = j.autoupdate || {};
            if (j.orphans && !j.orphansError) win.orphans = j.orphans;
            win.srcLoaded = true;
        });
    }
    function loadAutoupdate() {
        win.runJson(["autoupdate"], function (j) { if (j) win.autoupdate = j; });
        win.loadLastUpdate();
    }
    function loadLastUpdate() {
        win.runJson(["lastupdate"], function (j) { if (j) win.lastUpdate = win.pinLastUpdate(j); });
    }
    // the history still shows the pair the undo tool refused: no Undo for it
    function pinLastUpdate(lu) {
        if (lu && lu.undo === "ok" && lu.pair && lu.pair === win.rollbackRefused)
            return Object.assign({}, lu, { undo: win.rollbackRefusedRc === 14 ? "stalled" : "refused" });
        return lu;
    }
    function loadNews() {
        win.runJson(["news"], function (j) {
            win.newsLoaded = true;
            if (!j) return;
            win.news = j.items || [];
            win.newsStale = j.stale === true;
        });
    }
    // how many rows per source a search brings back: 60, and "Show more" adds 240 at a time (5 000 at most)
    property int searchLimit: 60
    function showMoreResults() { win.searchLimit = Math.min(5000, win.searchLimit + 240); win.runSearch(true); }
    function runSearch(keepLimit) {
        var q = win.query.trim();
        if (!q.length) return;
        if (keepLimit !== true && q !== win.srchFor) win.searchLimit = 60;
        win.searching = true;
        win.srchFor = q;
        win.runJson(["search", q, "--limit=" + win.searchLimit], function (j) {
            if (q !== win.query.trim()) return;      // a newer query owns the page
            win.searching = false;
            win.srch = j || { ok: false, notes: [qsTr("The search could not run.")] };
        });
    }

    // ══ details ═══════════════════════════════════════════════════════════
    function openDetail(a, src) {
        if (!a) return;
        win.pendingApp = null;
        var cat = win.appIndex[a.id];
        var app = cat ? cat : a;
        win.pushNav();                       // detail -> detail (a dependency, a pick) is a step too
        win.detailApp = app;
        win.lightboxAt = -1;
        win.detailSource = src || win.srcKind(app);
        win.detailPkgs = app.pkgs || [app.id];
        win.loadDetail();
    }
    function pickSource(src) {
        var a = win.detailApp;
        if (!a) return;
        if (src === win.srcKind(a) || (src === "pacman" && win.srcKind(a) === "nyxus")) {
            win.detailSource = win.srcKind(a);
            win.detailPkgs = a.pkgs || [a.id];
        } else {
            for (var i = 0; i < (a.alt || []).length; i++)
                if (a.alt[i].source === src) { win.detailSource = src; win.detailPkgs = a.alt[i].pkgs; }
        }
        win.loadDetail();
    }
    function detailSrcForIo() { return win.detailSource === "nyxus" ? "pacman" : win.detailSource; }
    function loadDetail() {
        var t = ++win.detailToken;
        var src = win.detailSrcForIo(), pkg = win.detailPkgs[0];
        win.detailInfo = {}; win.detailShots = []; win.detailPreview = {}; win.detailChangelog = {};
        win.detailInfoLoading = true; win.detailShotsLoading = true; win.detailPreviewLoading = true; win.detailChangelogLoading = true;
        win.runJson(["info", src, pkg], function (j) {
            if (t !== win.detailToken) return;
            win.detailInfoLoading = false;
            win.detailInfo = j || {};
            var act = win.detailInfo.installed === true ? "remove" : "install";
            if (src === "aur" && act === "install") { win.detailPreviewLoading = false; return; }
            win.runJson(["preview", act, src].concat(win.detailPkgs), function (p) {
                if (t !== win.detailToken) return;
                win.detailPreviewLoading = false;
                win.detailPreview = p ? Object.assign({ action: act }, p) : {};
            });
        });
        win.runJson(["shots", src, pkg], function (j) {
            if (t !== win.detailToken) return;
            win.detailShotsLoading = false;
            win.detailShots = (j && j.shots) || [];
        });
        win.runJson(["changelog", src, pkg], function (j) {
            if (t !== win.detailToken) return;
            win.detailChangelogLoading = false;
            win.detailChangelog = j || {};
        });
    }
    // Screenshots arrive as {url, path, caption}: `path` is set once the picture is in the cache. The page asks for
    // each missing one only when its tile is built (the list is lazy), one helper job each.
    property var shotBusy: ({})
    function fetchShot(i) {
        var t = win.detailToken, it = win.detailShots[i];
        if (!it || it.path || !it.url || win.shotBusy[it.url]) return;
        var b = Object.assign({}, win.shotBusy); b[it.url] = 1; win.shotBusy = b;
        win.runJson(["shot", it.url], function (j) {
            var b2 = Object.assign({}, win.shotBusy); delete b2[it.url]; win.shotBusy = b2;
            if (t !== win.detailToken) return;
            var arr = win.detailShots.slice();
            for (var k = 0; k < arr.length; k++) if (arr[k].url === it.url) {
                arr[k] = Object.assign({}, arr[k], j && j.ok ? { path: j.path } : { failed: true });
            }
            win.detailShots = arr;
        });
    }
    function closeDetail() {
        win.lightboxAt = -1;
        win.back();
    }

    // ══ actions ═══════════════════════════════════════════════════════════
    // One entry point for install / remove / update of one app, from a card, a
    // row, the details page or a right-click. It works out what the change
    // means first (store-io preview: extra packages, download, disk), then asks.
    function request(a, action, srcOverride, pkgsOverride) {
        if (!a) return;
        var src = srcOverride || win.srcKind(a);
        if (src === "nyxus") src = "pacman";
        var pkgs = pkgsOverride || a.pkgs || [a.id];
        if (!pkgs.length) return;
        if (win.jobState(a) !== "" && win.jobState(a) !== "checking") { win.status = qsTr("%1 is already in the queue.").arg(a.name || a.id); return; }
        var job = { id: a.id, name: a.label || a.name || a.id, action: action, source: src, pkgs: pkgs, icon: win.iconOf(a), glyph: win.glyphFor(a) };
        if (action === "update") { win.askUpdateOne(job, a); return; }
        if (src === "aur" && action === "install") { win.reviewAur(job, a, function (j) { win.enqueue(j); }); return; }   // always reviewed (S-3)
        if (action !== "remove" && !win.confirmInstall) { win.enqueue(job); return; }
        win.previewBusy = true;
        win.previewFor = a.id;
        win.runJson(["preview", action, src].concat(pkgs), function (p) {
            win.previewBusy = false;
            win.previewFor = "";
            win.askPlan(job, a, p);
        });
    }
    function askInstall_(id, action) {
        var a = win.appIndex[id];
        if (!a) return "unknown app";
        win.request(a, action);
        return a.id;
    }
    function planLines(p, max) {
        var it = (p && p.items) || [], out = [];
        for (var i = 0; i < it.length && i < max; i++)
            out.push(it[i].name + (it[i].version ? "  " + it[i].version : "") + (it[i].installed ? "  ·  " + win.fmtBytes(it[i].installed) : "")
                     + (it[i].note ? "  (" + it[i].note + ")" : ""));
        if (it.length > max) out.push(qsTr("…and %1 more").arg(it.length - max));
        return out;
    }
    // S-3: an AUR build script is community code; show it and require a confirm that is tied to
    // its hash. store-io re-checks the hash right before the build and refuses if it changed.
    function reviewAur(job, a, next) {
        if (win.aurUnattended) { next(job, a, null); return; }
        win.previewBusy = true;
        win.previewFor = a ? a.id : job.id;
        win.runJson(["pkgbuild", (job.pkgs || [job.id])[0]], function (p) {
            win.previewBusy = false;
            win.previewFor = "";
            if (!p || p.ok !== true) {
                win.status = qsTr("Could not fetch the build script for %1, so nothing was installed. %2").arg(job.name).arg(p && p.error ? p.error : "");
                return;
            }
            // Q-032 D5: the WHOLE script in a scrolling well (nothing elided), build()/package() one click
            // away, line count + fingerprint pinned under it; Continue only once it was read to the end.
            var text = String(p.text || "");
            var all = text.split("\n"), marks = [];
            for (var li = 0; li < all.length; li++) {
                var fm = /^\s*(prepare|pkgver|build|check|package[A-Za-z0-9_-]*)\s*\(\s*\)/.exec(all[li]);
                if (fm) marks.push({ label: fm[1] + "()", line: li + 1 });
            }
            var deps = p.aurDeps || [];
            var whole = p.truncated !== true;
            ask.show({
                title: qsTr("Review the build script for %1").arg(job.name),
                body: qsTr("This is the recipe (PKGBUILD) that will be built on this computer and then installed with administrator rights. Read it before you continue: it can run any command.")
                      + (deps.length ? "  " + qsTr("It also needs other AUR packages (%1) that have their own scripts; install those first, one at a time.").arg(deps.join(", ")) : "")
                      + (whole ? "" : "  " + qsTr("It is too long to show here whole, so it cannot be installed from the Store; read it at aur.archlinux.org/packages/%1.").arg(job.pkgs[0])),
                code: text,
                codeMarks: marks,
                codeNote: qsTr("%1 lines in all  ·  fingerprint (SHA-256) %2").arg(p.lines).arg(String(p.sha256)),
                warn: qsTr("Only continue if you trust the people who wrote this and the places it downloads from."),
                choices: whole ? [{ id: "go", label: qsTr("I reviewed it – Continue"), needsRead: true }] : [],
                defaultId: "", cancelLabel: qsTr("Cancel")
            }, function (id) {

                if (id !== "go") return;
                job.reviewed = String(p.sha256);
                next(job, a, null);
            });
        });
    }
    // C3: what this computer needs to start and work is never uninstalled from here (store-io refuses it as well)
    function tellProtected(names, others) {
        var who = names.slice(0, 4).join(", ") + (names.length > 4 ? "…" : "");
        ask.show({
            title: others ? qsTr("Uninstalling %1 is not possible here").arg(others) : names.length === 1 ? qsTr("%1 stays").arg(who) : qsTr("These programs stay"),
            body: others ? qsTr("It would take %1 along, and this computer needs that to start and work. Nothing was changed.").arg(who)
                         : qsTr("This computer needs %1 to start and work, so the Store does not uninstall it. Nothing was changed.").arg(who),
            choices: [], defaultId: "", cancelLabel: qsTr("Close")
        }, function (id) { });
    }
    function askPlan(job, a, p) {
        var rm = job.action === "remove";
        if (rm && p && p.protected && p.protected.length) {
            win.tellProtected(p.protected, job.pkgs.some(function (n) { return p.protected.indexOf(n) >= 0; }) ? "" : job.name);
            return;
        }
        var src = job.source;
        var n = p && p.items ? p.items.length : 0;
        var facts = [];
        if (!rm && p && p.download) facts.push(qsTr("%1 to download").arg(win.fmtBytes(p.download)));
        if (p && p.installed) facts.push(rm ? qsTr("frees %1").arg(win.fmtBytes(p.installed)) : qsTr("%1 on disk").arg(win.fmtBytes(p.installed)));
        if (n > 1) facts.push(rm ? qsTr("%1 packages uninstalled").arg(n) : qsTr("%1 packages added").arg(n));
        var where = win.srcLabel({ source: src, repo: a.repo });
        var body = rm
            ? qsTr("%1 is taken off this computer, with the parts only it needed. Your own files stay where they are, and changed settings files are kept as .pacsave.").arg(job.name)
            : (src === "flatpak" ? qsTr("%1 is installed from Flathub. It runs in its own sandbox and updates with your other Flatpak apps.").arg(job.name)
               : src === "aur" ? qsTr("%1 is built from a recipe (PKGBUILD) in the AUR. AUR recipes are written by the community and are not checked by Arch.").arg(job.name)
               : qsTr("%1 is downloaded from the Arch repositories and installed for everyone on this computer.").arg(job.name));
        if (src !== "flatpak") body += " " + qsTr("You will be asked for the administrator password.");
        var detail = (facts.length ? facts.join("  ·  ") + "\n" : "") + win.planLines(p, 9).join("\n");
        if (p && p.ok === false && p.error) detail = String(p.error);
        ask.show({
            title: rm ? qsTr("Uninstall %1?").arg(job.name) : qsTr("Install %1?").arg(job.name),
            body: body + "  " + qsTr("Source: %1.").arg(where),
            detail: detail,
            warn: (src === "aur" && !rm) ? qsTr("Only install AUR packages you trust. You can read the recipe on its AUR page first.") : "",
            choices: rm ? (p && p.ok === false ? [] : [{ id: "go", label: qsTr("Uninstall"), danger: true }]) : [{ id: "go", label: qsTr("Install") }],
            defaultId: "go", cancelLabel: qsTr("Cancel")
        }, function (id) { if (id === "go") win.enqueue(job); });
    }
    function askUpdateOne(job, a) {
        var u = win.updateFor(a) || a;
        if (job.source === "pacman") {
            ask.show({
                title: qsTr("Update the system?"),
                body: qsTr("Packages from the Arch repositories update together: Arch does not support updating just one, because it would be built against libraries this computer does not have yet. Update system takes all %1 of them, with a snapshot first.").arg(win.countBySource("pacman")),
                detail: (u.from && u.to) ? (u.name + "  " + u.from + " → " + u.to) : "",
                choices: [{ id: "all", label: qsTr("Update system") }], defaultId: "all", cancelLabel: qsTr("Not now")
            }, function (id) { if (id === "all") win.askUpdateGroup("pacman"); });
            return;
        }
        job.name = u.label || u.name || job.name;
        ask.show({
            title: qsTr("Update %1?").arg(job.name),
            body: job.source === "flatpak" ? qsTr("The Flatpak app is updated in place. Close it first if it is running.")
                                           : qsTr("The AUR package is rebuilt from its new recipe. You will be asked for the administrator password."),
            detail: (u.from || u.to) ? ((u.from || "?") + " → " + (u.to || qsTr("newest"))) + (u.dlSize ? "  ·  " + win.fmtBytes(u.dlSize) : "") : "",
            choices: [{ id: "go", label: qsTr("Update") }], defaultId: "go", cancelLabel: qsTr("Cancel")
        }, function (id) {
            if (id !== "go") return;
            job.action = "update";
            if (job.source === "aur") { win.reviewAur(job, a, function (j) { win.enqueue(j); }); return; }
            win.enqueue(job);
        });
    }
    function countBySource(src) {
        var n = 0;
        for (var i = 0; i < win.shownUpdates.length; i++)
            if (String(win.shownUpdates[i].source) === src) n++;
        return n;
    }
    // Update all, or one source's group. The system part goes through
    // nyxus-update: the same guarded path as Settings ▸ Updates and the timer.
    function askUpdateGroup(src) {
        if (win.busy && win.txCur && win.txCur.action === "upgrade") return;
        var ups = [], lines = [], sys = false, dl = 0;
        for (var i = 0; i < win.shownUpdates.length; i++) {
            var u = win.shownUpdates[i];
            if (src !== "all" && String(u.source) !== src) continue;
            if (String(u.source) === "aur" && !win.aurUnattended) continue;   // S-3: AUR updates are reviewed one at a time
            ups.push(u);
            dl += Number(u.dlSize || 0);
            if (u.restart) sys = true;
        }
        if (!ups.length) { win.status = qsTr("Everything is already up to date."); return; }
        for (var k = 0; k < ups.length && k < 10; k++)
            lines.push((ups[k].label || ups[k].name) + (ups[k].from && ups[k].to ? "  " + ups[k].from + " → " + ups[k].to : ""));
        if (ups.length > 10) lines.push(qsTr("…and %1 more").arg(ups.length - 10));
        var what = src === "all" ? qsTr("everything") : src === "pacman" ? qsTr("the system") : src === "aur" ? qsTr("AUR packages") : qsTr("Flatpak apps");
        ask.show({
            title: ups.length === 1 ? qsTr("Install 1 update?") : qsTr("Install %1 updates?").arg(ups.length),
            body: qsTr("Updates %1%2. A snapshot is taken first, so the system part can be undone from History. You will be asked for the administrator password. Keep the computer on until it finishes.")
                  .arg(what).arg(dl > 0 ? " (" + qsTr("%1 to download").arg(win.fmtBytes(dl)) + ")" : ""),
            detail: lines.join("\n"),
            warn: sys ? qsTr("This includes the kernel, graphics driver or core system. Save your work, and restart when it is done.") : "",
            choices: [{ id: "go", label: src === "all" ? qsTr("Update all") : qsTr("Update") }], defaultId: "go", cancelLabel: qsTr("Not now")
        }, function (id) {
            if (id !== "go") return;
            win.enqueue({ id: "__upgrade_" + src, name: src === "all" ? qsTr("All updates") : what, action: "upgrade", source: src, pkgs: [],
                          icon: "", glyph: "refresh" });
        });
    }
    // several selected packages at once (Installed ▸ select ▸ Delete): pacman says first what really goes (-Rsp, as for a
    // single one), then one question listing all of it, then one job for pacman (the AUR's too: they are uninstalled in the
    // same transaction that was shown) and one for Flatpak
    function askRemoveMany(list) {
        if (win.previewBusy) return;
        var by = {}, stay = [], n = 0;
        for (var i = 0; i < list.length; i++) {
            if (list[i].protected === true) { stay.push(list[i].id); continue; }
            var k = win.srcKind(list[i]) === "flatpak" ? "flatpak" : "pacman";
            (by[k] = by[k] || []).push((list[i].pkgs || [list[i].id])[0]);
            n++;
        }
        if (!n) { win.tellProtected(stay, ""); return; }
        var ks = Object.keys(by), plans = [];
        win.previewBusy = true;
        win.status = qsTr("Checking what would be uninstalled…");
        ks.forEach(function (key) {
            win.runJson(["preview", "remove", key].concat(by[key]), function (p) {
                plans.push(p || { ok: false, error: qsTr("The package manager did not answer.") });
                if (plans.length < ks.length) return;
                win.previewBusy = false;
                win.status = "";
                win.askRemovePlans(by, plans, n, stay);
            });
        });
    }
    function askRemovePlans(by, plans, n, stay) {
        var items = [], bytes = 0;
        for (var i = 0; i < plans.length; i++) {
            if (plans[i].protected && plans[i].protected.length) { win.tellProtected(plans[i].protected, qsTr("these %1 programs").arg(n)); return; }
            if (plans[i].ok === false) {
                ask.show({ title: qsTr("They cannot be uninstalled together"), body: qsTr("Nothing was changed."), detail: String(plans[i].error || ""),
                           choices: [], defaultId: "", cancelLabel: qsTr("Close") }, function (id) { });
                return;
            }
            items = items.concat(plans[i].items || []);
            bytes += Number(plans[i].installed || 0);
        }
        var extra = items.length - n;
        ask.show({
            title: n === 1 ? qsTr("Uninstall 1 program?") : qsTr("Uninstall %1 programs?").arg(n),
            body: qsTr("They are taken off this computer, with the parts only they needed. Your own files stay where they are.")
                  + (by.pacman ? " " + qsTr("You will be asked for the administrator password.") : ""),
            detail: (extra > 0 ? qsTr("%1 packages uninstalled").arg(items.length) + "  ·  " : "") + qsTr("frees %1").arg(win.fmtBytes(bytes)) + "\n" + win.planLines({ items: items }, 12).join("\n"),
            warn: stay.length ? qsTr("Not included, because this computer needs it: %1").arg(stay.slice(0, 6).join(", ") + (stay.length > 6 ? "…" : "")) : "",
            choices: [{ id: "go", label: qsTr("Uninstall all"), danger: true }], defaultId: "go", cancelLabel: qsTr("Cancel")
        }, function (id) {
            if (id !== "go") return;
            var ks = Object.keys(by);
            for (var j = 0; j < ks.length; j++)
                win.enqueue({ id: "__rm_" + ks[j] + "_" + Date.now(), name: by[ks[j]].length === 1 ? by[ks[j]][0] : qsTr("%1 packages").arg(by[ks[j]].length),
                              action: "remove", source: ks[j], pkgs: by[ks[j]], glyph: "trash" });
        });
    }
    function askFlathubCatalog() {
        ask.show({
            title: qsTr("Download Flathub's app catalog?"),
            body: qsTr("Flatpak keeps Flathub's catalog of names, descriptions and screenshots only after it is downloaded once. Without it, Flathub search shows package names only. This downloads the catalog (about 10 MB); nothing is installed."),
            choices: [{ id: "go", label: qsTr("Download") }], defaultId: "go", cancelLabel: qsTr("Not now")
        }, function (id) { if (id === "go") win.enqueue({ id: "__appstream", name: qsTr("Flathub catalog"), action: "appstream", source: "flatpak", pkgs: [], glyph: "layers" }); });
    }
    function askCleanCache() {
        var b = win.sources.cacheBytes || 0;
        ask.show({
            title: qsTr("Clean up the package cache?"),
            body: qsTr("Downloaded package files are kept so a version can be reinstalled without the internet. Clean up keeps the two newest versions of each package and deletes the older files. You will be asked for the administrator password."),
            detail: b ? qsTr("The cache holds %1 now.").arg(win.fmtBytes(b)) : "",
            choices: [{ id: "go", label: qsTr("Clean up") }], defaultId: "go", cancelLabel: qsTr("Cancel")
        }, function (id) { if (id === "go") win.enqueue({ id: "__cache", name: qsTr("Package cache"), action: "cache", source: "pacman", pkgs: [], glyph: "disk" }); });
    }
    function askOrphans() {
        var o = win.orphans || [];
        if (!o.length) { win.status = qsTr("No unneeded packages."); return; }
        ask.show({
            title: o.length === 1 ? qsTr("Uninstall 1 unneeded package?") : qsTr("Uninstall %1 unneeded packages?").arg(o.length),
            body: qsTr("These were installed only because something else needed them, and nothing needs them any more. Changed settings files are kept as .pacsave. You will be asked for the administrator password."),
            detail: o.slice(0, 14).join("\n") + (o.length > 14 ? "\n" + qsTr("…and %1 more").arg(o.length - 14) : ""),
            choices: [{ id: "go", label: qsTr("Uninstall"), danger: true }], defaultId: "go", cancelLabel: qsTr("Keep them")
        }, function (id) { if (id === "go") win.enqueue({ id: "__orphans", name: qsTr("Unneeded packages"), action: "orphans", source: "pacman", pkgs: o.slice(), glyph: "trash" }); });
    }
    // Undo the last update (Q-021). Shown first, from pacman.log: when, which
    // packages (from → to), the snapshot pair snap-pac took around it. The
    // root helper finds the same pair from snapper and is handed it with
    // --expect, so what the person is shown is exactly what is undone (if a
    // newer update landed in between it refuses and changes nothing).
    function updateLines(lu, max) {
        var out = [], groups = [["upgraded", "→"], ["downgraded", "→"], ["installed", "+"], ["removed", "−"], ["reinstalled", "↻"]];
        for (var g = 0; g < groups.length; g++) {
            var l = lu[groups[g][0]] || [];
            for (var i = 0; i < l.length; i++)
                out.push(groups[g][1] === "→" ? l[i].name + "  " + l[i].from + " → " + l[i].to : groups[g][1] + " " + l[i].name + "  " + (l[i].to || l[i].from));
        }
        if (max && out.length > max) { var n = out.length - max; out = out.slice(0, max); out.push(qsTr("…and %1 more").arg(n)); }
        return out;
    }
    // Why an update cannot be undone from here (Q-021 D5): the Store only ever
    // offers Undo when what it shows is exactly what would be undone.
    function noUndoReason(lu) {
        var u = lu && lu.undo;
        return u === "unfinished" ? qsTr("That update did not finish (%1), so it cannot be undone as one change. The restore points in Settings ▸ System ▸ Recovery include the one taken just before it.").arg(lu.status ? lu.status : qsTr("it stopped partway"))
             : u === "nopair" ? qsTr("No snapshot pair was recorded around that update, so the Store cannot undo exactly that one, and it will not undo a different one instead. The restore points in Settings ▸ System ▸ Recovery are the way back.")
             : u === "notool" ? qsTr("The undo tool (nyxus-update) is not on this computer. The restore points in Settings ▸ System ▸ Recovery are the way back.")
             : u === "oldtool" ? qsTr("The installed undo tool is too old to be told which update to undo, so it could undo a different one. Update the system to get the newer tool, or use the restore points in Settings ▸ System ▸ Recovery.")
             : u === "refused" ? qsTr("The undo tool says a different update is the last one, but the update history still shows this one, so the Store cannot show you what would be undone. It will not undo an update it cannot show. The restore points in Settings ▸ System ▸ Recovery are the way back.")
             : u === "stalled" ? qsTr("The undo tool could not tell which update to undo, because an earlier update run stopped partway and left an unfinished snapshot. Nothing was changed. The Store will not offer Undo for this update again. The restore points in Settings ▸ System ▸ Recovery are the way back.")
             : "";
    }
    function openRecovery() { Bus.openSettings("recovery"); }
    function askRollback() {
        win.runJson(["lastupdate"], function (lu) {
            if (lu) lu = win.pinLastUpdate(lu);
            if (lu) win.lastUpdate = lu;
            lu = lu || {};
            if (lu.ok === false) { win.status = String(lu.error || qsTr("Could not read the update history.")); return; }
            if (!lu.found) {
                ask.show({ title: qsTr("No update to undo"),
                           body: qsTr("The update history (pacman.log) has no system update in it, so there is nothing to undo here. Settings ▸ System ▸ Recovery lists the restore points."),
                           choices: [{ id: "recovery", label: qsTr("Open Recovery") }], defaultId: "", cancelLabel: qsTr("Close") },
                         function (id) { if (id === "recovery") win.openRecovery(); });
                return;
            }
            // no exact pin = no Undo: never undo a different update than the one shown
            if (lu.undo !== "ok" || !lu.pair) {
                ask.show({ title: qsTr("The update of %1 cannot be undone here").arg(win.fmtWhen(lu.ts)),
                           body: win.noUndoReason(lu) || qsTr("The Store cannot pin the undo to that update, so it does not offer one. Settings ▸ System ▸ Recovery lists the restore points."),
                           detail: win.updateLines(lu, 12).join("\n"),
                           choices: [{ id: "recovery", label: qsTr("Open Recovery") }], defaultId: "", cancelLabel: qsTr("Close") },
                         function (id) { if (id === "recovery") win.openRecovery(); });
                return;
            }
            var pair = lu.pair;
            ask.show({
                title: qsTr("Undo the update of %1?").arg(win.fmtWhen(lu.ts)),
                body: qsTr("This puts back exactly what that update changed (%1 packages), using the snapshots taken just before and after it. Everything you did since is kept, and a safety snapshot is taken first so the undo itself can be undone. If another update landed in the meantime, nothing is changed and you are told. You will be asked for the administrator password.").arg(lu.count),
                detail: qsTr("Snapshots %1 → %2").arg(lu.pre).arg(lu.post) + "\n" + win.updateLines(lu, 12).join("\n"),
                warn: lu.kernel ? qsTr("It changed the kernel or the graphics driver: restart as soon as the undo is done, and do not switch off while it runs.")
                                : qsTr("Restart afterwards so the older versions are the ones running."),
                choices: [{ id: "go", label: qsTr("Undo update"), danger: true }], defaultId: "", cancelLabel: qsTr("Cancel")
            }, function (id) {
                if (id === "go") win.enqueue({ id: "__rollback", name: qsTr("Undo last update"), action: "rollback", source: "pacman", pkgs: [],
                                               glyph: "refresh", expect: pair });
            });
        });
    }
    function requestLocal(path) {
        path = String(path || "");
        var isRef = /\.flatpakref$/.test(path);
        if (!isRef && !/\.pkg\.tar(\.(zst|xz|gz|bz2))?$/.test(path)) { win.status = qsTr("That is not a package file (.pkg.tar.zst or .flatpakref)."); return; }
        win.previewBusy = true;
        win.previewFor = path;
        win.runJson(["preview", "local", isRef ? "flatpak" : "pacman", path], function (p) {
            win.previewBusy = false;
            win.previewFor = "";
            var it = (p && p.items && p.items[0]) || {};
            var name = it.name || path.split("/").pop();
            if (!p || p.ok === false) { win.status = (p && p.error) || qsTr("That file could not be read."); return; }
            ask.show({
                title: qsTr("Install %1 from a file?").arg(name),
                body: isRef ? qsTr("The .flatpakref points at an app in a Flatpak repository; it is downloaded from there and installed in its sandbox.")
                            : qsTr("This package comes from a file, not from a repository: Arch has not checked it, and it will not update by itself. Install files only from people you trust. You will be asked for the administrator password."),
                detail: [name + (it.version ? "  " + it.version : ""), it.desc || "", it.installed ? qsTr("%1 on disk").arg(win.fmtBytes(it.installed)) : "",
                         (it.depends && it.depends.length) ? qsTr("Needs: %1").arg(it.depends.slice(0, 8).join(", ")) : "", path].filter(function (x) { return x; }).join("\n"),
                choices: [{ id: "go", label: qsTr("Install") }], defaultId: "go", cancelLabel: qsTr("Cancel")
            }, function (id) { if (id === "go") win.enqueue({ id: name, name: name, action: "local", source: isRef ? "flatpak" : "pacman", pkgs: [path], glyph: "box" }); });
        });
    }

    // ── the queue ────────────────────────────────────────────────────────
    function enqueue(job) {
        if (win.txCur && win.txCur.id === job.id) return;
        for (var i = 0; i < win.txQueue.length; i++) if (win.txQueue[i].id === job.id) return;
        var q = win.txQueue.slice();
        q.push(job);
        win.txQueue = q;
        win.txDockOpen = true;
        if (!win.txCur) win.nextJob();
        else win.status = qsTr("%1 is queued.").arg(job.name);
    }
    function unqueue(id) {
        var q = [];
        for (var i = 0; i < win.txQueue.length; i++) if (win.txQueue[i].id !== id) q.push(win.txQueue[i]);
        win.txQueue = q;
    }
    function nextJob() {
        if (win.txCur || !win.txQueue.length) return;
        var q = win.txQueue.slice(), job = q.shift();
        win.txQueue = q;
        win.txCur = job;
        win.txState = "running";
        win.txProgress = {};
        win.txOpen = null;
        win.txDetail = "";
        win.txFix = "";
        win.txCancelAsked = false;
        win.txCantStop = false;
        win.txMsg = win.verbing(job);
        txLines.clear();
        var cmd = ["python3", win.io(), "transaction", job.action, job.source].concat(job.pkgs || []).concat(win.flags())
                      .concat(job.reviewed ? ["--reviewed=" + job.reviewed] : [])
                      .concat(job.expect ? ["--expect=" + job.expect] : []);
        txProc.command = cmd;
        txProc.running = true;
        win.txToast();
    }
    function verbing(job) {
        var a = job.action;
        return a === "install" || a === "local" ? qsTr("Installing %1").arg(job.name)
             : a === "remove" ? qsTr("Uninstalling %1").arg(job.name)
             : a === "update" ? qsTr("Updating %1").arg(job.name)
             : a === "upgrade" ? (job.source === "all" ? qsTr("Installing all updates") : qsTr("Updating %1").arg(job.name))
             : a === "cache" ? qsTr("Cleaning the package cache")
             : a === "orphans" ? qsTr("Uninstalling unneeded packages")
             : a === "rollback" ? qsTr("Undoing the last update")
             : a === "appstream" ? qsTr("Downloading Flathub's app catalog") : job.name;
    }
    // ── the task card: install / update progress as a toast with a bar and Cancel ───────────
    // The share is the backend's own (pacman "(3/12)" step counter or a flatpak percentage); with none
    // the bar is a sweeping stripe, never an invented percentage. Cancel is the same SIGTERM the dock uses.
    readonly property real txFrac: {
        var p = win.txProgress;
        if (!p) return -1;
        if (p.m > 0) {
            var f = p.n / p.m;
            if (p.steps > 1) f = ((p.step - 1) + f) / p.steps;
            return Math.max(0, Math.min(1, f));
        }
        if (p.pct !== undefined && p.pct !== null) return Math.max(0, Math.min(1, p.pct / 100));
        return -1;
    }
    function txToast() {
        var job = win.txCur;
        if (!job) return;
        var det = win.txProgress && win.txProgress.label ? String(win.txProgress.label) : "";
        if (win.txProgress && win.txProgress.m > 0) det = qsTr("Step %1 of %2").arg(win.txProgress.n).arg(win.txProgress.m) + (det.length ? " · " + det : "");
        if (win.txQueue.length) det += (det.length ? "  ·  " : "") + qsTr("%1 more waiting").arg(win.txQueue.length);
        Bus.toastProgress("store-tx", win.txCancelAsked ? qsTr("Stopping…") : win.verbing(job), det, win.txFrac, (win.txCancelAsked || win.txCantStop) ? null : win.cancelTx);
    }
    function cancelTx() {
        if (!win.txCur || win.txCantStop) return;
        win.txCancelAsked = true;
        win.txMsg = qsTr("Stopping…");
        txProc.signal(15);
        win.txToast();
    }
    function readTx(line) {
        var j = null;
        try { j = JSON.parse(String(line)); } catch (e) { win.logLine(line); return; }
        if (j.event === "start") {
            if (j.steps > 1) win.txProgress = { step: j.step, steps: j.steps };
            win.logLine((j.dry ? "[" + qsTr("test mode") + "] " : "") + "$ " + String(j.command || ""));
        } else if (j.event === "line") {
            win.logLine(j.text || "");
        } else if (j.event === "cancel-refused") {
            win.txCancelAsked = false;
            win.txCantStop = true;
            win.logLine(j.text || "");
            win.status = String(j.text || "");
            win.txToast();
        } else if (j.event === "progress") {
            win.txProgress = Object.assign({}, win.txProgress, { n: j.n, m: j.m, pct: j.pct, label: j.label || "" });
            win.txToast();
        } else if (j.event === "done") {
            var job = win.txCur || {};
            var rc = j.returncode;
            win.txState = j.cancelled ? "cancelled" : (j.ok ? "done" : "failed");
            win.txMsg = j.cancelled ? (j.error ? String(j.error) : qsTr("Stopped."))
                : j.ok ? win.doneText(job)
                : (rc === 126 || rc === 127) ? qsTr("The password was cancelled or not accepted. Nothing was changed.")
                : j.error ? String(j.error)
                : qsTr("It did not finish (error %1). The log below says why.").arg(rc === undefined ? "?" : rc);
            win.txDetail = j.ok || j.cancelled ? "" : String(j.detail || "");
            win.txFix = j.ok || j.stoppedLate ? "" : String(j.fix || "");
            win.txFailedJob = j.ok || j.stoppedLate ? null : job;      // a stop or a failure can always be tried again
            if (!j.ok && /offline/.test(String(j.error || ""))) win.loadNet();
            if (!j.ok && !j.cancelled) win.txExpanded = true;     // a failure opens its own log
            // D8: remember the pair the undo tool refused; any finished update or undo forgets it
            if (job.action === "rollback" && !j.ok && (rc === 23 || rc === 14)) { win.rollbackRefused = String(job.expect || ""); win.rollbackRefusedRc = rc; }
            else if (j.ok && (job.action === "rollback" || job.action === "upgrade")) { win.rollbackRefused = ""; win.rollbackRefusedRc = 0; }
            if (j.ok) win.txDone++;
            if (j.ok && (job.action === "install" || job.action === "local") && job.source !== "aur-x")
                win.runJson(["desktop", job.source].concat(job.action === "local" ? [job.id] : job.pkgs), function (d) {
                    if (d && d.desktop) win.txOpen = { desktop: d.desktop, source: job.source, id: job.id, name: job.name, pkg: (job.pkgs || [""])[0] };
                });
        }
    }
    // the one fix a failure offers (Q-021)
    function fixLabel(f) {
        return f === "upgrade" ? qsTr("Update the system first") : f === "retry" ? qsTr("Try again")
             : f === "cache" ? qsTr("Clean up the cache") : f === "lookagain" ? qsTr("Look again")
             : f === "recovery" ? qsTr("Open Recovery") : f === "review" ? qsTr("Review it again") : "";
    }
    function runFix() {
        var f = win.txFix, job = win.txFailedJob;
        win.txFix = "";
        if (f === "upgrade") { win.go("updates"); win.askUpdateGroup("pacman"); }
        else if (f === "cache") win.askCleanCache();
        else if (f === "lookagain") win.askRollback();          // re-reads the history: the update that is last NOW
        else if (f === "recovery") win.openRecovery();
        else if (f === "retry" && job) win.retryTx();
        else if (f === "review" && job) {
            // the recipe changed after the review: show the NEW one; only a fresh "I reviewed it" builds
            var j2 = Object.assign({}, job); delete j2.reviewed;
            win.txFailedJob = null;
            win.reviewAur(j2, win.appIndex[job.id] || null, function (j3) { win.enqueue(j3); });
        }
    }
    // the retry path every failed or stopped job has (same job, same source; an AUR build keeps its review,
    // which store-io checks again against the recipe as it is now)
    function retryTx() {
        var job = win.txFailedJob;
        if (!job) return false;
        win.txFailedJob = null;
        win.txFix = "";
        win.enqueue(Object.assign({}, job));
        return true;
    }
    function doneText(job) {
        var a = job.action, t = win.testMode ? " " + qsTr("(test mode: nothing was really changed)") : "";
        return (a === "install" || a === "local" ? qsTr("%1 is installed.").arg(job.name)
              : a === "remove" ? qsTr("%1 is uninstalled.").arg(job.name)
              : a === "upgrade" ? (job.source === "all" ? qsTr("All updates are installed.") : qsTr("Updated: %1.").arg(job.name))
              : a === "update" ? qsTr("%1 is up to date.").arg(job.name)
              : a === "cache" ? qsTr("The package cache is cleaned up.")
              : a === "orphans" ? qsTr("Unneeded packages uninstalled.")
              : a === "rollback" ? qsTr("The last update is undone. Restart to finish.")
              : a === "appstream" ? qsTr("Flathub's app catalog is up to date.") : qsTr("Done.")) + t;
    }
    function logLine(s) {
        s = String(s || "").replace(/\s+$/, "");
        if (!s.length) return;
        txLines.append({ line: s });
        while (txLines.count > 600) txLines.remove(0);
    }
    function txFinished() {
        var job = win.txCur;
        win.txCur = null;
        if (win.txState === "running") { win.txState = win.txCancelAsked ? "cancelled" : "failed"; if (!win.txMsg.length) win.txMsg = qsTr("It stopped unexpectedly."); }
        win.status = win.txMsg;
        // the task card turns into the result and leaves on its own (one card, so no second "done" toast)
        if (job) Bus.toastProgress("store-tx", win.txState === "done" ? qsTr("Store: done") : win.txState === "cancelled" ? qsTr("Store: stopped") : qsTr("Store: not finished"), win.txMsg, -2, null);
        // everything a transaction touches is re-read
        win.loadCatalog();
        win.loadUpdates(false);
        if (win.instLoaded || (job && job.action !== "install")) win.loadInstalled();
        if (win.histLoaded) win.loadHistory();
        if (job && (job.action === "upgrade" || job.action === "rollback")) win.loadAutoupdate();
        if (win.srcLoaded && job && (job.action === "cache" || job.action === "orphans")) win.loadSources();
        if (win.detailApp) win.loadDetail();
        if (job && job.action === "appstream" && win.query.trim().length) win.runSearch();
        Qt.callLater(win.nextJob);
    }
    function launch(a) {
        var d = (a && a.desktop) ? a.desktop : win.desktopOf(a);
        if (!d && a && win.txOpen && win.txOpen.id === a.id) d = win.txOpen.desktop;
        if (!d) { win.status = qsTr("%1 has no window to open.").arg((a && (a.name || a.id)) || ""); return; }
        if (win.testMode) { win.status = qsTr("Test mode: would open %1").arg(d); return; }
        Quickshell.execDetached(["gtk-launch", d.replace(/\.desktop$/, "")]);
        win.status = qsTr("Opening %1…").arg((a && (a.label || a.name)) || d);
    }
    function openUrl(u) {
        if (!u) return;
        if (win.testMode) { win.status = qsTr("Test mode: would open %1").arg(u); return; }
        Quickshell.execDetached(["xdg-open", u]);
    }
    function copyText(t) {
        Run.cmd(["wl-copy", "--", String(t)], function () { win.status = qsTr("Copied “%1”.").arg(t); },
                function (why) { win.status = qsTr("Couldn't copy — %1").arg(why); });
    }
    function openSettingsUpdates() { Bus.openSettings("updates"); }

    // ══ right-click ═══════════════════════════════════════════════════════
    function appMenu(a, ctx) {
        if (!a) return;
        var rows = [], inst = win.isInstalled(a), d = win.desktopOf(a), u = win.updateFor(a), js = win.jobState(a);
        var name = a.label || a.name || a.id;
        if (inst && d) rows.push({ label: qsTr("Open"), icon: "play", action: function () { win.launch(a); } });
        if (ctx !== "detail") rows.push({ label: qsTr("Details"), icon: "info", action: function () { win.openDetail(a); } });
        rows.push({ separator: true });
        if (js === "queued") rows.push({ label: qsTr("Take out of the queue"), icon: "x", action: function () { win.unqueue(a.id); } });
        else if (js === "") {
            if (u) rows.push({ label: qsTr("Update…"), icon: "refresh", action: function () { win.request(a, "update", u.source); } });
            if (inst && a.protected !== true) rows.push({ label: qsTr("Uninstall…"), icon: "trash", action: function () { win.request(a, "remove"); } });
            else if (!inst) rows.push({ label: qsTr("Install…"), icon: "dl", action: function () { win.request(a, "install"); } });
        }
        rows.push({ separator: true });
        var pkg = (a.pkgs && a.pkgs.length) ? a.pkgs[0] : a.id;
        rows.push({ label: qsTr("Copy package name"), icon: "clip", hint: pkg, action: function () { win.copyText(pkg); } });
        var k = win.srcKind(a);
        var page = k === "aur" ? "https://aur.archlinux.org/packages/" + pkg : k === "flatpak" ? "https://flathub.org/apps/" + pkg
                 : "https://archlinux.org/packages/?q=" + pkg;
        rows.push({ label: k === "aur" ? qsTr("Open AUR page") : k === "flatpak" ? qsTr("Open Flathub page") : qsTr("Open package page"), icon: "globe",
                    action: function () { win.openUrl(page); } });
        if (a.categoryId && ctx !== "browse")
            rows.push({ label: qsTr("More in %1").arg(a.category || a.categoryId), icon: "apps", action: function () { win.browse("category", a.categoryId, a.category); } });
        Menu.openAtPointer(rows, null, name, 0, 0);
    }
    function moreMenu() {
        var rows = [
            { label: qsTr("Check for updates"), icon: "refresh", hint: "F5", action: function () { win.go("updates"); win.loadUpdates(true); } },
            { label: qsTr("Install a package file…"), icon: "box", action: function () { pickPkg.go(); } },
            { separator: true },
            { label: qsTr("Sources and upkeep"), icon: "layers", action: function () { win.go("sources"); } },
            { label: qsTr("Update history"), icon: "clock", action: function () { win.go("history"); } },
            { label: qsTr("Automatic updates in Settings"), icon: "gear", action: function () { win.openSettingsUpdates(); } },
            { separator: true },
            { label: qsTr("Reload everything"), icon: "refresh", hint: "Ctrl+R", action: function () { win.refresh(); } }
        ];
        Menu.openAtPointer(rows, null, qsTr("Store"), 0, 0);
    }

    // ══ keyboard ══════════════════════════════════════════════════════════
    // ── harness only: find a shown control so the fence can click it with its virtual pointer ──
    function _findShown(it, name, out) {
        if (!it || !it.visible || it.opacity === 0) return;
        if (it.objectName === name || (it.text !== undefined && String(it.text) === name)) out.push(it);
        var ch = it.children || [];
        for (var i = 0; i < ch.length; i++) win._findShown(ch[i], name, out);
    }
    function whereIs(spec) {
        var k = -1, name = String(spec), h = name.lastIndexOf("#");
        if (h > 0) { k = parseInt(name.slice(h + 1)); name = name.slice(0, h); }
        var root = keyRoot.parent, out = [], hits = [], W = keyRoot.Window.width, H = keyRoot.Window.height;
        win._findShown(root, name, out);
        for (var i = 0; i < out.length; i++) {
            var p = out[i].mapToItem(null, out[i].width / 2, out[i].height / 2);      // window pixels (title bar included)
            if (p.x >= 0 && p.y >= 0 && p.x < W && p.y < H) hits.push(p);
        }
        if (!hits.length) return "none";
        var q = k >= 0 ? hits[Math.min(k, hits.length - 1)] : hits[hits.length - 1];
        return Math.round(q.x) + " " + Math.round(q.y);
    }
    function refreshKey() {
        if (win.page === "updates" && !win.detailApp) win.loadUpdates(true); else win.refresh();
        return true;
    }
    function onKey(key, mods, text) {
        var ctrl = (mods & Qt.ControlModifier) !== 0, alt = (mods & Qt.AltModifier) !== 0;
        if (ask.shown) return false;
        // Tab while the Store itself holds the keyboard (just opened, or the focused item went away):
        // start in the app, at the search field, never in the title bar
        if ((key === Qt.Key_Tab || key === Qt.Key_Backtab) && keyRoot.Window.activeFocusItem === keyRoot) { win.focusSearch(); return true; }
        if ((ctrl && key === Qt.Key_F) || (key === Qt.Key_Slash && !ctrl)) { win.focusSearch(); return true; }
        if (key === Qt.Key_Escape) {
            if (win.lightboxAt >= 0) { win.lightboxAt = -1; return true; }
            if (win.detailApp) { win.closeDetail(); return true; }
            if (win.query.length) { win.setQuery(""); return true; }
            return false;
        }
        if ((alt && key === Qt.Key_Left) || key === Qt.Key_Back || key === Qt.Key_Backspace) return win.back();
        if ((alt && key === Qt.Key_Right) || key === Qt.Key_Forward) return win.forward();
        if (key === Qt.Key_F5 || (ctrl && key === Qt.Key_R)) return win.refreshKey();
        if (ctrl && key >= Qt.Key_1 && key <= Qt.Key_6) {
            win.go(["home", "installed", "updates", "history", "sources", "home"][key - Qt.Key_1]);
            return true;
        }
        if (ctrl && key === Qt.Key_U) { win.askUpdateGroup("all"); return true; }
        if (ctrl && key === Qt.Key_O) { pickPkg.go(); return true; }
        if (win.lightboxAt >= 0) {
            var n = win.detailShots.length;
            if (key === Qt.Key_Left) { win.lightboxAt = (win.lightboxAt + n - 1) % n; return true; }
            if (key === Qt.Key_Right) { win.lightboxAt = (win.lightboxAt + 1) % n; return true; }
        }
        return false;
    }
    // harness / IPC hooks (PV_STEPS calls functions on the window)
    function pvAnswer(id) { ask.pick(id); return ask.shown ? ask.title : "closed"; }
    property real pvScrollY: -1
    function pvScroll(y) { win.pvScrollY = -1; win.pvScrollY = y; return String(y); }
    function showShot(i) { win.lightboxAt = i; return String(i); }
    function showTxLog(on) { win.txExpanded = on !== false; return String(win.txExpanded); }
    function state() {
        return JSON.stringify({ page: win.page, detail: win.detailApp ? win.detailApp.id : "", src: win.detailSource, query: win.query, nav: win.navStack.length,
                                updChecking: win.updChecking, queue: win.txQueue.length, tx: win.txCur ? win.txCur.id : "", status: win.status });
    }
    function openApp(id) { var a = win.appIndex[id]; if (!a) return "unknown " + id; win.openDetail(a); return id; }
    // harness / IPC: press a key by name
    function pressKey(name) {
        var map = { esc: Qt.Key_Escape, f5: Qt.Key_F5, back: Qt.Key_Backspace, left: Qt.Key_Left, right: Qt.Key_Right, slash: Qt.Key_Slash };
        return win.onKey(map[name] || 0, 0, "") ? "handled" : "not handled";
    }

    // ══ lifecycle ═════════════════════════════════════════════════════════
    onOpenChanged: {
        win.pendingApp = null;
        if (open) {
            win.detailApp = null;
            win.page = win.landingId;
            win.navStack = [];
            win.fwdStack = [];
            win.refresh();
            win.ensure(win.page);
            Qt.callLater(win.keepKeys);
        }
    }
    // the keyboard stays IN the Store: on open, and whenever a page change took away the focused item
    // (otherwise Tab would start at the title bar and Esc / Alt+← would not reach the Store)
    function keepKeys() { if (win.open && !keyRoot.activeFocus) keyRoot.forceActiveFocus(); }
    onPageChanged: Qt.callLater(win.keepKeys)
    onDetailAppChanged: Qt.callLater(win.keepKeys)
    onIncludeAurChanged: if (win.open) win.refresh()
    onIncludeFlatpakChanged: if (win.open) win.refresh()

    Timer { id: srchDebounce; interval: 380; onTriggered: win.runSearch() }
    // a quiet re-check every 3 h while the window stays open
    Timer { interval: 3 * 3600 * 1000; repeat: true; running: win.open && !win.busy; onTriggered: win.loadUpdates(false) }

    // jobs whose helper exited: if no output was delivered 1.5 s later, free the queue place
    property var exitedJobs: []
    Timer { id: graceTimer; interval: 1500; onTriggered: { var l = win.exitedJobs; win.exitedJobs = []; for (var i = 0; i < l.length; i++) { try { l[i].settle(null); } catch (e) { } } } }
    Component {
        id: jobComp
        Process {
            id: jp
            property var cb: null
            property bool settled: false
            running: false
            function settle(j) {
                if (jp.settled) return;
                jp.settled = true;
                if (jp.cb) { try { jp.cb(j); } catch (e2) { console.warn("[Store] " + e2); } }
                jp.cb = null;
                win.jobsRunning = Math.max(0, win.jobsRunning - 1);
                Qt.callLater(function () { jp.destroy(); win.pumpJobs(); });
            }
            stdout: StdioCollector {
                id: jcol
                onStreamFinished: {
                    var j = null;
                    try { j = JSON.parse(String(jcol.text)); } catch (e) { j = null; }
                    jp.settle(j);
                }
            }
            // a helper that dies without output must still free its place in the queue
            onExited: { win.exitedJobs.push(jp); graceTimer.restart(); }
        }
    }
    Process {
        id: txProc
        running: false
        stdout: SplitParser { splitMarker: "\n"; onRead: function (line) { win.readTx(line); } }
        stderr: SplitParser { splitMarker: "\n"; onRead: function (line) { win.logLine(line); } }
        onRunningChanged: if (!txProc.running && win.txCur) win.txFinished()
    }
    // Install a package file…: Files in pick mode
    SetPickFile {
        id: pickPkg
        title: qsTr("Install a package file")
        filters: [{ name: qsTr("Packages"), globs: ["*.pkg.tar.zst", "*.pkg.tar.xz", "*.flatpakref"] }]
        onPicked: function (paths) { win.requestLocal(paths[0]); }
        onFailed: function (why) { win.status = why; }
    }

    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
        target: "store"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.storeOpen = true; return "store"; }
        function at(section: string): string {
            Bus.storeOpen = true;
            win.pendingApp = null;
            var raw = String(section || "").trim();
            var s = raw.toLowerCase();
            if (s.indexOf("search:") === 0) { win.setQuery(raw.substring(7)); return "search"; }
            if (s.indexOf("app:") === 0) return win.openAppTarget(raw.substring(4));
            if (s === "featured" || s === "recommended" || s === "" ) s = "home";
            if (["home", "installed", "updates", "history", "sources"].indexOf(s) >= 0) { win.go(s); return s; }
            for (var i = 0; i < win.categories.length; i++)
                if (win.categories[i].id === s) { win.browse("category", s, win.categories[i].name); return s; }
            win.go("home");
            return "home";
        }
        function dismiss(): string { Bus.storeOpen = false; return "hidden"; }
        function search(q: string): string { Bus.storeOpen = true; win.setQuery(q); return "search"; }
        function openFile(path: string): string { Bus.storeOpen = true; win.pendingApp = null; win.requestLocal(path); return "file"; }
        function checkUpdates(): string { Bus.storeOpen = true; win.go("updates"); win.loadUpdates(true); return "checking"; }
        function askUpdateAll(): string { if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off"; win.askUpdateGroup("all"); return ask.shown ? ask.title : "no-sheet"; }
        // m-19: harness verbs (ask*, answer, fix, key) answer only with developer_mode on (off by default).
        function askInstall(id: string, action: string): string {
            if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off";
            var a = win.appIndex[id];
            if (!a) return "unknown app";
            win.request(a, action || "install");
            return a.id;
        }
        function askUninstall(id: string): string { if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off"; return win.askInstall_(id, "remove"); }
        function askUpdate(id: string): string { if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off"; return win.askInstall_(id, "update"); }
        function answer(id: string): string { if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off"; ask.pick(id); return ask.shown ? ask.title : "closed"; }
        // Q-021 harness: undo the last update, the transaction result, the offered fix
        function askUndo(): string { if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off"; win.askRollback(); return "asking"; }
        function sheet(): string { return ask.shown ? JSON.stringify({ title: ask.title, body: ask.body, detail: ask.detail, warn: ask.warn }) : "closed"; }
        function tx(): string { return JSON.stringify({ state: win.txState, msg: win.txMsg, detail: win.txDetail, fix: win.txFix, running: win.txCur ? win.txCur.id : "", queue: win.txQueue.length, done: win.txDone }); }
        function fix(): string { if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off"; var f = win.txFix; win.runFix(); return f || "none"; }
        function cancel(): string { if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off"; win.cancelTx(); return win.txCur ? (win.txCantStop ? "cannot-stop" : "stopping") : "idle"; }
        function retry(): string { if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off"; return win.retryTx() ? "queued" : "nothing"; }
        function net(): string { if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off"; win.loadNet(); return win.online ? "online" : "offline"; }
        function showMore(): string { if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off"; win.showMoreResults(); return String(win.searchLimit); }
        // harness: the centre (window pixels) of a shown control, by its text or objectName ("name#k" = k-th match)
        function where(name: string): string { if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off"; return win.whereIs(name); }
        // harness: where the keyboard is
        function focus(): string { if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off";
            var w = keyRoot.Window;
            var chain = [], it = w.activeFocusItem;
            for (var i = 0; it && i < 5; i++, it = it.parent) chain.push(String(it).replace(/\(0x[0-9a-f]+\)/, "") + (it.objectName ? "#" + it.objectName : ""));
            return JSON.stringify({ keyRoot: keyRoot.activeFocus, active: w.active, item: chain.join(" < ") });
        }
        function lastUpdate(): string { win.loadLastUpdate(); return JSON.stringify({ undo: win.lastUpdate.undo || "", pair: win.lastUpdate.pair || "", status: win.lastUpdate.status || "" }); }
        function key(name: string): string { if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off"; return win.pressKey(name); }
        function state(): string {
            return JSON.stringify({ page: win.page, detail: win.detailApp ? win.detailApp.id : "", query: win.query, mode: win.mode,
                                    back: win.navStack.length, fwd: win.fwdStack.length, lightbox: win.lightboxAt, limit: win.searchLimit,
                                    updates: win.shownUpdates.length, queue: win.txQueue.length, tx: win.txCur ? win.txCur.id : "", txState: win.txState });
        }
    }

    Connections { target: ask; function onShownChanged() { if (!ask.shown) Qt.callLater(win.keepKeys); } }

    // ══ layout ════════════════════════════════════════════════════════════
    // a dropped .pkg.tar.zst / .flatpakref installs from the file (after asking)
    DropArea {
        anchors.fill: parent
        keys: ["text/uri-list"]
        onDropped: function (drop) {
            var u = drop.urls && drop.urls.length ? String(drop.urls[0]) : "";
            if (u.indexOf("file://") !== 0) return;
            win.requestLocal(decodeURIComponent(u.substring(7)));
            drop.accept(Qt.CopyAction);
        }
    }

    FocusScope {
        id: keyRoot
        anchors.fill: parent
        focus: true
        Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev.key, ev.modifiers, ev.text); }
        // the app-wide keys work wherever the keyboard is in this window (also on the title bar buttons)
        Shortcut { sequences: ["Alt+Left"]; enabled: win.visible && !ask.shown; onActivated: win.back() }
        Shortcut { sequences: ["Alt+Right"]; enabled: win.visible && !ask.shown; onActivated: win.forward() }
        Shortcut { sequences: ["Ctrl+F"]; enabled: win.visible && !ask.shown; onActivated: win.focusSearch() }
        Shortcut { sequences: ["F5", "Ctrl+R"]; enabled: win.visible && !ask.shown; onActivated: win.refreshKey() }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.BackButton | Qt.ForwardButton
            onClicked: function (m) { if (m.button === Qt.BackButton) win.back(); else win.forward(); }
        }

        RowLayout {
            anchors.fill: parent
            spacing: 0

            StoreRail { store: win; Layout.fillHeight: true }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.leftMargin: Theme.s6
                spacing: Theme.s5

                StoreHeader {
                    id: header; store: win; Layout.fillWidth: true
                    // ROOM FOR THE PLANET (T-0319): the sky behind the corner (AppWindow) shows between the search field and the
                    // two buttons, as it does between the tools of Files. The words on the left (the page's name, the status
                    // line under it, each 360 px at most) and Back and Forward come first; the field gives 64 px in a window of
                    // the usual size; under 100 px it is no room, and there is none.
                    readonly property int fieldW: win.skyOn && header.width < 1000 ? 236 : 300
                    readonly property int skyRoom: {
                        if (!win.skyOn) return 0;
                        const goes = (win.detailApp !== null || win.navStack.length > 0 || win.fwdStack.length > 0 ? 1 : 0) + (win.fwdStack.length > 0 ? 1 : 0);
                        const words = Math.min(360, Math.ceil(Math.max(nameWide.advanceWidth, statusWide.advanceWidth)) + Theme.s4);
                        const left = header.width - 2 * Theme.s5 - Theme.s6 - words - goes * 64 - header.fieldW - 2 * (48 + Theme.s4);
                        return left < 100 ? 0 : Math.min(148, Math.floor(left));
                    }
                }
                TextMetrics { id: nameWide; font.family: Theme.fUi; font.pixelSize: Theme.tTitle; font.weight: Font.DemiBold; text: header.where }
                TextMetrics { id: statusWide; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; text: win.status }
                Binding { target: header.field.Layout; property: "rightMargin"; value: header.skyRoom }
                Binding { target: header.field.Layout; property: "preferredWidth"; value: header.fieldW }

                // TEST MODE: impossible to miss, so a screenshot never passes for the real thing
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    visible: win.testMode
                    SmoothRect { property color swaInk: Theme.swaFill(Theme.swaWarnMi, 0.14); SwaPool {}
                        anchors.fill: parent
                        radius: Theme.r1
                        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWarnMi, 0.14)
                        border.width: Theme.hair
                        border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWarnMi, 0.55)
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s5
                        spacing: Theme.s4
                        SetGlyph { mx: Theme.mx; name: "warn"; size: 14; color: Theme.swaWarnMi }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: win.mode === "stub"
                                  ? qsTr("Test mode: sample data, and every install, update and uninstall runs against a stand-in package manager. Nothing on this computer changes.")
                                  : win.mode === "mock"
                                  ? qsTr("Test mode: sample data, and every install, update and uninstall is only simulated. Nothing on this computer changes.")
                                  : qsTr("Dry run: real package lists, but every install, update and uninstall is only simulated. Nothing on this computer changes.")
                            color: Theme.swaTextValue
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            elide: Text.ElideRight
                        }
                    }
                }

                // OFFLINE: said once, at the top, with what still works and the one thing to do
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    visible: !win.online
                    BoardFrame { anchors.fill: parent; radius: Theme.r1; level: 1; pool: false }          // T-0218: matte, the state in the line
                    SmoothRect {
                        visible: !Theme.mxBleed
                        anchors.fill: parent
                        radius: Theme.r1
                        color: Theme.soften(Theme.swaAccInk, 0.12)
                        border.width: Theme.hair
                        border.color: Theme.soften(Theme.swaAccInk, 0.55)
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s3
                        spacing: Theme.s4
                        SetGlyph { name: "wifi"; size: 14; color: Theme.mxBleed ? Theme.lmHot : Theme.swaAccInk }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: qsTr("You are offline. Installed apps and this computer's lists still work; installing, updating and searching the AUR or Flathub need the internet.")
                            color: Theme.swaText
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            elide: Text.ElideRight
                        }
                        SetButton {
                            small: true
                            ghost: true
                            icon: "refresh"
                            objectName: "sf-offline-retry"
                            text: qsTr("Try again")
                            onClicked: win.refresh()
                        }
                    }
                }

                Item {
                    id: pageArea
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    PageLoader { anchors.fill: parent; active: win.page === "home" && !win.detailApp; visible: active
                             sourceComponent: Component { StoreHome { store: win } } }
                    PageLoader { anchors.fill: parent; active: win.page === "browse" && !win.detailApp; visible: active
                             sourceComponent: Component { StoreBrowse { store: win } } }
                    PageLoader { anchors.fill: parent; active: win.page === "search" && !win.detailApp; visible: active
                             sourceComponent: Component { StoreSearch { store: win } } }
                    PageLoader { anchors.fill: parent; active: win.page === "installed" && !win.detailApp; visible: active
                             sourceComponent: Component { StoreInstalled { store: win } } }
                    PageLoader { anchors.fill: parent; active: win.page === "updates" && !win.detailApp; visible: active
                             sourceComponent: Component { StoreUpdates { store: win } } }
                    PageLoader { anchors.fill: parent; active: win.page === "history" && !win.detailApp; visible: active
                             sourceComponent: Component { StoreHistory { store: win } } }
                    PageLoader { anchors.fill: parent; active: win.page === "sources" && !win.detailApp; visible: active
                             sourceComponent: Component { StoreSources { store: win } } }
                    PageLoader { anchors.fill: parent; active: win.detailApp !== null; visible: active
                             sourceComponent: Component { StoreDetail { store: win } } }
                }

                StoreTx {
                    store: win
                    Layout.fillWidth: true
                    Layout.bottomMargin: Theme.s2
                    visible: win.txCur !== null || win.txQueue.length > 0 || (win.txState !== "" && win.txDockOpen)
                }
            }
        }

        // screenshot lightbox: over everything but the dialog
        StoreLightbox { anchors.fill: parent; z: 80; store: win; visible: win.lightboxAt >= 0 }
    }

    AskSheet { id: ask; anchors.fill: parent; z: 90 }
}
