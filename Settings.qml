// Nyxus Suxyn — MASTER SETTINGS. The control center, in the shell's own glass.
//
// ══ what this is, and what it is not ═══════════════════════════════════════
// This is THE Settings: one FloatingWindow, one catalog, one control kit. Not
// a second Settings app and not GTK nyxus-settings. SetPagePending.qml is a
// last-resort fallback for a catalog gap (now visible under Developer), not a
// dump door.
//
// ══ the shape — TRK-4300 (owner 2026-11-20, mockup approved) ═══════════════
// Joseph: "I was hoping to get settings and all those pages to look more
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
import QtQuick.Layouts


FloatingWindow {
    id: win

    // ── window ──────────────────────────────────────────────────────────
    title: win.currentPage ? qsTr("Settings — ") + win.currentPage.title : qsTr("Settings")
    // `visible` is driven by a Binding, not a plain `visible: Bus.settingsOpen`.
    // When the compositor or the user closes the window, the window system
    // WRITES `visible = false`, and a plain QML binding is destroyed by any
    // write. After that, no IPC dismiss/engage/open ever mapped it again (the
    // "dead after IPC dismiss" QA bug: reproduced 2026-11-24 headless). A
    // Binding element re-asserts on the next Bus.settingsOpen change.
    Binding { target: win; property: "visible"; value: Bus.settingsOpen }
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

    readonly property int sideW: Theme.wNav      // GRAMMAR s3
    readonly property int colMax: Theme.wColumn  // GRAMMAR s3
    readonly property int gutter: Theme.s9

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
    // the switcher now; SetHubDock.qml is kept on disk, unused.) ONE string, and that is the whole enforcement of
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
    readonly property color iceInteractive: Theme.stateLayer[0]
    readonly property color icePrimary:     Theme.stateLayer[5]
    readonly property color iceHairline:    Theme.lookSeam
    readonly property color icePeak:        Theme.tokenAccentPeak
    readonly property color magmaMark:      Theme.paintLayers.magma[5]
    readonly property color glacierText:    Theme.paintLayers.glacier[5]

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
            emit realname "$(getent passwd "$(id -un)" 2>/dev/null | cut -d: -f5 | cut -d, -f1)"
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
        for (var i = 0; i < all.length; i++) {
            var ipc = all[i].lastIpcObject || {};
            var title = String(all[i].title || ipc.title || "");
            if (title.indexOf("Settings") === 0)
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
                HyprCompat.dispatch("focuswindow title:^(Settings.*)$");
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
    IpcHandler {
        target: "qmlsettings"
        function ready(): string { return "ready"; }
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
    }

    onVisibleChanged: {
        // Closed from outside (WM close, Super+Q): bring the flag back in line
        // so the next open is a real false -> true edge, not a no-op.
        if (!win.visible && Bus.settingsOpen)
            Bus.settingsOpen = false;
        if (win.visible) {
            surface.forceActiveFocus();
            DiagnosticBus.append("rack: window mapped");
        } else {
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

        // ── the window ground — unchanged recipe (TRK-3050 / 3310 / 3745) ──
        // CutRect floor under the Pane so a terminal never shows through
        // (owner photo 2026-08-28); `Theme.surface`, not `elevated`, so a
        // card and the panel it sits on differ (owner 2026-09-06: "it needs
        // deffition"). Arithmetic in SetSlab.qml.
        CutRect {
            anchors.fill: parent
            radius: Theme.r3
            color: Theme.surface
        }

        Pane {
            anchors.fill: parent
            elevation: 2
            radius: Theme.r3
            fill: Theme.panelMid

            CutRect {
                anchors.fill: parent
                radius: Theme.r3
                gradTop:  Theme.swellGroundTop
                gradMid:  Theme.swellGroundMid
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

            ReactiveEdge {
                radiusTL: Theme.r3; radiusTR: Theme.r3
                radiusBR: Theme.r3; radiusBL: Theme.r3
            }

            MirrorEdge {
                radiusTL: Theme.r3; radiusTR: Theme.r3
                radiusBR: Theme.r3; radiusBL: Theme.r3
                depth: 20
                strength: 1.0
            }

            Rectangle {
                anchors.fill: parent
                radius: Theme.r3
                color: "transparent"
                antialiasing: true
                border.width: Theme.hair
                border.color: Theme.soften(win.iceHairline, 0.45)
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.margins: 1
            spacing: 0

            // ══ SIDEBAR ═════════════════════════════════════════════════
            FocusScope {
                id: sidebar
                Layout.preferredWidth: win.sideW
                Layout.fillHeight: true
                activeFocusOnTab: true

                // v2: a flat rail, darker toward the window edge, one hairline
                // on its right where it meets the page (mockup .side).
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.18) }
                        GradientStop { position: 1.0; color: "transparent" }
                    }
                }
                Rectangle {
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: Theme.hair
                    color: FaceKit.instLineSoft
                }

                Keys.onUpPressed: function (e) {
                    win.openCategory(win.navList[Math.max(0, win.navIndex - 1)].id);
                    e.accepted = true;
                }
                Keys.onDownPressed: function (e) {
                    win.openCategory(win.navList[Math.min(win.navList.length - 1, win.navIndex + 1)].id);
                    e.accepted = true;
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.topMargin: Theme.s6
                    anchors.leftMargin: Theme.s5
                    anchors.rightMargin: Theme.s5 + Theme.hair
                    anchors.bottomMargin: Theme.s6
                    spacing: Theme.s2

                    // account header → Accounts
                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 52
                        Layout.bottomMargin: Theme.s4

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.s2
                            spacing: Theme.s5

                            SetAvatar {
                                size: 44
                                source: win.machineFact("avatar")
                                initials: win.initialsOf(win.machineFact("user"))
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    text: win.machineFact("realname") !== "" ? win.machineFact("realname")
                                                                             : win.machineFact("user")
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tHead
                                    font.weight: Font.DemiBold
                                    color: Theme.text
                                    elide: Text.ElideRight
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    text: win.machineFact("admin") === "yes"
                                          ? qsTr("Local account · Administrator")
                                          : qsTr("Local account")
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    color: Theme.textDim
                                    elide: Text.ElideRight
                                }
                            }
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: win.openKey("account") }
                    }

                    // search — an etched field (v2): 32 tall, cut 4 at TL/BR
                    Item {
                        id: searchBox
                        Layout.fillWidth: true
                        Layout.preferredHeight: 32
                        Layout.topMargin: Theme.s2
                        Layout.bottomMargin: Theme.s6

                        SetEtch {
                            anchors.fill: parent
                            cut: Theme.instChamferSm
                            fill: Theme.soften(Theme.void_, 0.50)
                            edge: search.activeFocus ? FaceKit.instFocus : FaceKit.instLine
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.s5
                            anchors.rightMargin: Theme.s5
                            spacing: Theme.s5

                            NyxIcon { name: "search"; size: 16; color: FaceKit.instDim }

                            TextInput {
                                renderType: Theme.textCrisp
                                id: search
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                text: win.query
                                onTextChanged: win.query = text
                                color: Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                selectByMouse: true
                                selectionColor: Theme.soften(win.iceInteractive, 0.45)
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
                                    color: Theme.textDim
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody
                                }
                            }

                            SetKeycap {
                                visible: search.text === "" && !search.activeFocus
                                text: "Ctrl F"
                            }

                            NyxIcon {
                                visible: search.text !== ""
                                name: "x"; size: 16
                                color: clearHov.hovered ? FaceKit.text : FaceKit.instDim
                                HoverHandler { id: clearHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: { search.text = ""; search.forceActiveFocus(); } }
                            }
                        }
                    }

                    // categories
                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentHeight: navCol.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds

                        ColumnLayout {
                            id: navCol
                            width: parent.width
                            spacing: Theme.s2

                            AppNav { cap: qsTr("Settings") }

                            Repeater {
                                model: win.navList
                                delegate: ColumnLayout {
                                    id: navEntry
                                    required property var modelData
                                    required property int index
                                    readonly property bool isDev: navEntry.modelData.id === "developer"
                                    readonly property int pageCount: navEntry.modelData.id === ""
                                                                     ? 0
                                                                     : SettingsCatalog.inCategory(navEntry.modelData.id).length
                                    Layout.fillWidth: true
                                    spacing: 0

                                    // the divider above Developer
                                    Rectangle {
                                        visible: navEntry.isDev
                                        Layout.fillWidth: true
                                        Layout.topMargin: Theme.s4
                                        Layout.bottomMargin: Theme.s4
                                        implicitHeight: Theme.hair
                                        color: FaceKit.instLineSoft
                                    }

                                    AppNav {
                                        icon: win.navIcon(navEntry.modelData.id)
                                        label: navEntry.modelData.title
                                        // pending updates show their number; otherwise the page count
                                        count: navEntry.modelData.id === "updates" && UpdateWatch.count > 0
                                               ? String(UpdateWatch.count)
                                               : (navEntry.pageCount > 0 ? String(navEntry.pageCount) : "")
                                        current: win.currentCategory === navEntry.modelData.id
                                        focusRing: sidebar.activeFocus && current
                                        onTapped: {
                                            win.openCategory(navEntry.modelData.id);
                                            sidebar.forceActiveFocus();
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // where the settings live, and whether they saved
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        Layout.leftMargin: Theme.s4
                        Layout.topMargin: Theme.s3
                        text: SettingsStore.parseError !== ""
                              ? qsTr("settings.json is unreadable — showing defaults, nothing overwritten")
                              : (SettingsStore.status !== "" ? SettingsStore.status
                                                             : "Nyxus Suxyn · " + win.machineFact("host"))
                        color: SettingsStore.parseError !== "" ? Theme.warn : Theme.textDim
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tMicro
                        wrapMode: Text.WordWrap
                    }
                }
            }

            // ══ CONTENT ═════════════════════════════════════════════════
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // header (v2): back · breadcrumb (fTech 700 16, +0.02 em) · bell · help · close,
                // 56 tall, one soft hairline under it
                Item {
                    id: headStrip
                    Layout.fillWidth: true
                    Layout.preferredHeight: Theme.instTitleH
                    z: 10

                    Rectangle {
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: Theme.hair
                        color: FaceKit.instLineSoft
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: win.gutter
                        anchors.rightMargin: Theme.s5
                        spacing: Theme.s5

                        SetChromeBtn {
                            id: back
                            visible: win.currentCategory !== ""
                            icon: "chev"
                            tip: qsTr("Back")
                            onTapped: win.goUp()
                            // the chevron points left
                            rotation: 180
                        }

                        // breadcrumb: [Category ›] Title
                        Row {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: Theme.s4
                            clip: true

                            Text {
                                id: crumbParent
                                visible: win.currentKey !== "" && win.hasLanding
                                anchors.verticalCenter: parent.verticalCenter
                                text: win.currentCat ? win.currentCat.title : ""
                                font.family: FaceKit.fTech
                                font.pixelSize: Theme.instTTitle
                                font.weight: Font.Bold
                                font.letterSpacing: 0.02 * Theme.instTTitle
                                renderType: Theme.textRender
                                color: crumbHov.hovered ? FaceKit.text : FaceKit.instDim
                                HoverHandler { id: crumbHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: win.goUp() }
                            }
                            NyxIcon {
                                visible: crumbParent.visible
                                anchors.verticalCenter: parent.verticalCenter
                                name: "chev"; size: 16
                                color: FaceKit.instDim
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: win.currentPage ? win.currentPage.title
                                      : win.currentCat ? win.currentCat.title
                                      : qsTr("Home")
                                font.family: FaceKit.fTech
                                font.pixelSize: Theme.instTTitle
                                font.weight: Font.Bold
                                font.letterSpacing: 0.02 * Theme.instTTitle
                                renderType: Theme.textRender
                                color: FaceKit.text
                            }
                        }

                        SetChromeBtn {
                            icon: "bell"
                            tip: qsTr("Notifications")
                            active: win.drawer === "notify"
                            pip: win.waitingCount > 0
                            onTapped: win.toggleDrawer("notify")
                        }
                        SetChromeBtn {
                            icon: "help"
                            tip: qsTr("Help")
                            onTapped: Bus.openHelpAt("settings-map")
                        }
                        SetChromeBtn {
                            icon: "x"
                            danger: true
                            tip: qsTr("Close")
                            onTapped: Bus.settingsOpen = false
                        }
                    }
                }

                // room tabs (v2): the sibling pages of the open page's room, one tap apart
                Item {
                    id: roomTabs
                    readonly property var siblings: win.currentKey !== "" && win.currentCategory !== ""
                                                    ? SettingsCatalog.inCategory(win.currentCategory) : []
                    visible: siblings.length > 1
                    Layout.fillWidth: true
                    Layout.bottomMargin: Theme.s8
                    Layout.preferredHeight: visible ? Theme.s8 + tabFlow.implicitHeight + Theme.s6 + Theme.hair : 0
                    z: 9

                    Flow {
                        id: tabFlow
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.topMargin: Theme.s8
                        anchors.leftMargin: win.gutter; anchors.rightMargin: win.gutter
                        spacing: Theme.s4
                        Repeater {
                            model: roomTabs.siblings
                            delegate: SetTab {
                                required property var modelData
                                text: modelData.title
                                current: modelData.key === win.currentKey
                                onTapped: win.openKey(modelData.key)
                            }
                        }
                    }
                    Rectangle {
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: win.gutter; anchors.rightMargin: win.gutter
                        height: Theme.hair
                        color: FaceKit.instLineSoft
                    }
                }

                // body
                Item {
                    id: pageSlot
                    Layout.fillWidth: true
                    Layout.topMargin: roomTabs.visible ? 0 : Theme.s6
                    Layout.fillHeight: true
                    clip: true

                    // Home
                    Loader {
                        anchors.fill: parent
                        active: win.currentCategory === ""
                        visible: active
                        sourceComponent: homeComponent
                    }

                    // a category's landing
                    Loader {
                        anchors.fill: parent
                        active: win.currentCategory !== "" && win.currentKey === ""
                        visible: active
                        sourceComponent: landingComponent
                    }

                    // a page
                    Loader {
                        id: pageLoader
                        anchors.fill: parent
                        asynchronous: false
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
                                "gutter": win.gutter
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
                        color: Theme.warn
                        font.family: Theme.fNum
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

            SetSlab { anchors.fill: parent; level: 1; cornerRadius: Theme.r2 }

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
                    text: win.results.length === 0
                          ? qsTr("Nothing matches “%1”").arg(win.query.trim())
                          : qsTr("%1 RESULTS").arg(win.results.length)
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.weight: Font.DemiBold
                    font.letterSpacing: Theme.trackMicro
                    color: Theme.textDim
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

                        Rectangle {
                            anchors.fill: parent
                            radius: Theme.r1
                            visible: hit.on || hitHov.hovered
                            color: Theme.soften(Theme.paintLayers.glacier[3], hit.on ? 0.35 : 0.2)
                            border.width: hit.on ? 1 : 0
                            border.color: Theme.soften(Theme.tokenAccentInteractive, 0.5)
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.s5
                            anchors.rightMargin: Theme.s5
                            spacing: Theme.s5
                            Text {
                                renderType: Theme.textCrisp
                                Layout.preferredWidth: 18
                                horizontalAlignment: Text.AlignHCenter
                                text: hit.modelData.glyph
                                font.family: Theme.fIcon
                                font.pixelSize: Theme.tBody
                                font.weight: Font.Black
                                color: Theme.textMuted
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    text: hit.modelData.hit ? hit.modelData.hit.label : hit.modelData.title
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody
                                    font.weight: Font.Medium
                                    color: Theme.text
                                    elide: Text.ElideRight
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    text: (hit.cat ? hit.cat.title : "")
                                          + (hit.modelData.hit ? "  ›  " + hit.modelData.title : "")
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    color: Theme.textDim
                                    elide: Text.ElideRight
                                }
                            }
                            SetKeycap {
                                text: hit.modelData.hit ? qsTr("Setting") : qsTr("Page")
                                mono: false
                            }
                        }
                        HoverHandler { id: hitHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: win.openResult(hit.index) }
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
                    color: Theme.textDim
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

    // ══ HOME ════════════════════════════════════════════════════════════
    // Windows' landing / the macOS account header: who you are, what this
    // machine is, the five things people check most, and the switches they
    // flip most. Every figure is live (Sys, UpdateWatch, Prefs, machine
    // facts); nothing on it is typed.
    Component {
        id: homeComponent

        Flickable {
            id: homeFlick
            clip: true
            contentWidth: width
            contentHeight: homeCol.implicitHeight + Theme.s9
            boundsBehavior: Flickable.StopAtBounds
            ScrollRail { flick: homeFlick }

            ColumnLayout {
                id: homeCol
                // GRAMMAR s3: centred in the content area, pixel-snapped
                x: Math.max(win.gutter, Math.round((homeFlick.width - width) / 2))
                width: Math.max(0, Math.min(win.colMax, homeFlick.width - 2 * win.gutter))
                spacing: Theme.s6

                // account + device
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 116
                    SetSlab { anchors.fill: parent; level: 1; cornerRadius: Theme.r2 }

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: Theme.s7
                        spacing: Theme.s7

                        SetAvatar {
                            size: 72
                            source: win.machineFact("avatar")
                            initials: win.initialsOf(win.machineFact("user"))
                        }
                        ColumnLayout {
                            spacing: 2
                            Text {
                                renderType: Theme.textCrisp
                                text: win.machineFact("realname") !== "" ? win.machineFact("realname")
                                                                         : win.machineFact("user")
                                font.family: Theme.fTech
                                font.pixelSize: Theme.tTitle
                                font.weight: Font.DemiBold
                                color: Theme.text
                            }
                            Text {
                                renderType: Theme.textCrisp
                                text: win.machineFact("admin") === "yes"
                                      ? qsTr("Local account · Administrator") : qsTr("Local account")
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tLabel
                                color: Theme.textDim
                            }
                            SetLink { text: qsTr("Manage your account  ›"); onActivated: win.openKey("account") }
                        }
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            implicitWidth: 1
                            Layout.fillHeight: true
                            color: Theme.soften(win.iceHairline, 0.35)
                        }
                        RowLayout {
                            spacing: Theme.s5
                            Text {
                                renderType: Theme.textCrisp
                                text: ""            // laptop
                                font.family: Theme.fIcon
                                font.pixelSize: 34
                                font.weight: Font.Black
                                color: Theme.textMuted
                            }
                            ColumnLayout {
                                spacing: 2
                                Text {
                                    renderType: Theme.textCrisp
                                    text: win.machineFact("host")
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tHead
                                    font.weight: Font.DemiBold
                                    color: Theme.text
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    visible: text !== ""
                                    text: win.machineFact("model")
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tLabel
                                    color: Theme.textDim
                                }
                                SetLink { text: qsTr("Rename"); onActivated: win.openKey("about") }
                            }
                        }
                    }
                }

                // status board (redesign 2026-11-22): protection ring, storage, updates
                SetInstHome {
                    Layout.fillWidth: true
                    onOpenKey: function (k) { win.openKey(k); }
                }

                // quick tiles
                // GRAMMAR 9 rule 1 + 9c2: system items are rows, not
                // side-by-side tiles. At wColumn 680 the three tiles also
                // truncated their values.
                SetCard {
                    heading: qsTr("Quick settings")
                    SetRow {
                        icon: "wifi"
                        title: qsTr("Wi-Fi")
                        valueText: Sys.wifiOn ? (Sys.wifiName || qsTr("On")) : qsTr("Off")
                        navigates: true
                        onActivated: win.openKey("network")
                    }
                    SetRow {
                        readonly property int connected: {
                            var n = 0;
                            var d = Sys.btDevices;
                            for (var i = 0; i < d.length; i++)
                                if (d[i] && d[i].connected) n++;
                            return n;
                        }
                        icon: "bt"
                        title: qsTr("Bluetooth")
                        valueText: !Sys.btOn ? qsTr("Off")
                                   : connected > 0 ? qsTr("On \u00b7 %1 connected").arg(connected)
                                                   : qsTr("On")
                        navigates: true
                        onActivated: win.openKey("bluetooth")
                    }
                    SetRow {
                        icon: "brush"
                        title: qsTr("Look")
                        valueText: Theme.lookMagma ? qsTr("Magma") : qsTr("Glacier")
                        navigates: true
                        onActivated: win.openKey("appearance")
                    }
                }

                // rooms (redesign 2026-11-22): one card per sidebar room
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("ROOMS")
                    font.family: FaceKit.fNum
                    font.pixelSize: Theme.tCaption
                    font.weight: Font.DemiBold
                    font.letterSpacing: 2
                    color: FaceKit.dim
                    Layout.leftMargin: Theme.s2
                }
                // GRAMMAR 9 rule 1 + 9c2: the rooms are system navigation,
                // so they are one column of rows with ring-less glyphs, not a
                // 4-column tile grid.
                SetCard {
                    Repeater {
                        model: SettingsCatalog.categories
                        delegate: SetRow {
                            required property var modelData
                            icon: win.navIcon(modelData.id)
                            title: modelData.title
                            sub: modelData.blurb
                            navigates: true
                            onActivated: win.openCategory(modelData.id)
                        }
                    }
                }

                SetCard {
                    heading: qsTr("Recommended")
                    SetRow {
                        glyph: ""
                        title: qsTr("Volume")
                        sub: Sys.playbackSink ? Sys.sinkLabel(Sys.playbackSink) : qsTr("No output device")
                        SetSlider {
                            width: 240
                            from: 0; to: 1
                            value: Sys.volume
                            format: function (v) { return Math.round(v * 100) + "%"; }
                            onMoved: function (v) { Sys.setVolume(v); }
                        }
                    }
                    SetRow {
                        glyph: ""
                        title: qsTr("Do not disturb")
                        sub: qsTr("Silence notification banners")
                        SetSwitch {
                            checked: Sys.dnd
                            onToggled: function (v) { Sys.dnd = v; }
                        }
                    }
                    SetRow {
                        glyph: ""
                        title: qsTr("Display")
                        sub: qsTr("Brightness, night light, resolution and scale")
                        navigates: true
                        onActivated: win.openKey("display")
                    }
                    SetRow {
                        glyph: ""
                        title: qsTr("Appearance")
                        sub: qsTr("Glacier or Magma, corners, motion")
                        navigates: true
                        onActivated: win.openKey("appearance")
                    }
                }

                SetCard {
                    heading: qsTr("This device")
                    SetRow { glyph: ""; title: qsTr("Processor"); valueText: win.machineFact("cpu") }
                    SetRow { glyph: ""; title: qsTr("Memory"); valueText: win.machineFact("mem") }
                    SetRow {
                        glyph: ""
                        title: qsTr("System")
                        valueText: win.machineFact("os")
                                   + (win.machineFact("kernel") !== "" ? " · " + win.machineFact("kernel") : "")
                    }
                    SetRow {
                        glyph: ""
                        title: qsTr("About this system")
                        navigates: true
                        onActivated: win.openKey("about")
                    }
                }
            }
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
            contentHeight: landCol.implicitHeight + Theme.s9
            boundsBehavior: Flickable.StopAtBounds
            ScrollRail { flick: landFlick }

            ColumnLayout {
                id: landCol
                // GRAMMAR s3: centred in the content area, pixel-snapped
                x: Math.max(win.gutter, Math.round((landFlick.width - width) / 2))
                width: Math.max(0, Math.min(win.colMax, landFlick.width - 2 * win.gutter))
                spacing: Theme.s7

                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: win.currentCat ? win.currentCat.blurb : ""
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel
                    wrapMode: Text.WordWrap
                }

                Repeater {
                    model: SettingsCatalog.sectionsOf(win.currentCategory)
                    delegate: SetCard {
                        id: secCard
                        required property var modelData
                        heading: secCard.modelData.title
                        tone: win.tone

                        Repeater {
                            model: secCard.modelData.pages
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
        }
    }
}
