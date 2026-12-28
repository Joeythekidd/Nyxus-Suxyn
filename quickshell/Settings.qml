// Nyxus Suxyn — MASTER SETTINGS. The control center, in the shell's own glass.
//
// ══ what this is, and what it is not ═══════════════════════════════════════
// This is THE Settings: one FloatingWindow, one catalog, one control kit. Not
// a second Settings app and not GTK nyxus-settings. SetPagePending.qml is a
// last-resort fallback for a catalog gap (now visible under Developer), not a
// dump door.
//
// ══ the shape — TRK-4300 (owner 2026-11-20, mockup approved) ═══════════════
// the owner: "I was hoping to get settings and all those pages to look more
// normal of a setup, like normal as in Windows or Mac, but keep my design and
// look ... clean and professional and like a real system." He approved the
// mockup (both looks, 2026-11-20) with "settings looks great".
//
//   SIDEBAR   account header · "Find a setting" (Ctrl+F) · Home · the eleven
//             categories of SettingsCatalog.categories · a divider · Developer.
//             ↑/↓ move through it when it has focus; Enter/Space open.
//   HEADER    back button · breadcrumb title (Category › Page) · bell · close.
//   BODY      Home (account, device, quick tiles, recommended), a category
//             LANDING (its pages as grouped navigating rows, Windows-style), or
//             a page — SetPage, one readable column of SetCards.
//
// A category with ONE page opens that page directly; a landing with one row
// is a click that shows you nothing. Esc steps back one level (clear search
// → page → landing → Home) and closes the window from Home.
//
// The previous RACK shape (hub tiles · node tree · diagnostic bus) and the
// hub drawer are retired with this. Their reasoning is in git history
// (Settings.qml.bak-20261119 beside this file until the next commit).
//
// ══ leftover GTK nyxus_settings.py ═════════════════════════════════════════
// Letter C. Same settings.json keys, same deep-link ids. It is not launched
// from this window. PATH `nyxus-settings` on this host is NYXUS Panel.
//
// ══ a real window, not a flyout ════════════════════════════════════════════
// `FloatingWindow`, not `PanelWindow`. HORIZON's "transient surfaces rise out
// of the Line" is about transient surfaces; a control center is an application
// you leave open on one monitor while you change something and watch another.
// It must be movable, resizable, and present in the taskbar — which a
// layer-shell surface is none of.
//
// ══ writing ════════════════════════════════════════════════════════════════
// Everything saves through `SettingsStore`, which does a whole-document
// read-modify-write. That is what makes a second writer on `settings.json`
// safe; `Prefs.qml`'s single-writer warning is about schema-shaped writes, and
// this is not one. Read that file's header before adding a writer anywhere.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import QtQuick
import "./appkit"
import QtQuick.Layouts
import "SetIcons.js" as SetIcons
import "SetHeroArt.js" as SetHeroKinds
import "SetThings.js" as SetThings
import "appkit/CornerArtPlaces.js" as CornerArtPlaces


FloatingWindow {
    id: win
    // the pictures of the sky (T-0317, T-0319): the constellation at the foot of the index, a piece in the corner of Home and of
    // every room's landing (`RoomSky`, below), and every page's own (SetPage.qml). For tests: the constellation.
    readonly property bool skyOn: SettingsStore.value("sky_art", true) !== false
    readonly property Item skyItem: skyArt
    // settings-hub follow-up (T-0239): Home keeps one reading drawn over time, like every page at the
    // level does — battery on a battery machine, memory elsewhere, sampled each half minute this session
    property var homeSpark: []
    Timer {
        interval: 30000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: {
            var v = Sys.hasBattery ? Sys.batteryPercent : (Sys.memText !== "" ? Sys.memPercent : -1);
            if (v < 0) return;
            var a = win.homeSpark.slice(); a.push(v); if (a.length > 90) a.shift();
            win.homeSpark = a;
        }
    }
    // T-0242: the hero curve names the stretch of time it covers (a sample each half minute, up
    // to 45 min) — a bare curve left the reader guessing a day when it held minutes
    readonly property string homeSparkSpan: win.homeSpark.length < 2 ? ""
        : qsTr("last %1 min").arg(Math.max(1, Math.round(win.homeSpark.length / 2)))

    // ── window ──────────────────────────────────────────────────────────
    title: win.currentPage ? qsTr("Settings — ") + win.currentPage.title : qsTr("Settings")
    // `visible` is driven by a Binding, not a plain `visible: Bus.settingsOpen`.
    // When the compositor or the user closes the window, the window system
    // WRITES `visible = false`, and a plain QML binding is destroyed by any
    // write. After that, no IPC dismiss/engage/open ever mapped it again (the
    // "dead after IPC dismiss" QA bug: reproduced 2026-11-24 headless). A
    // Binding element re-asserts on the next Bus.settingsOpen change.
    Binding { target: win; property: "visible"; value: Bus.settingsOpen }
    // ls-win-by-address: WinCtl hands this window its Hyprland address when the toplevel maps (the same claim every
    // AppWindow makes), so focusing and "is it mapped" no longer depend on the TRANSLATED title.
    property string hyprAddress: ""
    Component.onDestruction: WinCtl.release(win)
    // THE WINDOW'S OWN BUTTONS (T-0187): the same four every app window has. As in AppWindow, each acts on THIS window
    // by its address, and "maximised" is read from the compositor so the button and Super+Up can never disagree.
    readonly property var hyprWin: (win.hyprAddress !== "" && WinCtl.byAddr[win.hyprAddress]) ? WinCtl.byAddr[win.hyprAddress] : null
    readonly property bool maximised: win.hyprWin ? win.hyprWin.fs === 1
        : (!!win._scr && win._scr.width > 0 && win.width >= win._scr.width - 4)
    function winDo(kind) {
        const a = win.hyprAddress;
        if (kind === "max") { layoutsHover.stop(); WinCtl.layoutsClose(); }
        if (a !== "") {
            if (kind === "min") WinCtl.minimise(a);
            else if (kind === "max") WinCtl.toggleMax(a);
            return;
        }
        // The address is not known yet (the first moments after opening). The button was pressed in this window, so
        // this window is the one the compositor has the keyboard in.
        if (kind === "min") WinCtl.minimiseActive();
        else if (kind === "max") HyprCompat.dispatch("fullscreen 1");
    }
    function openHelp() { Bus.openHelpAt("settings-map"); }
    // Snap layouts: resting the pointer on the maximise button offers the layouts, as on every app window.
    Timer {
        id: layoutsHover
        interval: 450
        onTriggered: {
            if (!maxBtn.hovered || win.hyprAddress === "" || !win.hyprWin) return;
            var p = maxBtn.mapToItem(null, maxBtn.width, maxBtn.height);
            WinCtl.layoutsWanted(win.hyprAddress, win.hyprWin.x + p.x, win.hyprWin.y + p.y + 4);
        }
    }
    // Opaque void, not transparent: a see-through window on tty1 is the
    // voyage sky (stars + planet) and reads as "Settings opened a wallpaper".
    color: Theme.void_

    // GRAMMAR s3: the window is wNav + wContent = 240 + 960 = 1200. The 680
    // wColumn then centres inside the 960 content area with exactly 140 px
    // each side. minimumSize still clears a 1366x768 screen's taskbar, and the
    // column simply narrows below wColumn.
    implicitWidth: Theme.wNav + Theme.wContent
    implicitHeight: 800
    minimumSize: Qt.size(960, 600)

    // ── FITS THE SCREEN IT OPENS ON (P1-T2, 2026-12-18) ──────────────────
    // 1200 x 800 is taller than the room above the taskbar on a 1366 x 768 (684) or 1280 x 800 (716) laptop, so
    // Settings opened with its foot under the bar. Settings is its own FloatingWindow, not an AppWindow, so it
    // carries the same fit AppWindow.qml has (the reasons and the measurements are written there; keep the two
    // in step): no bigger than the focused monitor's work area less one gutter each side, never below its own
    // minimum unless the room itself is smaller, and only ever while the window is hidden (a FloatingWindow
    // takes a new size only then). The fit never writes the size or the minimum: it lays its own value over
    // them through the three Bindings below, and a Binding switched off gives the window's own value back.
    property int _fitW: 0
    property int _fitH: 0
    property size _fitMin: Qt.size(0, 0)
    property bool _fitMinOn: false
    property bool _fitArmed: false
    Binding { target: win; property: "implicitWidth";  value: win._fitW;   when: win._fitW > 0;  restoreMode: Binding.RestoreBindingOrValue }
    Binding { target: win; property: "implicitHeight"; value: win._fitH;   when: win._fitH > 0;  restoreMode: Binding.RestoreBindingOrValue }
    Binding { target: win; property: "minimumSize";    value: win._fitMin; when: win._fitMinOn;  restoreMode: Binding.RestoreBindingOrValue }
    function workArea() {
        const m = WinCtl.focusedMon();
        if (m && m.ww > 0 && m.wh > 0) {
            // at a cold start the compositor may not have taken the bar's zone off yet: see AppWindow.workArea()
            const barHere = !Prefs.isTvScreen(m);
            return { w: m.ww, h: (barHere && m.wh >= m.h && m.h > Theme.chromeH) ? m.h - Theme.chromeH : m.wh };
        }
        const s = win._scr;
        // (no compositor figures at all: the screen's own size, less the bar where the bar is)
        if (s && s.width > 0 && s.height > Theme.chromeH) return { w: s.width, h: Prefs.isTvScreen(s) ? s.height : s.height - Theme.chromeH };
        return null;
    }
    readonly property var _scr: win.screen
    readonly property string _room: { const a = win.workArea(); return a ? (a.w + "x" + a.h) : ""; }
    on_RoomChanged: if (win._fitArmed && !win.visible) win.fitToScreen()
    function fitToScreen() {
        const a = win.workArea();
        if (!a) return;
        win._fitW = 0; win._fitH = 0; win._fitMinOn = false;      // step back to the window's own values, then fit those
        const om = win.minimumSize;
        const mw = Math.min(om.width, a.w), mh = Math.min(om.height, a.h);
        if (mw !== om.width || mh !== om.height) { win._fitMin = Qt.size(mw, mh); win._fitMinOn = true; }
        const aw = Math.max(mw, a.w - 2 * Theme.s8), ah = Math.max(mh, a.h - 2 * Theme.s8);
        const ow = win.implicitWidth, oh = win.implicitHeight;
        const w = Math.max(mw, Math.min(ow, aw)), h = Math.max(mh, Math.min(oh, ah));
        if (w !== ow) win._fitW = w;
        else if (!win.visible && win.width > a.w) { win._fitW = w - 1; win._fitW = 0; }
        if (h !== oh) win._fitH = h;
        else if (!win.visible && win.height > a.h) { win._fitH = h - 1; win._fitH = 0; }
    }
    Component.onCompleted: { win._fitArmed = true; win.fitToScreen(); }

    readonly property int sideW: Theme.wNav      // GRAMMAR s3
    // the owner 12-12: no unused room. Under the black glass the column grows with the window, up to a measure a row still reads
    // across; Home and the section landings may go wider, they are tiles. With theme_bleed off it is the 680 of GRAMMAR s3.
    readonly property int colMax: Theme.mxBleed ? 1120 : Theme.wColumn  // GRAMMAR s3
    readonly property int tileMax: Theme.mxBleed ? 1480 : Theme.wColumn
    readonly property int gutter: Theme.s9
    // Where you are, for the header: each crumb is a label and where a click on it goes.
    readonly property var sectionPages: ["network"]
    readonly property var crumbs: {
        var c = [{ label: qsTr("Settings"), to: "home" }];
        if (win.currentCategory === "") {
            c.push({ label: qsTr("Home"), to: "" });
        } else {
            c.push({ label: win.currentCat ? win.currentCat.title : "", to: "cat" });
            // a section with one page opens that page directly: no third crumb to repeat it
            // A page that IS its section's page adds no third crumb: the approved Network & internet
            // page (Wi-Fi, other networks, wired, VPN and airplane mode on one page) is headed
            // "Settings > Network & internet", and it is the page the registry calls "Wi-Fi".
            if (win.currentPage && win.hasLanding && win.sectionPages.indexOf(win.currentKey) >= 0)
                c[1] = { label: win.currentCat ? win.currentCat.title : win.currentPage.title, to: "" };
            else if (win.currentPage && win.hasLanding)
                c.push({ label: win.currentPage.title, to: "" });
            else if (win.currentPage && !win.hasLanding)
                c[1] = { label: win.currentPage.title, to: "" };
        }
        return c;
    }
    // THE PAGE'S PLACE (T-0109): where the open page stands among the pages of its room, in the catalogue's order
    // ("3 / 9"). Empty on Home, on a landing and in a room of one page: there is no place to tell.
    readonly property string pagePlace: {
        if (!win.currentPage || !win.hasLanding)
            return "";
        var all = SettingsCatalog.inCategory(win.currentCategory);
        for (var i = 0; i < all.length; i++)
            if (all[i].key === win.currentKey)
                return (i + 1) + " / " + all.length;
        return "";
    }
    function crumbGo(to) {
        if (to === "home") win.goHome();
        else if (to === "cat") win.goUp();
    }

    // ── navigation state ────────────────────────────────────────────────
    // currentCategory "" is Home. currentKey "" with a category is that
    // category's landing page.
    property string currentCategory: ""
    property string currentKey: ""
    property string query: ""
    property int resultIndex: 0

    readonly property var currentPage: win.currentKey === "" ? null
                                       : SettingsCatalog.find(win.currentKey)
    readonly property var currentCat: win.currentCategory === "" ? null
                                      : SettingsCatalog.category(win.currentCategory)
    // Home, the categories, then Developer — the sidebar's whole order, and
    // the list ↑/↓ walks.
    readonly property var navList: {
        var a = [{ id: "", title: qsTr("Home"), glyph: "" }];
        var c = SettingsCatalog.categories;
        for (var i = 0; i < c.length; i++)
            a.push(c[i]);
        var d = SettingsCatalog.developerCategories;
        for (var j = 0; j < d.length; j++)
            a.push(d[j]);
        return a;
    }
    readonly property int navIndex: {
        for (var i = 0; i < win.navList.length; i++)
            if (win.navList[i].id === win.currentCategory)
                return i;
        return 0;
    }
    // Does the open page sit under a landing (so the breadcrumb and Esc have
    // a level to step back to)?
    readonly property bool hasLanding: win.currentCategory !== ""
                                       && SettingsCatalog.inCategory(win.currentCategory).length > 1

    // ══ THE DRAWERS (TRK-3224) ══════════════════════════════════════════
    // "" · "notify". (TRK-4300: the "hub" drawer is retired — the sidebar IS
    // the switcher now; SetHubDock.qml was archived in T-0017.) ONE string, and that is the whole enforcement of
    // the owner's TRK-1811 ruling — *one section at a time, the rail is the
    // switcher*. Two drawers open at once would leave 1180 px of window with
    // no page visible in it.
    //
    // Both panels used to be layer-shell surfaces on `WlrLayer.Overlay`,
    // mapped for as long as Settings was open. Owner 2026-08-28: they sat on
    // top of every window he put beside Settings and nothing closed them. An
    // Overlay surface outranks every toplevel by protocol, so that was not a
    // stacking bug — it was the wrong kind of surface. They are Items inside
    // this window now, which means the compositor treats them as part of
    // Settings and anything that can cover Settings covers them.
    property string drawer: ""
    function toggleDrawer(which) {
        win.drawer = (win.drawer === which) ? "" : which;
    }

    readonly property bool searching: win.query.trim().length > 0
    // TRK-4300: keep the results that are real answers. Cross-link keywords
    // (Display lists "bluetooth, sound, printers" so those words find it)
    // also make five other pages match "night light" weakly; anything under
    // 40% of the best score is that echo, not an answer.
    readonly property var results: {
        if (!win.searching)
            return [];
        var all = SettingsCatalog.search(win.query);
        if (all.length === 0)
            return all;
        var floor = (all[0].score || 0) * 0.4;
        return all.filter(function (r) { return (r.score || 0) >= floor; });
    }

    // Each category owns a position on the sweep, spread across the whole
    // range. HORIZON's rule is hue as a function of horizontal position; a
    // settings window is one place, so the axis becomes "which room you are
    // in" instead. Teal at the top of the list, plum at the bottom, always the
    // same way round — which is what lets you know where you are from the
    // colour of the page before you have read its heading.
    function toneFor(catId) {
        for (var i = 0; i < SettingsCatalog.categories.length; ++i)
            if (SettingsCatalog.categories[i].id === catId)
                return SettingsCatalog.categories.length < 2 ? 0.35
                       : i / (SettingsCatalog.categories.length - 1);
        return 0.35;
    }

    readonly property real tone: win.toneFor(win.currentCategory)
    // `tone` is still passed into pages so Set* keep their API. It does not
    // paint chrome.
    //
    // Ice chrome — Theme.paintLayers.glacier, the kit's ice ramp. Same two
    // rungs the kit uses for interactive / on (index 0 and 5); mid (4) is
    // the 1 px seam, never a fill. tokenAccent* is now glacier too
    // (owner 2026-08-19 ~20:42). Hub LAYOUT is unchanged.
    readonly property color iceInteractive: Theme.litState[0]
    readonly property color icePrimary:     Theme.litState[5]
    readonly property color iceHairline:    Theme.seamInk
    readonly property color icePeak:        Theme.icePeak
    readonly property color magmaMark:      Theme.paintLayers.magma[5]
    readonly property color glacierText:    Theme.litLook[5]

    // How many notifications are actually waiting. `Sys.notifications` is the
    // tracked model of the NotificationServer this shell IS; there is no
    // second source and nothing here counts anything it invented.
    readonly property int waitingCount: {
        var model = Sys.notifications;
        if (!model)
            return 0;
        if (model.values !== undefined && model.values !== null)
            return model.values.length;
        return model.length === undefined ? 0 : model.length;
    }

    // ══ REAL MACHINE FACTS — the header chip and the status strip ═══════
    // TRK-3215. Nothing on the strip is typed: `os`, `host` and `model` come
    // out of one `sh -c` the way SetPageAbout's collector does (ONE Process,
    // not five — the hyprlock lesson in HANDOFF.md), and the update stamp
    // comes off the file `nyxus-update-check` actually writes. A field that
    // the machine cannot answer is absent, never invented.
    property var machine: ({})
    function machineFact(k) {
        var v = win.machine[k];
        return (v === undefined || v === null || v === "") ? "" : String(v);
    }

    Process {
        id: machineFacts
        running: true
        command: ["sh", "-c", `
            emit() { printf '%s\t%s\n' "$1" "$2"; }
            if [ -r /etc/os-release ]; then
              . /etc/os-release 2>/dev/null
              emit os "\${PRETTY_NAME:-\$NAME}"
            fi
            emit user "$(id -un 2>/dev/null)"
            emit host "$(uname -n 2>/dev/null)"
            if command -v hostnamectl >/dev/null 2>&1; then
              emit model "$(hostnamectl --json=short 2>/dev/null \\
                            | sed -n 's/.*"HardwareModel":"\\([^"]*\\)".*/\\1/p')"
            fi
            # TRK-4300 · Home's "This device" card. Same one Process.
            emit cpu "$(sed -n 's/^model name[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo 2>/dev/null | head -n1)"
            emit mem "$(awk '/^MemTotal:/ { printf "%.0f GiB", $2 / 1048576 }' /proc/meminfo 2>/dev/null)"
            emit kernel "$(uname -r 2>/dev/null)"
            case " $(id -Gn 2>/dev/null) " in *" wheel "*) emit admin yes ;; esac
            # T-0242 check fault 8: with id AND getent both dead, ",," matched *",,"* and invented
            # "Administrator" — the match only runs when id answered a name
            un="$(id -un 2>/dev/null)"
            if [ -n "$un" ]; then
              case ",$(getent group wheel | cut -d: -f4)," in *",$un,"*) emit admindb yes ;; esac   # what Your account reads, so the two never disagree
              emit realname "$(getent passwd "$un" 2>/dev/null | cut -d: -f5 | cut -d, -f1)"
            fi
            for f in "$HOME/.face" "$HOME/.face.icon"; do
              [ -r "$f" ] && { emit avatar "$f"; break; }
            done
        `]
        stdout: StdioCollector {
            onStreamFinished: {
                var next = {};
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var tab = lines[i].indexOf("\t");
                    if (tab <= 0)
                        continue;
                    var v = lines[i].substring(tab + 1).trim();
                    if (v !== "")
                        next[lines[i].substring(0, tab)] = v;
                }
                win.machine = next;
            }
        }
    }

    // Initials for the user chip when the account has no avatar file. Not a
    // placeholder: it is the real login name, reduced. `.charAt(0)` rather
    // than a string index — qmllint reads `s[0].toUpperCase()` as a call on
    // a missing property and fails audit item 2.
    function initialsOf(name) {
        var t = String(name || "").trim();
        if (t === "")
            return "?";
        var parts = t.split(/[\s._-]+/);
        if (parts.length >= 2 && parts[0].length > 0 && parts[1].length > 0)
            return String(parts[0].charAt(0) + parts[1].charAt(0)).toUpperCase();
        return String(t.charAt(0)).toUpperCase();
    }

    // ── navigation ──────────────────────────────────────────────────────
    // Every one of the three navigations puts an open drawer away. A page
    // loaded behind an open drawer is a page the person cannot see, and the

    // ── navigation ──────────────────────────────────────────────────────
    // Every navigation puts an open drawer away. A page loaded behind an
    // open drawer is a page the person cannot see, and the control they used
    // looks like it did nothing.
    // NyxIcon name of a sidebar entry (the catalogue's glyph is a Font Awesome code point)
    function navIcon(id) {
        var m = { "": "home", system: "display", devices: "bt", network: "wifi",
                  personal: "brush", apps: "apps", accounts: "user", time: "clock",
                  access: "access", privacy: "shield", updates: "refresh",
                  about: "info", developer: "code" };
        return m[id] || "gear";
    }

    // The Flickable of whatever is showing in the page slot (Home, a landing, a page).
    function pageFlick() {
        function firstFlick(it) {
            if (!it) return null;
            if (it.contentY !== undefined && it.contentHeight !== undefined) return it;
            var kids = it.children || [];
            for (var i = 0; i < kids.length; i++) {
                var f = firstFlick(kids[i]);
                if (f) return f;
            }
            return null;
        }
        var slot = pageSlot.children;
        for (var i = 0; i < slot.length; i++) {
            var ld = slot[i];
            if (ld.item !== undefined && ld.visible && ld.item)
                return firstFlick(ld.item);
        }
        return null;
    }
    // KEYBOARD (settings-hub-1211): what SetPage.revealFocus does for a page, for Home and the section landings
    function revealIn(fl) {
        var qw = fl && fl.visible ? fl.Window.window : null, it = qw ? qw.activeFocusItem : null, p = it;
        if (!Theme.mxBleed || !it) return;
        while (p && p !== fl.contentItem) p = p.parent;
        if (!p) return;
        var y = it.mapToItem(fl.contentItem, 0, 0).y, m = Theme.s6, most = Math.max(0, fl.contentHeight - fl.height);
        if (y - m < fl.contentY) fl.contentY = Math.max(0, y - m);
        else if (y + it.height + m > fl.contentY + fl.height) fl.contentY = Math.min(most, y + it.height + m - fl.height);
    }
    function goHome() {
        win.drawer = "";
        win.currentCategory = "";
        win.currentKey = "";
        win.query = "";
    }

    // A one-page category opens its page; anything else opens its landing.
    function openCategory(catId) {
        if (catId === "") {
            win.goHome();
            return;
        }
        win.drawer = "";
        win.query = "";
        var pages = SettingsCatalog.inCategory(catId);
        win.currentCategory = catId;
        win.currentKey = pages.length === 1 ? pages[0].key : "";
        DiagnosticBus.append("open: " + (win.currentKey !== "" ? win.currentKey : catId));
    }

    // One level up: page → its landing → Home.
    function goUp() {
        if (win.currentKey !== "" && win.hasLanding) {
            win.currentKey = "";
            return;
        }
        win.goHome();
    }

    // The one entry point for every deep link, from the bar's context menus to
    // the clock's "Time settings ›". Keys stay the ids the shell already used
    // (`datetime`, `dock`, `network`, `compositor`, …).
    function openKey(key) {
        // the notifications drawer: it lost its bell in the header, so pages reach it by key
        if (key === "@notify") {
            win.drawer = "notify";
            return;
        }
        // "room:privacy" is a section's landing, where its name is also a page's (settings-hub-1211)
        if (String(key).indexOf("room:") === 0 && SettingsCatalog.category(String(key).slice(5)) !== null) {
            win.openCategory(String(key).slice(5));
            return;
        }
        if (key === "media")
            key = "app-media";
        if (key === "control" || key === "monitor")
            key = (key === "monitor") ? "app-monitor" : "app-control";
        var p = SettingsCatalog.find(key);
        if (!p) {
            // A category id is a valid deep link too (`qs ipc call
            // qmlsettings at network` may mean the room, not the Wi-Fi page).
            if (SettingsCatalog.category(key) !== null) {
                win.openCategory(key);
                return;
            }
            // An unknown key is a caller bug, not a user error, and it must not
            // strand them on a blank window — Home is always a correct answer.
            console.warn("Settings: no page for key '" + key
                         + "' — opening Home. Valid keys are in "
                         + "SettingsCatalog.pages.");
            win.goHome();
            return;
        }
        win.drawer = "";
        win.currentCategory = p.cat;
        win.currentKey = p.key;
        win.query = "";
        DiagnosticBus.append("open: " + p.key);
    }

    function openResult(i) {
        if (i < 0 || i >= win.results.length)
            return;
        win.openKey(win.results[i].key);
        surface.forceActiveFocus();
    }

    onQueryChanged: win.resultIndex = 0

    // Do not assign `win.visible` here. It is bound to `Bus.settingsOpen`;
    // a write would break that binding and dismiss() would leave the window
    // mapped. Do not call `requestActivate` either — qmllint does not know
    // that member on this type (audit item 2, the 2026.08.07 class).
    // Hyprland.dispatch focuses the already-mapped window; the org.quickshell
    // float rule in nyxus-hyprland-rules.conf is what stops dwindle from
    // tiling it into a sliver (owner live ISO: every Settings button
    // appeared to do nothing).
    //
    // Mapping is this function's job, not Bus.openSettings. Callers used
    // to set settingsOpen true and then emit settingsRequested, which ran
    // the old "already open → unmap this frame" cycle on EVERY Start click.
    // USB 08-26 shell.log: `focuswindow title:^(Settings)` failed with
    // "No such window found" on every attempt. Cycle only when Hyprland
    // already has other toplevels and Settings is not one of them (the
    // TTY1 03:02 zombie flag). An empty toplevel list is unknown, not
    // "unmapped" — hyprctl from SSH also sees 0 clients while layers live.
    // Do not assign `win.visible` (breaks the binding). Do not call
    // `requestActivate` (audit item 2).
    function settingsToplevelVisible() {
        // lastIpcObject is a snapshot (WIP-117 / 13pu3). Ask Hyprland
        // again before we treat the list as live. Empty list stays
        // unknown, not "unmapped" — that is the TTY1 03:02 / SSH
        // hyprctl-sees-0-clients case, not a reason to unmap.
        Hyprland.refreshToplevels();
        var all = (Hyprland.toplevels && Hyprland.toplevels.values)
                  ? Hyprland.toplevels.values : [];
        if (!all || all.length === 0)
            return -1;
        var own = String(qsTr("Settings"));     // translated: the window's own title prefix, not an English literal
        for (var i = 0; i < all.length; i++) {
            if (win.hyprAddress !== "" && String(all[i].address || "").replace(/^0x/, "") === win.hyprAddress.replace(/^0x/, ""))
                return 1;
            var ipc = all[i].lastIpcObject || {};
            var title = String(all[i].title || ipc.title || "");
            if (title.indexOf("Settings") === 0 || title.indexOf(own) === 0)
                return 1;
        }
        return 0;
    }

    function raiseWindow() {
        var mapped = win.settingsToplevelVisible();
        if (Bus.settingsOpen && mapped === 0) {
            Bus.settingsOpen = false;
            remapSoon.restart();
            return;
        }
        if (!Bus.settingsOpen)
            Bus.settingsOpen = true;
        win.focusRetry();
    }

    Timer {
        id: remapSoon
        interval: 50
        repeat: false
        onTriggered: {
            Bus.settingsOpen = true;
            win.focusRetry();
        }
    }
    // ── audit-0908 · TRK-3964 · the dispatch that raced the compositor ──
    //
    // This was a one-shot 80 ms timer that dispatched
    // `focuswindow title:^(Settings)` and hoped. On the FIRST open the
    // toplevel is not mapped 80 ms after the request, so Hyprland answers
    // "No such window found" and the dispatch does nothing — exactly once per
    // open, reproduced deliberately on 2026-09-08 and recorded in the 08-26
    // shell.log before that. The comment above records the string as a bug
    // that was addressed; it was not. The window still ended up focused,
    // because the float/focus rule in nyxus-hyprland-rules.conf does it, so
    // the only symptom was a warning per open — but a code path that has
    // never once succeeded is not a fix, it is a spare part.
    //
    // The stopwatch is the defect. 80 ms is a guess about how fast a
    // compositor maps a window, and no constant can be right on every
    // machine: too small and it always misses, too large and every open feels
    // slow. So this now waits for the CONDITION instead of the clock — it
    // polls `settingsToplevelVisible()`, which is the same live
    // `refreshToplevels()` read `raiseWindow` already trusts, and dispatches
    // on the tick where the window actually exists.
    //
    // Bounded, because an unbounded poll on a window that never maps is a
    // timer that runs forever: FOCUS_TRIES × interval ≈ 780 ms, after which
    // it gives up SILENTLY. Silence is right — the float rule has focused the
    // window by then, and replacing a Hyprland warning with a Quickshell
    // warning would keep the noise and lose the fix.
    readonly property int focusTries: 13
    property int focusTry: 0

    function focusRetry() {
        win.focusTry = 0;
        focusSoon.restart();
    }

    Timer {
        id: focusSoon
        interval: 60
        repeat: true
        onTriggered: {
            // -1 is "cannot tell" (no toplevels reported at all — the SSH /
            // TTY1 case `settingsToplevelVisible` documents). Keep waiting on
            // it rather than dispatching into the dark or giving up early.
            if (win.settingsToplevelVisible() === 1) {
                focusSoon.stop();
                // Hyprland matches the WHOLE title, so `^(Settings)` never
                // found "Settings — Wi-Fi" (86 "No such window found" in one
                // QA session, 2026-11-20). Measured on 0.56.2: `^(Fil)` fails
                // on "Files", `^(Fil.*)$` focuses it.
                if (win.hyprAddress !== "" && win.hyprWin && win.hyprWin.special)
                    WinCtl.focus(win.hyprAddress);      // minimised: asked for again, it comes back to the desktop you are on
                else if (win.hyprAddress !== "")
                    HyprCompat.dispatch("focuswindow address:" + (win.hyprAddress.indexOf("0x") === 0 ? win.hyprAddress : "0x" + win.hyprAddress));
                else    // address not claimed yet: the translated title, escaped, as the fallback
                    HyprCompat.dispatch("focuswindow title:^(" + String(qsTr("Settings")).replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + ".*)$");
                return;
            }
            win.focusTry += 1;
            if (win.focusTry >= win.focusTries)
                focusSoon.stop();
        }
    }

    // The Bus carries which subject was asked for; consume it so that the next
    // plain "open Settings" does not reopen the last deep link.
    Connections {
        target: Bus
        function onSettingsRequested(key) {
            win.raiseWindow();
            if (key === "")
                win.goHome();
            else
                win.openKey(key);
        }
    }

    // Click door is `Bus.openSettings` (flyout gear, `qs ipc call nyxus
    // settings`). This handler is the stills / preview door. Verb is
    // `engage`, not `show` — `qs ipc` eats `show` (see Screensaver.qml).
    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
        target: "qmlsettings"
        function ready(): string { return "ready"; }
        // ALIGNMENT AND OVERFLOW of the open page, measured, not judged by eye: every row reports its
        // own layout faults (SetRow.layoutFaults), and rows are checked against each other (no two
        // rows of the page may overlap). Read-only. {"rows": n, "faults": [...]} ; an empty list
        // means every row's parts are inside its own card and no card overlaps another.
        function audit(): string {
            var rows = [], faults = [];
            function walk(it, depth) {
                if (!it || depth > 40) return;
                if (it.isSetRow === true && it.visible && it.height > 0) {
                    if (rows.indexOf(it) >= 0) return;      // reached twice (a Flickable's children ARE its contentItem's)
                    rows.push(it);
                }
                var k = it.children;
                if (k) for (var i = 0; i < k.length; i++) walk(k[i], depth + 1);
                if (it.contentItem && it.contentItem !== it) walk(it.contentItem, depth + 1);
            }
            walk(win.contentItem, 0);
            var boxes = [];
            for (var i = 0; i < rows.length; i++) {
                var r = rows[i], p = r.mapToItem(win.contentItem, 0, 0);
                var name = String(r.title || "(untitled)");
                var own = typeof r.layoutFaults === "function" ? r.layoutFaults() : "";
                if (own !== "") faults.push(name + ": " + own);
                boxes.push({ n: name, x: p.x, y: p.y, w: r.width, h: r.height });
            }
            for (var a = 0; a < boxes.length; a++)
                for (var b = a + 1; b < boxes.length; b++) {
                    var A = boxes[a], B = boxes[b];
                    if (A.x < B.x + B.w - 0.5 && B.x < A.x + A.w - 0.5 && A.y < B.y + B.h - 0.5 && B.y < A.y + A.h - 0.5)
                        faults.push(A.n + " overlaps " + B.n);
                }
            return JSON.stringify({ rows: rows.length, width: Math.round(win.width), height: Math.round(win.height), faults: faults });
        }
        // Keyboard walk (M-40): what holds keyboard focus right now. Read-only; the Tab-walk proof calls it
        // after every key. {"item": "<type>", "label": "<nearest title/text>", "ring": bool}
        function focus(): string {
            var qw = win.contentItem.Window.window;
            var it = qw ? qw.activeFocusItem : null;
            if (!it) return JSON.stringify({ item: "none", label: "", ring: false });
            var t = String(it).split("(")[0], lab = "", p = it, n = 0;
            while (p && n++ < 12 && lab === "") {
                lab = String(p.title || p.label || p.text || p.placeholderText || p.key || "");
                p = p.parent;
            }
            return JSON.stringify({ item: t, label: lab.slice(0, 60), ring: it.activeFocus === true });
        }
        function engage(): string {
            win.goHome();
            win.raiseWindow();
            return "home";
        }
        function at(key: string): string {
            win.openKey(key);
            win.raiseWindow();
            return key;
        }
        function dismiss(): string {
            Bus.settingsOpen = false;
            return "hidden";
        }
        // Scripted capture (build phase 2026-11-28): where the window is, and scrolling the
        // page without a pointer, so every part of every page can be photographed.
        function state(): string {
            var f = win.pageFlick();
            return JSON.stringify({ open: Bus.settingsOpen, category: win.currentCategory, key: win.currentKey,
                                    crumbs: win.crumbs.map(function (c) { return c.label; }),
                                    scroll: f ? Math.round(f.contentY) : -1,
                                    height: f ? Math.round(f.contentHeight) : -1,
                                    view: f ? Math.round(f.height) : -1 });
        }
        function scroll(y: int): string {
            var f = win.pageFlick();
            if (f) f.contentY = Math.max(0, Math.min(y, Math.max(0, f.contentHeight - f.height)));
            return state();
        }
    }

    Timer { id: pageKeep; interval: 30000 }
    onVisibleChanged: {
        if (win.visible) pageKeep.stop(); else pageKeep.restart();
        if (win.visible) WinCtl.claim(win); else WinCtl.release(win);
        if (!win.visible) Qt.callLater(win.fitToScreen);      // P1-T2: ready for the screen it opens on next
        // Closed from outside (WM close, Super+Q): bring the flag back in line
        // so the next open is a real false -> true edge, not a no-op.
        if (!win.visible && Bus.settingsOpen)
            Bus.settingsOpen = false;
        if (win.visible) {
            win.probeProtection();        // shown again: no answer about safety from before
            surface.openBegin();
            surface.forceActiveFocus();
            DiagnosticBus.append("rack: window mapped");
        } else {
            surface.openEnd();
            // A drawer is transient. Leaving one out across an unmap means
            // the next "open Settings" comes up showing a drawer nobody
            // asked for, over the page they deep-linked to.
            win.drawer = "";
            SettingsStore.flush();
        }
    }

    // ══ the surface ════════════════════════════════════════════════════
    Item {
        id: surface
        anchors.fill: parent

        // ── OPEN (polish 2026-11-28) ── each time the window goes from hidden to shown, its content
        // fades in and rises Theme.openRisePx over Theme.durOpen (160 ms) on Theme.curveRise: the
        // Presence primitive's tokens and curve, no bounce. Reduced motion (durOpen is motionMs, so 0)
        // skips it: the content is simply there. The rise is a Translate, so layout never moves.
        //   - Driven here, not by wrapping the surface in Presence: Presence keeps its content
        //     invisible until the fade starts, and an invisible surface cannot take the keyboard
        //     focus onVisibleChanged gives it on the same frame. Opacity 0 keeps focus working.
        //   - It STARTS ON THE FIRST FRAME THE WINDOW ACTUALLY PRESENTS, not when `visible` flips.
        //     Measured in the fenced harness on the real window (4 runs): the first frame lands
        //     54-198 ms after visible turns true, and visibleChanged(true) arrives a SECOND time
        //     199-384 ms in with no false between. Started from onVisibleChanged, the fade was mostly spent before it was
        //     seen, then restarted: the content showed at 0.88 and jumped back to 0. So only a real
        //     hidden -> shown edge arms it, and the first frameSwapped after that runs it. If no frame
        //     is presented within Theme.durSettle the fade runs anyway, so the content can never be
        //     left at 0.
        //   - CLOSE IS INSTANT. `visible` follows Bus.settingsOpen through a Binding, and the WM's
        //     close (Super+Q) reaches Qt as a close request that hides the window at once, under the
        //     compositor's own close animation; a sink would have to keep the window mapped after
        //     `visible` went false, fighting both.
        property real openP: 1
        property bool openShown: false     // the last edge acted on: true between a show and a hide
        property bool openArmed: false     // shown, at 0, waiting for its first presented frame
        opacity: surface.openP
        transform: Translate { y: (1 - surface.openP) * Theme.openRisePx }
        function openBegin() {
            if (surface.openShown) return;          // the repeated visibleChanged(true): already handled
            surface.openShown = true;
            openRise.stop();
            if (Theme.durOpen <= 0) { surface.openP = 1; return; }
            surface.openP = 0;
            surface.openArmed = true;
            openFallback.restart();
        }
        function openGo() {
            if (!surface.openArmed) return;
            surface.openArmed = false;
            openFallback.stop();
            openRise.restart();
        }
        function openEnd() {
            surface.openShown = false;
            surface.openArmed = false;
            openFallback.stop();
            openRise.stop();
            surface.openP = 1;
        }
        NumberAnimation {
            id: openRise
            target: surface; property: "openP"
            from: 0; to: 1
            duration: Theme.durOpen
            easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveRise
        }
        Connections {
            target: surface.Window.window
            enabled: surface.openArmed
            function onFrameSwapped() { surface.openGo(); }
        }
        Timer { id: openFallback; interval: Theme.durSettle; onTriggered: surface.openGo() }

        // ── the window ground — unchanged recipe (TRK-3050 / 3310 / 3745) ──
        // CutRect floor under the Pane so a terminal never shows through
        // (owner photo 2026-08-28); `Theme.surface`, not `elevated`, so a
        // card and the panel it sits on differ (owner 2026-09-06: "it needs
        // deffition"). Arithmetic in SetSlab.qml.
        // The window is ONE slab, all five layers from the one component (grammar s1), on the
        // canonical widget material with the floating-surface floor (1b / 1c). It used to be a
        // hand-drawn stack here at elevation 2: a 20 px bloom, a ReactiveEdge, a mirror at depth
        // 20 / strength 1.0 - brighter and busier than the widgets it is meant to match.
        DeepShadow { anchors.fill: parent; radius: Theme.r3 }
        StartSlab {
            anchors.fill: parent
            cornerRadius: Theme.r3
            level: 1
            floorOn: true
            ground: Theme.surface
            richGain: Theme.rdGlassGain      // readable-dark-1212: a panel this large lets its plum reach further (same peak)
        }

        RowLayout {
            anchors.fill: parent
            // NO inner margin: the approved window (StWindow) stands its index and header at 0,0.
            // A 1 px margin here put the index, the search field and the breadcrumb 1 px right and
            // 1 px down of the approved render and the close button 1 px left (measured on the
            // files after the both-looks verifier called it, 2026-11-28). The page keeps its place:
            // see pageSlot's topMargin.
            anchors.margins: 0
            spacing: 0

            // ══ SIDEBAR ═════════════════════════════════════════════════
            // ── the section index (grammar s9 rule 7; the approved StWindow) ──────
            // Search first, then the sections. A list on the window floor, not a card.
            // The account block that used to head this column is gone: the account is
            // the first row of Home (ACCOUNT), as in the approved render.
            FocusScope {
                id: sidebar
                Layout.preferredWidth: win.sideW
                Layout.fillHeight: true
                activeFocusOnTab: true

                Keys.onUpPressed: function (e) {
                    win.openCategory(win.navList[Math.max(0, win.navIndex - 1)].id);
                    e.accepted = true;
                }
                Keys.onDownPressed: function (e) {
                    win.openCategory(win.navList[Math.min(win.navList.length - 1, win.navIndex + 1)].id);
                    e.accepted = true;
                }

                // the hairline between the index and the page
                Rectangle {
                    visible: !Theme.mxBleed      // 12-11 bleed: no hairlines, the index and the page are told apart by their pools
                    x: parent.width - 1; y: Theme.s6
                    width: 1; height: parent.height - 2 * Theme.s6
                    color: Theme.soften(Theme.seamInk, Theme.aHover)
                }

                Item {
                    id: searchBox
                    x: Theme.s6; y: Theme.s6
                    width: parent.width - 2 * Theme.s6; height: 40
                    // ROSE: a field is a carved well; the rim wakes under the pointer and while you type
                    // 12-11 BLACK FROM THE GLASS: the search field is a deep black pool, hover deepens, focus = a white ring
                    MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: "deep"; radius: 12; wear: false; feather: [12, 5, 1]
                        hover: searchBoxHov.hovered || search.activeFocus; focused: search.activeFocus }
                    Loader { active: Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
                        sourceComponent: RoseFace { asField: true; roseRadius: Theme.rPlate; hot: searchBoxHov.hovered || search.activeFocus } }
                    HoverHandler { id: searchBoxHov }
                    FieldRim { visible: Theme.mxBleed && !search.activeFocus; radius: 12; hot: searchBoxHov.hovered; focused: search.activeFocus; quiet: true }   // field-rest-edge-1212; T-0187: quiet at rest
                    Loader { active: !Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
                        sourceComponent: StartSlab {
                            cornerRadius: Theme.r2; level: 1
                            floorOn: true; ground: Theme.elevated
                        } }
                    SetDisc {
                        x: Theme.s4 + 2; anchors.verticalCenter: parent.verticalCenter
                        disc: "edit-find"; glyph: "search"; size: 18; quiet: true
                    }
                    // Phase 10: right-click Cut / Copy / Paste / Select all over the whole search box
                    FieldMenu { target: search }
                    TextInput {
                        renderType: Theme.textCrisp
                        id: search
                        x: 38; anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - x - Theme.s4 - (keycap.visible ? keycap.width + Theme.s4 : 24)
                        text: win.query
                        onTextChanged: win.query = text
                        color: Theme.mxBleed ? Theme.mbW : Theme.textValue
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        selectByMouse: true
                        selectionColor: Theme.mxBleed ? Theme.mbA(0.25) : Theme.soften(win.iceInteractive, Theme.aRule)
                        clip: true
                        Keys.onEscapePressed: function (e) {
                            if (search.text !== "") {
                                search.text = "";
                                e.accepted = true;
                            } else {
                                surface.forceActiveFocus();
                                e.accepted = true;
                            }
                        }
                        Keys.onDownPressed: function (e) {
                            win.resultIndex = Math.min(Math.min(win.results.length, 8) - 1,
                                                       win.resultIndex + 1);
                            e.accepted = true;
                        }
                        Keys.onUpPressed: function (e) {
                            win.resultIndex = Math.max(0, win.resultIndex - 1);
                            e.accepted = true;
                        }
                        Keys.onReturnPressed: win.openResult(win.resultIndex)
                        Keys.onEnterPressed: win.openResult(win.resultIndex)
                        Text {
                            renderType: Theme.textCrisp
                            anchors.verticalCenter: parent.verticalCenter
                            visible: search.text === ""
                            text: qsTr("Find a setting")
                            color: Theme.swBody
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                        }
                    }
                    RoseFace {
                        small: true; still: true; spillA: 0
                        id: keycap
                        bare: Theme.mxBleed
                        visible: search.text === "" && !search.activeFocus
                        anchors { right: parent.right; rightMargin: Theme.s4; verticalCenter: parent.verticalCenter }
                        width: 2 * Math.ceil((kcText.implicitWidth + Theme.s4 * 2) / 2); height: 22
                        radius: Theme.r1
                        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.washDim, Theme.aWash)
                        border.width: Theme.mxBleed ? 0 : 1; border.color: Theme.soften(Theme.seamInk, Theme.aStrong)
                        MbPool { visible: Theme.mxBleed; anchors.fill: parent; z: -1; kind: "chip"; plain: false; radius: Theme.r1; wear: false }
                        Text {
                            id: kcText
                            anchors.centerIn: parent
                            text: "Ctrl F"; color: Theme.mxBleed ? Theme.mbT2 : Theme.textSoft
                            font.family: Theme.fNum; font.pixelSize: Theme.tCaption
                            renderType: Theme.textCrisp
                        }
                    }
                    NyxIcon {
                        visible: search.text !== ""
                        anchors { right: parent.right; rightMargin: Theme.s4; verticalCenter: parent.verticalCenter }
                        name: "x"; size: 16
                        color: Theme.mxBleed ? (clearHov.hovered ? Theme.mbW : Theme.mbT2) : clearHov.hovered ? Theme.textValue : Theme.textSoft
                        HoverHandler { id: clearHov; cursorShape: Qt.PointingHandCursor }
                        Accessible.role: Accessible.Button
                        Accessible.name: qsTr("Clear search")
                        Accessible.focusable: true
                        Accessible.onPressAction: { search.text = ""; search.forceActiveFocus(); }
                        TapHandler { onTapped: { search.text = ""; search.forceActiveFocus(); } }
                    }
                    // FOCUS (polish 2026-11-28): a lit FocusRing (Theme.focusRing, 1 px, plus its halo
                    // Theme.focusRingGap outside) while the field has focus; nothing when idle. It replaces
                    // the rim lift the field used to take on focus, so focus is one treatment, not two
                    // lit edges on top of each other.
                    FocusRing {
                        anchors.fill: parent
                        radius: Theme.r2
                        active: search.activeFocus && !Theme.mxBleed
                    }
                }

                Text {
                    id: indexLabel
                    x: Theme.s6 + Theme.s4; y: searchBox.y + searchBox.height + Theme.s8
                    text: qsTr("SETTINGS"); color: Theme.mxBleed ? Theme.mbT2 : Theme.textSoft
                    font.family: Theme.fUi; font.pixelSize: Theme.mxBleed ? Theme.typePx(9) : Theme.tLabel
                    font.weight: Theme.mxBleed ? Font.Medium : Font.Normal
                    font.letterSpacing: Theme.mxBleed ? 0.3 * 9 * Theme.typeScale : Theme.trackLabel
                    renderType: Theme.textCrisp
                }

                Flickable {
                    id: navFlick
                    // the entry the pointer is on, or the one the keyboard is on (-1: neither). THE INDEX LIGHT (T-0109)
                    property int hotIndex: -1
                    x: Theme.s4; y: searchBox.y + searchBox.height + Theme.s8 + 28
                    width: parent.width - 2 * Theme.s4
                    height: footLine.y - y - Theme.s4
                    clip: true
                    contentHeight: navCol.height
                    boundsBehavior: Flickable.StopAtBounds

                    // the ONE ice marker of the current section; it slides to the next (Theme.durBase follows Reduce motion)
                    Rectangle {
                        readonly property Item cur: navRep.itemAt(Math.max(0, win.navIndex))
                        visible: Theme.rose && cur !== null && !Theme.mxBleed
                        x: 2; width: 2; height: 20; radius: 1; color: Theme.threeBlacks ? Theme.tbOnMark : Theme.accentIceDim; z: 2   // 12-11: the cream mark
                        y: cur ? cur.y + Math.round((cur.children[0].height - height) / 2) : 0
                        Behavior on y { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
                    }
                    // THE INDEX LIGHT (T-0109): a plum hairline along the foot of the entry the pointer or the keyboard is on.
                    // ONE light for the whole index; it slides to the next entry (Theme.durBase follows Reduce motion) and
                    // fades out where it last stood. It fades before the entry's corners, so no second curve is drawn there.
                    Rectangle {
                        id: navLight
                        readonly property Item row: navFlick.hotIndex >= 0 ? navRep.itemAt(navFlick.hotIndex) : null
                        property real restY: 0
                        onRowChanged: if (navLight.row) navLight.restY = navLight.row.y + navLight.row.height
                        visible: Theme.mxBleed && navLight.opacity > 0.01
                        opacity: navLight.row ? 1 : 0
                        x: Theme.s6; z: 2
                        y: (navLight.row ? navLight.row.y + navLight.row.height : navLight.restY) - 1
                        width: Math.max(0, navCol.width - 2 * Theme.s6); height: 1
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: Theme.soften(Theme.swaPlumLit, 0) }
                            GradientStop { position: 0.5; color: Theme.soften(Theme.swaPlumLit, 0.9) }
                            GradientStop { position: 1.0; color: Theme.soften(Theme.swaPlumLit, 0) }
                        }
                        Behavior on y { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
                        Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                    }
                    Column {
                        id: navCol
                        width: parent.width
                        spacing: Theme.s2

                        Repeater {
                            id: navRep
                            model: win.navList
                            delegate: Column {
                                id: navEntry
                                required property var modelData
                                required property int index
                                readonly property bool isDev: navEntry.modelData.id === "developer"
                                readonly property int pageCount: navEntry.modelData.id === ""
                                                                 ? 0
                                                                 : SettingsCatalog.inCategory(navEntry.modelData.id).length
                                width: navCol.width
                                spacing: Theme.s2
                                // the index light goes where the pointer or the keyboard is, and leaves with it
                                readonly property bool lit: navHov.hovered || navRow.activeFocus
                                onLitChanged: {
                                    if (navEntry.lit)
                                        navFlick.hotIndex = navEntry.index;
                                    else if (navFlick.hotIndex === navEntry.index)
                                        navFlick.hotIndex = -1;
                                }
                                HoverHandler { id: navHov }

                                SetIndexRow {
                                    id: navRow
                                    // Privacy & security wears the protection state's shield (round 2)
                                    disc: navEntry.modelData.id === "privacy" ? win.protDisc
                                                                              : (SetIcons.CATEGORY_DISC[navEntry.modelData.id] || "")
                                    glyph: SetIcons.CATEGORY_GLYPH[navEntry.modelData.id] || "gear"
                                    label: navEntry.modelData.title
                                    // the Updates entry carries a real, changing number
                                    count: navEntry.modelData.id === "updates" && UpdateWatch.count > 0
                                           ? String(UpdateWatch.count)
                                           : (navEntry.pageCount > 0 ? String(navEntry.pageCount) : "")
                                    current: win.currentCategory === navEntry.modelData.id
                                    // ONE element shows focus (round 2): the sidebar FocusScope is also
                                    // activeFocus while the search field inside it has the focus, which
                                    // lit this outline next to the search FocusRing. Only the index itself.
                                    focusRing: sidebar.activeFocus && !search.activeFocus && current
                                    onTapped: {
                                        win.openCategory(navEntry.modelData.id);
                                        sidebar.forceActiveFocus();
                                    }
                                }
                            }
                        }
                    }
                }

                // the status line — also where a parse error on settings.json is announced
                Text {
                    id: footLine
                    renderType: Theme.textCrisp
                    x: Theme.s6 + Theme.s4
                    width: parent.width - x - Theme.s6
                    y: parent.height - height - Theme.s6
                    text: SettingsStore.parseError !== ""
                          ? qsTr("settings.json is unreadable — showing defaults, nothing overwritten")
                          : (SettingsStore.status !== "" ? SettingsStore.status
                                                         : "Nyxus Suxyn · " + win.machineFact("host"))
                    color: Theme.mxBleed ? (SettingsStore.parseError !== "" ? Theme.mbW : Theme.mbT3) : SettingsStore.parseError !== "" ? Theme.warnMi : Theme.textLabel
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.WordWrap
                }

                // THE CONSTELLATION (T-0319, the owner: "make [it] bigger, put it on the left side or bottom"): the Nyxus swirl as a
                // map of stars, whole, in the open glass between the last entry of the index and the line at its foot. It takes the
                // width of the index; a taller window opens the swirl further, a lower one leans it flatter, and where less
                // than skyLeast is free there is none. It has that room to itself: no entry and no word ever stands in it.
                AppCornerArt {
                    id: skyArt
                    readonly property real skyTop: navFlick.y + navCol.height + Theme.s4
                    readonly property real free: footLine.y - Theme.s4 - skyArt.skyTop
                    readonly property int skyLeast: 52
                    readonly property real reach: Math.max(1, Math.min(108, (skyArt.width - 2 * Theme.s5) / 2))      // from its middle to its outermost star
                    piece: win.skyOn && skyArt.free >= skyArt.skyLeast ? "constellation" : ""
                    x: Theme.s4; y: Math.round(skyArt.skyTop)
                    width: Math.max(0, sidebar.width - 2 * Theme.s4); height: Math.max(0, Math.floor(skyArt.free))
                    pieceX: width / 2; pieceY: height / 2; pieceR: skyArt.reach
                    pieceFlat: Math.max(0.1, Math.min(2.1, (skyArt.height / 2 - Theme.s4) / (skyArt.reach * 0.46)))
                    seed: 43; stars: 0.990
                }
            }

            // ══ CONTENT ═════════════════════════════════════════════════
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // ── the header: where you are, and the window's own buttons ───────
                // 56 tall. On the left the breadcrumb: every crumb but the last goes back to that level (and Alt+Left,
                // Backspace, Escape, as before), and the page's place in its room stands right after it. On the right
                // the same four buttons every app window has, in the same order, size and spacing (owner, 2026-12-24:
                // "make the top-right window buttons match across Settings and all first-party apps instead of leaving
                // Settings with only a close button, and keep subpage counters separate from those window buttons").
                // The back arrow and the bell that once sat here stay out: back is the breadcrumb, the notifications
                // drawer opens from System ▸ Notifications.
                Item {
                    id: headStrip
                    Layout.fillWidth: true
                    Layout.preferredHeight: Theme.s12 + Theme.s4
                    z: 10

                    Rectangle {
                        visible: !Theme.mxBleed
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: 1
                        color: Theme.soften(Theme.seamInk, Theme.aHover)
                    }

                    Row {
                        id: crumbRow
                        x: Theme.s8; anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.s4
                        Repeater {
                            model: win.crumbs
                            Row {
                                id: crumb
                                required property int index
                                required property var modelData
                                readonly property bool last: crumb.index === win.crumbs.length - 1
                                spacing: Theme.s4
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    textFormat: Text.PlainText
                                    text: crumb.modelData.label
                                    color: Theme.mxBleed ? (crumb.last || crumbHov.hovered ? Theme.mbW : Theme.mbT2) : crumb.last || crumbHov.hovered ? Theme.textValue : Theme.textSoft
                                    font.family: crumb.last ? Theme.fUiTitle : Theme.fUi
                                    font.pixelSize: crumb.last ? (Theme.mxBleed ? Theme.typePx(22) : Theme.tTitle) : Theme.tBody
                                    font.weight: crumb.last ? (Theme.mxBleed ? Font.Light : Font.DemiBold) : Font.Normal
                                    renderType: Theme.textCrisp
                                    HoverHandler { id: crumbHov; enabled: !crumb.last; cursorShape: Qt.PointingHandCursor }
                                    Accessible.role: Accessible.Link
                                    Accessible.name: crumb.modelData.label
                                    Accessible.focusable: true
                                    Accessible.onPressAction: win.crumbGo(crumb.modelData.to)
                                    TapHandler { id: crumbTap; enabled: !crumb.last; onTapped: win.crumbGo(crumb.modelData.to) }
                                    // THE CRUMB'S LIGHT (T-0109). A crumb that goes back wears a plum hairline under the
                                    // pointer and gives under the press; the level that is open carries a short plum mark:
                                    // where you are, read from the header before the page is.
                                    scale: crumbTap.pressed ? 0.985 : 1
                                    Behavior on scale { NumberAnimation { duration: Theme.durInstant; easing.type: Easing.OutQuad } }
                                    Rectangle {
                                        id: crumbLight
                                        visible: !crumb.last
                                        anchors.left: parent.left; anchors.right: parent.right
                                        anchors.top: parent.bottom; anchors.topMargin: Theme.s1
                                        height: 1
                                        color: Theme.soften(Theme.swaPlumLit, 0.9)
                                        opacity: crumbHov.hovered ? 1 : 0
                                        Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                                    }
                                    Rectangle {
                                        id: crumbMark
                                        visible: crumb.last && Theme.mxBleed
                                        anchors.left: parent.left
                                        anchors.top: parent.bottom; anchors.topMargin: Theme.s2
                                        width: Math.min(parent.width, 28); height: 2; radius: 1
                                        gradient: Gradient {
                                            orientation: Gradient.Horizontal
                                            GradientStop { position: 0.0; color: Theme.soften(Theme.swaPlumLit, 0.9) }
                                            GradientStop { position: 1.0; color: Theme.soften(Theme.swaPlumLit, 0) }
                                        }
                                    }
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    visible: !crumb.last
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "›"; color: Theme.mxBleed ? Theme.mbT3 : Theme.textLabel
                                    font.family: Theme.fUi; font.pixelSize: Theme.tHead
                                }
                            }
                        }
                    }

                    // THE PAGE'S PLACE (T-0109): a small plum-rimmed pill. Figures only, so it reads the same in every
                    // language; printed on the header's glass (no pool of its own). T-0187: it stands with the breadcrumb
                    // it belongs to (it says where you are), a clear way from the window's buttons, and steps aside if a
                    // long path in a narrow window would push it into them.
                    Rectangle {
                        id: headPlace
                        visible: Theme.mxBleed && win.pagePlace !== "" && x + width <= winBtns.x - Theme.s9
                        anchors { left: crumbRow.right; leftMargin: Theme.s6; verticalCenter: parent.verticalCenter }
                        width: headPlaceText.width + 2 * Theme.s5; height: 24; radius: 12
                        color: Theme.soften(Theme.swaPlumFill, headPlaceHov.hovered ? 0.2 : 0.1)
                        border.width: 1
                        border.color: Theme.soften(Theme.swaPlumLit, headPlaceHov.hovered ? 0.55 : 0.3)
                        Behavior on color { ColorAnimation { duration: Theme.durHover } }
                        Behavior on border.color { ColorAnimation { duration: Theme.durHover } }
                        HoverHandler { id: headPlaceHov }
                        Accessible.role: Accessible.StaticText
                        Accessible.name: win.pagePlace
                        MbT {
                            id: headPlaceText
                            anchors.centerIn: parent
                            px: 11; tone: 1; track: 0.04
                            text: win.pagePlace
                        }
                    }

                    // THE WINDOW'S BUTTONS: help · minimise · maximise · close, AppWindow's set (WinBtn.qml)
                    Row {
                        id: winBtns
                        anchors { right: parent.right; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                        spacing: Theme.s3
                        WinBtn {
                            id: helpBtn
                            kind: "help"; label: qsTr("Help"); kbd: "F1"
                            describe: qsTr("Open the help for Settings (F1)")
                            onAct: win.openHelp()
                        }
                        WinBtn {
                            id: minBtn
                            kind: "min"; label: qsTr("Minimise")
                            onAct: win.winDo("min")
                        }
                        WinBtn {
                            id: maxBtn
                            kind: "max"; maximised: win.maximised
                            label: win.maximised ? qsTr("Restore") : qsTr("Maximise")
                            onAct: win.winDo("max")
                            onHoveredChanged: {
                                if (maxBtn.hovered) { if (WinCtl.snapLayoutsOn) layoutsHover.restart(); }
                                else { layoutsHover.stop(); WinCtl.layoutsLeft(); }
                            }
                        }
                        WinBtn {
                            id: closeBtn
                            kind: "close"; label: qsTr("Close Settings"); kbd: "Esc"
                            describe: qsTr("Close this window (Esc)")
                            onAct: Bus.settingsOpen = false
                        }
                    }
                }

                // room tabs (v2): the sibling pages of the open page's room, one tap apart
                // (The row of sibling tabs that sat here - DISPLAY · SOUND · NOTIFICATIONS … - is
                // not in the approved pages. A section's pages are the rows of its landing
                // page, one click up the breadcrumb.)

                // body
                Item {
                    id: pageHost
                    Layout.fillWidth: true
                    Layout.topMargin: 1     // the page starts under the header's 1 px rule, where it measured equal to the approved render
                    Layout.fillHeight: true
                    clip: true

                  Item {
                    id: pageSlot
                    anchors.fill: parent

                    // Home
                    PageLoader {
                        anchors.fill: parent
                        active: win.currentCategory === ""
                        visible: active
                        sourceComponent: homeComponent
                    }

                    // a category's landing
                    PageLoader {
                        anchors.fill: parent
                        active: win.currentCategory !== "" && win.currentKey === ""
                        visible: active
                        sourceComponent: landingComponent
                    }

                    // a page
                    Loader {
                        id: pageLoader
                        anchors.fill: parent
                        // B-F3/F9: pages build off the UI thread (a busy mark shows meanwhile) and are unloaded
                        // 30 s after the window is hidden, so a hidden Settings keeps no page (and no page timers) alive.
                        asynchronous: true
                        active: win.visible || pageKeep.running
                        visible: win.currentKey !== ""

                        function load() {
                            var p = win.currentPage;
                            if (!p) {
                                pageLoader.setSource("", {});
                                return;
                            }
                            var file = p.page !== "" ? p.page : "SetPagePending.qml";
                            pageLoader.setSource(Qt.resolvedUrl(file), {
                                "entry": p,
                                "tone": win.toneFor(p.cat),
                                "colMax": win.colMax,
                                "gutter": win.gutter,
                                "roomLive": win.live
                            });
                        }

                        Component.onCompleted: pageLoader.load()

                        Connections {
                            target: win
                            function onCurrentKeyChanged() { pageLoader.load(); }
                        }

                        onStatusChanged: {
                            if (pageLoader.status === Loader.Error)
                                console.warn("Settings: page failed to load for key '"
                                             + win.currentKey + "' ("
                                             + pageLoader.source + ")");
                        }
                    }

                    BuildPace { on: pageLoader.status === Loader.Loading }

                    Text {
                        renderType: Theme.textCrisp
                        anchors.centerIn: parent
                        visible: pageLoader.status === Loader.Error && win.currentKey !== ""
                        width: parent.width * 0.7
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: qsTr("This page could not be loaded.\n")
                              + pageLoader.source
                              + "\n\nThe rest of Settings is unaffected."
                        color: Theme.mxBleed ? Theme.mbW : Theme.warnMi
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                    }

                    opacity: 1
                    NumberAnimation on opacity {
                        id: pageFade
                        running: false
                        from: 0; to: 1
                        duration: Theme.durQuick
                    }
                    Connections {
                        target: win
                        function onCurrentKeyChanged() { if (win.visible) pageFade.restart(); }
                        function onCurrentCategoryChanged() { if (win.visible) pageFade.restart(); }
                    }
                  }

                    // busy state while a page builds: a sibling OF the fading slot (not inside it), so a slow page always shows its dots
                    Row {
                        id: pageBusy
                        anchors.centerIn: parent
                        spacing: Theme.s3
                        visible: win.currentKey !== "" && pageLoader.status === Loader.Loading
                        property int step: 0
                        Timer {
                            interval: 160; repeat: true
                            running: pageBusy.visible && win.visible
                            onTriggered: pageBusy.step = (pageBusy.step + 1) % 3
                        }
                        Repeater {
                            model: 3
                            Rectangle {
                                required property int index
                                width: 6; height: 6; radius: 3
                                color: index === pageBusy.step ? Theme.swText : Theme.soften(Theme.swLabel, Theme.aRule)
                            }
                        }
                    }
                }
            }
        }

        // ══ search results (under the sidebar field) ════════════════════
        Item {
            id: searchDrop
            visible: win.searching
            z: 60
            x: Theme.s6 + Theme.s3
            y: searchBox.mapToItem(surface, 0, searchBox.height).y + Theme.s2
            width: 440
            height: dropCol.implicitHeight + 2 * Theme.s4

            SeptSlab { anchors.fill: parent; level: 1; cornerRadius: Theme.r2 }

            ColumnLayout {
                id: dropCol
                anchors.fill: parent
                anchors.margins: Theme.s4
                spacing: 0

                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.s5
                    Layout.topMargin: Theme.s2
                    Layout.bottomMargin: Theme.s3
                    textFormat: Text.PlainText
                    text: win.results.length === 0
                          ? qsTr("Nothing matches “%1”").arg(win.query.trim())
                          : qsTr("%1 RESULTS").arg(win.results.length)
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.weight: Font.DemiBold
                    font.letterSpacing: Theme.trackMicro
                    color: Theme.mxBleed ? Theme.mbT2 : Theme.textLabel
                }

                Repeater {
                    model: win.results.slice(0, 8)
                    delegate: Item {
                        id: hit
                        required property var modelData
                        required property int index
                        readonly property bool on: hit.index === win.resultIndex
                        readonly property var cat: SettingsCatalog.category(hit.modelData.cat)
                        Layout.fillWidth: true
                        implicitHeight: 46

                        MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: hit.on ? "deep" : "none"; radius: Theme.r1; wear: false
                            feather: Theme.mbRow; hover: hitHov.hovered && !hit.on }
                        Loader { active: (hit.on || hitHov.hovered) && !Theme.mxBleed; visible: active; anchors.fill: parent
                            sourceComponent: RoseFace {
                                bare: Theme.mxBleed
                                plain: true; asRow: true; on: hit.on; pressed: rfTap2.pressed; hot: hitHov.hovered
                                radius: Theme.r1
                                color: Theme.soften(Theme.litLook[3], hit.on ? 0.35 : 0.2)
                                border.width: hit.on ? 1 : 0
                                border.color: Theme.soften(Theme.iceInk, 0.5)
                            } }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.s5
                            anchors.rightMargin: Theme.s5
                            spacing: Theme.s5
                            // T-0166: a page about a real thing (a device, one of the system's apps) is found by that thing's own icon
                            SetDisc {
                                id: hitThing
                                visible: hitThing.real
                                Layout.preferredWidth: 18; Layout.preferredHeight: 18
                                bare: true; size: 18; glyph: ""
                                want: SetThings.art(SetHeroKinds.forPage(String(hit.modelData.key || "")), null)
                            }
                            Text {
                                visible: !hitThing.real
                                renderType: Theme.textCrisp
                                Layout.preferredWidth: 18
                                horizontalAlignment: Text.AlignHCenter
                                textFormat: Text.PlainText
                                text: hit.modelData.glyph
                                font.family: Theme.fIcon
                                font.pixelSize: Theme.tBody
                                font.weight: Font.Black
                                color: Theme.mxBleed ? Theme.mbT2 : Theme.textSoft
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: hit.modelData.hit ? hit.modelData.hit.label : hit.modelData.title
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody
                                    font.weight: Font.Medium
                                    color: Theme.mxBleed ? Theme.mbT1 : Theme.textValue
                                    elide: Text.ElideRight
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: (hit.cat ? hit.cat.title : "")
                                          + (hit.modelData.hit ? "  ›  " + hit.modelData.title : "")
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    color: Theme.mxBleed ? Theme.mbT3 : Theme.textLabel
                                    elide: Text.ElideRight
                                }
                            }
                            SetKeycap {
                                text: hit.modelData.hit ? qsTr("Setting") : qsTr("Page")
                                mono: false
                            }
                        }
                        HoverHandler { id: hitHov; cursorShape: Qt.PointingHandCursor }
                        Accessible.role: Accessible.Button
                        Accessible.name: hit.modelData.hit ? hit.modelData.hit.label : hit.modelData.title
                        Accessible.focusable: true
                        Accessible.onPressAction: win.openResult(hit.index)
                        TapHandler { id: rfTap2; onTapped: win.openResult(hit.index) }
                    }
                }

                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.s5
                    Layout.topMargin: Theme.s3
                    Layout.bottomMargin: Theme.s2
                    text: (win.results.length > 8 ? qsTr("+%1 more · ").arg(win.results.length - 8) : "")
                          + qsTr("↑ ↓ to move · Enter to open · Esc to clear")
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    color: Theme.mxBleed ? Theme.mbT3 : Theme.textLabel
                }
            }
        }

        // ══ notification drawer ═════════════════════════════════════════
        Rectangle {
            id: drawerScrim
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.45)
            opacity: win.drawer !== "" ? 1 : 0
            visible: drawerScrim.opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }
            TapHandler { onTapped: win.drawer = "" }
        }

        SetNotifyFlyout {
            id: notifyDrawer
            y: 0
            height: surface.height
            open: win.drawer === "notify"
            onCloseRequested: win.drawer = ""
        }

        // the first time Settings opens, the page goes in on the frames after the first one, not all in it (settings-freeze-1212).
        // Last in the surface: an item in front of the others would move the wear seeds
        FirstFrame { slot: pageSlot; open: win.visible }

        // ══ keyboard ════════════════════════════════════════════════════
        // Ctrl+F search · Esc one level up (then close from Home) ·
        // Alt+← / Backspace back · ↑/↓ walk the sidebar when it has focus.
        focus: true
        Keys.onEscapePressed: function (e) {
            e.accepted = true;
            if (win.drawer !== "") {
                win.drawer = "";
                return;
            }
            if (win.searching) {
                win.query = "";
                return;
            }
            if (win.currentCategory !== "") {
                win.goUp();
                return;
            }
            Bus.settingsOpen = false;
        }
        Keys.onPressed: function (e) {
            if (e.key === Qt.Key_F1) {
                // the key every desktop uses for help; the header's help button does the same
                win.openHelp();
                e.accepted = true;
                return;
            }
            if (e.key === Qt.Key_F && (e.modifiers & Qt.ControlModifier)) {
                search.forceActiveFocus();
                search.selectAll();
                e.accepted = true;
            } else if ((e.key === Qt.Key_Left && (e.modifiers & Qt.AltModifier))
                       || (e.key === Qt.Key_Backspace && !search.activeFocus)) {
                if (win.currentCategory !== "") {
                    win.goUp();
                    e.accepted = true;
                }
            } else if ((e.key === Qt.Key_Up || e.key === Qt.Key_Down) && surface.activeFocus) {
                sidebar.forceActiveFocus();
                win.openCategory(win.navList[e.key === Qt.Key_Up
                                             ? Math.max(0, win.navIndex - 1)
                                             : Math.min(win.navList.length - 1, win.navIndex + 1)].id);
                e.accepted = true;
            }
        }
    }

    // ── PROTECTION: is anything guarding the machine? ───────────────────────────
    // The same three probes Home ran on its own (a firewall, an encrypted volume, Secure Boot), now
    // held by the window (round 2) so the Home row, the Rooms row and the index entry of Privacy &
    // security show ONE state: the shield carried its tick while the chip said "0 of 3 on". Probed
    // each time Home is built and each time the window opens.
    property bool protFw: false
    property bool protEnc: false
    property bool protSb: false
    property bool protProbed: false
    property bool protFail: false
    // T-0242 check fault 8: each of the three is its own reading, and each can die on its own —
    // the script answers fw=? / enc=? when systemctl / lsblk themselves gave no answer (its exit
    // code is 0 either way, so deadness is judged per reading, never per exit code). An unknown
    // reading is never said as "off".
    property bool protFwKnown: false
    property bool protEncKnown: false
    property bool protSbKnown: false
    readonly property bool protAllKnown: win.protFwKnown && win.protEncKnown && win.protSbKnown
    readonly property int protScore: (win.protFw ? 1 : 0) + (win.protEnc ? 1 : 0) + (win.protSb ? 1 : 0)
    // The glyph by state: all three on = the shield with the tick ("security-high"); one or two =
    // "security-medium"; none = "security-low"; not probed yet = "security-medium" (no claim either
    // way). medium / low are the icon theme's names for those states. SetDiscArt.js has no drawing
    // for either yet, so SetDisc draws the house outline shield (NyxIcons "shield": outline, no tick,
    // no fill) for both, from the row's / entry's "shield" glyph, until Foundation adds them.
    // settings-hub-1211: what every page is doing now, for Home's rooms and the section tiles
    readonly property SetLive live: SetLive {
        // T-0242 fault 8: a count of three is only said when all three readings answered
        protText: !win.protProbed ? (win.protFail ? qsTr("Not all protections could be checked") : "") : !win.protAllKnown ? qsTr("Not all protections could be checked")
                  : win.protScore === 3 ? qsTr("All 3 protections on") : qsTr("%1 of 3 protections on").arg(win.protScore)
        fwText: !win.protProbed ? (win.protFail ? qsTr("Could not be checked") : "") : !win.protFwKnown ? qsTr("Could not be checked") : win.protFw ? qsTr("On") : qsTr("Off: inbound is open")
        sbText: !win.protProbed ? (win.protFail ? qsTr("Could not be checked") : "") : win.protSb ? qsTr("On") : qsTr("Off")
        userText: win.machineFact("realname") !== "" ? win.machineFact("realname") : win.machineFact("user")
        hostText: win.machineFact("model") !== "" ? win.machineFact("model") : win.machineFact("host")
        cpuText: win.machineFact("cpu")
        mf: ({ user: win.machineFact("user"), host: win.machineFact("host"), model: win.machineFact("model"), cpu: win.machineFact("cpu"), mem: win.machineFact("mem"), os: win.machineFact("os"), kernel: win.machineFact("kernel"),
               admin: win.machineFact("admin") === "yes" || win.machineFact("admindb") === "yes" ? "yes" : "", avatar: win.machineFact("avatar"), prot: win.protProbed, fw: win.protFw, enc: win.protEnc, sb: win.protSb, score: win.protScore,
               fwKnown: win.protFwKnown, encKnown: win.protEncKnown, sbKnown: win.protSbKnown, allKnown: win.protAllKnown, protFail: win.protFail })
    }
    readonly property string protDisc: !win.protProbed || !win.protAllKnown ? "security-medium"
                                       : (win.protScore === 3 ? "security-high"
                                          : (win.protScore === 0 ? "security-low" : "security-medium"))
    // An answer about safety is only ever this visit's (VER-0561). Shown again: what was read before is let go at once.
    // Moving about inside the window (back from the Firewall page, where it may just have been turned off): it is asked
    // again, and the answer before it goes after a quarter of a second, so a quick one changes nothing on screen.
    function forgetProtection() {
        protStale.stop();
        win.protProbed = false; win.protFail = false;
        win.protFw = false; win.protEnc = false; win.protSb = false;
        win.protFwKnown = false; win.protEncKnown = false; win.protSbKnown = false;
    }
    function askProtection() { if (protProbe.running) protProbe.again = true; else protProbe.running = true; }
    function probeProtection() { win.forgetProtection(); win.askProtection(); }
    function recheckProtection() { if (win.visible) { protStale.restart(); win.askProtection(); } }
    onCurrentKeyChanged: if (win.currentKey === "") win.recheckProtection()
    onCurrentCategoryChanged: if (win.currentKey === "") win.recheckProtection()
    Timer { id: protStale; interval: 250; onTriggered: win.forgetProtection() }
    Process {
        id: protProbe
        property bool again: false          // asked while it ran: that answer began before, a new one is taken
        property int code: -1
        property string out: ""
        running: true
        // T-0242 fault 8: `systemctl is-active` prints a word (active/inactive/unknown/failed) when
        // it ran — NO output means systemctl itself died, and that is fw=?, not fw=0. Same for
        // lsblk: its own failure is enc=?, not "no encrypted volume". Secure Boot is read from a
        // file, so it always answers.
        // It has a time limit: a probe that never ends is a check that failed.
        command: ["timeout", "-k", "2", "10", "sh", "-c",
            'f=$(systemctl is-active firewalld 2>/dev/null); u=$(systemctl is-active ufw 2>/dev/null); '
          + 'if [ "$f" = active ] || [ "$u" = active ]; then echo fw=1; '
          + 'elif [ -n "$f" ] || [ -n "$u" ]; then echo fw=0; '
          + 'else echo "fw=?"; fi; '
          + 'if l=$(lsblk -o FSTYPE -n 2>/dev/null); then '
          + 'if printf %s "$l" | grep -q crypto_LUKS; then echo enc=1; else echo enc=0; fi; '
          + 'else echo "enc=?"; fi; '
          + 'p=/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c; '
          + 'if [ -r "$p" ] && [ "$(od -An -t u1 "$p" 2>/dev/null | awk \'{print $NF}\')" = 1 ]; then echo sb=1; else echo sb=0; fi']
        stdout: StdioCollector { onStreamFinished: protProbe.out = String(this.text) }
        onExited: function (code) { protProbe.code = code; }
        onRunningChanged: {
            if (protProbe.running) { protProbe.code = -1; protProbe.out = ""; return; }
            if (protProbe.again) { protProbe.again = false; protProbe.running = true; return; }
            var t = protProbe.out;
            win.forgetProtection();
            if (protProbe.code !== 0 || t.trim() === "") { win.protFail = true; return; }    // a dead probe proves nothing off
            win.protFw = t.indexOf("fw=1") >= 0;
            win.protEnc = t.indexOf("enc=1") >= 0;
            win.protSb = t.indexOf("sb=1") >= 0;
            win.protFwKnown = t.indexOf("fw=?") < 0 && t.indexOf("fw=") >= 0;
            win.protEncKnown = t.indexOf("enc=?") < 0 && t.indexOf("enc=") >= 0;
            win.protSbKnown = t.indexOf("sb=") >= 0;
            win.protProbed = true;
        }
    }

    // ══ THE PLUM HAIRLINE (T-0109) ═════════════════════════════════════════
    // The top light of a hero: one device pixel of the look's plum that fades out before the card's corners (so it
    // never draws a second curve there). Home and every room's landing wear it over their hero; a page wears the same
    // line from SetPage.qml, so the three kinds of place in this window open the same way.
    component PlumLine: Rectangle {
        height: 1
        z: 2
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Theme.soften(Theme.swaPlumLit, 0) }
            GradientStop { position: 0.5; color: Theme.soften(Theme.swaPlumLit, 0.9) }
            GradientStop { position: 1.0; color: Theme.soften(Theme.swaPlumLit, 0) }
        }
    }

    // THE STAGE LIGHT (T-0109): a faint plum light that falls from the hairline over a hero and is gone by its foot, so the
    // hero stands in light on the glass. It is a light, not a fill (the glass shows through it), it takes the hero's own
    // corner (Theme.r2), and it is declared before the column it lights, so it lies under everything drawn there.
    // T-0185: its strength is Theme.stageLightA, one number for this window and SetPage (it stood as a grey sheen).
    component StageLight: Rectangle {
        radius: Theme.r2
        gradient: Gradient {
            GradientStop { position: 0.0; color: Theme.soften(Theme.swaPlumLit, Theme.stageLightA) }
            GradientStop { position: 1.0; color: Theme.soften(Theme.swaPlumLit, 0) }
        }
    }

    // THE ROOM'S OWN PIECE OF SKY (T-0319): behind the cards, in the column's upper right corner, as on every page (SetPage).
    // `room` is the room's id ("" is Home), `over` the column it lies under: the art leaves out what stands in front of it.
    component RoomSky: AppCornerArt {
        property string room: ""
        z: -1
        place: win.skyOn && CornerArtPlaces.ROOMS[room] ? CornerArtPlaces.ROOMS[room] : null
        width: over ? Math.min(420, over.width) : 0; height: 190
        x: over ? over.x + over.width - width : 0
    }

    // ══ HOME ════════════════════════════════════════════════════════════
    // Windows' landing / the macOS account header: who you are, what this
    // machine is, the five things people check most, and the switches they
    // flip most. Every figure is live (Sys, UpdateWatch, Prefs, machine
    // facts); nothing on it is typed.
    // ══ HOME ═════════════════════════════════════════════════════════════
    // The approved Home (.preview-home/shell/StSettingsHome.qml): four sections of the
    // ONE row - ACCOUNT, STATUS, QUICK, ROOMS. It used to be three different card
    // treatments on one page (a two-up account card, the jumbo status board with a ring
    // gauge and a 52 % readout, then cards of rows), plus RECOMMENDED and THIS DEVICE,
    // which only repeated controls that live on Sound, Notifications, Display,
    // Appearance and About. Every figure below is the one the old board showed.
    Component {
        id: homeComponent

        Flickable {
            id: homeFlick
            clip: true
            contentWidth: width
            contentHeight: homeCol.implicitHeight + 2 * Theme.s8
            boundsBehavior: Flickable.StopAtBounds
            ScrollRail { flick: homeFlick }
            Connections { target: homeFlick.Window.window; ignoreUnknownSignals: true; function onActiveFocusItemChanged() { win.revealIn(homeFlick); } }      // Tab into a tile below the fold brings it up (settings-hub-1211)

            // Protection: the window's probe (win.prot*), run again each time Home is built.
            Component.onCompleted: win.recheckProtection()
            // NO DATA YET (round 2): until Sys has measured / (or when its figures are not numbers) the
            // Storage row says "Checking…", shows no percentage and keeps its meter as an EMPTY TRACK, so
            // the row has the height it has with data (the meter row is 64) and nothing moves when the
            // figures land. It never prints "undefined", "NaN" or a "0%" nobody measured.
            readonly property bool diskKnown: typeof Sys.diskText === "string" && Sys.diskText !== ""
                                              && typeof Sys.diskPercent === "number" && isFinite(Sys.diskPercent)
            readonly property int btConnected: {
                var n = 0, d = Sys.btDevices;
                for (var i = 0; i < d.length; i++)
                    if (d[i] && Sys.btLinked(d[i])) n++;
                return n;
            }

            StageLight {
                id: homeStage
                visible: Theme.mxBleed && homeHeroSlot.height > 0
                x: homeCol.x; y: homeCol.y + homeHeroSlot.y
                width: homeCol.width; height: Math.min(homeHeroSlot.height, 260)
            }
            PlumLine {
                id: homeLine
                visible: Theme.mxBleed && homeCol.width > 0
                x: homeCol.x + Theme.s6; y: homeCol.y
                width: Math.max(0, homeCol.width - 2 * Theme.s6)
            }
            ColumnLayout {
                id: homeCol
                // GRAMMAR s3: the one column, centred in the content area, pixel-snapped
                x: Math.max(win.gutter, Math.round((homeFlick.width - width) / 2))
                y: Theme.s8
                width: Math.max(0, Math.min(win.tileMax, homeFlick.width - 2 * win.gutter))
                spacing: Theme.s9

                // ══ settings-hub-1211 · black from the glass: who you are and how the machine is doing, at a glance ══
                Loader { id: homeHeroSlot; Layout.fillWidth: true; active: Theme.mxBleed; visible: active; sourceComponent: SetHero {
                    id: homeHero
                    artItem: Component { Item {
                        SetAvatar { id: homeAv; anchors.horizontalCenter: parent.horizontalCenter; y: Math.max(8, Math.round((parent.height - 118) / 2)); size: 76
                            source: win.machineFact("avatar"); initials: win.initialsOf(win.machineFact("realname") !== "" ? win.machineFact("realname") : win.machineFact("user")) }
                        MbT { anchors.horizontalCenter: parent.horizontalCenter; anchors.top: homeAv.bottom; anchors.topMargin: 10; width: Math.min(Math.ceil(implicitWidth), parent.width); px: 11; tone: 2; elide: Text.ElideRight; text: win.machineFact("user") }
                        MbT { anchors.horizontalCenter: parent.horizontalCenter; anchors.top: homeAv.bottom; anchors.topMargin: 26; width: Math.min(Math.ceil(implicitWidth), parent.width); px: 10; tone: 3; elide: Text.ElideRight; text: win.machineFact("host") }
                    } }
                    title: win.machineFact("realname") !== "" ? win.machineFact("realname") : win.machineFact("user") !== "" ? win.machineFact("user") : qsTr("Your account")
                    status: win.machineFact("admin") === "yes" || win.machineFact("admindb") === "yes" ? qsTr("Administrator") : win.machineFact("user") !== "" ? qsTr("Standard account") : ""
                    sub: [win.machineFact("model"), win.machineFact("cpu").replace(/ w\/.*$/, "").replace(/ with .*$/, ""), win.machineFact("mem")].filter(function (x) { return x !== ""; }).join(" · ")
                    reads: [
                        // T-0242 fault 8: a score and "X is off" only out of readings that answered — an
                        // unknown reading is named as unchecked, never counted as off (and never "hot")
                        { label: qsTr("Protection"), value: win.protProbed && win.protAllKnown ? win.protScore + "/3" : win.protProbed || win.protFail ? qsTr("Not known") : "", pips: 3, pipsOn: win.protProbed ? win.protScore : 0,
                          note: !win.protProbed ? (win.protFail ? qsTr("could not be checked") : qsTr("Checking…"))
                                : !win.protFwKnown ? qsTr("The firewall could not be checked")
                                : !win.protFw ? qsTr("Firewall is off")
                                : !win.protEncKnown ? qsTr("Encryption could not be checked")
                                : !win.protEnc ? qsTr("No encrypted volume")
                                : !win.protSb ? qsTr("Secure Boot is off")
                                : qsTr("Firewall, encryption and Secure Boot"),
                          hot: win.protProbed && win.protFwKnown && !win.protFw, go: function () { win.openKey(win.protFwKnown && !win.protFw ? "firewall" : win.protSbKnown && !win.protSb ? "secboot" : "security"); } },
                        { label: qsTr("Storage"), usage: true, value: homeFlick.diskKnown ? String(Sys.diskPercent) : "", unit: "%", frac: homeFlick.diskKnown ? Sys.diskPercent / 100 : 0,
                          hot: homeFlick.diskKnown && Sys.diskPercent >= 90, hotText: qsTr("FULL"), note: homeFlick.diskKnown ? qsTr("%1 used").arg(Sys.diskText) : qsTr("Measuring…"), go: function () { win.openKey("storage"); } },
                        { label: qsTr("Updates"), value: UpdateWatch.checkedAt > 0 || UpdateWatch.count > 0 ? String(UpdateWatch.count) : "",
                          note: UpdateWatch.restartNeeded ? qsTr("Restart to finish") : UpdateWatch.count > 0 ? qsTr("waiting to install") : UpdateWatch.checkedAt > 0 ? qsTr("Up to date") : qsTr("Not checked yet"), go: function () { win.openKey("updates"); } },
                        Sys.hasBattery ? { label: qsTr("Battery"), value: String(Sys.batteryPercent), unit: "%", frac: Sys.batteryPercent / 100, hot: Sys.batteryPercent <= 10 && !Sys.batteryCharging, hotText: qsTr("LOW"),
                          spark: win.homeSpark, sparkMax: 100,
                          note: [String(Sys.batteryStatusWord), win.homeSparkSpan].filter(function (s) { return s !== ""; }).join(" · "), go: function () { win.openKey("power"); } }
                                       : { label: qsTr("Memory"), usage: true, value: Sys.memText !== "" ? String(Sys.memPercent) : "", unit: "%", frac: Sys.memText !== "" ? Sys.memPercent / 100 : 0, spark: win.homeSpark, sparkMax: 100,
                          note: Sys.memText === "" ? "" : [String(Sys.memText), win.homeSparkSpan].filter(function (s) { return s !== ""; }).join(" · "), go: function () { win.openKey("health"); } }
                    ]
                    SetButton { text: qsTr("Your account"); icon: "user"; onClicked: win.openKey("account") }
                    SetButton { text: qsTr("About this computer"); icon: "info"; onClicked: win.openKey("about") }
                    SetButton { text: qsTr("Find a setting"); icon: "search"; onClicked: { search.forceActiveFocus(); search.selectAll(); } }
                } }
                // what needs you: only when something does, each with the one thing to press
                Loader { id: needs; Layout.fillWidth: true; active: Theme.mxBleed; visible: active && item && item.n > 0; sourceComponent: SetCard {
                    readonly property int n: (nRestart.available ? 1 : 0) + (nFw.available ? 1 : 0) + (nDisk.available ? 1 : 0) + (nNet.available ? 1 : 0)
                    heading: qsTr("Needs you")
                    SetRow { id: nRestart; available: UpdateWatch.restartNeeded; icon: "power"; title: qsTr("Restart to finish updating")
                        sub: UpdateWatch.restartWhat !== "" ? UpdateWatch.restartWhat.charAt(0).toUpperCase() + UpdateWatch.restartWhat.slice(1) : qsTr("Parts of the system were updated and are waiting for a restart"); navigates: true; onActivated: win.openKey("updates") }
                    SetRow { id: nFw; available: win.protProbed && win.protFwKnown && !win.protFw; icon: "shield"; disc: "security-low"; title: qsTr("The firewall is off")
                        sub: qsTr("Anything on your network can reach this computer"); navigates: true; onActivated: win.openKey("firewall") }
                    SetRow { id: nDisk; available: homeFlick.diskKnown && Sys.diskPercent >= 90; icon: "disk"; title: qsTr("The disk is nearly full")
                        sub: homeFlick.diskKnown ? qsTr("%1 used").arg(Sys.diskText) : ""; navigates: true; onActivated: win.openKey("storage") }
                    SetRow { id: nNet; available: NetWatch.portal; icon: "wifi"; title: qsTr("This network wants you to sign in"); sub: Sys.wifiConnected ? Sys.wifiName : ""; navigates: true; onActivated: win.openKey("network") }
                } }
                // the things people flip most: the switch flips it here, the tile opens its page
                Loader { Layout.fillWidth: true; active: Theme.mxBleed; visible: active; sourceComponent: SetCard {
                    heading: qsTr("Quick"); bare: true
                    GridLayout {
                        Layout.fillWidth: true; columns: homeCol.width >= 1000 * Theme.typeScale ? 4 : Theme.typeScale >= 1.5 ? 1 : 2; columnSpacing: Theme.s5; rowSpacing: Theme.s5
                        SetNavTile { quick: true; columns: parent.columns; glyph: "wifi"; title: qsTr("Wi-Fi"); visible: Sys.hasWifi; line: win.live.of("network"); checked: Sys.wifiOn
                            onToggled: Sys.toggleWifi(); onActivated: win.openKey("network") }
                        SetNavTile { quick: true; columns: parent.columns; glyph: "bt"; title: qsTr("Bluetooth"); visible: Sys.btAdapter !== null; line: win.live.of("bluetooth"); checked: Sys.btOn
                            onToggled: Sys.toggleBt(); onActivated: win.openKey("bluetooth") }
                        SetNavTile { quick: true; columns: parent.columns; glyph: Sys.muted ? "sound-off" : "sound-high"; title: qsTr("Sound"); visible: !!Sys.sink; line: win.live.of("sound"); checked: !Sys.muted
                            onToggled: Sys.toggleMute(); onActivated: win.openKey("sound") }
                        SetNavTile { quick: true; columns: parent.columns; glyph: "bell"; title: qsTr("Do not disturb"); line: Sys.dnd ? qsTr("On · alerts wait quietly") : qsTr("Off · alerts show as they arrive"); checked: Sys.dnd
                            onToggled: function (v) { Sys.dnd = v; } onActivated: win.openKey("notifications") }
                    }
                } }
                Loader { id: homeRoomsLd; Layout.fillWidth: true; active: Theme.mxBleed; visible: active; sourceComponent: SetCard {
                    heading: qsTr("Rooms"); bare: true
                    SetTileField {
                        id: homeRooms
                        live: win.live
                        pages: SettingsCatalog.categories.map(function (c) { return { key: "room:" + c.id, title: c.title, blurb: c.blurb }; })
                        // the last card of Home: a tall window is shared out among the room rows, as the
                        // landing does with landCol.rowH; 0 (a short window) keeps every tile its natural size.
                        // T-0242 fault 7: `fill` lifts the tiles' own full-height cap HERE ONLY, so the rows
                        // really take the dealt height and a tall window keeps no dead field under them
                        // (the owner's law: use all space evenly; the landings keep the T-0185 cap)
                        fill: true
                        rowH: Math.max(0, Math.floor((homeFlick.height - 2 * Theme.s8 - homeRoomsLd.y - Theme.s9
                                                      - (homeRooms.rows - 1) * homeRooms.gap) / homeRooms.rows))
                        onOpenKey: function (k) { win.openCategory(k.slice(5)); }
                    }
                } }

                Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
                    sourceComponent: SetCard {
                        heading: qsTr("Account")
                        SetRow {
                            // the machine facts arrive a moment after the window is made: a plain name until then,
                            // never a blank title
                            title: win.machineFact("realname") !== "" ? win.machineFact("realname")
                                   : (win.machineFact("user") !== "" ? win.machineFact("user") : qsTr("Your account"))
                            sub: win.machineFact("admin") === "yes"
                                 ? qsTr("Local account · Administrator") : qsTr("Local account")
                            implicitHeight: Theme.gramRowHero
                            navigates: true
                            onActivated: win.openKey("account")
                            lead: SetAvatar {
                                anchors.centerIn: parent
                                size: 32
                                source: win.machineFact("avatar")
                                initials: win.initialsOf(win.machineFact("user"))
                            }
                        }
                        SetRow {
                            disc: "computer-laptop"
                            title: win.machineFact("host") !== "" ? win.machineFact("host") : qsTr("This computer")
                            sub: win.machineFact("model")
                            valueText: qsTr("Rename")
                            navigates: true
                            onActivated: win.openKey("about")
                        }
                    } }

                Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
                    sourceComponent: SetCard {
                        heading: qsTr("Status")
                        SetRow {
                            disc: win.protDisc
                            icon: "shield"
                            title: qsTr("Protection")
                            // ONE LINE IN EVERY STATE (round 2): it was cut with an ellipsis whenever the
                            // firewall was off. Short words, the Security page's own (Firewall on/off, an
                            // encrypted volume, Secure Boot on/off); the detail is on that page.
                            // T-0242 fault 8: each of the three speaks for its own reading — one whose
                            // reader died says "not checked", and the count is only given when all answered
                            sub: !win.protProbed ? (win.protFail ? qsTr("Not all protections could be checked") : qsTr("Checking…"))
                                 : (!win.protFwKnown ? qsTr("Firewall not checked") : win.protFw ? qsTr("Firewall on") : qsTr("Firewall off"))
                                   + " · " + (!win.protEncKnown ? qsTr("encryption not checked") : win.protEnc ? qsTr("Encrypted volume") : qsTr("No encrypted volume"))
                                   + " · " + (win.protSb ? qsTr("Secure Boot on") : qsTr("Secure Boot off"))
                            chip: !win.protProbed ? "" : !win.protAllKnown ? qsTr("Not fully checked")
                                 : (win.protScore === 3 ? qsTr("Secured")
                                                        : qsTr("%1 of 3 on").arg(win.protScore))
                            chipTone: !win.protAllKnown ? "dim" : win.protScore === 3 ? "ok" : (win.protScore === 0 ? "hot" : "warn")
                            implicitHeight: Theme.gramRowHero
                            navigates: true
                            chevron: false
                            onActivated: win.openKey(win.protFwKnown && !win.protFw ? "firewall" : (win.protSbKnown && !win.protSb ? "secboot" : "security"))
                        }
                        SetRow {
                            disc: "drive-harddisk"
                            title: qsTr("Storage")
                            sub: homeFlick.diskKnown ? Sys.diskText + qsTr(" used") : qsTr("Checking…")
                            meter: homeFlick.diskKnown ? Sys.diskPercent / 100 : 0
                            meterWarm: true
                            usage: true
                            valueText: homeFlick.diskKnown ? Sys.diskPercent + "%" : ""
                            // the slot keeps the width of the widest value in both states (round 3): the
                            // meter's track is the same length while "Checking…" and with the figures
                            valueReserve: "100%"
                            navigates: true
                            onActivated: win.openKey("storage")
                        }
                        SetRow {
                            disc: "system-software-update"
                            title: qsTr("Updates")
                            // "Up to date" only after a check has run (UpdateWatch.checkedAt, the same rule as
                            // SetInstHome); a machine that never checked says so
                            sub: UpdateWatch.count > 0 ? UpdateWatch.label
                                 : (UpdateWatch.checkedAt > 0 ? qsTr("Up to date") : qsTr("Not checked"))
                            chip: UpdateWatch.count > 0 ? String(UpdateWatch.count) : ""
                            chipTone: "warn"
                            navigates: true
                            onActivated: win.openKey("updates")
                        }
                    } }

                Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
                    sourceComponent: SetCard {
                        heading: qsTr("Quick")
                        SetRow {
                            disc: "network-wireless"
                            title: qsTr("Wi-Fi")
                            sub: !Sys.wifiOn ? qsTr("The wireless radio is off")
                                 : (Sys.wifiConnected ? Sys.wifiName : qsTr("Not connected"))
                            chip: Sys.wifiOn ? qsTr("On") : qsTr("Off")
                            chipTone: Sys.wifiOn ? "ok" : "dim"
                            navigates: true
                            onActivated: win.openKey("network")
                        }
                        SetRow {
                            disc: "preferences-system-bluetooth"
                            title: qsTr("Bluetooth")
                            sub: !Sys.btOn ? qsTr("Off")
                                 : homeFlick.btConnected > 0 ? qsTr("On \u00b7 %1 connected").arg(homeFlick.btConnected)
                                                             : qsTr("On · nothing connected")
                            chip: Sys.btOn ? qsTr("On") : qsTr("Off")
                            chipTone: Sys.btOn ? "ok" : "dim"
                            navigates: true
                            onActivated: win.openKey("bluetooth")
                        }
                        SetRow {
                            disc: "preferences-desktop-theme"
                            title: qsTr("Look")
                            sub: Theme.lookMagma ? qsTr("Ember") : qsTr("Glacier")
                            navigates: true
                            onActivated: win.openKey("appearance")
                        }
                    } }

                Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
                    sourceComponent: SetCard {
                        heading: qsTr("Rooms")
                        Repeater {
                            model: SettingsCatalog.categories
                            delegate: SetRow {
                                id: room
                                required property var modelData
                                readonly property int pages: SettingsCatalog.inCategory(room.modelData.id).length
                                // Privacy & security wears the protection state's shield (round 2)
                                disc: room.modelData.id === "privacy" ? win.protDisc
                                                                      : (SetIcons.CATEGORY_DISC[room.modelData.id] || "")
                                icon: SetIcons.CATEGORY_GLYPH[room.modelData.id] || "gear"
                                title: room.modelData.title
                                // System's caption is the approved Home's (round 2); the catalog's blurb for
                                // it ends "power and storage" and is left as it is for its other readers
                                sub: room.modelData.id === "system" ? qsTr("Display, sound, notifications, power and more")
                                                                    : room.modelData.blurb
                                valueText: room.pages > 0 ? String(room.pages) : ""
                                navigates: true
                                onActivated: win.openCategory(room.modelData.id)
                            }
                        }
                    } }
            }
            RoomSky { objectName: "roomSky"; room: ""; over: homeCol }
        }
    }

    // ══ CATEGORY LANDING ════════════════════════════════════════════════
    // Windows 11's "System" page: the room's pages as grouped navigating
    // rows, each with its one-line blurb, in SettingsCatalog `sections` order.
    Component {
        id: landingComponent

        Flickable {
            id: landFlick
            clip: true
            contentWidth: width
            contentHeight: landCol.implicitHeight + 2 * Theme.s8
            boundsBehavior: Flickable.StopAtBounds
            ScrollRail { flick: landFlick }
            Connections { target: landFlick.Window.window; ignoreUnknownSignals: true; function onActiveFocusItemChanged() { win.revealIn(landFlick); } }      // Tab into a tile below the fold brings it up (settings-hub-1211)

            StageLight {
                id: landStage
                visible: landHero.active && landHero.height > 0
                x: landCol.x; y: landCol.y + landHero.y
                width: landCol.width; height: Math.min(landHero.height, 260)
            }
            PlumLine {
                id: landLine
                visible: landHero.active && landCol.width > 0
                x: landCol.x + Theme.s6; y: landCol.y
                width: Math.max(0, landCol.width - 2 * Theme.s6)
            }
            ColumnLayout {
                id: landCol
                // GRAMMAR s3: centred in the content area, pixel-snapped
                x: Math.max(win.gutter, Math.round((landFlick.width - width) / 2))
                y: Theme.s8
                width: Math.max(0, Math.min(win.tileMax, landFlick.width - 2 * win.gutter))
                spacing: Theme.s9
                // (no intro line: the approved pages open on their first section. The section's
                // one-line description is the caption of its row on Home ▸ ROOMS.)

                // the sections as tiles. One-page sections stand together (Sharing · Firmware), and what is left of the window under
                // the hero is dealt out to the rows, so a room with two pages fills it as well as one with seven
                readonly property var secs: {
                    var a = SettingsCatalog.sectionsOf(win.currentCategory), out = [];
                    for (var i = 0; i < a.length; i++) {
                        var last = out.length > 0 ? out[out.length - 1] : null;
                        if (Theme.mxBleed && last && last.title !== "" && a[i].pages.length === 1) { last.title += " · " + a[i].title; last.pages = last.pages.concat(a[i].pages); }
                        else out.push({ title: a[i].title, pages: a[i].pages.slice() });
                    }
                    return out;
                }
                readonly property int most: Math.max(1, Math.floor((landCol.width + 14) / (262 * Theme.typeScale + 14)))
                readonly property int rowsAll: { var n = 0; for (var i = 0; i < landCol.secs.length; i++) n += Math.ceil(landCol.secs[i].pages.length / landCol.most); return Math.max(1, n); }
                readonly property int fixedH: { var h = 0; for (var i = 0; i < landCol.secs.length; i++) h += Theme.s9 + (landCol.secs[i].title !== "" ? 20 + Theme.s4 : 0) + 14 * (Math.ceil(landCol.secs[i].pages.length / landCol.most) - 1); return h; }
                readonly property int rowH: Math.floor((landFlick.height - 2 * Theme.s8 - landHero.height - landCol.fixedH) / landCol.rowsAll)

                Loader { id: landHero; Layout.fillWidth: true; active: Theme.mxBleed && win.currentCategory !== ""; visible: active; sourceComponent: SetRoomHero {
                    room: win.currentCategory; live: win.live
                    facts: win.live.mf
                    onOpenKey: function (k) { win.openKey(k); }
                } }
                Repeater {
                    model: landCol.secs
                    delegate: SetCard {
                        id: secCard
                        required property var modelData
                        heading: secCard.modelData.title
                        tone: win.tone
                        bare: Theme.mxBleed

                        // settings-hub-1211: each page is a tile with what it is doing now (SetLive), not a line in a list
                        Loader { Layout.fillWidth: true; active: Theme.mxBleed; visible: active; sourceComponent: SetTileField {
                            pages: secCard.modelData.pages; live: win.live; most: landCol.most; rowH: landCol.rowH
                            onOpenKey: function (k) { win.openKey(k); }
                        } }

                        Repeater {
                            model: Theme.mxBleed ? [] : secCard.modelData.pages
                            delegate: SetRow {
                                required property var modelData
                                glyph: modelData.glyph
                                title: modelData.title
                                sub: modelData.blurb
                                navigates: true
                                onActivated: win.openKey(modelData.key)
                            }
                        }
                    }
                }
            }
            RoomSky { objectName: "roomSky"; room: win.currentCategory; over: landCol }
        }
    }
}
